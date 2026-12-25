// 轻量折线图：AppKit + Core Graphics 自绘。
//
// 视觉要求（SystemPal 5.2 风格）：文字 + 简易折线，无动画、无渐变、无花哨特效。
import SwiftUI

struct TrendChartView: View {
    let title: String
    let points: [TrendPoint]
    let window: TimeInterval
    let currentValue: String
    /// 纵轴上限（百分比图传 100；速率图留空自动适配）
    var yMax: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .help(title)
                Spacer(minLength: 0)
                Text(currentValue)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .layoutPriority(1)
            }
            .lineLimit(1)

            PlotSurface(draw: drawChart)
                .frame(height: 37)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func drawChart(in context: CGContext, size: CGSize) {
        let grid = CGMutablePath()
        for i in 1..<8 {
            let x = size.width * CGFloat(i) / 8
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
        }
        grid.move(to: CGPoint(x: 0, y: size.height / 2))
        grid.addLine(to: CGPoint(x: size.width, y: size.height / 2))
        context.setStrokeColor(NSColor.separatorColor.cgColor)
        context.setLineWidth(0.5)
        context.addPath(grid)
        context.strokePath()
        // 基线（底部横线）
        let baseline = CGMutablePath()
        baseline.move(to: CGPoint(x: 0, y: size.height - 2))
        baseline.addLine(to: CGPoint(x: size.width, y: size.height - 2))
        context.setStrokeColor(NSColor.secondaryLabelColor.withAlphaComponent(0.4).cgColor)
        context.addPath(baseline)
        context.strokePath()

        guard let latest = points.last, window > 0 else { return }
        let maxValue = yMax ?? max(points.lazy.map(\.value).max() ?? 1, 0.001)
        guard maxValue > 0 else { return }
        let firstTime = latest.time.addingTimeInterval(-window)

        let path = CGMutablePath()
        for point in points where point.time >= firstTime {
            let x = 2 + (size.width - 4) * CGFloat(point.time.timeIntervalSince(firstTime) / window)
            let ratio = CGFloat(min(max(point.value / maxValue, 0), 1))
            let y = 2 + (size.height - 4) * (1 - ratio)
            if path.isEmpty || point.startsSegment {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(1.4)
        context.addPath(path)
        context.strokePath()
        if !path.isEmpty {
            let end = path.currentPoint
            context.setFillColor(NSColor.controlAccentColor.cgColor)
            context.fillEllipse(in: CGRect(x: end.x - 2, y: end.y - 2, width: 4, height: 4))
        }
    }
}
