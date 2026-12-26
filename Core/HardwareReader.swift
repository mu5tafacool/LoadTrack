import Darwin
import Foundation
import IOKit

struct GPUUsage: Equatable {
    /// 0...1
    var usage: Double
    /// Part of the shared memory, already included in the RAM total.
    var memory: UInt64
}

/// Reads the graphics processor from the driver's own counters.
struct GPUReader {
    private let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))

    func read() -> GPUUsage? {
        guard service != 0,
              let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
              let percent = stats["Device Utilization %"] as? Int else { return nil }
        let memory = stats["In use system memory"] as? Int ?? 0
        return GPUUsage(usage: Double(percent) / 100, memory: UInt64(max(0, memory)))
    }
}

/// Performance and efficiency cores of Apple silicon, counted separately.
struct CoreReader {
    struct Ticks: Equatable {
        var performance = CPUTicks(busy: 0, idle: 0)
        var efficiency = CPUTicks(busy: 0, idle: 0)
    }

    private let host = mach_host_self()
    /// Whether each core is a performance core; empty when macOS does not say (Intel).
    private let isPerformance: [Bool]

    init() {
        var types: [Int: Bool] = [:]
        for index in 0..<ProcessInfo.processInfo.processorCount {
            let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus/cpu\(index)")
            guard entry != 0 else { continue }
            defer { IOObjectRelease(entry) }
            func data(_ key: String) -> Data? {
                IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data
            }
            guard let type = data("cluster-type")?.first else { continue }
            types[data("logical-cpu-id")?.first.map(Int.init) ?? index] = type == UInt8(ascii: "P")
        }
        let count = ProcessInfo.processInfo.processorCount
        isPerformance = types.count == count ? (0..<count).compactMap { types[$0] } : []
    }

    func read() -> Ticks? {
        var count: natural_t = 0
        var size: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        guard !isPerformance.isEmpty,
              host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS,
              let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.size)) }
        guard Int(count) == isPerformance.count else { return nil }

        var ticks = Ticks()
        for core in isPerformance.indices {
            func value(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)]) }
            let busy = value(CPU_STATE_USER) &+ value(CPU_STATE_SYSTEM) &+ value(CPU_STATE_NICE)
            let group: WritableKeyPath<Ticks, CPUTicks> = isPerformance[core] ? \.performance : \.efficiency
            ticks[keyPath: group].busy &+= busy
            ticks[keyPath: group].idle &+= value(CPU_STATE_IDLE)
        }
        return ticks
    }
}
