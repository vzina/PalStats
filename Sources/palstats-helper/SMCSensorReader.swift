// SMCSensorReader：AppleSMC 用户态读取（CPU/GPU 温度、风扇转速）。
//
// ⚠️ 私有接口声明（必读）：
// - AppleSMC 为闭源内核扩展，以下结构体/选择器来自逆向工程成果；
//   参考实现：beltex/SMCKit（MIT License, https://github.com/beltex/SMCKit），
//   SMCParamStruct 布局与其逐字段一致（stride 必须为 80 字节，有断言保护）；
// - 机型差异大：键名/数据类型随机型与 macOS 版本变化，系统更新后可能失效；
// - 只读取芯片对应的温度候选键与实际转速，不依据枚举顺序推断硬件。
// 只读设计：本 Helper 只读取传感器，绝不写 SMC（不控制风扇转速，避免硬件风险）。
import Foundation
import IOKit

/// 单条传感器读数（Helper 内部模型；JSON 输出用）
struct SensorEntry {
    let label: String
    let value: Double
    let unit: String
}

enum SMCReaderError: Error, CustomStringConvertible {
    case driverNotFound        // 无 AppleSMC 服务（虚拟机/特殊环境）
    case failedToOpen          // 连接驱动失败
    case driverFailure(kern_return_t)
    case smcResult(UInt8)      // SMC 返回码非 0（132 = 键不存在）

    var description: String {
        switch self {
        case .driverNotFound: return "AppleSMC driver not found"
        case .failedToOpen: return "failed to open AppleSMC connection"
        case .driverFailure(let code): return "IOConnect failure: \(code)"
        case .smcResult(let code): return "SMC result: \(code)"
        }
    }
}

final class SMCSensorReader {

    // MARK: - AppleSMC 用户态协议（布局参照 beltex/SMCKit，MIT License）

    /// 32 字节数据区（C 数组桥接为元组，保证内联布局）
    private typealias SMCBytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                   UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                   UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                   UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

    private struct SMCVersion {
        var major: CUnsignedChar = 0
        var minor: CUnsignedChar = 0
        var build: CUnsignedChar = 0
        var reserved: CUnsignedChar = 0
        var release: CUnsignedShort = 0
    }

    private struct SMCPLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct SMCKeyInfoData {
        var dataSize: UInt32 = 0       // IOByteCount（4 字节）
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    /// 与 AppleSMC.kext 通信的固定 80 字节结构（stride 断言保护布局一致性）
    private struct SMCParamStruct {
        var key: UInt32 = 0
        var vers = SMCVersion()
        var pLimitData = SMCPLimitData()
        var keyInfo = SMCKeyInfoData()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0           // 操作选择器（见下方常量）
        var data32: UInt32 = 0
        var bytes: SMCBytes = (0, 0, 0, 0, 0, 0, 0, 0,
                               0, 0, 0, 0, 0, 0, 0, 0,
                               0, 0, 0, 0, 0, 0, 0, 0,
                               0, 0, 0, 0, 0, 0, 0, 0)
    }

    /// data8 操作选择器（AppleSMC 用户客户端约定）
    private enum Selector: UInt8 {
        case handleYPCEvent = 2   // IOConnectCallStructMethod 的实际 selector
        case readKey = 5
        case getKeyInfo = 9
    }

    private var connection: io_connect_t = 0

    init() throws {
        // kIOMainPortDefault：macOS 12+（替代已废弃的 kIOMasterPortDefault）
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { throw SMCReaderError.driverNotFound }
        let result = IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
        guard result == KERN_SUCCESS else { throw SMCReaderError.failedToOpen }
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    // MARK: - 对外接口

    // 非公开 SMC 键按芯片代际区分，参考 exelban/stats Modules/Sensors/values.swift。
    // 不识别的芯片不猜测，风扇仍可独立读取。Intel 按优先级选单个测点。
    private static func temperatureKeys() -> (cpu: [String], gpu: [String], intel: Bool) {
        var buffer = [CChar](repeating: 0, count: 128)
        var size = buffer.count
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return ([], [], false) }
        let brand = String(cString: buffer)
        if brand.contains("Intel") { return (["TCAD", "TC0D", "TC0F"], ["TG0D", "TCGC", "TGDD"], true) }
        let words = brand.split(separator: " ")
        guard words.count >= 2, words[0] == "Apple" else { return ([], [], false) }
        switch words[1] {
        case "M1": return (["Tp09","Tp0T","Tp01","Tp05","Tp0D","Tp0H","Tp0L","Tp0P","Tp0X","Tp0b"],
                           ["Tg05","Tg0D","Tg0L","Tg0T"], false)
        case "M2": return (["Tp1h","Tp1t","Tp1p","Tp1l","Tp01","Tp05","Tp09","Tp0D","Tp0X","Tp0b","Tp0f","Tp0j"],
                           ["Tg0f","Tg0j"], false)
        case "M3": return (["Te05","Te0L","Te0P","Te0S","Tf04","Tf09","Tf0A","Tf0B","Tf0D","Tf0E","Tf44","Tf49","Tf4A","Tf4B","Tf4D","Tf4E"],
                           ["Tf14","Tf18","Tf19","Tf1A","Tf24","Tf28","Tf29","Tf2A"], false)
        case "M4":
            let gpu = words.count == 2 ? ["Tg0G","Tg0H"] : ["Tg1U","Tg1k"]
            return (["Te05","Te0S","Te09","Te0H","Tp01","Tp05","Tp09","Tp0D","Tp0V","Tp0Y","Tp0b","Tp0e"],
                    gpu + ["Tg0K","Tg0L","Tg0d","Tg0e","Tg0j","Tg0k"], false)
        case "M5": return (["Tp00","Tp04","Tp08","Tp0C","Tp0G","Tp0K","Tp0O","Tp0R","Tp0U","Tp0X","Tp0a","Tp0d","Tp0g","Tp0j","Tp0m","Tp0p","Tp0u","Tp0y"],
                           ["Tg0U","Tg0X","Tg0d","Tg0g","Tg0j","Tg1Y","Tg1c","Tg1g"], false)
        case "M6": return (["Tp0j","Tp0g","Tp09","Tp07","Tp0m","Tp0L","Tp0I","Tp0d","Tp0E","Tp0G","Tp0b","Tp05","Te07","Te08","Te09","Te0c","Te0h","Te0i"],
                           ["Tg1e","Tg0d","Tg0c","Tg0b","Tg1c","Tg1d","Tg07","Tg1f","Tg09","Tg0a","Tg1g","Tg1h"], false)
        default: return ([], [], false)
        }
    }

