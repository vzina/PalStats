import AppKit
import XCTest
@testable import PalStats

final class AppearanceTests: XCTestCase {
    func testLegacyAppearanceAndColorRestoration() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let fresh = AppSettings(defaults: suite)
        XCTAssertEqual(fresh.panelTheme, .system)
        XCTAssertEqual(fresh.menuPalette, .classic)
        suite.set(false, forKey: SettingsKeys.followSystemTheme)
        suite.set(["cpu": [0.8, 0.4, 0.2]], forKey: SettingsKeys.metricColors)
        XCTAssertEqual(AppSettings(defaults: suite).menuPalette, .custom)
        var options = StripOptions()
        options.monochrome = true
        suite.set(try JSONEncoder().encode(options), forKey: SettingsKeys.stripOptions)
        let old = AppSettings(defaults: suite)
        XCTAssertEqual(old.panelTheme, .light)
        XCTAssertEqual(old.menuPalette, .monochrome)
        old.panelTheme = .dark
        old.menuPalette = .classic
        XCTAssertEqual(old.color(for: .cpu), UsagePalette.cpu)
        old.menuPalette = .custom
        let saved = AppSettings(defaults: suite)
        XCTAssertEqual(saved.panelTheme, .dark)
        XCTAssertEqual(saved.menuPalette, .custom)
        XCTAssertEqual(try XCTUnwrap(saved.color(for: .cpu)).redComponent, 0.8, accuracy: 0.001)
    }

    @MainActor
    func testPopoverThemeIsLocal() throws {
        let app = NSApplication.shared
        let original = app.appearance?.name
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let prefs = AppSettings(defaults: suite)
        let panel = PopoverPanelController(rootView: DetailPanelView(model: PanelModel(engine: MonitorEngine()), settings: prefs))
        prefs.panelTheme = .dark
        XCTAssertEqual(panel.panelAppearance, .darkAqua)
        prefs.panelTheme = .light
        XCTAssertEqual(panel.panelAppearance, .aqua)
        prefs.panelTheme = .system
        XCTAssertNil(panel.panelAppearance)
        XCTAssertEqual(app.appearance?.name, original)
        XCTAssertEqual(prefs.menuPalette, .classic)
    }
}
