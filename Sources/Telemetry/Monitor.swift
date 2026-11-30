import Foundation
import Observation

struct Snapshot {
    var cpu: CPUUsage
    var memory: MemoryUsage
    var gpu: GPUUsage?
    var thermals: Thermals
    var battery: Battery?
    var network: NetworkRate
    var disk: DiskStatus
}

/// The most recent values of one metric, oldest first.
struct History {
    static let capacity = 90
    private(set) var values: [Double] = []

    mutating func append(_ value: Double) {
        values.append(value)
        if values.count > Self.capacity {
            values.removeFirst(values.count - Self.capacity)
        }
    }
}

@Observable
final class Monitor {
    static let interval: Duration = .seconds(2)

    private(set) var snapshot: Snapshot?
    /// Per-app usage. Sampled only while the panel is open, because nothing else shows it.
    private(set) var apps: [AppUsage] = []
    var isPanelOpen = false {
        didSet {
            guard isPanelOpen != oldValue else { return }
            processSampler = ProcessSampler()
            apps = []
            if isPanelOpen { _ = processSampler.sample() }
        }
    }
    private(set) var cpuHistory = History()
    private(set) var systemCPUHistory = History()
    private(set) var gpuHistory = History()
    private(set) var memoryHistory = History()
    private(set) var downloadHistory = History()
    private(set) var uploadHistory = History()
    private(set) var powerHistory = History()

    @ObservationIgnored private var cpuSampler = CPUSampler()
    @ObservationIgnored private var networkSampler = NetworkSampler()
    @ObservationIgnored private var diskSampler = DiskSampler()
    @ObservationIgnored private var processSampler = ProcessSampler()
    @ObservationIgnored private let sensors = SensorReader()
    @ObservationIgnored private var lastTick: ContinuousClock.Instant?
    @ObservationIgnored private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    /// Takes one sample. The first call only records baselines for the rate-based metrics.
    func tick() {
        let now = ContinuousClock.now
        let elapsed = lastTick.map { (now - $0) / .seconds(1) } ?? 0
        lastTick = now

        let cpu = cpuSampler.sample()
        let network = networkSampler.sample(elapsed: elapsed)
        let disk = diskSampler.sample(elapsed: elapsed)
        if isPanelOpen, let apps = processSampler.sample() {
            self.apps = apps
        }
        guard let cpu, let network, let disk, let memory = MemorySampler.sample() else { return }

        let thermals = sensors.read()
        let gpu = GPUSampler.sample()
        snapshot = Snapshot(cpu: cpu, memory: memory, gpu: gpu, thermals: thermals,
                            battery: BatterySampler.sample(), network: network, disk: disk)

        cpuHistory.append(cpu.total)
        systemCPUHistory.append(cpu.system)
        gpuHistory.append(gpu?.utilization ?? 0)
        memoryHistory.append(memory.fraction)
        downloadHistory.append(network.download)
        uploadHistory.append(network.upload)
        powerHistory.append(thermals.systemPower ?? 0)
    }
}
