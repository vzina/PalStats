// 采样引擎：应用内唯一定时源。
//
// 设计要点：
// - 后台 utility QoS 队列定时采样（避免占用主线程/高优先级抢资源）；
// - 快照经主线程回调分发，UI 层唯一数据来源；
// - 刷新档位：低 5s / 中 2s / 高 1s（默认中档，控制自占用与耗电）；
// - 容错：任一采样器失败仅令对应字段为 nil，不影响其他指标；绝不抛错、不刷屏日志；
// - 趋势缓冲按设置时长（2~5 分钟）裁剪。
import Foundation

final class MonitorEngine {

    /// 数据刷新频率档位（耗电/精度权衡，设置页可选）
    enum Tier: Int, CaseIterable {
        case low = 0
        case medium = 1
        case high = 2

        /// 采样间隔（秒）
        var interval: TimeInterval {
            switch self {
            case .low: return 5.0
            case .medium: return 2.0
            case .high: return 1.0
            }
        }

        var label: String {
            switch self {
            case .low: return L("低（5 秒）", "Low (5 sec)")
            case .medium: return L("中（2 秒）", "Medium (2 sec)")
            case .high: return L("高（1 秒）", "High (1 sec)")
            }
        }
    }

    private let cpuSampler = CPUSampler()
    private let memorySampler = MemorySampler()
    private let networkSampler = NetworkSampler()
    private let diskSampler = DiskSampler()
    private let spaceSampler = DiskSpaceSampler()
    private let sensorSampler = SensorSampler(autoStart: false)
    private let batterySampler = BatterySampler()
    private let pressure = MemoryPressureMonitor()
    private var demand = SamplingDemand()
    private var sleeping = false
    private var requestedInterval: TimeInterval?
    private var lastCPU: Date?, lastNetwork: Date?, lastDisk: Date?, lastBattery: Date?

    private let queue = DispatchQueue(label: "com.palstats.monitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let trend: TrendStore
    private var currentInterval: TimeInterval = Tier.medium.interval

    /// 最新快照（仅采样队列写入；UI 请通过快照观察者回调获取，避免跨线程读）
    private(set) var latest: MetricSnapshot = .empty

    // MARK: - 快照观察者（主线程回调）
    //
    // 多个消费方（MenuBarAgent 渲染、PanelModel 图表）各自订阅；
    // 回调统一在主线程分发，UI 层可安全更新 @Published / NSStatusItem。
    private var observers: [UUID: (MetricSnapshot) -> Void] = [:]

    @discardableResult
    func addSnapshotObserver(_ block: @escaping (MetricSnapshot) -> Void) -> UUID {
        let token = UUID()
        queue.sync { observers[token] = block }
        return token
    }

    func removeSnapshotObserver(_ token: UUID) {
        queue.sync { _ = observers.removeValue(forKey: token) }
    }

    init(trendDurationSeconds: Int = 180) {
        trend = TrendStore(duration: TimeInterval(trendDurationSeconds))
    }

    deinit {
        timer?.cancel()
    }

    // MARK: - 生命周期

    /// 启动采样（interval 变更时自动重启定时器）
    func start(interval: TimeInterval) {
        queue.async { [weak self] in
            guard let self else { return }
            self.requestedInterval = interval
            self.reschedule()
        }
    }

    private func reschedule() {
        guard !sleeping, let requestedInterval else { return }
        sensorSampler.setDemand(enabled: demand.needsSensors, lowPower: demand.saving)
        let interval = demand.interval(requestedInterval)
        guard interval != currentInterval || timer == nil else { return }
        let first = timer == nil
        timer?.cancel()
        currentInterval = interval
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(80))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
        if first { tick(forceSpace: true) }
    }

    func configure(metrics: Set<MetricID>, cpuAlert: Bool, temperatureAlert: Bool, lowPower: Bool, inactive: Bool,
                   showSpace: Bool = false, diskAlert: Bool = false) {
        queue.async { [weak self] in
            guard let self else { return }
            self.demand = SamplingDemand(metrics: metrics, cpuAlert: cpuAlert, temperatureAlert: temperatureAlert,
                                         lowPower: lowPower, inactive: inactive, visible: self.demand.visible,
                                         showSpace: showSpace, diskAlert: diskAlert)
            self.reschedule()
        }
    }

    private func suspend() {
        timer?.cancel()
        timer = nil
        sensorSampler.stop()
        networkSampler.reset()
        diskSampler.reset()
        cpuSampler.reset()
        lastCPU = nil; lastDisk = nil; lastNetwork = nil; lastBattery = nil
    }

    func setSleeping(_ value: Bool) {
        queue.async { [weak self] in
            guard let self, self.sleeping != value else { return }
            self.sleeping = value
            if value { self.suspend() } else { self.reschedule() }
        }
    }

    func flushTraffic() { queue.sync { networkSampler.flush() } }

    func stop() {
        queue.async { [weak self] in
            self?.requestedInterval = nil
            self?.suspend()
        }
    }

    /// 趋势时长变更（设置页 2~5 分钟）；转发到采样队列执行，保证线程安全
    func setTrendDuration(_ seconds: TimeInterval) {
        queue.async { [weak self] in
            self?.trend.setDuration(seconds)
        }
    }

    // MARK: - 采样

    private func tick(forceSpace: Bool = false) {
        guard !sleeping, timer != nil else { return }
        let now = Date()
        var reused: Set<MetricID> = []
        if !SamplingDemand.due(&lastCPU, now, demand.fastCPU ? 0 : 5) { reused.insert(.cpu) }
        if !SamplingDemand.due(&lastNetwork, now, demand.fastNetwork ? 0 : 5) { reused.insert(.network) }
        if !SamplingDemand.due(&lastDisk, now, demand.fastDisk ? 0 : 5) { reused.insert(.disk) }
        let cpu = reused.contains(.cpu) ? latest.cpu : cpuSampler.sample()
        let network = reused.contains(.network) ? latest.network : networkSampler.sample(now: now)
        let disk = reused.contains(.disk) ? latest.disk : diskSampler.sample(now: now)
        let battery = SamplingDemand.due(&lastBattery, now, 60) ? batterySampler.sample() : latest.battery
        let space = spaceSampler.sample(now: now, interval: demand.spaceInterval,
                                        alert: demand.diskAlert, force: forceSpace)
        let snapshot = MetricSnapshot(
            timestamp: now,
            cpu: cpu,
            memory: memorySampler.sample(),
            network: network,
            disk: disk,
            sensors: sensorSampler.sample(),
            battery: battery,
            diskSpace: space, diskAlertDue: spaceSampler.alertDue,
            memoryPressure: pressure.current, traffic: networkSampler.today,
            reusedSamples: reused
        )
        latest = snapshot
        trend.append(snapshot)

        let callbacks = Array(observers.values)
        DispatchQueue.main.async {
            for callback in callbacks { callback(snapshot) }
        }
    }

    // 不额外发送采样事件：避免改变 CPU 差分、历史及告警防抖计数。
    func setPanelVisible(_ visible: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.demand.visible = visible
            self.reschedule()
            if !self.demand.needsSensors { self.latest.sensors = SensorGroup(temperatures: [], fans: []) }
            if visible && !self.sleeping {
                self.latest.diskSpace = self.spaceSampler.refresh(now: Date())
                self.latest.diskAlertDue = false
            }
        }
    }

    /// 在采样队列同步提取数据，闭包内不发布 UI 更新。
    func withTrend<T>(_ body: (TrendStore) -> T) -> T {
        queue.sync { body(trend) }
    }
}
