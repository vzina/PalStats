import Foundation

struct SamplingDemand {
    var metrics: Set<MetricID> = []
    var cpuAlert = false
    var temperatureAlert = false
    var lowPower = false
    var inactive = false
    var visible = false
    var showSpace = false
    var diskAlert = false

    var spaceInterval: TimeInterval? { visible ? 5 : (showSpace ? 10 : nil) }

    var saving: Bool { lowPower || inactive }
    var needsSensors: Bool { temperatureAlert || (!inactive && (visible || metrics.contains(.temperature) || metrics.contains(.fan))) }
    var fastCPU: Bool { cpuAlert || visible || metrics.contains(.cpu) || metrics.contains(.cores) }
    var fastNetwork: Bool { visible || metrics.contains(.network) }
    var fastDisk: Bool { visible || metrics.contains(.disk) }
    func interval(_ requested: TimeInterval) -> TimeInterval {
        if inactive && !cpuAlert { return max(requested, 5) }
        return lowPower && !visible && !cpuAlert ? max(requested, 2) : requested
    }

    static func due(_ last: inout Date?, _ now: Date, _ interval: TimeInterval) -> Bool {
        if let last, interval > 0 {
            let age = now.timeIntervalSince(last)
            if age >= 0 && age < interval - 0.1 { return false }
        }
        last = now
        return true
    }
}
