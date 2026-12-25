import XCTest
@testable import PalStats

final class CacheReclaimerTests: XCTestCase {
    func testOnlyManualRequestsCanPrompt() {
        var requests: [Bool] = []
        func record(_ authorize: Bool) -> CacheReclaimResult {
            requests.append(authorize)
            return .cancelled
        }
        XCTAssertEqual(CacheReclaimer.execute(.automatic, allowed: true, isRoot: false, run: record), .requiresAdmin)
        XCTAssertEqual(CacheReclaimer.execute(.manual, allowed: false, isRoot: false, run: record), .unavailable)
        XCTAssertTrue(requests.isEmpty)
        XCTAssertEqual(CacheReclaimer.execute(.manual, allowed: true, isRoot: false, run: record), .cancelled)
        XCTAssertEqual(requests, [true])
    }

    func testResults() {
        XCTAssertEqual(CacheReclaimer.interpret(status: 0, output: "done\n"), .success)
        XCTAssertEqual(CacheReclaimer.interpret(status: 0, output: "error:-128"), .cancelled)
        XCTAssertEqual(CacheReclaimer.interpret(status: 0, output: "error:-60005"), .requiresAdmin)
        XCTAssertEqual(CacheReclaimer.interpret(status: 0, output: "error:1"), .failed)
        XCTAssertEqual(CacheReclaimer.interpret(status: 1, output: "done"), .failed)
    }

    @MainActor
    func testScriptCompilesWithoutExecution() throws {
        let script = try XCTUnwrap(NSAppleScript(source: CacheReclaimer.script))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), String(describing: error))
    }
}
