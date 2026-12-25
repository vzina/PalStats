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

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 先注册观察者，再由 refreshTier 的首次发布启动采样，避免错过首帧。
        statusController = StatusItemController(engine: engine, settings: settings)

        // 告警服务：订阅快照评估阈值；状态变化 → 菜单栏文字着色
        //    （告警默认全关：AppSettings 默认值保证 evaluate 全部传 nil 阈值）
        engine.addSnapshotObserver { [weak self] snapshot in
            self?.alertService.evaluate(snapshot)
        }
        alertService.onStateChange = { [weak self] state in
            self?.statusController?.applyAlertState(state)
        }

        // 设置变化 → 引擎同步（刷新档位 / 趋势时长）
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
