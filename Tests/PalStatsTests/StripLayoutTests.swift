import AppKit
import XCTest
@testable import PalStats

final class StripLayoutTests: XCTestCase {
    func testLayoutAndMarkerPersistence() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        XCTAssertTrue(settings.stripOptions.stacks(.network))
        settings.stripOptions.layout = .single
        XCTAssertFalse(settings.stripOptions.stacks(.disk))
        settings.stripOptions.layout = .custom
        settings.stripOptions.inlineGroups = ["network", "temperature"]
        settings.stripOptions.monochrome = true
        settings.setColor(.magenta, key: StripMarker.read.rawValue)
        let saved = AppSettings(defaults: suite)
        XCTAssertTrue(saved.stripOptions.monochrome)
        XCTAssertFalse(saved.stripOptions.stacks(.network))
        XCTAssertFalse(saved.stripOptions.stacks(.fan))
        XCTAssertTrue(saved.stripOptions.stacks(.disk))
        XCTAssertGreaterThan(saved.color(key: "read", fallback: .black).redComponent, 0.9)
    }

    @MainActor
    func testMultipleColumns() throws {
        _ = NSApplication.shared
        var network = ReadoutColumn(rows: [.init(.download, "0B", "88.8M"), .init(.upload, "1K", "88.8M")])
        network.colors = [.download: .systemGreen, .upload: .systemBlue]
        let disk = ReadoutColumn(rows: [.init(.read, "10.1M", "88.8M"), .init(.write, "4B", "88.8M")])
        let width = disk.image(ink: .black, compact: true).size.width
        XCTAssertEqual(network.image(ink: .black, compact: true).size.width, width)
        var strip = MetricStrip(parts: [.init(column: network), .init(column: disk)], compact: true)
        let image = strip.image(dark: false)
        XCTAssertFalse(image.isTemplate)
        XCTAssertEqual(image.size, NSSize(width: 2 * width + 6, height: 20))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        var quadrants = Set<Int>()
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                quadrants.insert((x < bitmap.pixelsWide / 2 ? 0 : 1) + (y < bitmap.pixelsHigh / 2 ? 0 : 2))
            }
        }
        XCTAssertEqual(quadrants.count, 4)
        strip.monochrome = true
        XCTAssertTrue(strip.image(dark: true).isTemplate)
        network.stacked = false
        let single = network.image(ink: .black, compact: false)
        XCTAssertEqual(single.size.height, 18)
        XCTAssertGreaterThan(single.size.width, width)
    }
}
