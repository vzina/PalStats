// 进程终止：SIGTERM → 等待 2s → SIGKILL 升级；白名单前置拦截；EPERM 捕获。
//
// 用户确认的降级策略（全部路径返回明确结果码，绝不假设成功）：
// - 允许退出用户自有普通进程；
// - 白名单命中 → 直接返回 .protectedProcess，不发送任何信号；
// - 系统保护（EPERM/EACCES）→ 捕获并返回 .protectedProcess，不强行重试；
// - 进程已退出（ESRCH）→ .notFound，不算错误。
//
// 沙盒限制：App Store 沙盒版禁止 kill 其他进程，本模块在沙盒版必须整体隐藏。
import Foundation
import Darwin

enum TerminateResult: Equatable {
    case terminated          // SIGTERM 正常退出
    case forceTerminated     // SIGTERM 无效，SIGKILL 强制退出
    case protectedProcess    // 白名单拦截 或 系统保护（EPERM）
    case notFound            // 进程已不存在
    case failed(String)      // 其他失败（含 strerror 描述）
}

final class ProcessTerminator {

    /// SIGTERM 后等待优雅退出的宽限期
    private static let gracePeriod: TimeInterval = 2.0
    private static let pollInterval: TimeInterval = 0.1

    func terminate(_ item: ProcessItem, completion: @escaping (TerminateResult) -> Void) {
        // 沙盒限制：禁止 kill 其他进程 → 不发任何信号，明确返回失败原因
        //（UI 层已按 AppCapabilities 隐藏「结束进程」按钮，此处为防御性兜底）
        guard AppCapabilities.canTerminateProcesses else {
            Self.finish(.failed("沙盒环境不允许结束进程"), completion)
            return
        }

        // 1. 白名单前置拦截：不发送任何信号
        if SystemProcessWhitelist.isProtected(
            pid: item.pid, name: item.name, executablePath: item.executablePath) {
            Self.finish(.protectedProcess, completion)
            return
        }

        DispatchQueue.global(qos: .utility).async {
            // 2. SIGTERM：优雅退出请求
            let termResult = kill(item.pid, SIGTERM)
            if termResult != 0 {
                let err = errno
                if err == EPERM || err == EACCES {
                    Self.finish(.protectedProcess, completion)   // 系统保护，不强行尝试
                } else if err == ESRCH {
                    Self.finish(.notFound, completion)
                } else {
                    Self.finish(.failed(String(cString: strerror(err))), completion)
                }
                return
            }

            // 3. 宽限期内轮询等待优雅退出
            if Self.waitForExit(pid: item.pid, timeout: Self.gracePeriod) {
                Self.finish(.terminated, completion)
                return
            }

            // 4. 升级 SIGKILL
            let killResult = kill(item.pid, SIGKILL)
            if killResult != 0 {
                let err = errno
                if err == EPERM || err == EACCES {
                    Self.finish(.protectedProcess, completion)
                } else if err == ESRCH {
                    Self.finish(.terminated, completion)  // 宽限期内已退出
                } else {
                    Self.finish(.failed(String(cString: strerror(err))), completion)
                }
                return
            }

            if Self.waitForExit(pid: item.pid, timeout: 1.0) {
                Self.finish(.forceTerminated, completion)
            } else {
                // 极少数情况：进程处于不可中断状态（D 状态），等待系统回收
                Self.finish(.failed("进程未在预期时间内退出，可能处于不可中断状态"), completion)
            }
        }
    }

    /// 轮询进程是否已退出。
    /// 注意：kill(pid, 0) 对僵尸进程仍返回 0（未被父进程回收前），
    /// 此场景会等待超时后按失败处理——可接受的边界行为，不做激进假设。
    private static func waitForExit(pid: pid_t, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if kill(pid, 0) != 0 && errno == ESRCH { return true }
            Thread.sleep(forTimeInterval: Self.pollInterval)
        }
        return false
    }

    private static func finish(_ result: TerminateResult, _ completion: @escaping (TerminateResult) -> Void) {
        DispatchQueue.main.async { completion(result) }
    }
}
