import SwiftUI

struct PanelSettingsSection: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Section {
            Picker(L("趋势图时长", "Chart time range"), selection: Binding(
                get: { settings.trendDurationSeconds }, set: settings.setTrendDurationSeconds
            )) {
                ForEach(Array(stride(from: 120, through: 300, by: 30)), id: \.self) { seconds in
                    Text(Format.window(seconds)).tag(seconds)
                }
            }
            Picker(L("面板外观", "Appearance"), selection: $settings.panelTheme) {
                Text(L("跟随系统", "System")).tag(PanelTheme.system)
                Text(L("浅色", "Light")).tag(PanelTheme.light)
                Text(L("深色", "Dark")).tag(PanelTheme.dark)
            }.pickerStyle(.segmented).help(L("只改变详情面板，不影响菜单栏和偏好设置窗口。",
                                             "Applies only to the details panel, not the menu bar or settings window."))
        } header: { Text(L("详情面板", "Details Panel")) }
    }
}
