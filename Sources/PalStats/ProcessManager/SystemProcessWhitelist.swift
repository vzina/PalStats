// 系统关键进程白名单（用户确认：UI 拦截 + EPERM 捕获，绝不强行终止）。
//
// 双层防护：
// 1. 关键系统进程/守护进程在 UI 直接拦截。
// 2. ProcessTerminator 复核应用身份及用户，只请求正常退出。
//
// 边界说明：/System/Applications 下的用户级系统 App（计算器、地图等）不拦截，
// 与活动监视器行为一致；拦截范围聚焦"杀掉会影响系统稳定"的组件。
import Foundation

enum SystemProcessWhitelist {

    /// 关键进程名（可执行文件名，大小写敏感）。可按机型/系统版本补充。
    static let criticalNames: Set<String> = [
        "launchd",            // PID 1 及每用户会话守护，杀掉会话全灭
        "kernel_task",        // 内核本体
        "WindowServer",       // 图形合成器，杀掉强制注销
        "loginwindow",        // 登录会话管理
        "powerd",             // 电源管理
        "configd",            // 系统配置守护
        "syslogd",            // 系统日志
        "watchdogd",          // 看门狗
        "opendirectoryd",     // 目录服务（账号/登录依赖）
        "diskarbitrationd",   // 磁盘仲裁（卷挂载依赖）
        "securityd",          // 钥匙串/安全
        "fseventsd",          // 文件事件
    ]

    /// 系统关键路径前缀：可执行文件位于这些目录 → 视为系统组件，拦截。
    /// 注意：不含 /System/Applications（用户级系统 App 允许退出）。
    static let criticalPathPrefixes = [
        "/System/Library/",
        "/usr/lib/",
        "/usr/libexec/",
        "/usr/sbin/",
        "/sbin/",
    ]

    /// 是否受保护：pid / 名称 / 路径三重检查，任一命中即受保护。
    /// - pid <= 1：kernel 与 launchd（数字兜底，防名称伪装）
    /// - 自身进程：禁止自杀式终止
    static func isProtected(pid: pid_t, name: String, executablePath: String?) -> Bool {
        if pid <= 1 { return true }
        if pid == getpid() { return true }
        if criticalNames.contains(name) { return true }
        if let path = executablePath {
            // 应用的本地化名称可能与可执行文件名不同。
            if criticalNames.contains((path as NSString).lastPathComponent) { return true }
            if criticalPathPrefixes.contains(where: { path.hasPrefix($0) }) { return true }
        }
        return false
    }
}
