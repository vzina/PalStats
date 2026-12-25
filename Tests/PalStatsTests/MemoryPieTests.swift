import AppKit
import XCTest
@testable import PalStats

final class MemoryPieTests: XCTestCase {
    func testDisplayCacheDoesNotHideAlertsOrVisibleChanges() {
        func strip(_ free: UInt64, alert: Bool = false) -> MetricStrip {
            let memory = MemoryUsage(totalBytes: 10000, appBytes: 6000 - free, wiredBytes: 2000,
                                     compressedBytes: 0, cachedBytes: 2000, freeBytes: free,
                                     swapUsedBytes: 0, swapTotalBytes: 0)
            return MetricStrip(parts: [.init(memory: memory, alert: alert)], compact: true)
        }
        let first = strip(3000)
        XCTAssertTrue(first.matchesDisplay(strip(3001)))
        XCTAssertFalse(first.matchesDisplay(strip(3200)))
        XCTAssertFalse(first.matchesDisplay(strip(3000, alert: true)))
        var mono = first
        mono.monochrome = true
        XCTAssertFalse(first.matchesDisplay(mono))
    }

    func testRowStylesAndCombinedFallback() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        settings.setMetricEnabled(.cpu, true)
        settings.setRowStyle("pie", for: .cpu)
        XCTAssertEqual(settings.rowStyleID(for: .memory), "classicMemory")
        settings.setRowStyle("pieRing", for: .memory)
        settings.setRowStyle("rings", for: .cpu)
        let restored = AppSettings(defaults: suite)
        XCTAssertEqual(restored.rowStyleID(for: .cpu), "rings")
        XCTAssertEqual(restored.rowStyleID(for: .memory), "rings")
        restored.setMetricEnabled(.cpu, false)
        XCTAssertTrue(restored.usesClassicMemory)
        restored.setMetricEnabled(.cpu, true)
        restored.setRowStyle("pie", for: .cpu)
        XCTAssertTrue(restored.usesClassicMemory)
        restored.setRowStyle("halves", for: .cpu)
        restored.setRowStyle("numbers", for: .memory)
        XCTAssertEqual(restored.rowStyleID(for: .cpu), "pie")
        XCTAssertEqual(restored.rowStyleID(for: .memory), "numbers")
    }

    func testMemoryOnlyStyleAndPaletteRoundTrip() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        XCTAssertEqual(settings.memoryStyleID, "classicMemory")
        settings.memoryStyleID = "ringAndNumbers"
        XCTAssertEqual(AppSettings(defaults: suite).memoryStyleID, "ringAndNumbers")
        settings.memoryStyleID = "classicMemory"
        settings.setColor(.black, for: .cpu)
        settings.setColor(.white, key: MemoryPie.keys[1])
        let saved = AppSettings(defaults: suite)
        XCTAssertEqual(saved.visibleMetrics, [.memory])
        XCTAssertEqual(saved.memoryStyleID, "classicMemory")
        XCTAssertEqual(saved.memoryPalette[1].redComponent, 1, accuracy: 0.001)
        XCTAssertEqual(saved.memoryPalette[0], MemoryPie.colors[0])
        saved.resetMemoryPalette()
        XCTAssertEqual(saved.memoryPalette, MemoryPie.colors)
        XCTAssertEqual(try XCTUnwrap(saved.color(for: .cpu)).redComponent, 0, accuracy: 0.001)
    }

    @MainActor
    func testUniformDiameterAndCustomFill() throws {
        _ = NSApplication.shared
        let memory = MemoryUsage(totalBytes: 100, appBytes: 0, wiredBytes: 0, compressedBytes: 0,
                                 cachedBytes: 0, freeBytes: 100, swapUsedBytes: 0, swapTotalBytes: 0)
        for compact in [true, false] {
            for style in [MetricStyle.pie, .pieAndNumbers, .ringAndNumbers] {
                let part = MetricStrip.Part(text: "", percent: 50, style: style, alert: false)
                XCTAssertEqual(MetricStrip(parts: [part], compact: compact).image(dark: false).size, NSSize(width: 18, height: 18))
            }
            var palette = MemoryPie.colors
            palette[0] = .magenta
            let image = MetricStrip(parts: [.init(memory: memory, alert: false, palette: palette)], compact: compact).image(dark: false)
            let pixels = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
            let color = try XCTUnwrap(pixels.colorAt(x: pixels.pixelsWide / 2, y: pixels.pixelsHigh / 2)?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(color.redComponent, color.greenComponent + 0.3)
            XCTAssertGreaterThan(color.blueComponent, color.greenComponent + 0.3)
        }
    }

    func testPhysicalAccounting() {
        var stats = vm_statistics64()
        stats.free_count = 30
        stats.speculative_count = 5
        stats.external_page_count = 25
        stats.purgeable_count = 10
        stats.wire_count = 20
        stats.compressor_page_count = 8
        let sample = MemoryInfoReader.usage(stats: stats, page: 1, total: 100, swapUsed: 40, swapTotal: 60)
        XCTAssertEqual(MemoryBreakdown(sample).bytes, [25, 25, 30, 20])
        XCTAssertEqual(sample.appBytes, 22)
        XCTAssertEqual(sample.usedPercent, 50)
        stats.external_page_count = 200
        let inconsistent = MemoryInfoReader.usage(stats: stats, page: 1, total: 100, swapUsed: 0, swapTotal: 0)
        XCTAssertEqual(MemoryBreakdown(inconsistent).bytes, [25, 47, 8, 20])
    }

    func testLiveTotal() throws {
        let sample = try XCTUnwrap(MemorySampler().sample())
        let parts = MemoryBreakdown(sample)
        XCTAssertEqual(parts.bytes.reduce(0, +), sample.totalBytes)
        XCTAssertEqual(sample.usedPercent, Double(parts.applications + parts.wired) * 100 / Double(sample.totalBytes), accuracy: 0.001)
    }

    @MainActor
    func testClassicQuadrants() throws {
        _ = NSApplication.shared
        let memory = MemoryUsage(totalBytes: 100, appBytes: 25, wiredBytes: 25, compressedBytes: 0,
                                 cachedBytes: 25, freeBytes: 25, swapUsedBytes: 0, swapTotalBytes: 0)
        let strip = MetricStrip(parts: [.init(memory: memory, alert: false)], compact: true)
        let image = strip.image(dark: false)
        XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
        XCTAssertFalse(image.isTemplate)
        let pixels = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        func sample(_ x: Int, _ y: Int) throws -> NSColor {
            try XCTUnwrap(pixels.colorAt(x: x * pixels.pixelsWide / 4, y: y * pixels.pixelsHigh / 4)?.usingColorSpace(.sRGB))
        }
        let green = try sample(1, 1), blue = try sample(1, 3)
        let yellow = try sample(3, 3), red = try sample(3, 1)
        XCTAssertGreaterThan(green.greenComponent, green.redComponent + 0.3)
        XCTAssertGreaterThan(blue.blueComponent, blue.greenComponent + 0.3)
        XCTAssertGreaterThan(yellow.greenComponent, yellow.blueComponent + 0.3)
        XCTAssertGreaterThan(red.redComponent, red.greenComponent + 0.3)
    }
}
