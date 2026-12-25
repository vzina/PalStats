import Foundation

enum CacheReclaimResult: Equatable {
    case success, cancelled, requiresAdmin, unavailable, failed, busy

    var message: String {
        switch self {
        case .success: return L("已执行文件缓存回收，系统可能按需回填。", "Cache cleanup ran. macOS may refill the file cache as needed.")
        case .cancelled: return L("已取消，未释放文件缓存。", "Canceled. The file cache was not cleared.")
        case .requiresAdmin: return L("未获管理员授权，未执行缓存回收。", "Cache cleanup did not run because administrator approval was not granted.")
        case .unavailable: return L("当前环境不支持释放文件缓存。", "File cache cleanup is unavailable in this environment.")
        case .failed: return L("缓存回收未完成，请稍后重试。", "Cache cleanup did not finish. Please try again later.")
        case .busy: return L("已有缓存回收请求正在处理。", "Cache cleanup is already in progress.")
        }
    }
}

final class CacheReclaimer {
    static let shared = CacheReclaimer()
    private var running = false // 仅主线程访问，防止两个入口同时请求授权

    // 固定命令，无用户输入；只授权系统 purge，不提升主程序或传感器工具权限。
    static var script: String {
        let prompt = L("PalStats 请求回收文件缓存，不会回收 App 内存。此操作不保证提速。",
                       "PalStats wants to clear the file cache. This won’t free memory used by apps and may not improve performance.")
        return """
        try
            do shell script "/usr/sbin/purge" with administrator privileges with prompt "\(prompt)"
            return "done"
        on error errText number errCode
            return "error:" & (errCode as text)
        end try
        """
    }

    static func interpret(status: Int32, output: String) -> CacheReclaimResult {
        guard status == 0 else { return .failed }
        switch output.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "done": return .success
        case "error:-128", "error:-60006": return .cancelled
        case "error:-60005", "error:-60007": return .requiresAdmin
        default: return .failed
        }
    }

    enum Request { case manual, automatic }

    // 沙盒不支持该操作。后台永不调起系统授权，也不保存密码或复用手动授权。
    static func execute(_ request: Request, allowed: Bool, isRoot: Bool,
                        run: (Bool) -> CacheReclaimResult) -> CacheReclaimResult {
        guard allowed else { return .unavailable }
        if !isRoot && request == .automatic { return .requiresAdmin }
        return run(!isRoot)
    }

    func reclaim(_ request: Request, completion: @escaping (CacheReclaimResult) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !running else { completion(.busy); return }
        running = true
        DispatchQueue.global(qos: .utility).async {
            let result = Self.execute(request, allowed: AppCapabilities.canReleaseCache,
                                      isRoot: geteuid() == 0, run: Self.run)
            DispatchQueue.main.async {
                self.running = false
                completion(result)
            }
        }
    }

    private static func run(authorize: Bool) -> CacheReclaimResult {
        guard FileManager.default.isExecutableFile(atPath: "/usr/sbin/purge") else { return .unavailable }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: authorize ? "/usr/bin/osascript" : "/usr/sbin/purge")
        if authorize { process.arguments = ["-e", script] }
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return .unavailable }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit else { return .failed }
        if !authorize { return process.terminationStatus == 0 ? .success : .failed }
        return interpret(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}
