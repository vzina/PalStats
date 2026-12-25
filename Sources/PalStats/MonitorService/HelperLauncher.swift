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

enum HelperLauncher {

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
    static func runSensors(timeout: TimeInterval, url: URL? = nil) -> SensorGroup? {
        // 沙盒限制：禁止执行外部进程 → 直接返回 nil（调用方 SensorSampler 已整体停轮询，
        // 此处为防御性兜底，保证任何调用路径在沙盒下都不会拉起子进程）
        guard AppCapabilities.canRunHelper else { return nil }
        guard let helper = url ?? helperURL(),
              FileManager.default.isExecutableFile(atPath: helper.path) else {
            return nil
        }

        let process = Process()
        process.executableURL = helper
        process.arguments = ["sensors"]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        // 看门狗：超时强杀，防止 helper 卡死拖垮采样链路
        let watchdog = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

        // 读到管道关闭（进程退出或被杀）为止，再解析
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit() // 回收子进程，避免僵尸
        watchdog.cancel()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }

        return parseSensorGroup(data: data)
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
