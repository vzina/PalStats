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
    private var autoReleaseOver = 0
    private var autoReleaseActive = false

    /// 每份快照评估一次（主线程）。
    func evaluate(_ snapshot: MetricSnapshot) {
        let masterOn = settings.alertsMasterEnabled

        let events = evaluator.evaluate(
            snapshot,
            cpuThreshold: masterOn && settings.cpuAlertEnabled ? settings.cpuAlertThreshold : nil,
            memoryThreshold: masterOn && settings.memoryAlertEnabled ? settings.memoryAlertThreshold : nil,
            temperatureThreshold: masterOn && settings.temperatureAlertEnabled ? settings.temperatureAlertThreshold : nil)

        // 上升沿 → 系统通知（每轮触发只发一次）
        if events.cpuTriggered, let value = snapshot.cpu?.overallPercent {
            notifications.post(title: "PalStats 告警：CPU",
                               body: "CPU 负载 \(Format.percent(value))，超过阈值 \(Format.percent(settings.cpuAlertThreshold))")
        }
        if events.memoryTriggered, let value = snapshot.memory?.usedPercent {
            notifications.post(title: "PalStats 告警：内存",
                               body: "内存占用 \(Format.percent(value))，超过阈值 \(Format.percent(settings.memoryAlertThreshold))")
        }
        if events.temperatureTriggered, let value = snapshot.sensors.cpuTemperature?.value {
            notifications.post(title: "PalStats 告警：温度",
                               body: "CPU 温度 \(String(format: "%.0f", value))°C，超过阈值 \(String(format: "%.0f", settings.temperatureAlertThreshold))°C")
        }

        // 内存阈值行为（内存设置 Tab）：达到 memoryThresholdPercent 且选择「自动释放缓存」时尝试回收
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
        let behaviorOn = settings.memoryThresholdBehavior == .autoRelease
        guard behaviorOn, let usage = snapshot.memory else {
            autoReleaseOver = 0
            autoReleaseActive = false
            return
        }
        let threshold = Double(settings.memoryThresholdPercent)
        let value = usage.usedPercent
        if value >= threshold {
            autoReleaseOver += 1
            // 连续 3 次越限才行动（防抖），且每轮触发只尝试一次
            if autoReleaseOver >= AlertEvaluator.triggerSamples, !autoReleaseActive {
                autoReleaseActive = true
                attemptAutoRelease(usedPercent: value)
            }
        } else if value <= threshold - AlertEvaluator.recoverHysteresis {
            autoReleaseOver = 0
            autoReleaseActive = false
        } else {
            autoReleaseOver = 0
        }
    }

    private func attemptAutoRelease(usedPercent: Double) {
        reclaimer.reclaim(.automatic) { [weak self] result in
            guard let self else { return }
            // 如实反馈能力边界，禁止夸大宣传
            switch result {
            case .success:
                self.notifications.post(
                    title: "PalStats：已尝试释放文件缓存",
                    body: "内存占用 \(Format.percent(usedPercent))。已执行缓存回收；macOS 可能按需回填，效果有限。")
            case .requiresAdmin:
                self.notifications.post(
                    title: "PalStats：缓存释放需要管理员权限",
                    body: "后台不会请求管理员授权。可在面板中点击“释放文件缓存…”手动授权。")
            case .unavailable, .cancelled, .busy, .failed:
                break // 环境不支持：静默，不打扰
            }
        }
    }
}
