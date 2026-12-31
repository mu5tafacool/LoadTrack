import Metal
import XCTest

final class CoreTests: XCTestCase {
    func testCPUUsage() {
        let start = CPUTicks(busy: 100, idle: 100)
        XCTAssertEqual(CPUTicks(busy: 125, idle: 175).usage(since: start), 0.25)
        XCTAssertEqual(start.usage(since: start), 0)
    }

    func testCPUCounterWrapsAround() {
        let start = CPUTicks(busy: .max - 9, idle: 0)
        XCTAssertEqual(CPUTicks(busy: 10, idle: 20).usage(since: start), 0.5)
    }

    func testHelpersBelongToTheirApp() {
        XCTAssertEqual(AppUsageReader.appName(path: "/Applications/A B.app/Contents/Frameworks/H.app/Contents/MacOS/H"), "A B")
        XCTAssertEqual(AppUsageReader.appName(path: "/usr/libexec/tool"), "tool")
    }

    func testWebProcessesAreCountedWithTheirApp() {
        var reader = AppUsageReader()
        XCTAssertFalse(reader.read().contains { $0.name.hasPrefix("com.apple.WebKit") })
    }

    func testLiveTotalsArePlausible() throws {
        let memory = try XCTUnwrap(SystemReader().usedMemory())
        XCTAssertGreaterThan(memory, 0)
        XCTAssertLessThanOrEqual(memory, ProcessInfo.processInfo.physicalMemory)
        XCTAssertNotNil(SystemReader().cpuTicks())
    }

    func testCoreGroupsAddUpToTheTotal() throws {
        let cores = CoreReader()
        guard let ticks = cores.read() else { throw XCTSkip("No core types on this Mac") }
        let total = try XCTUnwrap(SystemReader().cpuTicks())
        let sum = Double(ticks.performance.busy) + Double(ticks.efficiency.busy)
        XCTAssertEqual(sum / Double(total.busy), 1, accuracy: 0.01)
    }

    /// Background work runs on efficiency cores only, so this checks which group is which.
    func testBackgroundWorkUsesEfficiencyCores() throws {
        let cores = CoreReader()
        guard let idle = cores.read() else { throw XCTSkip("No core types on this Mac") }
        Thread.sleep(forTimeInterval: 0.5)
        let before = try XCTUnwrap(cores.read())
        // Other heavy work, such as a build, would hide the difference between the groups.
        guard before.performance.usage(since: idle.performance) < 0.4 else { throw XCTSkip("This Mac is busy") }
        let end = Date().addingTimeInterval(1.5)
        let work = DispatchGroup()
        for _ in 0..<6 {
            work.enter()
            Thread.detachNewThread {
                pthread_set_qos_class_self_np(QOS_CLASS_BACKGROUND, 0)
                while Date() < end {}
                work.leave()
            }
        }
        // Wait for all of it, so it cannot disturb the next test.
        work.wait()
        let after = try XCTUnwrap(cores.read())
        XCTAssertGreaterThan(after.efficiency.usage(since: before.efficiency), 0.7)
        XCTAssertLessThan(after.performance.usage(since: before.performance), 0.7)
    }

    func testDriverNamesAreParsed() throws {
        let process = try XCTUnwrap(AppGPUReader.process(creator: "pid 414, Window, Server"))
        XCTAssertEqual(process.0, 414)
        XCTAssertEqual(process.1, "Window, Server")
        XCTAssertNil(AppGPUReader.process(creator: "unknown"))
    }

    func testTopListHasTheLeaderOfEachColumn() {
        var apps = (1...9).map { AppUsage(name: "ram\($0)", cpu: 0, memory: UInt64(50 + $0)) }
        apps.append(AppUsage(name: "cpu", cpu: 0.02, memory: 1))
        apps.append(AppUsage(name: "gpu", cpu: nil, gpu: 0.01, memory: nil))
        let top = AppUsageReader.top(apps, count: 6, totalMemory: 100).map(\.name)
        XCTAssertEqual(top.count, 6)
        XCTAssertEqual(top.first, "ram9")
        XCTAssertTrue(top.contains("cpu") && top.contains("gpu"))
    }

