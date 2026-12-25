import AppKit

// 将所有指标合成一张按需绘制的矢量图，原按钮继续接收左右键并定位弹窗。
struct MetricStrip: Equatable {
    // 紧凑模式只改变间距与文字，图标始终采用经典内存图的外径。
    static let iconDiameter: CGFloat = 18

    struct Part: Equatable {
        let text: String
        let percent: Int?
        let ring: Bool
        let alert: Bool
        let combined: CombinedGauge?
        var column: ReadoutColumn?
        var cpuPie: CPUPie?
        var memoryPie: MemoryBreakdown?
        var palette: [NSColor] = []
        var tint: NSColor? = nil
        var capacityText = false

        init?(space: DiskSpace?, style: DiskStyle, settings: AppSettings, alert: Bool = false) {
            guard let space, style != .speed else { return nil }
            let text: String
            switch style {
            case .free, .pieFree: text = Format.diskBytes(space.available)
            case .percent: text = "D" + Format.percent(space.usedPercent)
            default: text = ""
            }
            let graph: MetricStyle
            switch style {
            case .pie: graph = .pie
            case .pieFree: graph = .pieAndNumbers
            case .ring: graph = .ringAndNumbers
            default: graph = .numbers
            }
            self.init(text: text, percent: space.usedPercent, style: graph, alert: alert,
                      tint: settings.color(key: space.level.key, fallback: space.level.color))
            capacityText = graph == .numbers
        }

        init(cpu: CPULoad, alert: Bool) {
            self.init(text: "", percent: nil, style: .numbers, alert: alert)
            cpuPie = CPUPie(cpu)
        }

        init(memory: MemoryUsage, alert: Bool, palette: [NSColor] = MemoryPie.colors) {
            self.init(text: "", percent: nil, style: .numbers, alert: alert)
            self.palette = palette
            memoryPie = MemoryBreakdown(memory)
        }

        init(sensors: SensorColumn) {
            self.init(column: sensors.column(compact: false))
        }

        init(column: ReadoutColumn) {
            self.init(text: "", percent: nil, style: .numbers, alert: column.rows.contains(where: \.warning))
            self.column = column
        }

        init(gauge: CombinedGauge, text: String) {
            combined = gauge
            self.text = text
            percent = nil
            ring = false
            alert = gauge.cpuAlert || gauge.memoryAlert
        }

        init(text: String, percent: Double?, style: MetricStyle, alert: Bool, tint: NSColor? = nil) {
            self.tint = tint
            combined = nil
            self.percent = style == .numbers ? nil : percent.map { Int(min(100, max(0, $0)).rounded()) }
            self.text = style == .pie && self.percent != nil ? "" : text
            ring = style == .ringAndNumbers
            self.alert = alert
        }
    }

    let parts: [Part]
    let compact: Bool
    var monochrome = false
    var monoDigits = true

    // 小图只比较扇区边界的整度变化；始终与最后一次实际绘制的图形比较。
    func matchesDisplay(_ previous: MetricStrip) -> Bool {
        guard compact == previous.compact, monochrome == previous.monochrome,
              monoDigits == previous.monoDigits, parts.count == previous.parts.count else { return false }
        for (current, old) in zip(parts, previous.parts) {
            if current == old { continue }
            guard let a = current.memoryPie, let b = old.memoryPie,
                  current.alert == old.alert, current.palette == old.palette,
                  Self.angles(a) == Self.angles(b) else { return false }
        }
        return true
    }

    private static func angles(_ pie: MemoryBreakdown) -> [Int] {
        let total = Double(pie.free + pie.cache + pie.applications + pie.wired)
        guard total > 0 else { return [] }
        return [pie.wired, pie.wired + pie.applications, pie.wired + pie.applications + pie.cache].map {
            Int((Double($0) * 360 / total).rounded())
        }
    }

