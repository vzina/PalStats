import SwiftUI

struct PanelSettingsSection: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Section {
            Picker("趋势图时长", selection: Binding(get: { settings.trendDurationSeconds },
                                                  set: settings.setTrendDurationSeconds)) {
                ForEach(Array(stride(from: 120, through: 300, by: 30)), id: \.self) { seconds in
                    Text(Format.window(seconds)).tag(seconds)
                }
            }
            Picker("面板外观", selection: $settings.panelTheme) {
                Text("跟随系统").tag(PanelTheme.system)
                Text("浅色").tag(PanelTheme.light)
                Text("深色").tag(PanelTheme.dark)
            }.pickerStyle(.segmented).help("只改变详情面板，不影响菜单栏和偏好设置窗口。")
        } header: { Text("详情面板") }
    }
}
