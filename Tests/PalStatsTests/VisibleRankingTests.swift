import Combine
import XCTest
@testable import PalStats

final class VisibleRankingTests: XCTestCase {
    @MainActor
    func testNewBaselineAndStableSelectionAcrossReopen() async {
        let first = expectation(description: "首帧先展示内存")
        let second = expectation(description: "补采后显示 CPU")
        let reopened = expectation(description: "再次打开不沿用旧 CPU 值")
        let model = ProcessListModel(sampleDelay: 20_000_000) {
            var count = 0
            return ProcessScanSession {
                count += 1
                return [ProcessItem(pid: 12, name: "Editor", executablePath: "/test/editor",
                                    memoryBytes: UInt64(count), cpuPercent: count == 1 ? nil : 18,
                                    launchDate: Date(timeIntervalSince1970: 10))]
            }
        }
        var frames = 0
        let subscription = model.$processes.dropFirst().sink { items in
            guard let item = items.first else { return }
            frames += 1
            switch frames {
            case 1:
                XCTAssertNil(item.cpuPercent)
                XCTAssertEqual(item.memoryBytes, 1)
                model.selection = item.id
                first.fulfill()
            case 2:
                XCTAssertEqual(item.cpuPercent, 18)
                XCTAssertEqual(item.memoryBytes, 2)
                second.fulfill()
            case 3:
                XCTAssertNil(item.cpuPercent)
                XCTAssertEqual(item.memoryBytes, 2)
            case 4:
                XCTAssertNil(item.cpuPercent)
                XCTAssertEqual(item.memoryBytes, 1)
                reopened.fulfill()
            default: break
            }
        }
        defer { model.stop(); subscription.cancel() }
        model.start()
        model.start()
        await fulfillment(of: [first, second], timeout: 2, enforceOrder: true)
        XCTAssertNotNil(model.selection)
        model.stop()
        model.start()
        await fulfillment(of: [reopened], timeout: 2)
        XCTAssertNotNil(model.selection)
    }

    @MainActor
    func testPeriodicRefreshAndStop() async {
        let updates = expectation(description: "可见时刷新")
        updates.expectedFulfillmentCount = 3
        let hiddenScan = expectation(description: "隐藏后不再扫描")
        hiddenScan.isInverted = true
        let model = ProcessListModel(refreshDelay: 20_000_000) {
            var count = 0
            return ProcessScanSession {
                count += 1
                if count > 3 { hiddenScan.fulfill() }
                return [ProcessItem(pid: 12, name: "Editor", executablePath: "/test/editor",
                                    memoryBytes: 1, cpuPercent: 11, startTicks: count < 3 ? 100 : 200)]
            }
        }
        let subscription = model.$processes.dropFirst().sink { items in
            if items.first?.startTicks == 100 { model.selection = items.first?.id }
            if items.first?.startTicks == 200 { model.stop() }
            updates.fulfill()
        }
        defer { model.stop(); subscription.cancel() }
        model.start()
        await fulfillment(of: [updates], timeout: 2)
        XCTAssertNil(model.selection)
        model.refresh()
        await fulfillment(of: [hiddenScan], timeout: 0.08)
    }
}
