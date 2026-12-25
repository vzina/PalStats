// PalStats 应用入口。
//
// 架构说明：
// - 菜单栏部分使用 AppKit（NSStatusItem），弹窗/设置面板使用 SwiftUI，混合栈；
// - LSUIElement=YES（Info.plist），无 Dock 图标，纯菜单栏常驻应用；
// - 数据层（MonitorService）与视图层（PopoverView/Settings）完全解耦。
import SwiftUI

@main
struct PalStatsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var language = AppLanguage.shared

    var body: some Scene {
        // 偏好设置窗口：右键菜单「偏好设置…」或 ⌘, 打开。
        Settings {
            EmptyView()
        }.commands {
            CommandGroup(replacing: .appSettings) {
                Button(L("偏好设置…", "Settings…")) { SettingsWindowController.shared.present() }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
