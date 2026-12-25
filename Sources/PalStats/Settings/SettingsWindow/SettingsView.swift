// 三个常用入口，面板和内存设置分别嵌入通用与告警页。
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            MenuBarSettingsTab()
                .tabItem { Label(L("菜单栏", "Menu Bar"), systemImage: "menubar.rectangle") }
            AlertsSettingsTab()
                .tabItem { Label(L("告警", "Alerts"), systemImage: "bell") }
            GeneralSettingsTab()
                .tabItem { Label(L("通用", "General"), systemImage: "gearshape") }
        }
        // 窗口尺寸克制：单屏分组，不做复杂仪表盘
        .frame(width: AppLanguage.isChinese ? 472 : 560, height: 400)
    }
}
