import AppKit
import XCTest
@testable import PalStats

final class ReleaseCheckTests: XCTestCase {
    private func check(_ tag: String, build: String = "3", status: Int = 200,
                       draft: Bool = false, prerelease: Bool = false) throws -> ReleaseCheck.Result {
        let data = try JSONSerialization.data(withJSONObject: ["tag_name": tag, "draft": draft, "prerelease": prerelease])
        let installed = AppVersion(info: ["CFBundleShortVersionString": "1.0.2", "CFBundleVersion": build])
        return try ReleaseCheck.evaluate(data, status: status, installed: installed)
    }

    func testCompareStableAndBeta() throws {
        XCTAssertEqual(try check("v1.0.10"), .available("1.0.10"))
        XCTAssertEqual(try check("v1.0.2"), .current)
        XCTAssertEqual(try check("v1.0.2", build: "3b3"), .available("1.0.2"))
        XCTAssertEqual(try check("v1.0.1", build: "3b3"), .ahead("1.0.1"))
    }

    func testRejectInvalidResponses() {
        for tag in ["1.0.3", "v1.0", "v1.0.3-beta", "v1.0.03", "v1.0.3/other"] {
            XCTAssertThrowsError(try check(tag))
        }
        XCTAssertThrowsError(try check("v1.0.3", draft: true))
        XCTAssertThrowsError(try check("v1.0.3", prerelease: true))
        XCTAssertThrowsError(try check("v1.0.3", status: 429))
        XCTAssertThrowsError(try ReleaseCheck.evaluate(Data(), status: 200, installed: .current))
    }

    @MainActor
    func testCheckMenuDoesNotStartRequest() throws {
        _ = NSApplication.shared
        let controller = StatusItemController(engine: MonitorEngine(), settings: .shared)
        let item = try XCTUnwrap(controller.makeContextMenu().item(withTitle: L("检查更新…", "Check for Updates…")))
        XCTAssertNotNil(item.action)
        XCTAssertFalse(UpdateChecker.shared.checking)
    }
}
