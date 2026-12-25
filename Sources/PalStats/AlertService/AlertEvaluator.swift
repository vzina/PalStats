import Foundation

struct AlertState: Equatable {
    var cpuActive = false
    var memoryActive = false
    var temperatureActive = false
    var diskActive = false
    var anyActive: Bool { cpuActive || memoryActive || temperatureActive || diskActive }
}

/// 剩余容量使用十进制 GB，与磁盘容量显示口径一致。
struct DiskAlertThreshold: Equatable {
    enum Unit: String { case percent, gigabytes }
    let unit: Unit
    let value: Int

    func remaining(_ space: DiskSpace) -> Double {
        switch unit {
        case .percent: return 100 * Double(space.available) / Double(space.total)
        case .gigabytes: return Double(space.available) / 1_000_000_000
        }
    }

    var label: String { unit == .percent ? "\(value)%" : "\(value) GB" }
}

final class AlertEvaluator {
    static let triggerSamples = 3
    static let recoverSamples = 3
    static let recoverHysteresis = 2.0

    /// 仅在状态真正改变时产生事件。缺测打断连续计数，不把缺测当作恢复。
    struct Channel {
        enum Edge { case none, triggered, recovered }
        private(set) var active = false
        private var count = 0
        private var previousThreshold: Double?

        mutating func observe(_ value: Double?, threshold: Double?, low: Bool = false,
                              margin: Double = AlertEvaluator.recoverHysteresis) -> Edge {
            guard let threshold else { self = Channel(); return .none }
            if previousThreshold != threshold {
                count = 0
                previousThreshold = threshold
            }
            guard let value, value.isFinite else { count = 0; return .none }
            let crossing = low ? value < threshold : value >= threshold
            let recovering = low ? value >= threshold + margin : value <= threshold - margin
            guard active ? recovering : crossing else { count = 0; return .none }
            count += 1
            guard count >= (active ? AlertEvaluator.recoverSamples : AlertEvaluator.triggerSamples) else { return .none }
            count = 0
            active.toggle()
            return active ? .triggered : .recovered
        }
    }

    private var cpu = Channel(), memory = Channel(), temperature = Channel(), disk = Channel()
    private var lastTemperatureSample: Date?
    private var lastDiskSample: UUID?
    private var lastDiskRule: DiskAlertThreshold?

    var state: AlertState {
        AlertState(cpuActive: cpu.active, memoryActive: memory.active,
                   temperatureActive: temperature.active, diskActive: disk.active)
    }

    struct Events {
        var cpuTriggered = false
        var cpuRecovered = false
        var memoryTriggered = false
        var memoryRecovered = false
        var temperatureTriggered = false
        var temperatureRecovered = false
        var diskTriggered = false
        var diskRecovered = false
        var hasAnyEvent: Bool {
            cpuTriggered || cpuRecovered || memoryTriggered || memoryRecovered
                || temperatureTriggered || temperatureRecovered || diskTriggered || diskRecovered
        }
    }

    func evaluate(_ snapshot: MetricSnapshot,
                  cpuThreshold: Double?,
                  memoryThreshold: Double?,
                  temperatureThreshold: Double?,
                  diskThreshold: DiskAlertThreshold? = nil) -> Events {
        var events = Events()
        let cpuEdge: Channel.Edge = snapshot.reusedSamples.contains(.cpu) && cpuThreshold != nil
            ? .none : cpu.observe(snapshot.cpu?.overallPercent, threshold: cpuThreshold)
        events.cpuTriggered = cpuEdge == .triggered
        events.cpuRecovered = cpuEdge == .recovered
        let usage = snapshot.memory.flatMap { $0.totalBytes > 0 ? $0.usedPercent : nil }
        let memoryEdge = memory.observe(usage, threshold: memoryThreshold)
        events.memoryTriggered = memoryEdge == .triggered
        events.memoryRecovered = memoryEdge == .recovered

        // 温度与容量各自独立去重：缓存温度不能提前结束磁盘评估。
        if let threshold = temperatureThreshold, let value = snapshot.sensors.cpuTemperature?.value {
            if lastTemperatureSample != snapshot.sensors.sampledAt {
                lastTemperatureSample = snapshot.sensors.sampledAt
                let edge = temperature.observe(value, threshold: threshold)
                events.temperatureTriggered = edge == .triggered
                events.temperatureRecovered = edge == .recovered
            }
        } else {
            lastTemperatureSample = nil
            temperature = Channel()
        }

        if lastDiskRule != diskThreshold {
            lastDiskRule = diskThreshold
            disk = Channel()
            lastDiskSample = nil
        }
        if let rule = diskThreshold, snapshot.diskAlertDue {
            guard let space = snapshot.diskSpace else {
                _ = disk.observe(nil, threshold: Double(rule.value))
                return events
            }
            if lastDiskSample != space.sampleID {
                lastDiskSample = space.sampleID
                let margin = rule.unit == .percent ? min(2, 100 - rule.value) : 1
                let edge = disk.observe(rule.remaining(space), threshold: Double(rule.value),
                                        low: true, margin: Double(margin))
                events.diskTriggered = edge == .triggered
                events.diskRecovered = edge == .recovered
            }
        }
        return events
    }
}
