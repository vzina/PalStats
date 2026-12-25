import AppKit
import XCTest
@testable import PalStats

final class CPUPieTests: XCTestCase {
    func testCPUStyleIsIndependent() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        XCTAssertEqual(settings.visibleMetrics, [.memory])
        settings.setMetricEnabled(.cpu, true)
        settings.setRowStyle("classicCPU", for: .cpu)
        settings.setRowStyle("classicCPU", for: .memory)
        XCTAssertTrue(settings.usesClassicMemory)
        settings.setRowStyle("rings", for: .cpu)
        let saved = AppSettings(defaults: suite)
        XCTAssertTrue(saved.combinesUsage)
        saved.setRowStyle("classicMemory", for: .memory)
        XCTAssertEqual(saved.rowStyleID(for: .cpu), "classicCPU")
        XCTAssertFalse(MetricStyle.choices(for: .memory).contains(.classicCPU))
    }

    @MainActor
    func testSectorsAndAlertRim() throws {
        _ = NSApplication.shared
        let load = try XCTUnwrap(CPUSampler.load(previous: [0,0,0,0], current: [25,25,50,0], topology: nil))
        func strip(_ alert: Bool) -> MetricStrip {
            MetricStrip(parts: [.init(cpu: load, alert: alert)], compact: true)
        }
        func bitmap(_ alert: Bool) throws -> NSBitmapImageRep {
            let image = strip(alert).image(dark: false)
            XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
            XCTAssertFalse(image.isTemplate)
            return try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        }
        func pixel(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> NSColor {
            try XCTUnwrap(image.colorAt(x: x * image.pixelsWide / 18, y: y * image.pixelsHigh / 18)?.usingColorSpace(.sRGB))
        }
        let normal = try bitmap(false)
        let user = try pixel(normal, 13, 4), system = try pixel(normal, 13, 13), idle = try pixel(normal, 4, 9)
        XCTAssertGreaterThan(user.greenComponent, user.redComponent + 0.2)
        XCTAssertGreaterThan(system.redComponent, system.greenComponent + 0.3)
        XCTAssertEqual(idle.redComponent, idle.greenComponent, accuracy: 0.08)
        let rim = try pixel(bitmap(true), 1, 9)
        XCTAssertGreaterThan(rim.redComponent, rim.greenComponent + 0.3)
        var mono = strip(false)
        mono.monochrome = true
        XCTAssertTrue(mono.image(dark: true).isTemplate)
    }
}
