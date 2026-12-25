import XCTest
@testable import PalStats

final class CPULoadTests: XCTestCase {
    func testEfficiencyFirstAndWeightedTotals() throws {
        // 每核依次为用户、系统、空闲、低优先级用户时间。
        let ticks: [Int32] = [10, 5, 80, 5, 110, 40, 50, 0]
        let load = try XCTUnwrap(CPUSampler.load(previous: Array(repeating: 0, count: 8),
                                                current: ticks, topology: [.efficiency, .performance]))
        XCTAssertEqual(load.eClusterPercent, 20)
        XCTAssertEqual(load.pClusterPercent, 75)
        XCTAssertEqual(load.overallPercent, 170 / 3.0, accuracy: 0.001)
        XCTAssertEqual(load.cores[0].user, 0.15, accuracy: 0.001)
        XCTAssertEqual(load.systemPercent, 15, accuracy: 0.001)
        XCTAssertEqual(load.userPercent + load.systemPercent, load.overallPercent, accuracy: 0.001)
    }

    func testWrapAndUnknownTopology() throws {
        let load = try XCTUnwrap(CPUSampler.load(previous: [Int32.max,0,-1,0],
                                                current: [Int32.min,0,0,0], topology: []))
        XCTAssertEqual(load.overallPercent, 50)
        XCTAssertNil(load.pClusterPercent)
        XCTAssertNil(load.eClusterPercent)
        XCTAssertEqual(load.cores.count, 1)
        XCTAssertNil(CPUSampler.load(previous: [0], current: [0], topology: nil))
    }

    func testLocalCores() throws {
        let sampler = CPUSampler()
        _ = sampler.sample()
        usleep(250_000)
        let load = try XCTUnwrap(sampler.sample())
        XCTAssertEqual(load.cores.count, load.coreCount)
        XCTAssertTrue(load.cores.allSatisfy { (0...1).contains($0.user + $0.system) })
        print("CPU topology:", load.cores.map { $0.cluster == .performance ? "P" : ($0.cluster == .efficiency ? "E" : "-") }.joined())
        if let p = load.pCoreCount, let e = load.eCoreCount {
            XCTAssertEqual(p + e, load.coreCount)
            XCTAssertEqual(load.cores.filter { $0.cluster == .performance }.count, p)
        }
    }
}
