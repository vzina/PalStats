import SwiftUI

/// 自动回收和内存通知原本独立，不能因合并页面而更改用户的触发条件。
struct MemoryActionSection: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Section {
            Toggle(L("自动尝试释放文件缓存", "Try to clear the file cache automatically"), isOn: Binding(
                get: { settings.memoryThresholdBehavior == .autoRelease },
                set: { enabled in
                    settings.setMemoryThresholdBehavior(enabled ? .autoRelease : .notifyOnly)
                    if enabled { NotificationService.shared.requestAuthorizationIfNeeded() }
                }
            ))
            if settings.memoryThresholdBehavior == .autoRelease {
                HStack {
                    Text(L("释放阈值", "Memory threshold")).fixedSize()
                    Slider(value: Binding(get: { Double(settings.memoryThresholdPercent) },
                                          set: { settings.setMemoryThreshold(percent: Int($0)) }), in: 50...99, step: 1)
                    Text("\(settings.memoryThresholdPercent)%").monospacedDigit().frame(width: 40)
                }
                Text(L("后台不会请求管理员授权。普通权限下只尝试发送手动释放提醒，需允许通知。仅回收文件缓存，不回收 App 内存，不保证提速。",
                       "PalStats never requests administrator access in the background. Without it, PalStats can only remind you to clear the cache manually if notifications are allowed. Clearing the file cache doesn’t free app memory or guarantee better performance."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } header: { Text(L("内存操作", "Memory Actions")) }
    }
}
