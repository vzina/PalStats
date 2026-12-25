// 通用设置：开机自启、权限引导和版本信息。
//
// 权限引导原则（产品规格）：温和说明用途、不强制、可拒绝。
import SwiftUI
import ServiceManagement

struct GeneralSettingsTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        Form {
            Section {
                Toggle("开机自启", isOn: launchAtLoginBinding)
                Picker("刷新频率", selection: Binding(get: { settings.refreshTier }, set: settings.setRefreshTier)) {
                    ForEach(MonitorEngine.Tier.allCases, id: \.self) { tier in
                        Text(tier.label).tag(tier)
                    }
                }.help("刷新越频繁，耗电越高。")
            }
            PanelSettingsSection()
            Section {
                DisclosureGroup("权限与辅助工具") {
                    VStack(alignment: .leading, spacing: 10) {
                        permissionLine("基础监控", "统计数据只保存在本机，无需额外授权。")
                        permissionLine("通知", "首次开启告警时请求授权。拒绝后，菜单栏仍会标红。")
                        if AppCapabilities.isSandboxed {
                            permissionLine("沙盒限制", "不读取温度和风扇，不释放文件缓存，进程列表只读。")
                        } else {
                            permissionLine("温度与风扇", "随附的辅助工具只读取传感器，不控制风扇。无法读取时自动隐藏。")
                            permissionLine("退出应用", "只请求当前用户的普通应用正常退出，不强制终止受保护的系统进程。")
                            permissionLine("文件缓存", "手动释放时由系统请求管理员授权，可取消。不保存密码，不回收 App 内存，不保证提速。")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading).padding(.vertical, 6)
                }
            }
            Section("关于 PalStats") {
                LabeledContent("当前版本") {
                    Text(AppVersion.current.label).monospacedDigit().textSelection(.enabled)
                }
                HStack(spacing: 18) {
                    if !AppCapabilities.isSandboxed {
                        Button(updates.checking ? "正在检查更新…" : "检查更新…") { updates.check() }
                            .disabled(updates.checking)
                            .help("仅点击时查询 GitHub 上的最新正式版，不自动下载安装。")
                    }
                    Link("更新记录", destination: URL(string: "https://github.com/vzina/PalStats/releases")!)
                    Link("反馈问题", destination: URL(string: "https://github.com/vzina/PalStats/issues")!)
                }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 8)
    }

    private func permissionLine(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.system(size: 12, weight: .medium)).frame(width: 68, alignment: .leading)
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }

    /// 开机自启：SMAppService.mainApp（macOS 13+，替代已废弃的旧 ServiceManagement API）。
    /// 容错：注册/注销失败（如签名无效）时恢复开关原状，不崩溃、不弹窗刷屏。
    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { settings.launchAtLogin },
            set: { newValue in
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    settings.setLaunchAtLogin(newValue)
                } catch {
                    // 失败：保持原状态（@Published 未变，UI 自动回弹）
                    settings.setLaunchAtLogin(!newValue)
                }
            }
        )
    }
}
