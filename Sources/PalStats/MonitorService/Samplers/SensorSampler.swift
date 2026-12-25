import Foundation

/// 仅在有需求时轮询。锁只保护调度状态和缓存，不在锁内等待 Helper。
final class SensorSampler {
    typealias Reader = (HelperLauncher.Request) -> SensorGroup?
    private let read: Reader
    private let queue = DispatchQueue(label: "com.palstats.sensor", qos: .utility)
    private let lock = NSLock()
    private var cachedGroup = SensorGroup(temperatures: [], fans: [])
    private var enabled = false
    private var lowPower = false
    private var failures = 0
    private var timer: DispatchSourceTimer?
    private var request: HelperLauncher.Request?
    private var generation: UInt64 = 0

    var helperAvailable: Bool { !sample().isEmpty }

    init(autoStart: Bool = true, read: @escaping Reader = { HelperLauncher.runSensors(timeout: 1, request: $0) }) {
        self.read = read
        if autoStart { start() }
    }

    deinit { stop() }

    func start() { setDemand(enabled: true, lowPower: false) }
    func stop() { setDemand(enabled: false, lowPower: false) }

    func setDemand(enabled requested: Bool, lowPower: Bool) {
        let active = requested && AppCapabilities.canRunHelper
        lock.lock()
        defer { lock.unlock() }
        if !active {
            enabled = false
            generation &+= 1
            timer?.cancel()
            timer = nil
            request?.cancel()
            request = nil
            failures = 0
            cachedGroup = SensorGroup(temperatures: [], fans: [])
            return
        }
        guard !enabled || self.lowPower != lowPower else { return }
        let first = !enabled
        enabled = true
        self.lowPower = lowPower
        // 已经在读取时只更新策略，完成时使用新的周期，不重复拉起进程。
        if request == nil { scheduleLocked(after: first ? 0 : interval) }
    }

    private var interval: TimeInterval {
        min(120, (lowPower ? 30.0 : 15.0) * Double(1 << failures))
    }

    func sample() -> SensorGroup {
        lock.lock()
        defer { lock.unlock() }
        let age = -cachedGroup.sampledAt.timeIntervalSinceNow
        guard age >= 0, age <= (lowPower ? 60 : 30) else {
            return SensorGroup(temperatures: [], fans: [])
        }
        return cachedGroup
    }

    func updateCache(_ group: SensorGroup?) {
        lock.lock()
        defer { lock.unlock() }
        cachedGroup = group ?? SensorGroup(temperatures: [], fans: [])
    }

    // 一次性定时器；取消后即使已有排队事件，也无法重新启动轮询。
    private func scheduleLocked(after delay: TimeInterval) {
        timer?.cancel()
        generation &+= 1
        let id = generation
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + delay, leeway: .milliseconds(delay == 0 ? 0 : 500))
        timer.setEventHandler { [weak self, read] in
            guard let token = self?.begin(id) else { return }
            let result = read(token)
            self?.finish(token, result)
        }
        self.timer = timer
        timer.resume()
    }

    private func begin(_ id: UInt64) -> HelperLauncher.Request? {
        lock.lock()
        defer { lock.unlock() }
        guard enabled, generation == id, request == nil else { return nil }
        timer?.cancel()
        timer = nil
        let token = HelperLauncher.Request()
        request = token
        return token
    }

    private func finish(_ token: HelperLauncher.Request, _ group: SensorGroup?) {
        lock.lock()
        defer { lock.unlock() }
        guard enabled, request === token else { return }
        request = nil
        cachedGroup = group ?? SensorGroup(temperatures: [], fans: [])
        failures = cachedGroup.isEmpty ? min(3, failures + 1) : 0
        scheduleLocked(after: interval)
    }
}
