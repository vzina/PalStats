// 通用设置：开机自启、权限引导和版本信息。
//
// 权限引导原则（产品规格）：温和说明用途、不强制、可拒绝。
import SwiftUI
import ServiceManagement

struct GeneralSettingsTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var language = AppLanguage.shared

    var body: some View {
        Form {
            Section {
                Picker(L("界面语言", "Language"), selection: Binding(get: { language.choice }, set: { language.select($0) })) {
                    Text(L("跟随系统", "System Default")).tag(AppLanguage.Choice.system)
                    Text("简体中文").tag(AppLanguage.Choice.chinese)
                    Text("English").tag(AppLanguage.Choice.english)
                }
                Toggle(L("开机自启", "Open at login"), isOn: launchAtLoginBinding)
                Picker(L("刷新频率", "Refresh rate"), selection: Binding(get: { settings.refreshTier }, set: settings.setRefreshTier)) {
                    ForEach(MonitorEngine.Tier.allCases, id: \.self) { tier in
                        Text(tier.label).tag(tier)
                    }
                }.help(L("刷新越频繁，耗电越高。", "More frequent updates use more power."))
            }
            PanelSettingsSection()
            Section {
                DisclosureGroup(L("权限与辅助工具", "Permissions and Helper Tool")) {
                    VStack(alignment: .leading, spacing: 10) {
                        permissionLine(L("基础监控", "Monitoring"), L("统计数据只保存在本机，无需额外授权。",
                            "Statistics stay on this Mac. No additional permissions are needed."))
                        permissionLine(L("通知", "Notifications"), L("首次开启告警时请求授权。拒绝后，菜单栏仍会标红。",
                            "PalStats asks for permission when you first enable alerts. If you decline, menu bar readings still turn red."))
                        if AppCapabilities.isSandboxed {
                            permissionLine(L("沙盒限制", "Sandbox limits"), L("不读取温度和风扇，不释放文件缓存，进程列表只读。",
                                "PalStats can’t read temperatures or fan speeds, or clear the file cache. The process list is read-only."))
                        } else {
                            permissionLine(L("温度与风扇", "Sensors and fans"), L("随附的辅助工具只读取传感器，不控制风扇。无法读取时自动隐藏。",
                                "The included helper reads sensors but never controls fans. Unavailable readings are hidden."))
                            permissionLine(L("退出应用", "Quitting apps"), L("只请求当前用户的普通应用正常退出，不强制终止受保护的系统进程。",
                                "PalStats only asks your apps to quit normally. It never force quits protected system processes."))
                            permissionLine(L("文件缓存", "File cache"), L("手动释放时由系统请求管理员授权，可取消。不保存密码，不回收 App 内存，不保证提速。",
                                "When you clear the file cache manually, macOS asks for administrator access. You can cancel. PalStats doesn’t save your password. Clearing the cache doesn’t free app memory or guarantee better performance."))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading).padding(.vertical, 6)
                }
            }
            Section(L("关于 PalStats", "About PalStats")) {
                LabeledContent(L("当前版本", "Current version")) {
                    Text(AppVersion.current.label).monospacedDigit().textSelection(.enabled)
                }
                if updates.supportsAutomaticChecks {
                    Toggle(L("自动检查更新", "Automatically check for updates"), isOn: $updates.automaticChecks)
                    Picker(L("检查频率", "Check frequency"), selection: $updates.frequency) {
                        Text(L("每天", "Daily")).tag(UpdateFrequency.daily)
                        Text(L("每周", "Weekly")).tag(UpdateFrequency.weekly)
                    }.disabled(!updates.automaticChecks)
                    LabeledContent(L("上次检查", "Last checked")) {
                        Text(updates.lastChecked?.formatted(date: .abbreviated, time: .shortened) ?? L("从未检查", "Never"))
                    }
                    Text(L("下载和安装更新前会询问你。", "You’ll be asked before updates are downloaded or installed."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 18) {
                    if !AppCapabilities.isSandboxed {
                        Button(updates.checking ? L("正在检查更新…", "Checking for Updates…") : L("检查更新…", "Check for Updates…")) { updates.check() }
                            .disabled(updates.checking)
                            .help(L("立即检查最新正式版。", "Check for the latest stable release now."))
                    }
                    Link(L("更新记录与下载", "Releases and Downloads"), destination: UpdateChecker.releases)
                    Link(L("反馈问题", "Report an Issue"), destination: URL(string: "https://github.com/vzina/PalStats/issues")!)
                }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 8)
    }

    private func permissionLine(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.system(size: 12, weight: .medium))
                .frame(width: AppLanguage.isChinese ? 68 : 112, alignment: .leading)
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
