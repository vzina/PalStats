import AppKit

enum CombinedStyle: String, CaseIterable {
    case separate, pieRing, rings, halves, classicMemory

    var title: String {
        switch self {
        case .separate: return L("独立显示", "Separate")
        case .pieRing: return L("外环 + 内饼图", "Ring + Pie")
        case .rings: return L("双层圆环", "Dual Rings")
        case .halves: return L("左右半圆", "Split Circle")
        case .classicMemory: return L("经典四色内存", "Classic Memory")
        }
    }
}

// 固定 sRGB 色值，避免系统强调色改变两项指标的含义。
enum UsagePalette {
    static let cpu = NSColor(srgbRed: 26/255, green: 90/255, blue: 232/255, alpha: 1) // #1A5AE8
    static let memory = NSColor(srgbRed: 233/255, green: 225/255, blue: 21/255, alpha: 1) // #E9E115
}

struct CombinedGauge: Equatable {
    let style: CombinedStyle
    let cpu: Double
    let memory: Double
    let cpuAlert: Bool
    let memoryAlert: Bool

    var cpuColor = UsagePalette.cpu
    var memoryColor = UsagePalette.memory

    func draw(in context: CGContext, at origin: CGPoint) {
        let cpuInk: NSColor = cpuAlert ? .systemRed : cpuColor
        let memoryInk: NSColor = memoryAlert ? .systemRed : memoryColor
        context.saveGState()
        defer { context.restoreGState() }
        let radius = MetricStrip.iconDiameter / 2
        context.translateBy(x: origin.x + radius, y: origin.y + radius)

        // 整圆从 12 点顺时针；半圆从顶部向各自一侧展开，两个刻度相互独立。
        func gauge(_ value: Double, _ color: NSColor, radius: CGFloat, ring: Bool, side: Int = 0) {
            let angle = side == 0 ? 2 * CGFloat.pi : CGFloat(side) * .pi
            let fraction = CGFloat(min(100, max(0, value))) / 100
            let center = CGPoint.zero
            context.saveGState()
            defer { context.restoreGState() }
            if side != 0 {
                // 从同一个完整圆裁出两半，仅在中线留缝，不缩小圆的上下边缘。
                let x = side < 0 ? -radius : 0.5
                context.clip(to: CGRect(x: x, y: -radius, width: radius - 0.5, height: 2 * radius))
            }
            func segment(_ progress: CGFloat, alpha: CGFloat) {
                guard progress > 0 else { return }
                context.beginPath()
                if !ring { context.move(to: center) }
                context.addArc(center: center, radius: radius, startAngle: .pi / 2,
                               endAngle: .pi / 2 - angle * progress, clockwise: side >= 0)
                context.setAlpha(alpha)
                context.drawPath(using: ring ? .stroke : .fill)
            }
            context.setLineWidth(2)
            context.setFillColor(color.cgColor)
            context.setStrokeColor(color.cgColor)
            segment(1, alpha: 0.30)
            segment(fraction, alpha: 1)
        }
        switch style {
        case .pieRing, .rings:
            gauge(memory, memoryInk, radius: radius - 1, ring: true)
            gauge(cpu, cpuInk, radius: style == .rings ? 4.5 : 5.5, ring: style == .rings)
        case .halves:
            gauge(cpu, cpuInk, radius: radius, ring: false, side: -1)
            gauge(memory, memoryInk, radius: radius, ring: false, side: 1)
        case .separate, .classicMemory: break
        }
    }
}
