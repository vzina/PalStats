import SwiftUI

/// 一根柱代表一个逻辑核，按逻辑编号排列。仅在选中 CPU 时创建。
struct CoreLoadView: View {
    let load: CPULoad

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 9) {
                Text("\(load.coreCount) 核").fontWeight(.medium)
                Spacer(minLength: 0)
                legend("用户", load.userPercent, .green)
                legend("系统", load.systemPercent, .red)
                legend("空闲", max(0, 100 - load.overallPercent), .secondary.opacity(0.4))
            }.font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.85)

            PlotSurface { context, size in
                guard !load.cores.isEmpty else { return }
                let slot = size.width / CGFloat(load.cores.count)
                let width = max(1, slot - min(3, slot * 0.18))
                for (index, core) in load.cores.enumerated() {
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
                    if index > 0, core.cluster != load.cores[index - 1].cluster {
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
    }

    private func legend(_ label: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 7, height: 7)
            Text("\(label) \(Format.percent(value))")
        }
    }
}
