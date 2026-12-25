// 传感器采样器：后台轮询随包 Helper（SMC 温度/风扇），缓存结果供引擎同步读取。
//
// 降级策略（用户确认，必须遵守）：
// - 温度/风扇为 SharedHelper 依赖的可选能力；
// - Helper 缺失 / 读取失败 / 超时（1s）→ 保持空 SensorGroup → UI 自动隐藏，绝不崩溃、不刷屏报错；
// - 正常轮询周期 15s（温度/风扇变化慢，低频轮询控制自身占用）；
//   失败后周期翻倍退避（上限 120s），成功后恢复 15s。
//
// 线程模型：轮询在 utility 队列；缓存读写用 NSLock 保护；
// sample() 由引擎采样队列同步调用，只返回缓存、绝不阻塞等子进程。
import Foundation

final class SensorSampler {

    var helperAvailable: Bool { !sample().isEmpty }

    private static let normalInterval: TimeInterval = 15
    private static let maxBackoffInterval: TimeInterval = 120

    private let lock = NSLock()
    private var cachedGroup = SensorGroup(temperatures: [], fans: [])
    private var currentInterval = normalInterval
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.palstats.sensor", qos: .utility)

    init(autoStart: Bool = true) {
        if autoStart { start() }
    }

    deinit { timer?.cancel() }

    func start() {
        // 沙盒限制：禁止执行外部进程（Helper）→ 传感器能力整体关闭，缓存恒为空组，
        // UI（菜单栏温度/风扇项、面板图表、硬件区）自动隐藏——降级策略统一生效
        guard AppCapabilities.canRunHelper else { return }
        queue.async { [weak self] in
            guard let self else { return }
            self.scheduleTimer(interval: self.currentInterval)
            self.refresh()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
        }
    }

    /// 同步返回缓存的传感器组（引擎采样队列调用；不阻塞、不触发子进程）
    func sample() -> SensorGroup {
        lock.lock()
        defer { lock.unlock() }
        if -cachedGroup.sampledAt.timeIntervalSinceNow > Self.normalInterval * 2 {
            return SensorGroup(temperatures: [], fans: [])
        }
        return cachedGroup
    }

    // MARK: - 私有

    private func scheduleTimer(interval: TimeInterval) {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in self?.refresh() }
        timer.resume()
        self.timer = timer
    }

    func updateCache(_ group: SensorGroup?) {
        lock.lock()
        defer { lock.unlock() }
        cachedGroup = group ?? SensorGroup(temperatures: [], fans: [])
    }

    private func refresh() {
        // 独立串行队列上读取，失败立即清空旧值，保持退避；不阻塞主采样引擎。
        let group = HelperLauncher.runSensors(timeout: 1)
        updateCache(group)
        currentInterval = group == nil ? min(currentInterval * 2, Self.maxBackoffInterval) : Self.normalInterval
        scheduleTimer(interval: currentInterval)
    }
}
