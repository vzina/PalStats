import SwiftUI

/// 每组的柱形和文字共享核心类型；组内保留逻辑编号顺序。
struct CoreLoadView: View {
    let load: CPULoad
    var showGroups = false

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
        return [Group(cores: efficiency, caption: "能效核 ×\(efficiency.count) · 平均 \(Format.percent(e))"),
                Group(cores: performance, caption: "性能核 ×\(performance.count) · 平均 \(Format.percent(p))")]
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 9) {
                Text("\(load.coreCount) 核").fontWeight(.medium)
                Spacer(minLength: 0)
                legend("用户", load.userPercent, .green)
                legend("系统", load.systemPercent, .red)
                legend("空闲", max(0, 100 - load.overallPercent), .secondary.opacity(0.4))
            }.font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.85)

            let sections = groups
            if sections.isEmpty {
                bars(load.cores)
            } else {
                HStack(spacing: 8) {
                    ForEach(sections.indices, id: \.self) { index in
                        let section = sections[index]
                        VStack(spacing: 3) {
                            bars(section.cores)
                            Text(section.caption).font(.caption.monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.85)
                        }.frame(maxWidth: .infinity)
                    }
                }
                .help("平均值是该组核心的使用率，不是占整机的比例。")
            }
        }
    }

    private func bars(_ cores: [CoreLoad]) -> some View {
        PlotSurface { context, size in
            guard !cores.isEmpty else { return }
            let slot = size.width / CGFloat(cores.count)
            let width = max(1, slot - min(3, slot * 0.18))
            for (index, core) in cores.enumerated() {
                let x = CGFloat(index) * slot + (slot - width) / 2
                let user = size.height * core.user
                let system = size.height * core.system
                func bar(_ top: CGFloat, _ height: CGFloat, _ color: NSColor) {
                    guard height > 0 else { return }
                    context.setFillColor(color.cgColor)
                    context.fill(CGRect(x: x, y: top, width: width, height: height))
                }
                bar(0, size.height, .secondaryLabelColor.withAlphaComponent(0.16))
                bar(size.height - user, user, .systemGreen)
                bar(size.height - user - system, system, .systemRed)
                if index > 0, core.cluster != cores[index - 1].cluster {
                    let edge = CGFloat(index) * slot
                    context.setFillColor(NSColor.secondaryLabelColor.cgColor)
                    context.fill(CGRect(x: edge - 0.5, y: 0, width: 1, height: size.height))
                }
            }
        }
        .frame(height: 28)
        .accessibilityHidden(true)
        .help("每列表示一个逻辑核的当前负载，绿色为用户进程，红色为系统，灰色为空闲。")
    }

    private func legend(_ label: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 7, height: 7)
            Text("\(label) \(Format.percent(value))")
        }
    }
}
