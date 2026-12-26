import Darwin
import Foundation
import IOKit

/// GPU time per process, from the driver's own counters (Apple silicon).
struct AppGPUReader {
    struct Usage {
        /// Short process name from the driver.
        let name: String
        /// Share of the time the GPU worked for this process, 0...1.
        var share: Double
    }

    private let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
    /// GPU nanoseconds per connection to the driver. A process can have several.
    private var known: [UInt64: UInt64] = [:]
    private var lastRead: UInt64?

    /// The first call only stores a starting point and returns nothing.
    mutating func read() -> [pid_t: Usage] {
        var iterator: io_iterator_t = 0
        guard service != 0, IORegistryEntryGetChildIterator(service, kIOServicePlane, &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }

        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let elapsed = lastRead.map { Double(now - $0) }
        var next: [UInt64: UInt64] = [:]
        var result: [pid_t: Usage] = [:]
        while case let client = IOIteratorNext(iterator), client != 0 {
            defer { IOObjectRelease(client) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(client, &id) == KERN_SUCCESS,
                  let queues = property("AppUsage", of: client) as? [[String: Any]],
                  let creator = property("IOUserClientCreator", of: client) as? String,
                  let (pid, name) = Self.process(creator: creator) else { continue }
            let time = queues.reduce(UInt64(0)) { $0 &+ (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0) }
            next[id] = time
            guard let elapsed, elapsed > 0 else { continue }
            // A connection opened since the last read starts at 0.
            let old = known[id] ?? 0
            let share = time > old ? Double(time - old) / elapsed : 0
            result[pid, default: Usage(name: name, share: 0)].share += share
        }
        known = next
        lastRead = now
        return result
    }

    /// "pid 414, WindowServer" -> (414, "WindowServer")
    static func process(creator: String) -> (pid_t, String)? {
        let parts = creator.split(separator: ",", maxSplits: 1)
        guard parts.count == 2, parts[0].hasPrefix("pid "), let pid = pid_t(parts[0].dropFirst(4)) else { return nil }
        return (pid, parts[1].trimmingCharacters(in: .whitespaces))
    }

    private func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
