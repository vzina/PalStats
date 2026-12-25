import Foundation

/// 双向累计字节。按设备差分后才相加，防止新设备带入历史值或拔出设备产生下溢。
struct ByteCounters: Equatable {
    let input: UInt64
    let output: UInt64

    static func sum(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let (value, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? .max : value
    }
}

struct CounterBaseline<ID: Hashable> {
    private var previous: (devices: [ID: ByteCounters], time: Date)?

    mutating func reset() { previous = nil }

    mutating func advance(_ devices: [ID: ByteCounters]?, at now: Date) -> (bytes: ByteCounters, seconds: Double)? {
        guard let devices, !devices.isEmpty else { reset(); return nil }
        defer { previous = (devices, now) }
        guard let previous else { return nil }
        let dt = now.timeIntervalSince(previous.time)
        guard dt.isFinite, dt > 0.001 else { return nil }
        var input: UInt64 = 0, output: UInt64 = 0
        var valid = false
        for (id, current) in devices {
            guard let old = previous.devices[id], current.input >= old.input, current.output >= old.output else { continue }
            valid = true
            input = ByteCounters.sum(input, current.input - old.input)
            output = ByteCounters.sum(output, current.output - old.output)
        }
        return valid ? (ByteCounters(input: input, output: output), dt) : nil
    }
}
