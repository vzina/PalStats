import XCTest
@testable import PalStats

final class SamplingDemandTests: XCTestCase {
    func testLocalRateReadings() {
        let network = NetworkSampler(defaults: nil)
        let disk = DiskSampler()
        let t = Date()
        _ = network.sample(now: t)
        _ = disk.sample(now: t)
        let later = t.addingTimeInterval(1)
        let net = network.sample(now: later)
        let io = disk.sample(now: later)
        print("Local network available: \(net != nil), disk available: \(io != nil)")
        for rate in [net?.rxBytesPerSec, net?.txBytesPerSec, io?.readBytesPerSec, io?.writeBytesPerSec].compactMap({ $0 }) {
            XCTAssertTrue(rate.isFinite && rate >= 0)
        }
    }

    func testHiddenMetricsAndLowPower() {
        var demand = SamplingDemand(metrics: [.memory])
        XCTAssertFalse(demand.needsSensors)
        XCTAssertFalse(demand.fastCPU || demand.fastNetwork || demand.fastDisk)
        demand.lowPower = true
        XCTAssertEqual(demand.interval(1), 2)
        demand.visible = true
        XCTAssertTrue(demand.needsSensors && demand.fastCPU && demand.fastNetwork && demand.fastDisk)
        demand.visible = false
        demand.inactive = true
        XCTAssertEqual(demand.interval(1), 5)
        demand.temperatureAlert = true
        demand.cpuAlert = true
        XCTAssertTrue(demand.needsSensors && demand.fastCPU)
        XCTAssertEqual(demand.interval(1), 1)
        demand = SamplingDemand(metrics: [.cores, .network, .fan])
        XCTAssertTrue(demand.fastCPU && demand.fastNetwork && demand.needsSensors)
        XCTAssertFalse(demand.fastDisk)
    }

    func testSamplingFrequencyOverMinute() {
        var last: Date?
        let start = Date()
        func calls(_ seconds: Double) -> Int {
            last = nil
            return (0..<60).filter { SamplingDemand.due(&last, start.addingTimeInterval(Double($0)), seconds) }.count
        }
        XCTAssertEqual(calls(0), 60)
        XCTAssertEqual(calls(5), 12)
        XCTAssertEqual(calls(60), 1)
    }

    func testSleepResetsBaselines() {
        let engine = MonitorEngine()
        engine.start(interval: 5)
        defer { engine.stop() }
        let first = engine.withTrend { _ in engine.latest.timestamp }
        engine.setSleeping(true)
        engine.setSleeping(false)
        let second = engine.withTrend { _ in engine.latest }
        XCTAssertGreaterThan(second.timestamp, first)
        XCTAssertNil(second.cpu)
        XCTAssertNil(second.network)
        XCTAssertNil(second.disk)
        XCTAssertNotNil(second.memory)
    }

    func testCachedValuesAreNotNewObservations() {
        let store = TrendStore(duration: 180)
        let evaluator = AlertEvaluator()
        let cpu = CPULoad(overallPercent: 95, pClusterPercent: nil, eClusterPercent: nil,
                          coreCount: 1, pCoreCount: nil, eCoreCount: nil)
        for index in 0..<5 {
            let snapshot = MetricSnapshot(timestamp: Date().addingTimeInterval(Double(index)), cpu: cpu,
                                          memory: nil, network: nil, disk: nil, sensors: .init(temperatures: [], fans: []),
                                          battery: nil, reusedSamples: index == 0 ? [] : [.cpu])
            store.append(snapshot)
            _ = evaluator.evaluate(snapshot, cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        }
        XCTAssertFalse(evaluator.state.cpuActive)
        XCTAssertEqual(store.series(metric: .cpu, PanelModel.Series.cpu.value(in:)).count, 1)
    }
}
