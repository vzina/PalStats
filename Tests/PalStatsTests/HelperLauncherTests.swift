// HelperLauncher 单元测试：JSON 解析、合理性过滤、失败降级路径。
// 不依赖真实 Helper 运行（真实 SMC 读取属于集成行为，失败路径即为降级）。
import XCTest
@testable import PalStats

final class HelperLauncherTests: XCTestCase {

    func testParseValidPayload() {
        let json = """
        {"ok":true,"temperatures":[{"label":"CPU","value":45.2,"unit":"°C"}],\
        "fans":[{"label":"风扇 1","value":1800,"unit":"RPM"}]}
        """
        let group = HelperLauncher.parseSensorGroup(data: Data(json.utf8))
        XCTAssertNotNil(group)
        XCTAssertEqual(group?.temperatures.first?.value, 45.2)
        XCTAssertEqual(group?.fans.first?.value, 1800)
    }

    func testParseNotOkReturnsNil() {
        let json = #"{"ok":false,"error":"driver not found"}"#
        XCTAssertNil(HelperLauncher.parseSensorGroup(data: Data(json.utf8)))
    }

    func testParseGarbageReturnsNil() {
        XCTAssertNil(HelperLauncher.parseSensorGroup(data: Data("not json".utf8)))
        XCTAssertNil(HelperLauncher.parseSensorGroup(data: Data()))
    }

    func testSanityFilterRejectsAbsurdValues() {
        // 温度 9999°C / 风扇 999999 RPM 均为脏数据 → 全部过滤 → nil
        let json = """
        {"ok":true,"temperatures":[{"label":"X","value":9999,"unit":"°C"}],\
        "fans":[{"label":"F","value":999999,"unit":"RPM"}]}
        """
        XCTAssertNil(HelperLauncher.parseSensorGroup(data: Data(json.utf8)))
    }

    func testEmptySensorListsReturnNil() {
        // ok=true 但无任何传感器 → 视为不可用（UI 隐藏）
        let json = #"{"ok":true,"temperatures":[],"fans":[]}"#
        XCTAssertNil(HelperLauncher.parseSensorGroup(data: Data(json.utf8)))
    }

    func testMissingHelperReturnsNil() {
        // 不存在的 helper 路径 → nil（降级，不崩溃、不抛错）
        let result = HelperLauncher.runSensors(
            timeout: 0.5, url: URL(fileURLWithPath: "/nonexistent/palstats-helper"))
        XCTAssertNil(result)
    }

    func testHelperURLLookupDoesNotCrash() {
        // 定位逻辑本身不应崩溃（找不到返回 nil 即可）
        _ = HelperLauncher.helperURL()
    }
}
