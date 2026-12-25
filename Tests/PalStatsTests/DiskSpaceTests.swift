import AppKit
import XCTest
@testable import PalStats

final class DiskSpaceTests: XCTestCase {
    func testThresholdsAndInvalidReadings() {
        XCTAssertNil(DiskSpace(total: 0, available: 0))
        XCTAssertNil(DiskSpace(total: 100, available: -1))
        XCTAssertNil(DiskSpace(total: 100, available: 101))
        for (free, level) in [(0, DiskSpace.Level.low), (9, .low), (10, .caution), (20, .caution), (21, .normal), (100, .normal)] {
            let space = DiskSpace(total: 100, available: Int64(free))
            XCTAssertEqual(space?.level, level)
            XCTAssertEqual(space?.usedPercent, Double(100 - free))
        }
    }

    func testCacheAndFailure() {
        let now = Date()
        var calls = 0
        let sampler = DiskSpaceSampler {
            calls += 1
            return calls == 2 ? nil : DiskSpace(total: 100, available: 25)
        }
        XCTAssertNotNil(sampler.sample(now: now))
        XCTAssertNotNil(sampler.sample(now: now.addingTimeInterval(9), interval: 10))
        XCTAssertNotNil(sampler.sample(now: now.addingTimeInterval(59)))
        XCTAssertNil(sampler.sample(now: now.addingTimeInterval(60)))
        XCTAssertNil(sampler.sample(now: now.addingTimeInterval(61)))
        XCTAssertNotNil(sampler.refresh(now: now.addingTimeInterval(62)))
        XCTAssertEqual(calls, 3)
    }

    func testDisplayAndAlertCadence() {
        let start = Date()
        var calls = 0
        let sampler = DiskSpaceSampler { calls += 1; return DiskSpace(total: 100, available: 5) }
        let evaluator = AlertEvaluator()
        var demand = SamplingDemand()
        for second in 0...120 {
            let now = start.addingTimeInterval(Double(second))
            demand.visible = second < 30
            demand.showSpace = second < 60
            var snapshot = MetricSnapshot.empty
            snapshot.diskSpace = sampler.sample(now: now, interval: demand.spaceInterval, alert: true)
            snapshot.diskAlertDue = sampler.alertDue
            XCTAssertEqual(sampler.alertDue, second % 60 == 0)
            let result = evaluator.evaluate(snapshot, cpuThreshold: nil, memoryThreshold: nil,
                                            temperatureThreshold: nil, diskThreshold: .init(unit: .percent, value: 10))
            XCTAssertEqual(result.diskTriggered, second == 120)
            if second == 29 { XCTAssertEqual(calls, 6) }
            if second == 59 { XCTAssertEqual(calls, 9) }
            if second == 61 || second == 62 { _ = sampler.refresh(now: now) }
        }
        XCTAssertEqual(calls, 13)
        _ = sampler.sample(now: start.addingTimeInterval(300), interval: nil)
        XCTAssertEqual(calls, 13)
        _ = sampler.sample(now: start.addingTimeInterval(301), interval: nil, force: true)
        XCTAssertEqual(calls, 14)
    }

    @MainActor
    func testStyles() throws {
        _ = NSApplication.shared
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        XCTAssertEqual(settings.diskStyle, .speed)
        XCTAssertEqual(settings.visibleMetrics, [.memory])
        let space = try XCTUnwrap(DiskSpace(total: 100, available: 5))
        settings.setColor(.magenta, key: space.level.key)
        for style in DiskStyle.allCases where style != .speed {
            settings.diskStyle = style
            XCTAssertEqual(AppSettings(defaults: suite).diskStyle, style)
            XCTAssertNil(MetricStrip.Part(space: nil, style: style, settings: settings))
            let part = try XCTUnwrap(MetricStrip.Part(space: space, style: style, settings: settings))
            XCTAssertEqual(part.tint, settings.color(key: space.level.key, fallback: .black))
            if style == .ring || style == .pie {
                XCTAssertEqual(MetricStrip(parts: [part], compact: true).image(dark: false).size.width, 18)
                XCTAssertEqual(part.percent, 95)
                XCTAssertEqual(part.ring, style == .ring)
            }
        }
    }

    func testLocalDataVolume() throws {
        let space = try XCTUnwrap(DiskSpaceSampler().sample(now: Date()))
        XCTAssertEqual(space.used + space.available, space.total)
        XCTAssertGreaterThan(space.total, 0)
    }
}
