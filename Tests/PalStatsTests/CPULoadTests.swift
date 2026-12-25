import XCTest
@testable import PalStats

final class CPULoadTests: XCTestCase {
    @MainActor
    func testCoreLabelsFollowTheirBars() throws {
        let topology = Array(repeating: CPUCluster.performance, count: 10) + Array(repeating: .efficiency, count: 4)
        for map in [topology, Array(topology.reversed())] {
            let ticks: [Int32] = map.flatMap { $0 == .efficiency ? [57, 0, 43, 0] : [11, 0, 89, 0] }
            let load = try XCTUnwrap(CPUSampler.load(previous: Array(repeating: 0, count: ticks.count),
                                                    current: ticks, topology: map))
            let groups = CoreLoadView(load: load, showGroups: true, labels: CoreLabels(language: "zh-Hans")).groups
            XCTAssertEqual(groups.map(\.caption), ["能效核 4 核 · 57%", "性能核 10 核 · 11%"])
            let english = CoreLoadView(load: load, showGroups: true, labels: CoreLabels(language: "en-US")).groups
            XCTAssertEqual(english.map(\.caption), ["4 E-cores · 57%", "10 P-cores · 11%"])
            XCTAssertEqual(groups.map { $0.cores.map(\.user) }, [Array(repeating: 0.57, count: 4), Array(repeating: 0.11, count: 10)])
            XCTAssertTrue(CoreLoadView(load: load).groups.isEmpty)
        }
    }

    func testEqualWidthsAndHoverAcrossRows() {
        for count in [1, 8, 14, 24, 32, 33, 48, 64, 65, 128] {
            let grid = CoreGrid(count: count, width: 318)
            XCTAssertEqual(grid.rows, (count + 31) / 32)
            XCTAssertLessThanOrEqual(grid.columns, 32)
            for index in 0..<count {
                let rect = grid.rect(index)
                XCTAssertEqual(rect.width, grid.rect(0).width)
                XCTAssertLessThanOrEqual(rect.maxX, 318.001)
                XCTAssertLessThanOrEqual(rect.maxY, grid.height)
                XCTAssertEqual(grid.index(at: CGPoint(x: rect.midX, y: rect.midY)), index)
                XCTAssertNil(grid.index(at: CGPoint(x: rect.maxX + 0.5, y: rect.midY)))
            }
            XCTAssertNil(grid.index(at: CGPoint(x: 1, y: 30)))
        }
    }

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
