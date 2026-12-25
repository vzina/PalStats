import AppKit
import XCTest
@testable import PalStats

final class SettingsWindowTests: XCTestCase {
    func testVersionUsesBundleMetadata() {
        let beta = AppVersion(info: ["CFBundleShortVersionString": "1.0.2", "CFBundleVersion": "3b2"])
        XCTAssertEqual(beta.label, "1.0.2 Beta 2（构建号 3b2）")
        XCTAssertEqual(AppVersion(info: ["CFBundleShortVersionString": "1.0.1", "CFBundleVersion": "2"]).label,
                       "1.0.1（构建号 2）")
        XCTAssertEqual(AppVersion(info: ["CFBundleShortVersionString": "2.0.0"]).label, "2.0.0")
        XCTAssertEqual(AppVersion(info: [:]).label, "开发版")
    }

    @MainActor
    func testAboutMenuOpensPanel() throws {
        _ = NSApplication.shared
        let controller = StatusItemController(engine: MonitorEngine(), settings: .shared)
        let menu = controller.makeContextMenu()
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == "关于 PalStats" })
        let existing = NSApp.windows.filter(\.isVisible)
        menu.performActionForItem(at: index)
        let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && !existing.contains($0) && $0.canBecomeKey })
        defer { panel.close() }
        menu.performActionForItem(at: index)
        XCTAssertTrue(panel.isVisible)
    }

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
