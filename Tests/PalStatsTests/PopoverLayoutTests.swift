import AppKit
import Combine
import XCTest
@testable import PalStats

final class PopoverLayoutTests: XCTestCase {
    @MainActor
    func testPanelUpdatesOnlyWhileVisible() throws {
        _ = NSApplication.shared
        guard NSScreen.main != nil else { throw XCTSkip("需要图形会话") }
        let item = NSStatusBar.system.statusItem(withLength: 48)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try XCTUnwrap(item.button)
        let engine = MonitorEngine()
        let model = PanelModel(engine: engine)
        let panel = PopoverPanelController(rootView: DetailPanelView(model: model, settings: .shared))
        var changes = 0
        let observation = model.objectWillChange.sink { changes += 1 }
        defer { observation.cancel(); engine.stop() }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        func measure() -> Int {
            changes = 0
            let tick = expectation(description: "下一次采样")
            let token = engine.addSnapshotObserver { _ in tick.fulfill() }
            wait(for: [tick], timeout: 2)
            engine.removeSnapshotObserver(token)
            return changes
        }
        engine.start(interval: 1)
        settle()
        panel.toggle(relativeTo: button)
        settle()
        let visible = measure()
        panel.toggle(relativeTo: button)
        settle()
        let hidden = measure()
        print("Panel changes per sample: visible=\(visible), hidden=\(hidden)")
        XCTAssertEqual(visible, 1)
        XCTAssertEqual(hidden, 0)
        let priorTime = model.snapshot.timestamp
        panel.toggle(relativeTo: button)
        settle()
        XCTAssertGreaterThan(model.snapshot.timestamp, priorTime)
        model.select(.memory)
        XCTAssertEqual(model.selection, .memory)
        XCTAssertGreaterThanOrEqual(model.points.count, 3)
        XCTAssertEqual(model.points.last?.value, model.snapshot.memory?.usedPercent)
        panel.toggle(relativeTo: button)
    }

    func testDockAndMenuBarBounds() {
        let visible = NSRect(x: 0, y: 62, width: 1024, height: 680)
        for (origin, expected) in [(12, 62), (100, 100), (300, 260)] {
            let frame = NSRect(origin: NSPoint(x: 10, y: CGFloat(origin)), size: PopoverPanelController.size)
            let dy = PopoverPanelController.verticalOffset(content: frame, visible: visible, barBottom: 734)
            XCTAssertEqual(frame.minY + dy, CGFloat(expected))
        }
    }

    @MainActor
    func testDetailBelowMenuBar() throws {
        _ = NSApplication.shared
        guard NSScreen.main != nil else { throw XCTSkip("需要图形会话") }
        let item = NSStatusBar.system.statusItem(withLength: 380)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try XCTUnwrap(item.button)
        button.title = "CPU 22%   MEM 26%   NET ↓1.7K ↑8.0K   DISK R4.0K W534K"
        let model = PanelModel(engine: MonitorEngine())
        let controller = PopoverPanelController(rootView: DetailPanelView(model: model, settings: .shared))
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }
        settle()
        let bar = try XCTUnwrap(button.window)
        for width in [380, 180, 410] {
            item.length = CGFloat(width)
            settle()
            controller.toggle(relativeTo: button)
            settle()
            for step in 0...1 {
                if step == 1 { item.length = 320; settle() }
                let panel = try XCTUnwrap(controller.contentFrameOnScreen)
                let screen = try XCTUnwrap(bar.screen)
                let limit = min(screen.visibleFrame.maxY, bar.frame.minY)
                XCTAssertEqual(panel.size, PopoverPanelController.size)
                XCTAssertLessThanOrEqual(panel.maxY, limit)
                XCTAssertGreaterThanOrEqual(panel.minY, screen.visibleFrame.minY)
            }
            controller.toggle(relativeTo: button)
            settle()
            XCTAssertNil(controller.contentFrameOnScreen)
        }
    }
}
