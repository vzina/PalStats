import XCTest
@testable import PalStats

final class RateAndTrafficTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_735_732_800)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func pair(_ rx: UInt64, _ tx: UInt64) -> ByteCounters { ByteCounters(input: rx, output: tx) }

    func testNetwork64BitLinkChangesAndReset() {
        let sampler = NetworkSampler(defaults: nil, calendar: utc, now: noon)
        let large = UInt64(UInt32.max)
        XCTAssertNil(sampler.sample(now: noon, counters: ["a": pair(large, 200), "b": pair(900, 500)]))
        let next = sampler.sample(now: noon.addingTimeInterval(10), counters: ["a": pair(large + 100, 280), "c": pair(9000, 1000)])
        XCTAssertEqual(next?.rxBytesPerSec, 10)
        XCTAssertEqual(next?.txBytesPerSec, 8)
        let partial = sampler.sample(now: noon.addingTimeInterval(12), counters: ["a": pair(0, 0), "c": pair(9020, 1002)])
        XCTAssertEqual(partial?.rxBytesPerSec, 10)
        XCTAssertEqual(sampler.today, TrafficTotals(download: 120, upload: 82))
        sampler.reset()
        XCTAssertNil(sampler.sample(now: noon.addingTimeInterval(14), counters: ["a": pair(9999, 9999)]))
        XCTAssertEqual(sampler.today, TrafficTotals(download: 120, upload: 82))
    }

    func testDiskDetachAttachAndReadFailure() {
        let sampler = DiskSampler()
        XCTAssertNil(sampler.sample(now: noon, counters: [1: pair(100, 100), 2: pair(1000, 900)]))
        let rate = sampler.sample(now: noon.addingTimeInterval(2), counters: [1: pair(120, 160), 3: pair(5000, 9000)])
        XCTAssertEqual(rate?.readBytesPerSec, 10)
        XCTAssertEqual(rate?.writeBytesPerSec, 30)
        XCTAssertNil(sampler.sample(now: noon.addingTimeInterval(3), counters: [1: pair(0, 0)]))
        XCTAssertNil(sampler.sample(now: noon.addingTimeInterval(4), counters: nil))
        XCTAssertNil(sampler.sample(now: noon.addingTimeInterval(5), counters: [1: pair(10, 10)]))
        XCTAssertEqual(sampler.sample(now: noon.addingTimeInterval(6), counters: [1: pair(10, 10)])?.readBytesPerSec, 0)
        sampler.reset()
        XCTAssertNil(sampler.sample(now: noon.addingTimeInterval(7), counters: [1: pair(50, 50)]))
    }

    func testDailyCheckpointRestartAndMidnight() throws {
        let name = "PalStatsTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = NetworkSampler(defaults: defaults, calendar: utc, now: noon)
        _ = first.sample(now: noon, counters: ["a": pair(100, 200)])
        _ = first.sample(now: noon.addingTimeInterval(60), counters: ["a": pair(120, 220)])
        let second = NetworkSampler(defaults: defaults, calendar: utc, now: noon.addingTimeInterval(120))
        XCTAssertEqual(second.today, TrafficTotals(download: 20, upload: 20))
        XCTAssertNil(second.sample(now: noon.addingTimeInterval(120), counters: ["a": pair(900, 1000)]))
        _ = second.sample(now: noon.addingTimeInterval(122), counters: ["a": pair(905, 1007)])
        second.flush()
        XCTAssertEqual(NetworkSampler(defaults: defaults, calendar: utc, now: noon.addingTimeInterval(124)).today,
                       TrafficTotals(download: 25, upload: 27))
        let tomorrow = utc.startOfDay(for: noon).addingTimeInterval(86400)
        XCTAssertNil(second.sample(now: tomorrow, counters: ["a": pair(3000, 4000)]))
        XCTAssertEqual(second.today, .zero)
        XCTAssertEqual(NetworkSampler(defaults: defaults, calendar: utc, now: tomorrow).today, .zero)
    }

    func testVPNAndVirtualLinksExcluded() {
        for name in ["utun1", "tun0", "tap1", "ipsec0", "lo0", "bridge100", "awdl0", "vmenet1"] {
            XCTAssertFalse(NetworkSampler.includes(name))
        }
        XCTAssertTrue(NetworkSampler.includes("en0"))
        XCTAssertTrue(NetworkSampler.includes("en12"))
    }
}
