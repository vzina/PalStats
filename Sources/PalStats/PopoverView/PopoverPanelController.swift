// NSPopover 桥接：承载 SwiftUI 面板视图（AppKit 容器 + SwiftUI 内容混合栈）。
//
// - behavior = .transient：点击面板外部自动关闭（菜单栏工具惯例）；
// - animates = false：简约克制，不做弹出动画（SystemPal 5.2 风格要求）。
import AppKit
import SwiftUI
import Combine

final class PopoverPanelController: NSObject, NSPopoverDelegate {

    private let popover = NSPopover()
    private let model: PanelModel
    private var themeSubscription: AnyCancellable?
    var panelAppearance: NSAppearance.Name? { popover.appearance?.name }
    static let size = NSSize(width: 346, height: 474)

    // 窗口外框还包含系统箭头和透明边距；实际内容以承载视图为准。
    var contentFrameOnScreen: NSRect? {
        guard popover.isShown, let view = popover.contentViewController?.view,
              let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    init(rootView: DetailPanelView) {
        model = rootView.model
        super.init()
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = false
        let host = NSHostingController(rootView: rootView)
        // 首次定位前确定尺寸，避免 SwiftUI 布局后向上扩张覆盖菜单栏。
        host.sizingOptions = []
        popover.contentViewController = host
        popover.contentSize = Self.size
        // 只覆盖弹窗及其内容，nil 交还系统管理；不更改 NSApp.appearance。
        themeSubscription = rootView.settings.$panelTheme.removeDuplicates().sink { [weak popover, weak host] theme in
            popover?.appearance = theme.appearance
            host?.view.appearance = theme.appearance
        }
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            model.start()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if !popover.isShown { model.stop() }
            // 提升为 key window，保证面板内按钮可交互、Esc 可关闭
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // 包括点击外部和 Esc 关闭。
    func popoverDidClose(_ notification: Notification) {
        model.stop()
    }
}
