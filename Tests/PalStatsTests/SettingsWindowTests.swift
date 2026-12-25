import AppKit
import XCTest
@testable import PalStats

final class SettingsWindowTests: XCTestCase {
    @MainActor
    func testSettingsMenuShowsAndReopensOneWindow() throws {
        _ = NSApplication.shared
        let controller = StatusItemController(engine: MonitorEngine(), settings: .shared)
        let menu = controller.makeContextMenu()
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == "偏好设置…" })
        func visible() -> [NSWindow] {
            NSApp.windows.filter { $0.isVisible && $0.title == "PalStats 偏好设置" }
        }
        menu.performActionForItem(at: index)
        let window = try XCTUnwrap(visible().first)
        defer { window.close() }
        menu.performActionForItem(at: index)
        XCTAssertEqual(visible(), [window])
        window.close()
        XCTAssertTrue(visible().isEmpty)
        menu.performActionForItem(at: index)
        XCTAssertEqual(visible(), [window])
    }
}
