import AppKit
import XCTest
@testable import PalStats

final class MetricStripTests: XCTestCase {
    func testColorPersistenceAndReset() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        XCTAssertEqual(settings.color(for: .cpu), UsagePalette.cpu)
        XCTAssertEqual(settings.color(for: .memory), UsagePalette.memory)
        settings.setColor(NSColor(srgbRed: 0.3, green: 0.2, blue: 0.1, alpha: 1), for: .cpu)
        settings.setColor(NSColor(srgbRed: 0.8, green: 0.6, blue: 0.4, alpha: 1), for: .memory)
        let saved = AppSettings(defaults: suite)
        XCTAssertEqual(try XCTUnwrap(saved.color(for: .cpu)).redComponent, 0.3, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(saved.color(for: .memory)).greenComponent, 0.6, accuracy: 0.001)
        XCTAssertNil(saved.color(for: .network))
        saved.resetColors()
        XCTAssertEqual(AppSettings(defaults: suite).color(for: .cpu), UsagePalette.cpu)
        XCTAssertEqual(saved.color(for: .memory), UsagePalette.memory)
    }

    func testCombinedPreferencesAndFallback() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        suite.set(["cpu", "memory"], forKey: SettingsKeys.enabledMetrics)
        let settings = AppSettings(defaults: suite)
        XCTAssertTrue(settings.combinesUsage)
        XCTAssertEqual(settings.combinedStyle, .pieRing)
        XCTAssertFalse(settings.combinedNumbers)
        settings.combinedStyle = .halves
        settings.combinedNumbers = true
        let restored = AppSettings(defaults: suite)
        XCTAssertEqual(restored.combinedStyle, .halves)
        XCTAssertTrue(restored.combinedNumbers)
        restored.setMetricEnabled(.memory, false)
        XCTAssertFalse(restored.combinesUsage)
        restored.setMetricEnabled(.memory, true)
        XCTAssertTrue(restored.combinesUsage)
        restored.combinedStyle = .separate
        XCTAssertFalse(restored.combinesUsage)
    }

    @MainActor
    func testCombinedColors() throws {
        _ = NSApplication.shared
        for style in [CombinedStyle.pieRing, .rings, .halves] {
            for flags in 0...3 {
                let gauge = CombinedGauge(style: style, cpu: 100, memory: 100,
                                          cpuAlert: flags & 1 != 0, memoryAlert: flags & 2 != 0)
                let image = MetricStrip(parts: [.init(gauge: gauge, text: "")], compact: true).image(dark: false)
                XCTAssertEqual(image.size.width, 18)
                XCTAssertFalse(image.isTemplate)
                // 在指定的 sRGB 画布上取样，避免 TIFF 通过设备默认色彩空间往返。
                let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
                let canvas = try XCTUnwrap(CGContext(data: nil, width: 36, height: 36, bitsPerComponent: 8,
                    bytesPerRow: 144, space: space, bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
                canvas.scaleBy(x: 2, y: 2)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
                image.draw(in: NSRect(origin: .zero, size: image.size))
                NSGraphicsContext.restoreGraphicsState()
                canvas.flush()
                let bytes = try XCTUnwrap(canvas.data).assumingMemoryBound(to: UInt8.self)
                func sample(_ x: Int) throws -> NSColor {
                    let offset = canvas.bytesPerRow * 18 + x * 8
                    let alpha = CGFloat(bytes[offset + 3])
                    let divisor = max(1, alpha)
                    return NSColor(srgbRed: CGFloat(bytes[offset]) / divisor,
                                   green: CGFloat(bytes[offset + 1]) / divisor,
                                   blue: CGFloat(bytes[offset + 2]) / divisor, alpha: alpha / 255)
                }
                let cpu = try sample(4), memory = try sample(style == .halves ? 13 : 16)
                XCTAssertGreaterThan(cpu.alphaComponent, 0.7)
                XCTAssertGreaterThan(memory.alphaComponent, 0.7)
                // 亮黄的红分量也高于绿分量，不能用红绿大小关系判定告警。
                for (pixel, alert, rgb) in [(cpu, gauge.cpuAlert, [26, 90, 232]),
                                           (memory, gauge.memoryAlert, [233, 225, 21])] {
                    if alert {
                        XCTAssertGreaterThan(pixel.redComponent, pixel.greenComponent + 0.3)
                    } else {
                        for (channel, expected) in zip([pixel.redComponent, pixel.greenComponent, pixel.blueComponent], rgb) {
                            XCTAssertEqual(channel * 255, CGFloat(expected), accuracy: 3)
                        }
                    }
                }
            }
        }
    }

    func testIndependentStyles() throws {
        let name = "PalStatsTests.\(UUID())"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: suite)
        XCTAssertEqual(settings.style(for: .cpu), .pieAndNumbers)
        XCTAssertEqual(settings.style(for: .memory), .pieAndNumbers)
        settings.setStyle(.pie, for: .cpu)
        settings.setStyle(.ringAndNumbers, for: .memory)
        let restored = AppSettings(defaults: suite)
        XCTAssertEqual(restored.style(for: .cpu), .pie)
        XCTAssertEqual(restored.style(for: .memory), .ringAndNumbers)
        XCTAssertEqual(restored.style(for: .network), .numbers)
    }

    @MainActor
    func testPieFillAndRing() throws {
        _ = NSApplication.shared
        func bitmap(_ percent: Double, _ style: MetricStyle = .pie) throws -> NSBitmapImageRep {
            let part = MetricStrip.Part(text: "50%", percent: percent, style: style, alert: false)
            let image = MetricStrip(parts: [part], compact: false).image(dark: false)
            XCTAssertTrue(image.isTemplate)
            let data = try XCTUnwrap(image.tiffRepresentation)
            return try XCTUnwrap(NSBitmapImageRep(data: data))
        }
        func alpha(_ image: NSBitmapImageRep, _ x: Int) -> CGFloat {
            image.colorAt(x: x * image.pixelsWide / Int(image.size.width), y: image.pixelsHigh / 2)?.alphaComponent ?? -1
        }
        let empty = try bitmap(0), half = try bitmap(50), full = try bitmap(100)
        XCTAssertEqual(half.size.width, 18)
        XCTAssertEqual(alpha(empty, 11), 0)
        XCTAssertEqual(alpha(half, 4), 0)
        XCTAssertGreaterThan(alpha(half, 11), 0.9)
        XCTAssertGreaterThan(alpha(full, 4), 0.9)
        let ring = try bitmap(100, .ringAndNumbers)
        XCTAssertEqual(alpha(ring, 8), 0)
        XCTAssertGreaterThan(alpha(ring, 1), 0.9)
        XCTAssertGreaterThan(ring.size.width, half.size.width)
    }

    @MainActor
    func testAlertColor() throws {
        _ = NSApplication.shared
        let state = AlertState(cpuActive: true)
        let parts = [MetricID.cpu, .memory].map {
            MetricStrip.Part(text: "", percent: 100, style: .pie, alert: IconStateBridge.active($0, in: state))
        }
        let image = MetricStrip(parts: parts, compact: true).image(dark: true)
        XCTAssertFalse(image.isTemplate)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        let cpu = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 5, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        let memory = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide * 4 / 5, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(cpu.redComponent, cpu.greenComponent + 0.3)
        XCTAssertGreaterThan(memory.greenComponent, 0.9)
    }
}
