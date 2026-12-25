// AppCapabilities 单元测试：验证非沙盒环境下的探测结论与能力开关一致性。
//
// 说明：沙盒路径本身无法在 swift test（非沙盒进程）中直接构造——
// 沙盒判定依赖签名注入的 entitlement，属于集成行为；
// 此处验证非沙盒环境的正确基线，沙盒隐藏逻辑由 UI 层 if 分支保证（代码走查）。
import XCTest
@testable import PalStats

final class AppCapabilitiesTests: XCTestCase {

    func testNonSandboxedEnvironmentBaseline() {
        XCTAssertFalse(AppCapabilities.isSandboxed, "swift test 运行于非沙盒进程")
        XCTAssertTrue(AppCapabilities.canRunHelper)
        XCTAssertTrue(AppCapabilities.canReleaseCache)
        XCTAssertTrue(AppCapabilities.canTerminateProcesses)
    }
}