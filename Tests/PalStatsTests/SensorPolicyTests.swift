import XCTest
@testable import PalStats

final class SensorPolicyTests: XCTestCase {
    private func sample(cpu: Double? = nil, fans: [Double] = []) -> SensorGroup {
        var temperatures = [SensorReading(label: "GPU", value: 99, unit: "°C")]
        if let cpu { temperatures.append(SensorReading(label: "CPU", value: cpu, unit: "°C")) }
        return SensorGroup(temperatures: temperatures, fans: fans.enumerated().map {
            SensorReading(label: "风扇 \($0.offset + 1)", value: $0.element, unit: "RPM")
        })
    }

    private func snapshot(_ group: SensorGroup) -> MetricSnapshot {
        MetricSnapshot(timestamp: Date(), cpu: nil, memory: nil, network: nil, disk: nil,
                       sensors: group, battery: nil)
    }

    func testDistinctCPUReadingsOnly() {
        let evaluator = AlertEvaluator()
        func triggered(_ group: SensorGroup) -> Bool {
            evaluator.evaluate(snapshot(group), cpuThreshold: nil, memoryThreshold: nil,
                               temperatureThreshold: 90).temperatureTriggered
        }
        for _ in 0..<4 { XCTAssertFalse(triggered(sample())) }
        let hot = sample(cpu: 95)
        for _ in 0..<5 { XCTAssertFalse(triggered(hot)) }
        XCTAssertFalse(triggered(sample(cpu: 94)))
        XCTAssertTrue(triggered(sample(cpu: 93)))
        XCTAssertFalse(triggered(sample()))
        XCTAssertFalse(evaluator.state.temperatureActive)
    }

    func testFailureClearsCacheAndZeroRPMIsValid() {
        let sampler = SensorSampler(autoStart: false)
        sampler.updateCache(sample(cpu: 49, fans: [0]))
        XCTAssertEqual(sampler.sample().cpuTemperature?.value, 49)
        XCTAssertEqual(sampler.sample().fastestFan?.value, 0)
        sampler.updateCache(nil)
        XCTAssertTrue(sampler.sample().isEmpty)
        XCTAssertFalse(sampler.helperAvailable)
    }

    func testFanLeaderCanChange() {
        let store = TrendStore(duration: 120)
        store.append(snapshot(sample(fans: [0, 1100])))
        store.append(snapshot(sample(fans: [1200, 700])))
        XCTAssertEqual(store.fanSeries().map(\.value), [1100, 1200])
    }

    func testUnidentifiedTemperatureIsNotCPU() {
        let data = Data(#"{"ok":true,"temperatures":[{"label":"TCMb","value":96,"unit":"°C"}]}"#.utf8)
        XCTAssertNil(HelperLauncher.parseSensorGroup(data: data))
    }
}
