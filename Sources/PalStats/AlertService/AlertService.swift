// 告警服务：编排「阈值评估 → 系统通知 → 菜单栏图标变色 → 内存自动释放」。
//
// 产品规则（严格遵守）：
// - 告警默认全部关闭（AppSettings 默认值 + 本服务传 nil 阈值双保险）；
// - 触发时：菜单栏文字变红（IconStateBridge）+ 系统通知（一次上升沿只发一次，不重复骚扰）；
// - 不做任何阻塞弹窗；
// - 内存「自动释放缓存」行为受能力边界约束：purge 需管理员权限、仅回收文件缓存、效果有限，
//   结果如实经通知反馈，不夸大。
//
// 线程：evaluate 由引擎快照观察者回调驱动（主线程），内部无并发问题。
import Foundation

final class AlertService {

    private let settings = AppSettings.shared
    private let evaluator = AlertEvaluator()
    private let notifications = NotificationService.shared
    private let reclaimer = CacheReclaimer.shared

    /// 状态变化回调（主线程）：驱动菜单栏图标着色
    var onStateChange: ((AlertState) -> Void)?
    private var lastPublishedState = AlertState()

    // 内存阈值行为（内存设置 Tab）的独立防抖：与告警通知阈值解耦
    private var autoRelease = AlertEvaluator.Channel()

    /// 每份快照评估一次（主线程）。
    func evaluate(_ snapshot: MetricSnapshot) {
        let masterOn = settings.alertsMasterEnabled
        let diskRule = settings.diskAlertRule

        let events = evaluator.evaluate(
            snapshot,
            cpuThreshold: masterOn && settings.cpuAlertEnabled ? settings.cpuAlertThreshold : nil,
            memoryThreshold: masterOn && settings.memoryAlertEnabled ? settings.memoryAlertThreshold : nil,
            temperatureThreshold: masterOn && settings.temperatureAlertEnabled ? settings.temperatureAlertThreshold : nil,
            diskThreshold: diskRule)

        // 上升沿 → 系统通知（每轮触发只发一次）
        if events.cpuTriggered, let value = snapshot.cpu?.overallPercent {
            let load = Format.percent(value)
            let threshold = Format.percent(settings.cpuAlertThreshold)
            notifications.post(title: L("PalStats 告警：CPU", "PalStats: High CPU Load"),
                               body: L("CPU 负载 \(load)，超过阈值 \(threshold)",
                                       "CPU load is \(load), above the \(threshold) threshold."))
        }
        if events.memoryTriggered, let value = snapshot.memory?.usedPercent {
            let usage = Format.percent(value)
            let threshold = Format.percent(settings.memoryAlertThreshold)
            notifications.post(title: L("PalStats 告警：内存", "PalStats: High Memory Usage"),
                               body: L("内存占用 \(usage)，超过阈值 \(threshold)",
                                       "Memory usage is \(usage), above the \(threshold) threshold."))
        }
        if events.temperatureTriggered, let value = snapshot.sensors.cpuTemperature?.value {
            let temperature = String(format: "%.0f", value)
            let threshold = String(format: "%.0f", settings.temperatureAlertThreshold)
            notifications.post(title: L("PalStats 告警：温度", "PalStats: High CPU Temperature"),
                               body: L("CPU 温度 \(temperature)°C，超过阈值 \(threshold)°C",
                                       "CPU temperature is \(temperature)°C, above the \(threshold)°C threshold."))
        }

        if events.diskTriggered, let space = snapshot.diskSpace, let diskRule {
            let available = Format.diskBytes(space.available)
            notifications.post(title: L("PalStats：系统盘空间不足", "PalStats: Low Startup Disk Space"),
                               body: L("可用 \(available)，低于阈值 \(diskRule.label)。",
                                       "Available space is \(available), below the \(diskRule.label) threshold."))
        }

        // 自动释放使用独立阈值，不跟随通知总开关。
        evaluateMemoryAction(snapshot)

        // 状态变化 → 回调（图标变色）
        let newState = evaluator.state
        if newState != lastPublishedState {
            lastPublishedState = newState
            onStateChange?(newState)
        }
    }

    /// 用户开启告警总开关时温和请求通知授权（可拒绝，不强制）
    func requestNotificationAuthorizationIfNeeded() {
        notifications.requestAuthorizationIfNeeded()
    }

    // MARK: - 内存自动释放（降级容错：不假设成功）

    private func evaluateMemoryAction(_ snapshot: MetricSnapshot) {
        let enabled = settings.memoryThresholdBehavior == .autoRelease && AppCapabilities.canReleaseCache
        let value = snapshot.memory.flatMap { $0.totalBytes > 0 ? $0.usedPercent : nil }
        let threshold = enabled ? Double(settings.memoryThresholdPercent) : nil
        if autoRelease.observe(value, threshold: threshold) == .triggered, let value {
            attemptAutoRelease(usedPercent: value)
        }
    }

    private func attemptAutoRelease(usedPercent: Double) {
        reclaimer.reclaim(.automatic) { [weak self] result in
            guard let self else { return }
            // 如实反馈能力边界，禁止夸大宣传
            switch result {
            case .success:
                let usage = Format.percent(usedPercent)
                self.notifications.post(
                    title: L("PalStats：已尝试释放文件缓存", "PalStats: Attempted to Clear File Cache"),
                    body: L("内存占用 \(usage)。已执行缓存回收；macOS 可能按需回填，效果有限。",
                            "Memory usage was \(usage). PalStats ran cache cleanup, but macOS may refill the cache as needed, limiting the benefit."))
            case .requiresAdmin:
                self.notifications.post(
                    title: L("PalStats：缓存释放需要管理员权限", "PalStats: Administrator Approval Required"),
                    body: L("后台不会请求管理员授权。可在面板中点击“释放文件缓存…”手动授权。",
                            "PalStats won’t ask for administrator approval in the background. Click “Clear File Cache…” in the panel to authorize it."))
            case .unavailable, .cancelled, .busy, .failed:
                break // 环境不支持：静默，不打扰
            }
        }
    }
}
