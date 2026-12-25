import SwiftUI

/// 自动回收和内存通知原本独立，不能因合并页面而更改用户的触发条件。
struct MemoryActionSection: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Section {
            Toggle("自动尝试释放文件缓存", isOn: Binding(
                get: { settings.memoryThresholdBehavior == .autoRelease },
                set: { enabled in
                    settings.setMemoryThresholdBehavior(enabled ? .autoRelease : .notifyOnly)
                    if enabled { NotificationService.shared.requestAuthorizationIfNeeded() }
                }
            ))
            if settings.memoryThresholdBehavior == .autoRelease {
                HStack {
                    Text("释放阈值")
                    Slider(value: Binding(get: { Double(settings.memoryThresholdPercent) },
                                          set: { settings.setMemoryThreshold(percent: Int($0)) }), in: 50...99, step: 1)
                    Text("\(settings.memoryThresholdPercent)%").monospacedDigit().frame(width: 40)
                }
                Text("后台不会请求管理员授权。普通权限下只尝试发送手动释放提醒，需允许通知。仅回收文件缓存，不回收 App 内存，不保证提速。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: { Text("内存操作") }
    }
}
