import Darwin

struct CPUTicks: Equatable {
    var busy: UInt32
    var idle: UInt32

    /// Share of all cores in use since `earlier`, 0...1. The counters wrap around.
    func usage(since earlier: CPUTicks) -> Double {
        let busyTicks = Double(busy &- earlier.busy)
        let total = busyTicks + Double(idle &- earlier.idle)
        return total > 0 ? busyTicks / total : 0
    }
}

/// Reads whole-system totals from the kernel. One read takes about a microsecond.
struct SystemReader {
    private let host = mach_host_self()

    func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks // user, system, idle, nice
        return CPUTicks(busy: ticks.0 &+ ticks.1 &+ ticks.3, idle: ticks.2)
    }

    /// App memory + wired + compressed, like "Memory Used" in Activity Monitor.
    func usedMemory() -> UInt64? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let app = UInt64(info.internal_page_count) - min(UInt64(info.purgeable_count), UInt64(info.internal_page_count))
        return (app + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * UInt64(getpagesize())
    }
}
