// 采样器冒烟测试：在本机真实调用系统 API，验证数据层可用性与容错行为。
// 注意：差分型采样器（CPU/网络/磁盘）首次调用无基准返回 nil，属预期行为。
import XCTest
@testable import PalStats

final class SamplerSmokeTests: XCTestCase {

    func testMemorySamplerReturnsData() {
        let usage = MemorySampler().sample()
        XCTAssertNotNil(usage, "vm_statistics64 读取应成功")
        guard let usage else { return }
        XCTAssertGreaterThan(usage.totalBytes, 0)
        XCTAssertGreaterThanOrEqual(usage.usedPercent, 0)
        XCTAssertLessThanOrEqual(usage.usedPercent, 100)
    }

    func testCPUSamplerSecondSampleHasBaseline() {
        let sampler = CPUSampler()
        _ = sampler.sample() // 首次：建立 tick 基准
        usleep(200_000)
        let load = sampler.sample()
        XCTAssertNotNil(load, "第二次采样应有差分结果")
        guard let load else { return }
        XCTAssertGreaterThanOrEqual(load.overallPercent, 0)
        XCTAssertLessThanOrEqual(load.overallPercent, 100)
        XCTAssertGreaterThan(load.coreCount, 0)
    }

    func testDiskSamplerNoCrash() {
        _ = DiskSampler().sample() // 首次 nil 属预期；只验证不崩溃
    }

    func testNetworkSamplerNoCrash() {
        _ = NetworkSampler().sample()
    }

    func testBatterySamplerOptional() {
        // 台式机无电池 → nil；笔记本 → 有值。两种都不应崩溃。
        _ = BatterySampler().sample()
    }

    func testSensorSamplerEmptyWithoutHelper() {
        // 降级策略验证：autoStart=false 不启动 Helper 轮询，初始态必为空 → UI 隐藏。
        // 注：测试环境中 helper 不在可执行文件同目录，即使 autoStart 也恒为空；
        // 此处显式关闭轮询，保证测试确定性。
        let sampler = SensorSampler(autoStart: false)
        XCTAssertTrue(sampler.sample().isEmpty)
        XCTAssertFalse(sampler.helperAvailable)
    }
}
