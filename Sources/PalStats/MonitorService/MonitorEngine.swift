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
            case .low: return "低（5 秒）"
            case .medium: return "中（2 秒）"
            case .high: return "高（1 秒）"
            }
        }
    }

    private let cpuSampler = CPUSampler()
    private let memorySampler = MemorySampler()
    private let networkSampler = NetworkSampler()
    private let diskSampler = DiskSampler()
    private let spaceSampler = DiskSpaceSampler()
    private let sensorSampler = SensorSampler()
    private let batterySampler = BatterySampler()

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
            guard interval != self.currentInterval || self.timer == nil else { return }
            self.timer?.cancel()
            self.currentInterval = interval

            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            // 下方已立即采样，下一次只在完整周期后执行。
            timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(80))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer

            self.tick() // 立即采样一次，避免首帧空白
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
        }
    }

    /// 趋势时长变更（设置页 2~5 分钟）；转发到采样队列执行，保证线程安全
    func setTrendDuration(_ seconds: TimeInterval) {
        queue.async { [weak self] in
            self?.trend.setDuration(seconds)
        }
    }

    // MARK: - 采样

    private func tick() {
        let now = Date()
        let snapshot = MetricSnapshot(
            timestamp: now,
            cpu: cpuSampler.sample(),
            memory: memorySampler.sample(),
            network: networkSampler.sample(now: now),
            disk: diskSampler.sample(now: now),
            sensors: sensorSampler.sample(),
            battery: batterySampler.sample(),
            diskSpace: spaceSampler.sample(now: now)
        )
        latest = snapshot
        trend.append(snapshot)

        let callbacks = Array(observers.values)
        DispatchQueue.main.async {
            for callback in callbacks { callback(snapshot) }
        }
    }

    // 不额外发送采样事件：避免改变 CPU 差分、历史及告警防抖计数。
    func refreshSpaceOnOpen() {
        queue.async { [weak self] in
            guard let self else { return }
            self.latest.diskSpace = self.spaceSampler.sample(now: Date(), opening: true)
        }
    }

    /// 在采样队列同步提取数据，闭包内不发布 UI 更新。
    func withTrend<T>(_ body: (TrendStore) -> T) -> T {
        queue.sync { body(trend) }
    }
}
