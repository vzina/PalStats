// 快捷操作区：打开系统「活动监视器」+ 隐私说明。
import SwiftUI
import AppKit

struct QuickActionsView: View {

    var body: some View {
        HStack {
            Spacer()
            Button(action: Self.openActivityMonitor) {
                Label(L("打开活动监视器", "Open Activity Monitor"), systemImage: "arrow.up.right.square")
            }.buttonStyle(.link).font(.system(size: 12))
        }
    }

    /// 打开系统活动监视器（路径随 macOS 版本变化，逐一探测；都找不到则静默不做）
    static func openActivityMonitor() {
        let candidates = [
            "/System/Applications/Utilities/Activity Monitor.app",  // macOS 13+
            "/Applications/Utilities/Activity Monitor.app",          // 旧路径/用户迁移场景
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: path),
                configuration: NSWorkspace.OpenConfiguration())
            return
        }
    }
}
