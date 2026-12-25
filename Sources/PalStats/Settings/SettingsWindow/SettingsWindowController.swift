import AppKit
import SwiftUI
import Combine

// LSUIElement 应用没有常驻主窗口。菜单与快捷键共用同一个窗口，不依赖 SwiftUI 内部选择器。
@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()
    private var languageChange: AnyCancellable?

    private init() {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = L("PalStats 偏好设置", "PalStats Settings")
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        super.init(window: window)
        languageChange = AppLanguage.shared.objectWillChange.receive(on: DispatchQueue.main).sink { [weak window] in
            window?.title = L("PalStats 偏好设置", "PalStats Settings")
        }
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        // 菜单栏代理可能仍在后台；先注册可见窗口，再请求激活。
        if !NSApp.isActive {
            window.orderFrontRegardless()
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
    }
}
