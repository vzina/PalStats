// Helper 启动器：定位并调用随包 palstats-helper（SMC 传感器读取），解析 JSON 输出。
//
// 调用契约：
// - 命令：palstats-helper sensors；超时（默认 1s）强杀，绝不无限等待；
// - 成功：{"ok":true,"temperatures":[...],"fans":[...]} → SensorGroup；
// - 任何失败（缺失/超时/解析失败/ok=false/合理性过滤后为空）→ nil → 调用方隐藏。
//
// 沙盒限制：App Store 沙盒版禁止执行外部进程 → 本启动器在沙盒版必须整体禁用
// （SensorSampler 随之保持空组，UI 自动隐藏，行为一致、不崩溃）。
import Foundation
import Darwin

enum HelperLauncher {

    /// 单次启动的取消令牌。取消与启动竞态时，启动方负责清理刚创建的进程。
    final class Request {
        fileprivate let done = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var process: Process?
        private var cancelled = false

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        fileprivate func attach(_ process: Process) {
            lock.lock()
            let shouldStop = cancelled
            if !shouldStop { self.process = process }
            lock.unlock()
            if shouldStop { Self.stop(process) }
        }

        func cancel() {
            lock.lock()
            let running = process
            process = nil
            cancelled = true
            lock.unlock()
            done.signal()
            if let running { Self.stop(running) }
        }

        private static func stop(_ process: Process) {
            if process.isRunning, process.processIdentifier > 1 {
                _ = Darwin.kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    /// 异步读取传感器；completion 回主线程（nil = 不可用）
    static func readSensors(timeout: TimeInterval = 1.0,
                            completion: @escaping (SensorGroup?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let group = runSensors(timeout: timeout)
            DispatchQueue.main.async { completion(group) }
        }
    }

    /// 定位 helper：优先 bundle 辅助可执行文件，回退主可执行文件同目录（覆盖 swift run 调试场景）
    static func helperURL(bundle: Bundle = .main) -> URL? {
        if let url = bundle.url(forAuxiliaryExecutable: "palstats-helper") {
            return url
        }
        if let executable = bundle.executableURL {
            let candidate = executable.deletingLastPathComponent()
                .appendingPathComponent("palstats-helper")
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// 同步执行（仅限后台线程调用）。任何失败路径都返回 nil，不抛错。
    static func runSensors(timeout: TimeInterval, url: URL? = nil, request: Request = Request()) -> SensorGroup? {
        // 沙盒限制：禁止执行外部进程 → 直接返回 nil（调用方 SensorSampler 已整体停轮询，
        // 此处为防御性兜底，保证任何调用路径在沙盒下都不会拉起子进程）
        guard AppCapabilities.canRunHelper, timeout.isFinite, timeout > 0, !request.isCancelled else { return nil }
        let deadline = DispatchTime.now() + timeout
        let process = Process()
        let stdout = Pipe()
        let reader = stdout.fileHandleForReading
        let fd = reader.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return nil }
        defer { try? reader.close() }

        // 文件检查及进程启动也计入时限；Foundation 异步回收子进程。
        DispatchQueue.global(qos: .utility).async {
            guard let helper = url ?? helperURL(), FileManager.default.isExecutableFile(atPath: helper.path),
                  !request.isCancelled else { request.cancel(); return }
            process.executableURL = helper
            process.arguments = ["sensors"]
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { [weak request] _ in request?.done.signal() }
            do {
                try process.run()
                request.attach(process)
            } catch { request.cancel() }
        }
        guard request.done.wait(timeout: deadline) == .success else {
            request.cancel()
            return nil
        }
        guard !request.isCancelled, process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
        // 协议仅有两项温度和至多四台风扇。限制输出并拒绝未关闭的管道，不依赖阻塞 EOF。
        var bytes = [UInt8](repeating: 0, count: 8193)
        let count = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress!, $0.count) }
        guard count > 0, count < bytes.count else { return nil }
        var extra: UInt8 = 0
        guard Darwin.read(fd, &extra, 1) == 0 else { return nil }
        return parseSensorGroup(data: Data(bytes.prefix(count)))
    }

    /// 解析 helper JSON 输出 → SensorGroup；格式不符/合理性过滤后为空 → nil
    static func parseSensorGroup(data: Data) -> SensorGroup? {
        guard !data.isEmpty,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (object["ok"] as? Bool) == true else {
            return nil
        }

        let temperatures = parseReadings(object["temperatures"])
            .filter { ["CPU", "GPU"].contains($0.label) && $0.unit == "°C" && (10...120).contains($0.value) }
        let fans = parseReadings(object["fans"])
            .filter { $0.unit == "RPM" && !$0.label.isEmpty && $0.value >= 0 && $0.value < 15_000 }

        guard !temperatures.isEmpty || !fans.isEmpty else { return nil }
        return SensorGroup(temperatures: temperatures, fans: fans)
    }

    private static func parseReadings(_ value: Any?) -> [SensorReading] {
        (value as? [[String: Any]])?.compactMap { item in
            guard let label = item["label"] as? String,
                  let number = item["value"] as? Double else { return nil }
            return SensorReading(label: label, value: number,
                                 unit: item["unit"] as? String ?? "")
        } ?? []
    }
}
