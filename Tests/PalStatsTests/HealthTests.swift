import XCTest
@testable import PalStats

final class HealthTests: XCTestCase {
    func testMemoryPressureRequiresUnambiguousEvent() {
        XCTAssertNil(MemoryPressureLevel(event: []))
        XCTAssertNil(MemoryPressureLevel(event: [.normal, .critical]))
        XCTAssertEqual(MemoryPressureLevel(event: .normal), .normal)
        XCTAssertEqual(MemoryPressureLevel(event: .warning), .warning)
        XCTAssertEqual(MemoryPressureLevel(event: .critical), .critical)
    }

    func testHealthUsesCompatibleUnits() {
        XCTAssertEqual(BatterySampler.health(raw: 4500, nominal: nil, maximum: 100, design: 5000), 90)
        XCTAssertEqual(BatterySampler.health(raw: nil, nominal: 4200, maximum: 100, design: 5000), 84)
        XCTAssertEqual(BatterySampler.health(raw: nil, nominal: nil, maximum: 4100, design: 5000), 82)
        XCTAssertEqual(BatterySampler.health(raw: 5050, nominal: nil, maximum: 100, design: 5000), 100)
        XCTAssertNil(BatterySampler.health(raw: nil, nominal: nil, maximum: 100, design: 5000))
        XCTAssertNil(BatterySampler.health(raw: 5000, nominal: nil, maximum: 100, design: 0))
        XCTAssertNil(BatterySampler.health(raw: 5000, nominal: nil, maximum: 100, design: nil))
    }

    func testRemainingTimeOnlyWhenDischarging() {
        XCTAssertEqual(BatterySampler.remainingMinutes(seconds: 3720, external: false, charging: false), 62)
        XCTAssertNil(BatterySampler.remainingMinutes(seconds: 3720, external: true, charging: false))
        XCTAssertNil(BatterySampler.remainingMinutes(seconds: 3720, external: false, charging: true))
        for seconds in [-2.0, -1, 0, 59, .nan, .infinity, .greatestFiniteMagnitude] {
            XCTAssertNil(BatterySampler.remainingMinutes(seconds: seconds, external: false, charging: false))
        }
    }
}
