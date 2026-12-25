// 系统通知：UNUserNotificationCenter 封装。
//
// 权限策略（产品规格：温和引导、不强制）：
// - 授权请求只在用户「首次开启告警」时发起一次，可拒绝，不重复弹窗；
// - 被拒绝后静默降级：告警仍然驱动菜单栏图标变色，只是不发系统通知。
//
// 已知限制（风险表 #6）：ad-hoc 签名的开发版通知可能偶发不可达；
// 正式分发需 Developer ID 签名 + 公证（见打包批次）。
import Foundation
import UserNotifications

final class NotificationService {

    static let shared = NotificationService()

    private let center = UNUserNotificationCenter.current()
    static func allowed(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    /// 温和请求通知授权（仅首次开启告警时调用；结果经 completion 回主线程）
    func requestAuthorizationIfNeeded(completion: ((Bool) -> Void)? = nil) {
        // 每次以系统状态为准；曾发起请求不等于获得授权，且用户可能在系统设置中撤销。
        center.getNotificationSettings { settings in
            let handle = { (granted: Bool) in
                DispatchQueue.main.async { completion?(granted) }
            }
            switch settings.authorizationStatus {
            case .notDetermined:
                self.center.requestAuthorization(options: [.alert]) { granted, _ in
                    handle(granted)
                }
            default:
                handle(Self.allowed(settings.authorizationStatus))
            }
        }
    }

    /// 发送通知。失败静默（ completionHandler nil 不重试），不刷屏。
    /// 声音置 nil：简约克制风格，不做声音打扰。
    func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil
        let request = UNNotificationRequest(
            identifier: UUID().uuidString, content: content, trigger: nil)
        center.getNotificationSettings { settings in
            guard Self.allowed(settings.authorizationStatus) else { return }
            self.center.add(request, withCompletionHandler: nil)
        }
    }
}