    /// Runs known GPU work and compares Metal's own timing with the value from the driver.
    func testGPUTimeMatchesMetal() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw XCTSkip("No GPU") }
        let source = """
        kernel void work(device float *out [[buffer(0)]], uint i [[thread_position_in_grid]]) {
            float x = i; for (int n = 0; n < 20000; n++) { x = metal::sin(x) + 1.0; } out[i] = x;
        }
        """
        let function = try XCTUnwrap(device.makeLibrary(source: source, options: nil).makeFunction(name: "work"))
        let pipeline = try device.makeComputePipelineState(function: function)
        let count = 50_000
        let buffer = try XCTUnwrap(device.makeBuffer(length: count * 4))

        var reader = AppGPUReader()
        _ = reader.read()
        let start = Date()
        var metalTime = 0.0
        while Date().timeIntervalSince(start) < 1.5 {
            let commands = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(commands.makeComputeCommandEncoder())
            encoder.setComputePipelineState(pipeline)
            encoder.setBuffer(buffer, offset: 0, index: 0)
            encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
            encoder.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            metalTime += commands.gpuEndTime - commands.gpuStartTime
        }
        Thread.sleep(forTimeInterval: 0.2)
        let elapsed = Date().timeIntervalSince(start)
        let usage = reader.read()
        guard let own = usage[getpid()] else { throw XCTSkip("No GPU time per app on this Mac") }
        let all = usage.values.reduce(0) { $0 + $1.share }
        print("GPU check: Metal \(metalTime / elapsed), driver \(own.share), all apps \(all)")
        XCTAssertGreaterThan(metalTime, 0.1)
        // Metal's time also contains waiting while other apps use the GPU. So our own share can be
        // lower than Metal's, but not higher, and all apps together must cover it.
        XCTAssertGreaterThan(own.share, 0.1)
        XCTAssertLessThan(own.share * elapsed / metalTime, 1.1)
        XCTAssertGreaterThan(all * elapsed / metalTime, 0.9)
    }

    func testGPUIsPlausible() throws {
        guard let gpu = GPUReader().read() else { throw XCTSkip("No GPU counters on this Mac") }
        XCTAssertTrue((0...1).contains(gpu.usage))
        XCTAssertLessThanOrEqual(gpu.memory, ProcessInfo.processInfo.physicalMemory)
    }

    /// One busy thread must show up as about one core, which also checks the time units.
    func testBusyThreadCountsAsOneCore() throws {
        var reader = AppUsageReader()
        _ = reader.read()
        let end = Date().addingTimeInterval(1)
        while Date() < end {}
        let name = AppUsageReader.appName(path: try XCTUnwrap(Bundle.main.executablePath))
        let own = try XCTUnwrap(reader.read().first { $0.name == name })
        XCTAssertEqual(try XCTUnwrap(own.cpu) * Double(ProcessInfo.processInfo.activeProcessorCount), 1, accuracy: 0.4)
    }

    func testNetworkCountersWrapAround() {
        let start: [UInt16: NetworkReader.Counters] = [4: .init(received: .max - 9, sent: 100), 5: .init(received: 1, sent: 1)]
        // Interface 5 is gone and 6 is new, so neither has a known difference.
        let end: [UInt16: NetworkReader.Counters] = [4: .init(received: 10, sent: 150), 6: .init(received: 999, sent: 999)]
        XCTAssertEqual(NetworkReader.bytes(from: start, to: end), NetworkBytes(received: 20, sent: 50))
    }

    func testNetworkUsageStartsAgainAtMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Istanbul"))
        let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        var usage = NetworkUsage()
        usage.add(NetworkBytes(received: 5_000_000_000, sent: 1), at: midnight.addingTimeInterval(-10), calendar: calendar)
        usage.add(NetworkBytes(received: 5_000_000_000, sent: 1), at: midnight.addingTimeInterval(-5), calendar: calendar)
        XCTAssertEqual(usage.received, 10_000_000_000)
        // The total survives being saved.
        usage = try JSONDecoder().decode(NetworkUsage.self, from: JSONEncoder().encode(usage))
        usage.add(NetworkBytes(received: 7, sent: 3), at: midnight.addingTimeInterval(-1), calendar: calendar)
        XCTAssertEqual(usage.received, 10_000_000_007)
        usage.add(NetworkBytes(received: 7, sent: 3), at: midnight.addingTimeInterval(1), calendar: calendar)
        XCTAssertEqual(usage.received, 7)
        XCTAssertEqual(usage.sent, 3)
    }

    func testNetworkHardwareIsFound() throws {
        XCTAssertFalse(try XCTUnwrap(NetworkReader.counters()).isEmpty)
    }
}
