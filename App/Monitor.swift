import AppKit
import Observation

/// Reads the values every 5 seconds, and only the ones that are on screen.
/// Network use is always counted, because it is a total for the day.
@MainActor
@Observable
final class Monitor {
    static let interval: TimeInterval = 5
    /// While nothing is on screen. Short, as the network counters start again every 4 GB.
    private static let backgroundInterval: TimeInterval = 15
    static let historyLength = 60 // 5 minutes

    private(set) var cpu = 0.0
    private(set) var usedMemory: UInt64 = 0
    private(set) var history: [Double] = []
    private(set) var gpuHistory: [Double] = []
    private(set) var gpu: GPUUsage?
    /// Usage of the performance and efficiency cores; `nil` on Intel.
    private(set) var cores: (performance: Double, efficiency: Double)?
    /// The 10 biggest users; the desktop panel shows 6 of them.
    private(set) var topApps: [AppUsage] = []
    private(set) var network = NetworkUsage()
    let totalMemory = ProcessInfo.processInfo.physicalMemory
    var memory: Double { Double(usedMemory) / Double(totalMemory) }

    @ObservationIgnored var readsApps = false {
        didSet {
            guard readsApps != oldValue else { return }
            apps = AppUsageReader()
            topApps = [] // Old values would look like current ones.
            guard readsApps else { return }
            _ = apps.read()
            // While already running, the next regular update can be 5 seconds away.
            guard isRunning else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.updateApps() }
        }
    }
    @ObservationIgnored var onUpdate: () -> Void = {}
    @ObservationIgnored private let system = SystemReader()
    @ObservationIgnored private var apps = AppUsageReader()
    @ObservationIgnored private let gpuReader = GPUReader()
    @ObservationIgnored private let coreReader = CoreReader()
    @ObservationIgnored private var lastTicks: CPUTicks?
    @ObservationIgnored private var lastCores: CoreReader.Ticks?
    @ObservationIgnored private var networkReader = NetworkReader()
    @ObservationIgnored private var networkSaved = Date.distantPast
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isRunning = false

    init() {
        if let data = UserDefaults.standard.data(forKey: "network"),
           let saved = try? JSONDecoder().decode(NetworkUsage.self, from: data) { network = saved }
        updateNetwork()
        startTimer()
    }

    func setRunning(_ running: Bool) {
        guard running != isRunning else { return }
        isRunning = running
        startTimer()
        guard running else { return }
        lastTicks = system.cpuTicks()
        lastCores = coreReader.read()
        usedMemory = system.usedMemory() ?? usedMemory
        // A first value soon, instead of after 5 seconds.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.update() }
    }

    private func startTimer() {
        timer?.invalidate()
        let interval = isRunning ? Self.interval : Self.backgroundInterval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateNetwork()
                self?.update()
            }
        }
        // Lets macOS combine this wake-up with others, which saves energy.
        timer.tolerance = interval / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func update() {
        guard isRunning, let ticks = system.cpuTicks() else { return }
        if let lastTicks { cpu = ticks.usage(since: lastTicks) }
        lastTicks = ticks
        usedMemory = system.usedMemory() ?? usedMemory
        gpu = gpuReader.read()
        let coreTicks = coreReader.read()
        if let coreTicks, let lastCores {
            cores = (coreTicks.performance.usage(since: lastCores.performance),
                     coreTicks.efficiency.usage(since: lastCores.efficiency))
        }
        lastCores = coreTicks
        gpuHistory = (gpuHistory + [gpu?.usage ?? 0]).suffix(Self.historyLength)
        history = (history + [cpu]).suffix(Self.historyLength)
        updateApps()
        onUpdate()
    }

    func resetNetwork() {
        updateNetwork()
        network = NetworkUsage()
        saveNetwork()
    }

    func saveNetwork() {
        networkSaved = .now
        UserDefaults.standard.set(try? JSONEncoder().encode(network), forKey: "network")
    }

    private func updateNetwork() {
        network.add(networkReader.read())
        // Not every time, to write less to the disk.
        if abs(networkSaved.timeIntervalSinceNow) >= 60 { saveNetwork() }
    }

    private func updateApps() {
        guard readsApps else { return }
        topApps = AppUsageReader.top(apps.read(), count: 10, totalMemory: totalMemory)
    }
}
