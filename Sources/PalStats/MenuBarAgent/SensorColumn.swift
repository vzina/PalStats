import AppKit
import CoreText

/// 温度和风扇可独立缺测，单项时不保留另一行的空位。
struct SensorColumn: Equatable {
    let temperature: Int?
    let rpm: Int?
    let warning: Bool

    init?(group: SensorGroup, visible: [MetricID], warning: Bool) {
        temperature = visible.contains(.temperature) ? group.cpuTemperature.map { Int($0.value.rounded()) } : nil
        rpm = visible.contains(.fan) ? group.fastestFan.map { Int($0.value.rounded()) } : nil
        guard temperature != nil || rpm != nil else { return nil }
        self.warning = temperature != nil && warning
    }

    func column(compact: Bool) -> ReadoutColumn {
        var rows: [ReadoutColumn.Row] = []
        if let temperature {
            let suffix = compact ? "°" : "°C"
            rows.append(.init(.temperature, "\(temperature)" + suffix, "000" + suffix, warning: warning))
        }
        if let rpm { rows.append(.init(.fan, String(rpm), "00000")) }
        return ReadoutColumn(rows: rows)
    }

    func image(ink: NSColor, compact: Bool) -> NSImage {
        column(compact: compact).image(ink: ink, compact: compact)
    }
}

/// 共用标识与数值的基线。双行共享数值宽度，单行每个数值单独右对齐。
struct ReadoutColumn: Equatable {
    struct Row: Equatable {
        let marker: StripMarker
        let value: String
        let reserve: String
        let warning: Bool
        init(_ marker: StripMarker, _ value: String, _ reserve: String, warning: Bool = false) {
            self.marker = marker
            self.value = value
            self.reserve = reserve
            self.warning = warning
        }
    }
    let rows: [Row]
    var stacked = true
    var fixed = true
    var monoDigits = true
    var colors: [StripMarker: NSColor] = [:]

    func styled(_ metric: MetricID, settings: AppSettings) -> Self {
        var copy = self
        let options = settings.stripOptions
        copy.stacked = options.stacks(metric)
        copy.fixed = options.fixedWidth
        copy.monoDigits = options.monospaced
        if settings.menuPalette != .monochrome {
            for row in rows {
                copy.colors[row.marker] = settings.color(key: row.marker.rawValue, fallback: row.marker.color)
            }
        }
        return copy
    }

    private static let thermometer = NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: nil)
    private static let fan = NSImage(systemSymbolName: "fanblades.fill", accessibilityDescription: nil)

    func image(ink: NSColor, compact: Bool) -> NSImage {
        let double = stacked && rows.count == 2
        let pointSize: CGFloat = double ? 10 : (compact ? 11 : 12)
        let font = monoDigits ? NSFont.monospacedDigitSystemFont(ofSize: pointSize, weight: .medium) : NSFont.systemFont(ofSize: pointSize, weight: .medium)
        let symbolWidth: CGFloat = double ? 10 : 12
        let gap: CGFloat = compact ? 1 : 3
        let widths = rows.map { row -> CGFloat in
            let actual = (row.value as NSString).size(withAttributes: [.font: font]).width
            let minimum = fixed ? (row.reserve as NSString).size(withAttributes: [.font: font]).width : 0
            return ceil(max(actual, minimum)) + symbolWidth + gap
        }
        let size = NSSize(width: double ? widths.max()! : widths.reduce(0, +) + CGFloat(rows.count - 1) * 5, height: double ? 20 : 18)
        return NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            var left: CGFloat = 0
            for (index, row) in rows.enumerated() {
                let midY: CGFloat = double ? (index == 0 ? 15 : 5) : 9
                let right = double ? size.width : left + widths[index]
                let color: NSColor = row.warning ? .systemRed : (colors[row.marker] ?? ink)
                ctx.saveGState()
                ctx.textMatrix = .identity
                func draw(_ string: String, edge: CGFloat, centered: Bool, color: NSColor) {
                    let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
                    let line = CTLineCreateWithAttributedString(attributed)
                    let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                    ctx.textPosition = CGPoint(x: edge - advance * (centered ? 0.5 : 1), y: (midY - font.capHeight / 2).rounded())
                    CTLineDraw(line, ctx)
                }
                let symbol = row.marker == .temperature ? Self.thermometer : (row.marker == .fan ? Self.fan : nil)
                if let symbol {
                    let scale = min(symbolWidth / symbol.size.width, (double ? 10 : 14) / symbol.size.height)
                    let w = symbol.size.width * scale, h = symbol.size.height * scale
                    let rect = CGRect(x: left + (symbolWidth - w) / 2, y: midY - h / 2, width: w, height: h)
                    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                    symbol.draw(in: rect)
                    color.setFill()
                    rect.fill(using: .sourceIn)
                    ctx.endTransparencyLayer()
                } else {
                    draw(row.marker.glyph, edge: left + symbolWidth / 2, centered: true, color: color)
                }
                draw(row.value, edge: right, centered: false, color: row.warning ? .systemRed : ink)
                ctx.restoreGState()
                if !double { left = right + 5 }
            }
            return true
        }
    }
}

extension StripMarker {
    var glyph: String {
        switch self {
        case .download: return "↓"
        case .upload: return "↑"
        case .read: return "R"
        case .write: return "W"
        case .performance: return "P"
        case .efficiency: return "E"
        case .temperature: return "T"
        case .fan: return "F"
        }
    }
}
