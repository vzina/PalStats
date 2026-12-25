// AlertEvaluator 单元测试：防抖触发、滞回恢复、默认关闭、数据缺失容错。
import XCTest
@testable import PalStats

final class AlertEvaluatorTests: XCTestCase {

    private func cpuSnapshot(_ percent: Double) -> MetricSnapshot {
        MetricSnapshot(
            timestamp: Date(),
            cpu: CPULoad(overallPercent: percent, pClusterPercent: nil, eClusterPercent: nil,
                         coreCount: 8, pCoreCount: nil, eCoreCount: nil),
            memory: MemoryUsage(totalBytes: 16 * 1024 * 1024 * 1024,
                                appBytes: 0, wiredBytes: 0, compressedBytes: 0,
                                cachedBytes: 0, freeBytes: 0,
                                swapUsedBytes: 0, swapTotalBytes: 0),
            network: nil, disk: nil,
            sensors: SensorGroup(temperatures: [], fans: []),
            battery: nil)
    }

    /// 连续 3 次越限 → 触发（防抖生效：前 2 次不触发）
    func testTriggerAfterConsecutiveSamples() {
        let evaluator = AlertEvaluator()
        var events = evaluator.evaluate(cpuSnapshot(95), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertFalse(events.cpuTriggered, "第 1 次越限不应触发")
        events = evaluator.evaluate(cpuSnapshot(95), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertFalse(events.cpuTriggered, "第 2 次越限不应触发")
        events = evaluator.evaluate(cpuSnapshot(95), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertTrue(events.cpuTriggered, "第 3 次越限应触发")
        XCTAssertTrue(evaluator.state.cpuActive)
    }

    /// 波动重置：越限计数不连续时不触发
    func testNonConsecutiveSamplesDoNotTrigger() {
        let evaluator = AlertEvaluator()
        _ = evaluator.evaluate(cpuSnapshot(95), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        _ = evaluator.evaluate(cpuSnapshot(95), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        let mid = evaluator.evaluate(cpuSnapshot(50), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertFalse(mid.cpuTriggered)
        XCTAssertFalse(evaluator.state.cpuActive)
    }

    /// 滞回恢复：跌破 阈值-2 连续 3 次才恢复
    func testRecoveryWithHysteresis() {
        let evaluator = AlertEvaluator()
        for _ in 0..<3 {
            _ = evaluator.evaluate(cpuSnapshot(95), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        }
        XCTAssertTrue(evaluator.state.cpuActive)

        // 滞回带内（89）：不恢复
        _ = evaluator.evaluate(cpuSnapshot(89), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        _ = evaluator.evaluate(cpuSnapshot(89), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        _ = evaluator.evaluate(cpuSnapshot(89), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertTrue(evaluator.state.cpuActive, "滞回带内不应恢复")

        // 跌破 88（90-2）连续 3 次 → 恢复
        var events = evaluator.evaluate(cpuSnapshot(80), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertFalse(events.cpuRecovered)
        events = evaluator.evaluate(cpuSnapshot(80), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertFalse(events.cpuRecovered)
        events = evaluator.evaluate(cpuSnapshot(80), cpuThreshold: 90, memoryThreshold: nil, temperatureThreshold: nil)
        XCTAssertTrue(events.cpuRecovered, "连续 3 次跌破滞回带应恢复")
        XCTAssertFalse(evaluator.state.cpuActive)
    }

    /// 阈值为 nil（告警关闭）→ 永不触发，且复位状态
    func testDisabledThresholdNeverTriggers() {
        let evaluator = AlertEvaluator()
        for _ in 0..<10 {
            let events = evaluator.evaluate(cpuSnapshot(100), cpuThreshold: nil, memoryThreshold: nil, temperatureThreshold: nil)
            XCTAssertFalse(events.hasAnyEvent)
        }
        XCTAssertFalse(evaluator.state.anyActive)
    }

    /// 温度数据缺失（Helper 未安装）→ 即使阈值开启也不触发、不报错
    func testMissingSensorDataIsSkipped() {
        let evaluator = AlertEvaluator()
        for _ in 0..<10 {
            let events = evaluator.evaluate(cpuSnapshot(10), cpuThreshold: nil, memoryThreshold: nil, temperatureThreshold: 90)
            XCTAssertFalse(events.hasAnyEvent, "无传感器数据时不应产生事件")
        }
        XCTAssertFalse(evaluator.state.temperatureActive)
    }
}
