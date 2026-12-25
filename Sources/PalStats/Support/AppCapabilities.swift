// 能力探测：运行时判定 App Sandbox 状态（功能降级总开关）。
//
// App Store 沙盒版能力差异（产品规格：必须区分并处理，代码内逐处标注）：
// - 禁止执行外部进程（palstats-helper）→ 温度/风扇整体隐藏；
// - 禁止执行 /usr/sbin/purge → 「释放缓存」隐藏（右键菜单 + 内存详情按钮）；
// - 禁止 kill 其他进程 → 进程列表只读（隐藏「结束进程」）。
// 非沙盒版（Developer ID / ad-hoc 调试）全部能力可用。
//
// 判定方式：
// 1. com.apple.security.app-sandbox entitlement（权威；签名时注入，运行时只读）；
// 2. APP_SANDBOX_CONTAINER_ID 环境变量兜底（沙盒进程启动时由系统注入）。
// 启动时判定一次并缓存——沙盒状态运行期间不会变化。
import Foundation
import Security

enum AppCapabilities {

    /// 是否运行在 App Sandbox 中
    static let isSandboxed: Bool = detectSandbox()

    /// 可执行随包 Helper（SMC 传感器读取）
    static var canRunHelper: Bool { !isSandboxed }

    /// 可尝试释放文件缓存（purge）
    static var canReleaseCache: Bool { !isSandboxed }

    /// 可终止用户进程
    static var canTerminateProcesses: Bool { !isSandboxed }

    private static func detectSandbox() -> Bool {
        // 1. entitlement 检查（权威来源）
        if let task = SecTaskCreateFromSelf(nil) {
            let value = SecTaskCopyValueForEntitlement(
                task, "com.apple.security.app-sandbox" as CFString, nil)
            if let flag = value as? Bool { return flag }
            if value != nil { return true } // entitlement 存在（非 bool 形态，极罕见）
        }
        // 2. 环境变量兜底
        return ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }
}