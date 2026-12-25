import AppKit
import Darwin

enum TerminateResult: Equatable {
    case requested
    case protectedProcess
    case notFound
    case failed(String)
}

protocol RunningApplicationIdentity {
    var processIdentifier: pid_t { get }
    var isTerminated: Bool { get }
    var activationPolicy: NSApplication.ActivationPolicy { get }
    var launchDate: Date? { get }
    var executableURL: URL? { get }
}

extension NSRunningApplication: RunningApplicationIdentity {}

final class ProcessTerminator {
    /// 确认框打开期间应用可能退出或重启。身份不同或无法核实就不发送请求。
    static func matches(_ item: ProcessItem, application: any RunningApplicationIdentity) -> Bool {
        guard let launch = item.launchDate, let path = item.executablePath else { return false }
        return application.processIdentifier == item.pid && !application.isTerminated
            && application.activationPolicy == .regular && application.launchDate == launch
            && application.executableURL?.path == path
    }

    func terminate(_ item: ProcessItem, completion: @escaping (TerminateResult) -> Void) {
        DispatchQueue.main.async {
            // 沙盒版本保持只读。通过系统应用对象请求正常退出，不自动升级为强制终止。
            guard AppCapabilities.canTerminateProcesses,
                  !SystemProcessWhitelist.isProtected(pid: item.pid, name: item.name, executablePath: item.executablePath) else {
                completion(.protectedProcess)
                return
            }
            guard let app = NSRunningApplication(processIdentifier: item.pid), Self.matches(item, application: app) else {
                completion(.notFound)
                return
            }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(item.pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  info.pbi_uid == getuid(), info.pbi_ruid == getuid() else {
                completion(.protectedProcess)
                return
            }
            // 系统接受退出请求不等于已经退出，应用可能正在等待用户保存文档。
            if app.terminate() {
                completion(.requested)
            } else {
                completion(app.isTerminated ? .notFound : .failed(L("应用未接受退出请求或受系统保护。",
                                                                   "The app declined the quit request or is protected by macOS.")))
            }
        }
    }
}
