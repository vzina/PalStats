import XCTest
@testable import PalStats

final class TrendHoverTests: XCTestCase {
    private let end = Date(timeIntervalSinceReferenceDate: 1_000)
    private var axis: TrendAxis { TrendAxis(end: end, window: 120, width: 244) }

    func testNearestActualSampleByTime() {
        let points = [TrendPoint(time: end.addingTimeInterval(-8), value: 4),
                      TrendPoint(time: end.addingTimeInterval(-2), value: 0),
                      TrendPoint(time: end, value: 8)]
        XCTAssertEqual(axis.x(for: points[0].time), 226, accuracy: 0.001)
        XCTAssertEqual(axis.sample(at: 230, points: points)?.value, 4)
        XCTAssertEqual(axis.sample(at: 237, points: points)?.value, 0)
        XCTAssertEqual(axis.sample(at: 239, points: points)?.time, points[1].time)
        XCTAssertEqual(axis.sample(at: 244, points: points)?.time, end)
        XCTAssertNil(axis.sample(at: 100, points: points))
    }

    func testGapHasNoSyntheticReading() {
        let points = [TrendPoint(time: end.addingTimeInterval(-60), value: 40),
                      TrendPoint(time: end.addingTimeInterval(-2), value: 5, startsSegment: true),
                      TrendPoint(time: end, value: 0)]
        XCTAssertEqual(axis.sample(at: 122, points: points)?.value, 40)
        XCTAssertNil(axis.sample(at: 123, points: points))
        XCTAssertNil(axis.sample(at: 237, points: points))
        XCTAssertEqual(axis.sample(at: axis.x(for: points[1].time), points: points)?.value, 5)
        XCTAssertNotNil(axis.sample(at: 241, points: points))
    }

    func testEmptySingleAndInvalidGeometry() {
        let points = [TrendPoint(time: end, value: 99)]
        XCTAssertNil(axis.sample(at: 242, points: []))
        XCTAssertNil(axis.sample(at: 200, points: points))
        XCTAssertEqual(axis.sample(at: 242, points: points)?.value, 99)
        XCTAssertNil(axis.sample(at: .nan, points: points))
        XCTAssertNil(TrendAxis(end: end, window: 0, width: 244).sample(at: 242, points: points))
        XCTAssertNil(TrendAxis(end: end, window: 120, width: 4).sample(at: 2, points: points))
    }
}
