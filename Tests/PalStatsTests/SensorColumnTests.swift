import AppKit
import XCTest
@testable import PalStats

final class SensorColumnTests: XCTestCase {
    private func column(rpm: Double, visible: [MetricID] = [.temperature, .fan]) throws -> SensorColumn {
        let group = SensorGroup(temperatures: [.init(label: "CPU", value: 54, unit: "°C")],
                                fans: [.init(label: "风扇 1", value: rpm, unit: "RPM")])
        return try XCTUnwrap(SensorColumn(group: group, visible: visible, warning: true))
    }

    @MainActor
    func testWidthAndFallback() throws {
        _ = NSApplication.shared
        let normal = try column(rpm: 999)
        let next = try column(rpm: 1000)
        let fan = try column(rpm: 0, visible: [.fan])
        XCTAssertEqual(normal.image(ink: .black, compact: false).size, next.image(ink: .black, compact: false).size)
        XCTAssertEqual(fan.rpm, 0)
        XCTAssertFalse(fan.warning)
        XCTAssertEqual(fan.image(ink: .black, compact: true).size.height, 18)
        XCTAssertNil(SensorColumn(group: MetricSnapshot.empty.sensors, visible: [.temperature, .fan], warning: true))
    }

    @MainActor
    func testStackedAlertOnlyTintsTemperature() throws {
        _ = NSApplication.shared
        let strip = MetricStrip(parts: [.init(sensors: try column(rpm: 1234))], compact: false)
        let image = strip.image(dark: true)
        XCTAssertEqual(image.size.height, 20)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        var red = [0, 0], white = [0, 0]
        for y in 0..<bitmap.pixelsHigh {
            let row = y < bitmap.pixelsHigh / 2 ? 0 : 1
            for x in 0..<bitmap.pixelsWide {
                guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), pixel.alphaComponent > 0.6 else { continue }
                if pixel.redComponent > pixel.greenComponent + 0.3 { red[row] += 1 }
                if pixel.greenComponent > 0.85 { white[row] += 1 }
            }
        }
        XCTAssertGreaterThan(red[0], 10)
        XCTAssertGreaterThan(white[1], 10)
        XCTAssertEqual(red[1], 0)
    }
}
