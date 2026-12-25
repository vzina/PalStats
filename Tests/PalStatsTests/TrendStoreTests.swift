// TrendStore 单元测试：验证时长裁剪与序列提取。
import XCTest
@testable import PalStats

final class TrendStoreTests: XCTestCase {

    private func snapshot(at time: Date, cpu: Double) -> MetricSnapshot {
        MetricSnapshot(
            timestamp: time,
            cpu: CPULoad(overallPercent: cpu, pClusterPercent: nil, eClusterPercent: nil,
                         coreCount: 8, pCoreCount: nil, eCoreCount: nil),
            memory: nil, network: nil, disk: nil,
            sensors: SensorGroup(temperatures: [], fans: []),
            battery: nil)
    }

    func testAppendAndSeries() {
        let store = TrendStore(duration: 120)
        let now = Date()
        store.append(snapshot(at: now.addingTimeInterval(-10), cpu: 10))
        store.append(snapshot(at: now, cpu: 20))
        let series = store.cpuSeries()
        XCTAssertEqual(series.count, 2)
        XCTAssertEqual(series.last?.value, 20)
    }

    func testSelectedSeriesPreservesZeroAndBreaksOnMissingSamples() {
        let store = TrendStore(duration: 120)
        let now = Date()
        store.append(snapshot(at: now.addingTimeInterval(-2), cpu: 0))
        store.append(.empty)
        store.append(snapshot(at: now.addingTimeInterval(1), cpu: 40))
        store.append(snapshot(at: now.addingTimeInterval(3), cpu: 45))
        store.append(snapshot(at: now.addingTimeInterval(23), cpu: 20))
        let points = store.series(PanelModel.Series.cpu.value(in:))
        XCTAssertEqual(points.map(\.value), [0, 40, 45, 20])
        XCTAssertEqual(points.map(\.startsSegment), [true, true, false, true])
    }

    func testTrimByDuration() {
        let store = TrendStore(duration: 120)
        let now = Date()
        // 早于 120s 窗口的点应被裁剪
        store.append(snapshot(at: now.addingTimeInterval(-300), cpu: 1))
        store.append(snapshot(at: now.addingTimeInterval(-60), cpu: 2))
        store.append(snapshot(at: now, cpu: 3))
        let series = store.cpuSeries()
        XCTAssertEqual(series.count, 2)
        XCTAssertEqual(series.first?.value, 2)
    }

    func testSetDurationTriggersTrim() {
        let store = TrendStore(duration: 300)
        let now = Date()
        store.append(snapshot(at: now.addingTimeInterval(-200), cpu: 1))
        store.append(snapshot(at: now, cpu: 2))
        store.setDuration(120) // 缩短窗口 → 旧点被裁剪
        XCTAssertEqual(store.cpuSeries().count, 1)
    }

    // MARK: - 传感器序列（温度/风扇趋势图数据源）

    private func sensorSnapshot(at time: Date, temperature: Double?, fan: Double?) -> MetricSnapshot {
        MetricSnapshot(
            timestamp: time,
            cpu: nil, memory: nil, network: nil, disk: nil,
            sensors: SensorGroup(
                temperatures: temperature.map { [SensorReading(label: "TH0p", value: $0, unit: "°C")] } ?? [],
                fans: fan.map { [SensorReading(label: "风扇 1", value: $0, unit: "RPM")] } ?? []),
            battery: nil)
    }

    func testTemperatureSeriesSkipsMissingReadings() {
        // 传感器 15s 轮询、引擎 tick 更密：无读数的采样点必须跳过而非填 0
        // （填 0 会被图表画成"温度骤降到 0"的假谷底）
        let store = TrendStore(duration: 120)
        let now = Date()
        store.append(sensorSnapshot(at: now.addingTimeInterval(-20), temperature: 50, fan: nil))
        store.append(sensorSnapshot(at: now.addingTimeInterval(-10), temperature: nil, fan: nil))
        store.append(sensorSnapshot(at: now, temperature: 60, fan: nil))
        let series = store.temperatureSeries(label: "TH0p")
        XCTAssertEqual(series.count, 2)
        XCTAssertEqual(series.first?.value, 50)
        XCTAssertEqual(series.last?.value, 60)
    }

    func testTemperatureSeriesUnknownLabelEmpty() {
        let store = TrendStore(duration: 120)
        store.append(sensorSnapshot(at: Date(), temperature: 50, fan: nil))
        XCTAssertTrue(store.temperatureSeries(label: "NONEXISTENT").isEmpty)
    }

    func testFanSeriesSkipsMissing() {
        let store = TrendStore(duration: 120)
        let now = Date()
        store.append(sensorSnapshot(at: now, temperature: nil, fan: 1200))
        store.append(sensorSnapshot(at: now.addingTimeInterval(-5), temperature: nil, fan: nil))
        let series = store.fanSeries(label: "风扇 1")
        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series.first?.value, 1200)
    }
}
