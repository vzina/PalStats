// 轻量折线图：AppKit + Core Graphics 自绘。
//
// 视觉要求（SystemPal 5.2 风格）：文字 + 简易折线，无动画、无渐变、无花哨特效。
import SwiftUI

/// 绘制和悬停共用时间轴。只在同一段内选择最近的实际采样，不跨缺测区插值。
struct TrendAxis {
    let end: Date
    let window: TimeInterval
    let width: CGFloat

    func x(for time: Date) -> CGFloat {
        2 + (width - 4) * CGFloat(1 + time.timeIntervalSince(end) / window)
    }

    func sample(at x: CGFloat, points: [TrendPoint]) -> TrendPoint? {
        guard width > 4, window > 0, x.isFinite, x >= 0, x <= width else { return nil }
        let target = min(width - 2, max(2, x))
        var low = 0, high = points.count
        while low < high {
            let mid = low + (high - low) / 2
            if self.x(for: points[mid].time) < target { low = mid + 1 } else { high = mid }
        }
        guard low < points.count else { return nil }
        let right = points[low]
        let distance = self.x(for: right.time) - target
        if distance == 0 { return right }
        guard low > 0, !right.startsSegment else { return nil }
        let left = points[low - 1]
        let leftX = self.x(for: left.time)
        guard leftX >= 2 else { return nil }
        return target - leftX <= distance ? left : right
    }
}

struct TrendChartView: View {
    let title: String
    let points: [TrendPoint]
    let window: TimeInterval
    let currentValue: String
    /// 纵轴上限（百分比图传 100；速率图留空自动适配）
    let yMax: Double?
    let formatter: (Double) -> String
    @State private var cursor: (x: CGFloat, width: CGFloat)? = nil

    init(title: String, points: [TrendPoint], window: TimeInterval, currentValue: String,
         yMax: Double? = nil, formatter: @escaping (Double) -> String = { String(format: "%.1f", $0) }) {
        self.title = title
        self.points = points
        self.window = window
        self.currentValue = currentValue
        self.yMax = yMax
        self.formatter = formatter
    }

    private var hovered: TrendPoint? {
        guard let cursor, let last = points.last else { return nil }
        return TrendAxis(end: last.time, window: window, width: cursor.width).sample(at: cursor.x, points: points)
    }

    var body: some View {
        let point = hovered
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(0.8).help(title)
                Spacer(minLength: 0)
                if let point {
                    Text(point.time, format: .dateTime.hour().minute().second())
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(point.map { formatter($0.value) } ?? (cursor == nil ? currentValue : L("无采样", "No sample")))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .layoutPriority(1)
            }
            .lineLimit(1)

            PlotSurface { context, size in
                drawChart(in: context, size: size, hovered: point)
            }
                .frame(height: 37)
                .overlay {
                    GeometryReader { proxy in
                        Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                            switch phase {
                            case .active(let location): cursor = (location.x, proxy.size.width)
                            case .ended: cursor = nil
                            }
                        }
                    }
                }
                .onDisappear { cursor = nil }
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func drawChart(in context: CGContext, size: CGSize, hovered: TrendPoint?) {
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
        let axis = TrendAxis(end: latest.time, window: window, width: size.width)

        let path = CGMutablePath()
        for point in points where point.time >= firstTime {
            let x = axis.x(for: point.time)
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
        if let hovered {
            let x = axis.x(for: hovered.time)
            let y = 2 + (size.height - 4) * (1 - CGFloat(min(max(hovered.value / maxValue, 0), 1)))
            context.setStrokeColor(NSColor.secondaryLabelColor.cgColor)
            context.setLineWidth(0.75)
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: size.height))
            context.strokePath()
            context.setFillColor(NSColor.controlAccentColor.cgColor)
            context.fillEllipse(in: CGRect(x: x - 2, y: y - 2, width: 4, height: 4))
        }
    }
}
