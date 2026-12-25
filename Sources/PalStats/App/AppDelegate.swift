// AppKit 生命周期入口：组装各模块、启动采样引擎、响应设置变化。
//
// 职责边界：
// - 只做组装与生命周期管理，不承载业务逻辑；
// - 菜单栏 UI → MenuBarAgent；面板 UI → PopoverView；采样 → MonitorService。
import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let settings = AppSettings.shared
    private lazy var engine = MonitorEngine(trendDurationSeconds: settings.trendDurationSeconds)
    private let alertService = AlertService()
    private var statusController: StatusItemController?
    private var cancellables = Set<AnyCancellable>()
    private var screenOff = false
    private var sessionInactive = false

    private func updateDemand() {
        var metrics = Set(settings.visibleMetrics)
        let showSpace = metrics.contains(.disk) && settings.diskStyle != .speed
        if settings.diskStyle != .speed { metrics.remove(.disk) }
        engine.configure(metrics: metrics,
                         cpuAlert: settings.alertsMasterEnabled && settings.cpuAlertEnabled,
                         temperatureAlert: settings.alertsMasterEnabled && settings.temperatureAlertEnabled,
                         lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                         inactive: screenOff || sessionInactive, showSpace: showSpace,
                         diskAlert: settings.diskAlertRule != nil)
    }

    private func observePower() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.publisher(for: name).sink { [weak self] event in
                guard let self else { return }
                switch event.name {
                case NSWorkspace.willSleepNotification: self.engine.setSleeping(true); return
                case NSWorkspace.didWakeNotification: self.engine.setSleeping(false)
                case NSWorkspace.screensDidSleepNotification: self.screenOff = true
                case NSWorkspace.screensDidWakeNotification: self.screenOff = false
                case NSWorkspace.sessionDidResignActiveNotification: self.sessionInactive = true
                case NSWorkspace.sessionDidBecomeActiveNotification: self.sessionInactive = false
                default: break
                }
                self.updateDemand()
            }.store(in: &cancellables)
        }
        NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateDemand() }.store(in: &cancellables)
        settings.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateDemand() }.store(in: &cancellables)
        updateDemand()
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
        engine.flushTraffic()
    }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        // 先注册观察者，再由 refreshTier 的首次发布启动采样，避免错过首帧。
        statusController = StatusItemController(engine: engine, settings: settings)
        UpdateChecker.shared.start()

        // 告警服务：订阅快照评估阈值；状态变化 → 菜单栏文字着色
        //    （告警默认全关：AppSettings 默认值保证 evaluate 全部传 nil 阈值）
        engine.addSnapshotObserver { [weak self] snapshot in
            self?.alertService.evaluate(snapshot)
        }
        alertService.onStateChange = { [weak self] state in
            self?.statusController?.applyAlertState(state)
        }

        // 设置变化 → 引擎同步（刷新档位 / 趋势时长）
        observePower()
        settings.$refreshTier
            .removeDuplicates()
            .sink { [weak self] tier in
                self?.engine.start(interval: tier.interval)
            }
            .store(in: &cancellables)

        settings.$trendDurationSeconds
            .removeDuplicates()
            .sink { [weak self] seconds in
                self?.engine.setTrendDuration(TimeInterval(seconds))
            }
            .store(in: &cancellables)
    }
}
