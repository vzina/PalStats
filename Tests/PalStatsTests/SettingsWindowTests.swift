import AppKit
import XCTest
@testable import PalStats

final class SettingsWindowTests: XCTestCase {
    @MainActor
    func testLanguageOverridePersistsAndResets() throws {
        let suite = "PalStats.language.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let language = AppLanguage(defaults: defaults, preferences: ["en"])
        XCTAssertEqual(language.choice, .system)
        language.select(.chinese)
        XCTAssertEqual(AppLanguage(defaults: defaults, preferences: ["en"]).identifier, "zh-Hans")
        language.select(.english)
        XCTAssertEqual(AppLanguage(defaults: defaults, preferences: ["zh-Hans"]).identifier, "en")
        language.select(.system)
        XCTAssertEqual(language.identifier, "en")
        XCTAssertEqual(AppLanguage(defaults: defaults, preferences: ["zh-Hans"]).identifier, "zh-Hans")
    }

    @MainActor
    func testSwitchLanguageInOpenSettings() throws {
        _ = NSApplication.shared
        let language = AppLanguage.shared
        let previous = language.choice
        let controller = StatusItemController(engine: MonitorEngine(), settings: .shared)
        let settings = SettingsWindowController.shared
        settings.present()
        let window = try XCTUnwrap(settings.window)
        defer { language.select(previous); window.close() }
        for choice in [AppLanguage.Choice.english, .chinese, .english] {
            language.select(choice)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            let chinese = choice == .chinese
            XCTAssertEqual(window.title, chinese ? "PalStats 偏好设置" : "PalStats Settings")
            XCTAssertTrue(window.isVisible)
            XCTAssertEqual(window.contentView?.bounds.width, chinese ? 472 : 560)
            XCTAssertEqual(CoreLabels.system.total(14), chinese ? "14 核" : "14 cores")
            XCTAssertNotNil(controller.makeContextMenu().item(withTitle: chinese ? "偏好设置…" : "Settings…"))
        }
    }

    func testLanguagePreferences() {
        XCTAssertEqual(AppLanguage.resolve(["en-GB", "zh-Hans"]), "en")
        XCTAssertEqual(AppLanguage.resolve(["zh-CN", "en"]), "zh-Hans")
        XCTAssertEqual(AppLanguage.resolve(["fr-FR", "zh-Hans"]), "zh-Hans")
        XCTAssertEqual(AppLanguage.resolve(["fr-FR"]), "en")
        XCTAssertEqual(CoreLabels.system.chinese, AppLanguage.isChinese)
        print("PalStats language:", AppLanguage.current)
    }

    func testVersionUsesBundleMetadata() {
        let beta = AppVersion(info: ["CFBundleShortVersionString": "1.0.2", "CFBundleVersion": "3b2"])
        XCTAssertEqual(beta.label, L("1.0.2 Beta 2（构建号 3b2）", "1.0.2 Beta 2 (Build 3b2)"))
        XCTAssertEqual(AppVersion(info: ["CFBundleShortVersionString": "1.0.1", "CFBundleVersion": "2"]).label,
                       L("1.0.1（构建号 2）", "1.0.1 (Build 2)"))
        XCTAssertEqual(AppVersion(info: ["CFBundleShortVersionString": "2.0.0"]).label, "2.0.0")
        XCTAssertEqual(AppVersion(info: [:]).label, L("开发版", "Development Build"))
    }

    @MainActor
    func testAboutMenuOpensPanel() throws {
        _ = NSApplication.shared
        let controller = StatusItemController(engine: MonitorEngine(), settings: .shared)
        let menu = controller.makeContextMenu()
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == L("关于 PalStats", "About PalStats") })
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
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == L("偏好设置…", "Settings…") })
        func visible() -> [NSWindow] {
            NSApp.windows.filter { $0.isVisible && $0.title == L("PalStats 偏好设置", "PalStats Settings") }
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
