// 三个常用入口，面板和内存设置分别嵌入通用与告警页。
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            MenuBarSettingsTab()
                .tabItem { Label("菜单栏", systemImage: "menubar.rectangle") }
            AlertsSettingsTab()
                .tabItem { Label("告警", systemImage: "bell") }
            GeneralSettingsTab()
                .tabItem { Label("通用", systemImage: "gearshape") }
        }
        // 窗口尺寸克制：单屏分组，不做复杂仪表盘
        .frame(width: 472, height: 400)
    }
}
