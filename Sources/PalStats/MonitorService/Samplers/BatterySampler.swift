// 电池采样器：IORegistry AppleSmartBattery（IOKit 公开注册表接口，非私有 API）。
//
// - 笔记本（Intel / Apple Silicon）存在此服务；台式机不存在 → nil → UI 隐藏；
// - 健康 = MaxCapacity / DesignCapacity；循环次数 = CycleCount；
// - 任一键读取失败按 nil 处理，不崩溃（降级容错）。
import Foundation
import IOKit

final class BatterySampler {

    func sample() -> BatteryInfo? {
        // kIOMainPortDefault：macOS 12+（替代已废弃 kIOMasterPortDefault）
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        func integer(_ key: String) -> Int? {
            guard let cf = IORegistryEntryCreateCFProperty(
                service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
                return nil
            }
            return (cf as? NSNumber)?.intValue
        }

        guard let current = integer("CurrentCapacity"),
              let maxCapacity = integer("MaxCapacity"),
              maxCapacity > 0 else {
            return nil
        }

        let design = integer("DesignCapacity")
        let health = design.flatMap { $0 > 0 ? Int(Double(maxCapacity) / Double($0) * 100) : nil }
        let percent = Int(Double(current) / Double(maxCapacity) * 100)
        let external = integer("ExternalConnected") == 1

        return BatteryInfo(
            percent: max(0, min(100, percent)),
            isCharging: external,
            cycleCount: integer("CycleCount"),
            healthPercent: health)
    }
}
