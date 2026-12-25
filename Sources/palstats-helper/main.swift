// SharedHelper（独立命令行辅助工具）：读取 CPU/GPU 温度与风扇转速（SMC）。
//
// 协议：palstats-helper sensors → JSON 输出到 stdout。
// 成功：{"ok":true,"temperatures":[{"label":"CPU","value":45.2,"unit":"°C"}],"fans":[...]}
// 失败：{"ok":false,"error":"..."}（退出码恒为 0——主 App 对失败静默降级，不视为错误）。
//
// 超时约定：主 App 最多等待 1s，超时即杀——本程序不得做长时间阻塞操作。
//
// 沙盒限制：独立 Helper 方案仅适用于非沙盒构建；App Store 沙盒版禁止执行外部进程，
// 传感器能力在沙盒版整体移除（主 App 侧自动隐藏温度/风扇项）。
import Foundation

func emit(_ payload: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          let string = String(data: data, encoding: .utf8) else {
        print(#"{"ok":false,"error":"encode failed"}"#)
        return
    }
    print(string)
}

let arguments = CommandLine.arguments
guard arguments.count > 1, arguments[1] == "sensors" else {
    emit(["ok": false, "error": "usage: palstats-helper sensors"])
    exit(0)
}

do {
    let reader = try SMCSensorReader()
    let result = try reader.readSensors()
    emit([
        "ok": true,
        "temperatures": result.temperatures.map {
            ["label": $0.label, "value": $0.value, "unit": $0.unit] as [String: Any]
        },
        "fans": result.fans.map {
            ["label": $0.label, "value": $0.value, "unit": $0.unit] as [String: Any]
        },
    ])
} catch {
    // 任何失败（驱动缺失/连接失败/SMC 返回码）→ ok=false，主 App 静默隐藏传感器项
    emit(["ok": false, "error": "\(error)"])
}
exit(0)