    func image(dark: Bool) -> NSImage {
        let diameter = Self.iconDiameter
        let gap: CGFloat = compact ? 6 : 10
        let font = monoDigits ? NSFont.monospacedDigitSystemFont(ofSize: compact ? 11 : 12, weight: .medium) : NSFont.systemFont(ofSize: compact ? 11 : 12, weight: .medium)
        let template = !parts.contains { part in
            if part.alert { return true }
            if monochrome { return false }
            return part.cpuPie != nil || part.memoryPie != nil || part.combined != nil || part.tint != nil || part.column?.colors.isEmpty == false
        }
        let ink: NSColor = !template && dark ? .white : .black
        var x: CGFloat = 0
        var labels: [(NSAttributedString, NSPoint)] = []
        var charts: [(Part, NSRect, NSColor)] = []
        var combined: (CombinedGauge, CGPoint)?
        var columns: [(NSImage, CGFloat)] = []
        for part in parts {
            let color: NSColor = part.alert && part.combined == nil ? .systemRed : (monochrome ? ink : (part.tint ?? ink))
            if let pie = part.cpuPie {
                columns.append((pie.image(diameter: diameter, ink: monochrome ? ink : nil, alert: part.alert), x))
                x += diameter
            }
            if let pie = part.memoryPie {
                columns.append((MemoryPie.image(pie, diameter: diameter, palette: part.palette,
                                                ink: monochrome ? ink : nil, alert: part.alert), x))
                x += diameter
            }
            if var readout = part.column {
                if monochrome { readout.colors = [:] }
                let column = readout.image(ink: ink, compact: compact)
                columns.append((column, x))
                x += column.size.width
            }
            if var gauge = part.combined {
                if monochrome { gauge.cpuColor = ink; gauge.memoryColor = ink }
                combined = (gauge, CGPoint(x: x, y: 0))
                x += diameter + (part.text.isEmpty ? 0 : 4)
            }
            if part.percent != nil {
                charts.append((part, NSRect(x: x, y: 0, width: diameter, height: diameter), color))
                x += diameter + (part.text.isEmpty ? 0 : 3)
            }
            if !part.text.isEmpty {
                let label = NSAttributedString(string: part.text, attributes: [.font: font, .foregroundColor: (part.alert || part.capacityText) ? color : ink])
                let size = label.size()
                labels.append((label, NSPoint(x: x, y: floor((diameter - size.height) / 2))))
                x += ceil(size.width)
            }
            x += gap
        }
        let height = max(diameter, columns.map { $0.0.size.height }.max() ?? 0)
        let image = NSImage(size: NSSize(width: max(1, x - gap), height: height), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            defer { ctx.restoreGState() }
            for (column, left) in columns {
                column.draw(at: NSPoint(x: left, y: (height - column.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
            }
            ctx.translateBy(x: 0, y: (height - diameter) / 2)
            if let (gauge, origin) = combined { gauge.draw(in: ctx, at: origin) }
            for (part, bounds, color) in charts {
                guard let percent = part.percent else { continue }
                let line: CGFloat = part.ring ? 2.5 : 1.15
                let circle = bounds.insetBy(dx: line / 2, dy: line / 2)
                let center = CGPoint(x: bounds.midX, y: bounds.midY)
                ctx.saveGState()
                ctx.setLineWidth(line)
                ctx.setStrokeColor(color.withAlphaComponent(part.ring ? 0.28 : 0.85).cgColor)
                ctx.strokeEllipse(in: circle)
                if percent > 0 {
                    ctx.setStrokeColor(color.cgColor)
                    ctx.setFillColor(color.cgColor)
                    ctx.beginPath()
                    if !part.ring { ctx.move(to: center) }
                    let start = CGFloat.pi / 2
                    ctx.addArc(center: center, radius: circle.width / 2, startAngle: start,
                               endAngle: start - CGFloat(percent) * .pi / 50, clockwise: true)
                    ctx.drawPath(using: part.ring ? .stroke : .fill)
                }
                ctx.restoreGState()
            }
            for (label, point) in labels { label.draw(at: point) }
            return true
        }
        image.isTemplate = template
        return image
    }
}
