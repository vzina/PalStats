import Foundation
import IOKit
import IOKit.ps

/// 每次由采样引擎调用；设计容量和循环次数变化慢，独立缓存 30 分钟。
final class BatterySampler {
    private var healthCache: (time: Date, health: Int?, cycles: Int?)?

    /// Apple Silicon 上 MaxCapacity 常为百分制，而 DesignCapacity 为 mAh。
    /// 优先取原始满充容量；未知单位或明显异常时隐藏，不显示虚假健康度。
    static func health(raw: Int?, nominal: Int?, maximum: Int?, design: Int?) -> Int? {
        guard let design, design > 100 else { return nil }
        for case let full? in [raw, nominal, maximum] where full > 100 {
            let percent = Double(full) / Double(design) * 100
            if (1...125).contains(percent) { return min(100, Int(percent.rounded())) }
        }
        return nil
    }

    static func remainingMinutes(seconds: TimeInterval, external: Bool, charging: Bool) -> Int? {
        // IOPS 的 unknown/unlimited 为负数；电源切换期间估计可能仍为上一次读数。
        guard !external, !charging, seconds.isFinite, seconds >= 60,
              seconds / 60 < Double(Int.max) else { return nil }
        return Int(seconds / 60)
    }

    func sample() -> BatteryInfo? {
        // AppleSmartBattery 的字段依机型而异；无内置电池或受限时不显示。
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { healthCache = nil; return nil }
        defer { IOObjectRelease(service) }
        func integer(_ key: String) -> Int? {
            let value = IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue()
            return (value as? NSNumber)?.intValue
        }
        guard let current = integer("CurrentCapacity"), let maximum = integer("MaxCapacity"),
              current >= 0, maximum > 0, current <= maximum else { return nil }
        let now = Date()
        let age = healthCache.map { now.timeIntervalSince($0.time) } ?? .infinity
        if !(0..<1800).contains(age) {
            let health = Self.health(raw: integer("AppleRawMaxCapacity"), nominal: integer("NominalChargeCapacity"),
                                     maximum: maximum, design: integer("DesignCapacity"))
            let cycles = integer("CycleCount").flatMap { $0 >= 0 ? $0 : nil }
            healthCache = (now, health, cycles)
        }
        let charging = integer("IsCharging") == 1
        let external = integer("ExternalConnected")
        var info = BatteryInfo(percent: Int((Double(current) * 100 / Double(maximum)).rounded()),
                               isCharging: charging, cycleCount: healthCache?.cycles, healthPercent: healthCache?.health)
        info.externalPower = external == 1
        if external == 0 && !charging {
            info.remainingMinutes = Self.remainingMinutes(seconds: IOPSGetTimeRemainingEstimate(), external: false, charging: false)
        }
        return info
    }
}
