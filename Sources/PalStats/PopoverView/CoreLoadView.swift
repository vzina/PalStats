import SwiftUI

/// 同一张网格绘制全部核心；多行时均分列数，末行不拉宽。
struct CoreGrid {
    let count: Int
    let width: CGFloat
    var rows: Int { max(1, (count + 31) / 32) }
    var columns: Int { max(1, (count + rows - 1) / rows) }
    var height: CGFloat { CGFloat(rows * 32 - 4) }
    private var gap: CGFloat { columns <= 16 ? 3 : (columns <= 24 ? 2 : 1.5) }
    private var pitch: CGFloat { (width + gap) / CGFloat(columns) }

    func rect(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index % columns) * pitch, y: CGFloat(index / columns) * 32,
               width: max(0, pitch - gap), height: 28)
    }

    func index(at point: CGPoint) -> Int? {
        guard point.x >= 0, point.x < width, point.y >= 0, point.y < height else { return nil }
        let index = Int(point.y / 32) * columns + Int(point.x / pitch)
        return index < count && rect(index).contains(point) ? index : nil
    }
}

struct CoreLabels {
    static let system = CoreLabels(language: Locale.preferredLanguages.first ?? "en")
    let chinese: Bool
    init(language: String) { chinese = Locale(identifier: language).language.languageCode?.identifier == "zh" }

    func total(_ count: Int) -> String {
        chinese ? "\(count) 核" : "\(count) \(count == 1 ? "core" : "cores")"
    }

    func caption(_ cluster: CPUCluster, count: Int, percent: Double) -> String {
        let name = cluster == .efficiency ? (chinese ? "能效核" : "E") : (chinese ? "性能核" : "P")
        let title = chinese ? "\(name) \(count) 核" : "\(count) \(name)-\(count == 1 ? "core" : "cores")"
        return "\(title) · \(Format.percent(percent))"
    }
}

struct CoreSummary: View {
    let efficiency: String
    let performance: String
    let labels: CoreLabels

    var body: some View {
        HStack(spacing: 4) {
            Text(efficiency)
            Spacer(minLength: 0)
            Text(performance)
        }.font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.85)
            .help(labels.chinese ? "百分比是各组核心的平均使用率。" : "E-cores: efficiency. P-cores: performance. Percentages show average usage per group.")
    }
}

struct CoreLoadView: View {
    let load: CPULoad
    var showGroups = false
    var labels = CoreLabels.system
    @State private var hovered: Int?

    struct Group {
        let cores: [CoreLoad]
        let caption: String
    }

    var groups: [Group] {
        guard showGroups, let e = load.eClusterPercent, let p = load.pClusterPercent else { return [] }
        let efficiency = load.cores.filter { $0.cluster == .efficiency }
        let performance = load.cores.filter { $0.cluster == .performance }
        guard !efficiency.isEmpty, !performance.isEmpty,
              efficiency.count + performance.count == load.cores.count else { return [] }
        return [Group(cores: efficiency, caption: labels.caption(.efficiency, count: efficiency.count, percent: e)),
                Group(cores: performance, caption: labels.caption(.performance, count: performance.count, percent: p))]
    }

    var body: some View {
        let sections = groups
        let cores = sections.isEmpty ? load.cores : sections.flatMap(\.cores)
        let split = sections.first?.cores.count
        VStack(spacing: 4) {
            header(cores, split: split)
            GeometryReader { proxy in
                let grid = CoreGrid(count: cores.count, width: proxy.size.width)
                PlotSurface { context, _ in
                    for (index, core) in cores.enumerated() {
                        let rect = grid.rect(index)
                        let user = rect.height * core.user
                        let system = rect.height * core.system
                        func fill(_ y: CGFloat, _ height: CGFloat, _ color: NSColor) {
                            guard height > 0 else { return }
                            context.setFillColor(color.cgColor)
                            context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: height))
                        }
                        fill(rect.minY, rect.height, .secondaryLabelColor.withAlphaComponent(0.16))
                        fill(rect.maxY - user, user, .systemGreen)
                        fill(rect.maxY - user - system, system, .systemRed)
                        if index == split, index % grid.columns != 0 {
                            let edge = (rect.minX + grid.rect(index - 1).maxX) / 2
                            context.setFillColor(NSColor.secondaryLabelColor.cgColor)
                            context.fill(CGRect(x: edge - 0.5, y: rect.minY, width: 1, height: rect.height))
                        }
                        if hovered == index {
                            context.setStrokeColor(NSColor.labelColor.cgColor)
                            context.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
                        }
                    }
                }.contentShape(Rectangle()).onContinuousHover { phase in
                    if case .active(let point) = phase { hovered = grid.index(at: point) }
                    else { hovered = nil }
                }
            }.frame(height: CoreGrid(count: cores.count, width: 0).height)
                .accessibilityHidden(true)
                .help(labels.chinese ? "每列代表一个逻辑核，悬停查看单核使用率。" : "Each bar represents one logical core. Hover to see its usage.")
            if sections.count == 2 {
                CoreSummary(efficiency: sections[0].caption, performance: sections[1].caption, labels: labels)
            }
        }
    }

    private func header(_ cores: [CoreLoad], split: Int?) -> some View {
        let index = hovered.flatMap { cores.indices.contains($0) ? $0 : nil }
        let user = index.map { cores[$0].user * 100 } ?? load.userPercent
        let system = index.map { cores[$0].system * 100 } ?? load.systemPercent
        let busy = index == nil ? load.overallPercent : user + system
        return HStack(spacing: 7) {
            if let index {
                let id = split.map { index < $0 ? "E\(index + 1)" : "P\(index - $0 + 1)" } ?? "#\(index + 1)"
                Text("\(id)  \(Format.percent(busy))").fontWeight(.medium)
            } else {
                Text(labels.total(cores.count)).fontWeight(.medium)
            }
            Spacer(minLength: 0)
            legend(labels.chinese ? "用户" : "User", user, .green)
            legend(labels.chinese ? "系统" : "System", system, .red)
            legend(labels.chinese ? "空闲" : "Idle", max(0, 100 - busy), .secondary.opacity(0.4))
        }.font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.85)
    }

    private func legend(_ label: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 7, height: 7)
            Text("\(label) \(Format.percent(value))")
        }
    }
}