    func readSensors() throws -> (temperatures: [SensorEntry], fans: [SensorEntry]) {
        let keys = Self.temperatureKeys()
        func temperature(_ label: String, _ candidates: [String]) -> SensorEntry? {
            var values: [Double] = []
            for key in candidates {
                guard let value = try? readDecoded(Self.fourCharCode(key)), (10...120).contains(value) else { continue }
                values.append(value)
                if keys.intel { break }
            }
            guard !values.isEmpty else { return nil }
            return SensorEntry(label: label, value: values.reduce(0, +) / Double(values.count), unit: "°C")
        }
        let temperatures = [temperature("CPU", keys.cpu), temperature("GPU", keys.gpu)].compactMap { $0 }
        let count = try? readDecoded(Self.fourCharCode("FNum"))
        let limit = count.flatMap { (0...4).contains($0) ? Int($0) : nil } ?? 4
        let fans = (0..<limit).compactMap { index -> SensorEntry? in
            guard let rpm = try? readDecoded(Self.fourCharCode("F\(index)Ac")), (0..<15000).contains(rpm) else { return nil }
            return SensorEntry(label: "风扇 \(index + 1)", value: rpm.rounded(), unit: "RPM")
        }
        return (temperatures, fans)
    }

    /// 读取并解码一个键（先取 keyInfo 得类型/长度，再按键读取）
    private func readDecoded(_ key: UInt32) throws -> Double? {
        var infoInput = SMCParamStruct()
        infoInput.key = key
        infoInput.data8 = Selector.getKeyInfo.rawValue
        let infoOutput = try callDriver(&infoInput)
        let dataType = infoOutput.keyInfo.dataType
        let dataSize = min(Int(infoOutput.keyInfo.dataSize), 32)
        guard dataSize > 0 else { return nil }
        let data = try readKey(key, dataType: dataType, size: dataSize)
        return Self.decode(data, dataType: dataType)
    }

    private func readKey(_ key: UInt32, dataType: UInt32, size: Int) throws -> [UInt8] {
        var input = SMCParamStruct()
        input.key = key
        input.keyInfo.dataSize = UInt32(size)
        input.keyInfo.dataType = dataType
        input.data8 = Selector.readKey.rawValue
        let output = try callDriver(&input)
        return Array(Self.bytesToArray(output.bytes).prefix(size))
    }

    /// 实际驱动调用：selector 恒为 2（HandleYPCEvent），具体操作在 data8
    private func callDriver(_ input: inout SMCParamStruct) throws -> SMCParamStruct {
        guard MemoryLayout<SMCParamStruct>.stride == 80 else { throw SMCReaderError.failedToOpen }
        var output = SMCParamStruct()
        var outputSize = MemoryLayout<SMCParamStruct>.stride
        let result = IOConnectCallStructMethod(
            connection,
            UInt32(Selector.handleYPCEvent.rawValue),
            &input,
            MemoryLayout<SMCParamStruct>.stride,
            &output,
            &outputSize)
        guard result == KERN_SUCCESS else { throw SMCReaderError.driverFailure(result) }
        guard outputSize == 80, output.result == 0 else { throw SMCReaderError.smcResult(output.result) }
        return output
    }

    // MARK: - 解码与工具

    /// 按 SMC 数据类型解码读数（仅支持只读传感器常见类型；未知类型返回 nil 跳过）
    private static func decode(_ data: [UInt8], dataType: UInt32) -> Double? {
        switch dataType {
        case fourCharCode("sp78"):
            // 有符号 7 位整数 + 8 位小数：sign * ((i & 0x7F) * 256 + frac) / 256
            guard data.count >= 2 else { return nil }
            let sign: Double = (data[0] & 0x80) == 0 ? 1 : -1
            let mantissa = Double(Int(data[0] & 0x7F) * 256 + Int(data[1]))
            return sign * mantissa / 256.0
        case fourCharCode("flt "):
            // IEEE 754 小端 float（部分机型温度/风扇用此类型）
            guard data.count >= 4 else { return nil }
            let bits = UInt32(data[0]) | UInt32(data[1]) << 8 | UInt32(data[2]) << 16 | UInt32(data[3]) << 24
            return Double(Float(bitPattern: bits))
        case fourCharCode("fpe2"):
            // 无符号 14 位指数 + 2 位小数（Intel 风扇转速常用）
            guard data.count >= 2 else { return nil }
            return Double((Int(data[0]) << 6) + (Int(data[1]) >> 2))
        case fourCharCode("ui8 "):
            guard let first = data.first else { return nil }
            return Double(first)
        default:
            return nil
        }
    }

    /// 字符串 → 4CC（大端）
    private static func fourCharCode(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in string.utf8.prefix(4) {
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    private static func bytesToArray(_ bytes: SMCBytes) -> [UInt8] {
        withUnsafeBytes(of: bytes) { Array($0) }
    }
}
