import SwiftUI
import XCTest
@testable import PalStats

final class PlotSurfaceTests: XCTestCase {
    @MainActor
    func testBothChartsDrawContent() throws {
        _ = NSApplication.shared
        let load = try XCTUnwrap(CPUSampler.load(previous: [0,0,0,0], current: [40,30,30,0], topology: nil))
        let now = Date()
        let points = [TrendPoint(time: now.addingTimeInterval(-120), value: 30), TrendPoint(time: now, value: 70)]
        let host = NSHostingView(rootView: VStack {
            CoreLoadView(load: load)
            TrendChartView(title: "CPU", points: points, window: 120, currentValue: "70%", yMax: 100)
        }.frame(width: 310, height: 160))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 310, height: 160), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        func surfaces(_ view: NSView) -> [PlotSurface.Surface] {
            if let surface = view as? PlotSurface.Surface { return [surface] }
            return view.subviews.flatMap(surfaces)
        }
        let plots = surfaces(host)
        XCTAssertEqual(plots.count, 2)
        for plot in plots {
            XCTAssertGreaterThan(plot.bounds.width, 250)
            let bitmap = try XCTUnwrap(plot.bitmapImageRepForCachingDisplay(in: plot.bounds))
            plot.cacheDisplay(in: plot.bounds, to: bitmap)
            let x = bitmap.pixelsWide / 3
            let opaque = (0..<bitmap.pixelsHigh).filter { (bitmap.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.55 }
            XCTAssertFalse(opaque.isEmpty)
        }
    }
}
