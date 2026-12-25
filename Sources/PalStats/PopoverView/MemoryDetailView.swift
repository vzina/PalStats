import SwiftUI

/// 四个色块与饼图严格使用同一份物理内存快照。
struct MemoryDetailView: View {
    let memory: MemoryUsage
    let palette: [NSColor]
    var pressure: MemoryPressureLevel? = nil

    var body: some View {
        let breakdown = MemoryBreakdown(memory)
        let values = breakdown.bytes
        HStack(spacing: 24) {
            VStack(spacing: 5) {
                ForEach(values.indices, id: \.self) { index in
                    HStack(spacing: 9) {
                        Text(MemoryPie.titles[index]).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(Format.bytes(values[index])).monospacedDigit()
                        RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: palette[index]))
                            .frame(width: 9, height: 9).overlay(RoundedRectangle(cornerRadius: 2).stroke(.primary.opacity(0.14)))
                    }.accessibilityElement(children: .combine)
                }
            }.font(.system(size: 12))
            VStack(spacing: 3) {
                Image(nsImage: MemoryPie.image(breakdown, diameter: 65, palette: palette)).accessibilityHidden(true)
                Text(L("共 \(Format.bytes(memory.totalBytes))", "\(Format.bytes(memory.totalBytes)) total")).font(.caption.monospacedDigit())
            }.lineLimit(1).minimumScaleFactor(0.85).frame(width: 94)
        }
        HStack {
            Text(L("其中压缩 \(Format.bytes(memory.compressedBytes))", "Compressed: \(Format.bytes(memory.compressedBytes))"))
                .help(L("压缩器实际占用，已包含在 App 与其他中。", "Actual memory used by the compressor, already included in App & Other."))
            Spacer()
            Text(L("交换已用 \(Format.bytes(memory.swapUsedBytes))", "Swap Used: \(Format.bytes(memory.swapUsedBytes))"))
                .help(L("交换空间总量：\(Format.bytes(memory.swapTotalBytes))，不计入物理内存。", "Total swap: \(Format.bytes(memory.swapTotalBytes)). Not counted as physical memory."))
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        if let pressure {
            HStack(spacing: 5) {
                Text(L("内存压力", "Memory Pressure")).foregroundStyle(.secondary)
                switch pressure {
                case .normal: Label(L("正常", "Normal"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .warning: Label(L("警告", "Warning"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                case .critical: Label(L("严重", "Critical"), systemImage: "exclamationmark.octagon.fill").foregroundStyle(.red)
                }
            }.font(.caption).accessibilityElement(children: .combine)
        }
    }
}

struct CacheActionView: View {
    @State private var reclaiming = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if AppCapabilities.canReleaseCache {
                    Button(reclaiming ? L("正在处理…", "Working…") : L("释放文件缓存…", "Clear File Cache…")) {
                        reclaiming = true
                        message = nil
                        CacheReclaimer.shared.reclaim(.manual) { result in
                            reclaiming = false
                            message = result.message
                        }
                    }.disabled(reclaiming).controlSize(.small)
                }
                QuickActionsView()
            }
            if AppCapabilities.canReleaseCache {
                Text(message ?? L("点击后由 macOS 请求管理员授权，可取消。", "macOS will ask for admin approval. You can cancel."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(L("系统按需管理缓存，不回收 App 内存，不保证提速。", "macOS manages the cache. Clearing it won’t free app memory and may not improve performance."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
