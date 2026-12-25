import XCTest
import UserNotifications
@testable import PalStats

final class AlertEdgeTests: XCTestCase {
    private func snapshot(_ load: Int) -> MetricSnapshot {
        MetricSnapshot(timestamp: Date(), cpu: CPULoad(overallPercent: Double(load), pClusterPercent: nil,
            eClusterPercent: nil, coreCount: 1, pCoreCount: nil, eCoreCount: nil),
            memory: MemoryUsage(totalBytes: 100, appBytes: UInt64(load), wiredBytes: 0, compressedBytes: 0,
                                cachedBytes: 0, freeBytes: 0, swapUsedBytes: 0, swapTotalBytes: 0),
            network: nil, disk: nil, sensors: SensorGroup(temperatures: [], fans: []), battery: nil)
    }

    func testEdgesAndInterruptedDebounce() {
        let evaluator = AlertEvaluator()
        func step(_ value: Int?) -> AlertEvaluator.Events {
            evaluator.evaluate(value.map(snapshot) ?? .empty, cpuThreshold: 90, memoryThreshold: 90, temperatureThreshold: nil)
        }
        for value in [50, 50, 50, 95, 95, nil, 95, 95] { XCTAssertFalse(step(value).hasAnyEvent) }
        let first = step(95)
        XCTAssertTrue(first.cpuTriggered && first.memoryTriggered)
        for value in [89, 95, 95, 95, 80, 80, nil, 80, 80] { XCTAssertFalse(step(value).hasAnyEvent) }
        let recovery = step(80)
        XCTAssertTrue(recovery.cpuRecovered && recovery.memoryRecovered)
        XCTAssertFalse(evaluator.state.anyActive)
        for _ in 0..<3 { XCTAssertFalse(step(80).hasAnyEvent) }
    }

    func testDistinctCapacityReadingsAndTemperatureCache() throws {
        let evaluator = AlertEvaluator()
        let temp = SensorGroup(temperatures: [.init(label: "CPU", value: 65, unit: "°C")], fans: [])
        let low = try XCTUnwrap(DiskSpace(total: 100, available: 9))
        let sampler = DiskSpaceSampler { low }
        let rule = DiskAlertThreshold(unit: .percent, value: 10)
        func step(_ space: DiskSpace?) -> AlertEvaluator.Events {
            var sample = MetricSnapshot(timestamp: Date(), cpu: nil, memory: nil, network: nil, disk: nil, sensors: temp, battery: nil)
            sample.diskSpace = space
            return evaluator.evaluate(sample, cpuThreshold: nil, memoryThreshold: nil, temperatureThreshold: 90, diskThreshold: rule)
        }
        let start = Date()
        for second in [0, 1, 2, 59, 60, 61] {
            XCTAssertFalse(step(sampler.sample(now: start.addingTimeInterval(Double(second)))).hasAnyEvent)
        }
        XCTAssertTrue(step(sampler.sample(now: start.addingTimeInterval(120))).diskTriggered)
        XCTAssertTrue(IconStateBridge.active(.disk, in: evaluator.state))
        XCTAssertTrue(evaluator.state.anyActive)
        for free in [11, 9, 9, 9, 12, 12] { XCTAssertFalse(step(DiskSpace(total: 100, available: Int64(free))).hasAnyEvent) }
        XCTAssertTrue(step(DiskSpace(total: 100, available: 12)).diskRecovered)
    }

    func testDecimalGBAndDisabledRule() {
        let evaluator = AlertEvaluator()
        let rule = DiskAlertThreshold(unit: .gigabytes, value: 20)
        for available in [20, 19, 19, 20, 19, 19] {
            var sample = MetricSnapshot.empty
            sample.diskSpace = DiskSpace(total: 500_000_000_000, available: Int64(available) * 1_000_000_000)
            XCTAssertFalse(evaluator.evaluate(sample, cpuThreshold: nil, memoryThreshold: nil, temperatureThreshold: nil, diskThreshold: rule).hasAnyEvent)
        }
        var sample = MetricSnapshot.empty
        sample.diskSpace = DiskSpace(total: 500_000_000_000, available: 0)
        XCTAssertTrue(evaluator.evaluate(sample, cpuThreshold: nil, memoryThreshold: nil, temperatureThreshold: nil, diskThreshold: rule).diskTriggered)
        XCTAssertFalse(evaluator.evaluate(sample, cpuThreshold: nil, memoryThreshold: nil, temperatureThreshold: nil).hasAnyEvent)
        XCTAssertFalse(evaluator.state.diskActive)
    }

    func testDiskPersistenceAndAuthorization() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let prefs = AppSettings(defaults: suite)
        XCTAssertFalse(prefs.diskAlertEnabled)
        prefs.diskAlertEnabled = true
        XCTAssertNil(prefs.diskAlertRule)
        prefs.setAlertsMasterEnabled(true)
        prefs.diskAlertValue = 12
        prefs.diskAlertUnit = .gigabytes
        prefs.diskAlertValue = 24
        let saved = AppSettings(defaults: suite)
        XCTAssertEqual(saved.diskAlertRule, DiskAlertThreshold(unit: .gigabytes, value: 24))
        saved.diskAlertUnit = .percent
        XCTAssertEqual(saved.diskAlertValue, 12)
        XCTAssertFalse(NotificationService.allowed(.denied))
        XCTAssertFalse(NotificationService.allowed(.notDetermined))
        XCTAssertTrue(NotificationService.allowed(.authorized))
    }
}
