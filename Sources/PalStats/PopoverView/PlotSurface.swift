import SwiftUI

/// 小面积、低频图表直接绘制到 AppKit 的视图后备存储，不创建 SwiftUI Canvas 渲染管线。
struct PlotSurface: NSViewRepresentable {
    let draw: (CGContext, CGSize) -> Void

    final class Surface: NSView {
        var paint: ((CGContext, CGSize) -> Void)?
        override var isFlipped: Bool { true }
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsDisplay = true
        }
        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.saveGState()
            context.clear(dirtyRect)
            paint?(context, bounds.size)
            context.restoreGState()
        }
    }

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.paint = draw
        view.needsDisplay = true
    }
}
