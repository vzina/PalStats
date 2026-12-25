// 趋势环形缓冲：保存最近 durationSeconds 的快照序列，供折线图提取数据。
//
// - 容量估算：高档 1s × 300s = 300 点，开销可忽略；
// - 线程约束：仅在 MonitorEngine 的采样队列上访问（append/setDuration 均由引擎转发）；
// - 纯数据层，无 UI 依赖。
import Foundation

/// 折线图数据点
struct TrendPoint {
    let time: Date
    let value: Double
    var startsSegment = false
}

final class TrendStore {
    private var snapshots: [MetricSnapshot] = []
    private var duration: TimeInterval

    init(duration: TimeInterval) {
        self.duration = max(60, duration)
    }

    /// 设置趋势时长（设置页可调 120~300 秒）
    func setDuration(_ seconds: TimeInterval) {
        duration = max(60, seconds)
        trim(now: Date())
    }

    func append(_ snapshot: MetricSnapshot) {
        snapshots.append(snapshot)
        trim(now: snapshot.timestamp)
    }

    private func trim(now: Date) {
        let cutoff = now.addingTimeInterval(-duration)
        if let firstValid = snapshots.firstIndex(where: { $0.timestamp >= cutoff }) {
            if firstValid > 0 { snapshots.removeFirst(firstValid) }
        } else {
            snapshots.removeAll()
        }
    }

    // 只提取选中指标。缺测点跳过，不把缺测画成零。
    func series(metric: MetricID? = nil, _ value: (MetricSnapshot) -> Double?) -> [TrendPoint] {
        var result: [TrendPoint] = []
        result.reserveCapacity(snapshots.count)
        var gap = true
        for snapshot in snapshots {
            if let metric, snapshot.reusedSamples.contains(metric) { continue }
            guard let number = value(snapshot), number.isFinite else { gap = true; continue }
            // 正常采样最慢为 5 秒；睡眠唤醒或读取中断时不跨空白连线。
            if let last = result.last, snapshot.timestamp.timeIntervalSince(last.time) > 8 { gap = true }
            result.append(TrendPoint(time: snapshot.timestamp, value: number, startsSegment: gap))
            gap = false
        }
        return result
    }

    func cpuSeries() -> [TrendPoint] {
        snapshots.map { TrendPoint(time: $0.timestamp, value: $0.cpu?.overallPercent ?? 0) }
    }

    func memorySeries() -> [TrendPoint] {
        snapshots.map { TrendPoint(time: $0.timestamp, value: $0.memory?.usedPercent ?? 0) }
    }

    func networkRxSeries() -> [TrendPoint] {
        snapshots.map { TrendPoint(time: $0.timestamp, value: $0.network?.rxBytesPerSec ?? 0) }
    }

    func networkTxSeries() -> [TrendPoint] {
        snapshots.map { TrendPoint(time: $0.timestamp, value: $0.network?.txBytesPerSec ?? 0) }
    }

    func diskReadSeries() -> [TrendPoint] {
        snapshots.map { TrendPoint(time: $0.timestamp, value: $0.disk?.readBytesPerSec ?? 0) }
    }

    func diskWriteSeries() -> [TrendPoint] {
        snapshots.map { TrendPoint(time: $0.timestamp, value: $0.disk?.writeBytesPerSec ?? 0) }
    }

    /// 指定标签的温度序列。
    /// 注意：传感器 15s 轮询一次，引擎 tick 更密——无读数的采样点直接跳过（compactMap），
    /// 绝不用 0 填充（0 会被图表画成"温度骤降到 0"的假谷底）。
    func temperatureSeries(label: String) -> [TrendPoint] {
        snapshots.compactMap { snapshot in
            guard let value = snapshot.sensors.temperatures.first(where: { $0.label == label })?.value else {
                return nil
            }
            return TrendPoint(time: snapshot.timestamp, value: value)
        }
    }

    /// 多风扇机型按每次采样的最高转速绘制，不能只回看当前最快的那一台。
    func fanSeries(label: String? = nil) -> [TrendPoint] {
        snapshots.compactMap { snapshot in
            let fan: SensorReading?
            if let label { fan = snapshot.sensors.fans.first { $0.label == label } }
            else { fan = snapshot.sensors.fastestFan }
            return fan.map { TrendPoint(time: snapshot.timestamp, value: $0.value) }
        }
    }
}
