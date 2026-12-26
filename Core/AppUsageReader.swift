import Darwin
import Foundation

struct AppUsage: Identifiable, Equatable {
    let name: String
    /// Share of all cores, 0...1, so it can be compared with the total.
    /// `nil`, like `memory`, for system services that macOS does not let us read.
    var cpu: Double?
    /// Share of GPU time, 0...1.
    var gpu = 0.0
    var memory: UInt64?
    var id: String { name }
}

/// Usage per app, with helper processes added to their app. macOS does not let a normal app
/// read processes of other users, so system services such as WindowServer only have a GPU value.
struct AppUsageReader {
    private struct Known {
        let start: UInt64
        let name: String
        var time: UInt64
    }

    private var known: [pid_t: Known] = [:]
    private var lastRead: UInt64?
    private var gpuReader = AppGPUReader()

    /// The first call only stores a starting point, so its CPU values are 0.
    mutating func read() -> [AppUsage] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let now = mach_absolute_time()
        // Process times and this clock use the same unit.
        let elapsed = lastRead.map { Double(now - $0) * Double(ProcessInfo.processInfo.activeProcessorCount) }

        var next: [pid_t: Known] = [:]
        var apps: [String: AppUsage] = [:]
        for pid in pids.prefix(max(0, Int(count))) where pid > 0 {
            var info = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard result == 0 else { continue }
            let time = info.ri_user_time + info.ri_system_time
            // The start time tells a reused process id from the old process.
            let old = known[pid].flatMap { $0.start == info.ri_proc_start_abstime ? $0 : nil }
            guard let name = old?.name ?? Self.name(of: pid) else { continue }
            next[pid] = Known(start: info.ri_proc_start_abstime, name: name, time: time)

            var cpu = 0.0
            if let old, let elapsed, elapsed > 0, time > old.time { cpu = Double(time - old.time) / elapsed }
            var app = apps[name] ?? AppUsage(name: name, cpu: 0, memory: 0)
            app.cpu = (app.cpu ?? 0) + cpu
            app.memory = (app.memory ?? 0) + info.ri_phys_footprint
            apps[name] = app
        }
        for (pid, usage) in gpuReader.read() {
            let name = next[pid]?.name ?? Self.path(of: pid).map(Self.appName) ?? usage.name
            apps[name, default: AppUsage(name: name)].gpu += usage.share
        }
        known = next
        lastRead = now
        return Array(apps.values)
    }

    /// The biggest users of CPU, GPU and RAM in one list: the top two of each, then the next ones.
    static func top(_ apps: [AppUsage], count: Int, totalMemory: UInt64) -> [AppUsage] {
        func memory(_ app: AppUsage) -> Double { Double(app.memory ?? 0) / Double(totalMemory) }
        func share(_ app: AppUsage) -> Double { max(app.cpu ?? 0, app.gpu, memory(app)) }
        let rankings = [apps.sorted { ($0.cpu ?? 0) > ($1.cpu ?? 0) }, apps.sorted { $0.gpu > $1.gpu },
                        apps.sorted { memory($0) > memory($1) }]
        var names = Set<String>()
        var result: [AppUsage] = []
        for app in rankings.flatMap({ $0.prefix(2) }) + apps.sorted(by: { share($0) > share($1) })
        where result.count < count && names.insert(app.name).inserted {
            result.append(app)
        }
        return result.sorted { share($0) > share($1) }
    }

    /// "/Applications/A.app/.../A Helper.app/..." -> "A"; without an app, the file name.
    static func appName(path: String) -> String {
        let parts = path.split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        return parts.last.map(String.init) ?? path
    }

    /// Web pages run in WebKit processes outside their app, so those get the name of the app
    /// that shows them. "Web pages" is left for when macOS does not tell.
    private static func name(of pid: pid_t) -> String? {
        guard let path = path(of: pid) else { return nil }
        let name = appName(path: path)
        guard name.hasPrefix("com.apple.WebKit") else { return name }
        guard let owner = responsiblePID?(pid), owner > 0, owner != pid,
              let ownerPath = Self.path(of: owner) else { return "Web pages" }
        return appName(path: ownerPath)
    }

    /// Not a public function, so it is looked up by name and may be missing in a later macOS.
    private static let responsiblePID: (@convention(c) (pid_t) -> pid_t)? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(defaultHandle, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    private static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }
}
