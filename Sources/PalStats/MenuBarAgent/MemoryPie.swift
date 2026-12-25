import AppKit

/// 菜单栏和详情共用同一图例。按参考图从顶部顺时针依次为红、黄、蓝、绿。
enum MemoryPie {
    static let keys = ["memory.free", "memory.cache", "memory.applications", "memory.wired"]
    static var titles: [String] {
        [L("空闲", "Free"), L("文件缓存 ≈", "File Cache ≈"),
         L("App 与其他 ≈", "Apps & Other ≈"), L("固定内存", "Wired")]
    }
    static let colors: [NSColor] = [
        NSColor(srgbRed: 56/255, green: 181/255, blue: 137/255, alpha: 1),  // 薄荷绿
        NSColor(srgbRed: 81/255, green: 128/255, blue: 229/255, alpha: 1),  // 湖蓝
        NSColor(srgbRed: 232/255, green: 175/255, blue: 66/255, alpha: 1),  // 琥珀
        NSColor(srgbRed: 220/255, green: 105/255, blue: 96/255, alpha: 1)   // 珊瑚红
    ]

    static func preview(palette: [NSColor]) -> NSImage {
        SectorPie.image(values: [40, 20, 28, 12], colors: palette.count == 4 ? palette : colors,
                        diameter: 52, ink: nil, alert: false)
    }

    static func image(_ breakdown: MemoryBreakdown, diameter: CGFloat, palette: [NSColor] = colors,
                      ink: NSColor? = nil, alert: Bool = false) -> NSImage {
        let values = breakdown.bytes
        let resolved = palette.count == values.count ? palette : colors
        return SectorPie.image(values: values.map(Double.init), colors: resolved, diameter: diameter, ink: ink, alert: alert)
    }
}

/// 仅保留两个累计边界，避免每次渲染缓存整组分核数据。
struct CPUPie: Equatable {
    let user: Int
    let busy: Int

    init(_ load: CPULoad) {
        func degrees(_ percent: Double) -> Int {
            Int((max(0, min(100, percent)) * 3.6).rounded())
        }
        user = degrees(load.userPercent)
        busy = max(user, degrees(load.userPercent + load.systemPercent))
    }

    func image(diameter: CGFloat, ink: NSColor?, alert: Bool) -> NSImage {
        SectorPie.image(values: [Double(360 - busy), Double(busy - user), Double(user)],
                        colors: [.systemGray, .systemRed, .systemGreen], diameter: diameter, ink: ink, alert: alert)
    }
}

private enum SectorPie {
    static func image(values: [Double], colors: [NSColor], diameter: CGFloat, ink: NSColor?, alert: Bool) -> NSImage {
        let size = NSSize(width: diameter, height: diameter)
        let total = values.reduce(0, +)
        return NSImage(size: size, flipped: false) { _ in
            guard total > 0, let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let radius = diameter / 2
            let center = CGPoint(x: radius, y: radius)
            var angle = CGFloat.pi / 2
            for index in values.indices.reversed() where values[index] > 0 {
                let next = angle - 2 * .pi * CGFloat(values[index] / total)
                let color = ink?.withAlphaComponent(0.24 + CGFloat(index) * 0.75 / CGFloat(values.count - 1)) ?? colors[index]
                ctx.setFillColor(color.cgColor)
                ctx.beginPath()
                ctx.move(to: center)
                ctx.addArc(center: center, radius: radius, startAngle: angle, endAngle: next, clockwise: true)
                ctx.fillPath()
                angle = next
            }
            if alert {
                ctx.setStrokeColor(NSColor.systemRed.cgColor)
                ctx.setLineWidth(2)
                ctx.strokeEllipse(in: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1))
            }
            return true
        }
    }
}
