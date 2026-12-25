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
    private var placementObservers = Set<AnyCancellable>()
    var panelAppearance: NSAppearance.Name? { popover.appearance?.name }
    static let size = NSSize(width: 346, height: 474)

    // 使用内容坐标而非带有阴影和箭头的窗口外框。屏幕原点可能为负。
    static func verticalOffset(content: NSRect, visible: NSRect, barBottom: CGFloat) -> CGFloat {
        let top = min(visible.maxY, barBottom)
        return min(top - content.maxY, max(0, visible.minY - content.minY))
    }

    private func keepVisible(below bar: NSWindow) {
        guard let window = popover.contentViewController?.view.window else { return }
        func adjust(_ owner: PopoverPanelController, _ window: NSWindow, _ bar: NSWindow) {
            guard let frame = owner.contentFrameOnScreen, let screen = bar.screen else { return }
            let dy = Self.verticalOffset(content: frame, visible: screen.visibleFrame, barBottom: bar.frame.minY)
            guard dy != 0 else { return }
            window.setFrameOrigin(NSPoint(x: window.frame.minX, y: window.frame.minY + dy))
        }
        // 菜单栏宽度变化时 AppKit 会重新定位弹窗，等这一轮布局完成后再校正。
        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: window)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak window, weak bar] _ in
                guard let self, let window, let bar else { return }
                adjust(self, window, bar)
            }.store(in: &placementObservers)
        adjust(self, window, bar)
    }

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
            if popover.isShown, let bar = button.window { keepVisible(below: bar) }
        }
    }

    // 包括点击外部和 Esc 关闭。
    func popoverDidClose(_ notification: Notification) {
        placementObservers.removeAll()
        model.stop()
    }
}
