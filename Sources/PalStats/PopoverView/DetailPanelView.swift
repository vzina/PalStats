import SwiftUI

private struct PanelVisibilityKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var palStatsPanelVisible: Bool {
        get { self[PanelVisibilityKey.self] }
        set { self[PanelVisibilityKey.self] = newValue }
    }
}

struct DetailPanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("PalStats").font(.headline)
                Spacer()
                if let memory = model.snapshot.memory {
                    Text("内存已用 \(Format.percent(memory.usedPercent))")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                }
            }.padding(.horizontal, 14).padding(.vertical, 7)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    if let memory = model.snapshot.memory {
                        MemoryDetailView(memory: memory, palette: settings.memoryPalette, pressure: model.snapshot.memoryPressure)
                        Divider()
                    }
                    if let space = model.snapshot.diskSpace {
                        DiskSpaceView(space: space, color: Color(nsColor: settings.color(key: space.level.key, fallback: space.level.color)))
                        Divider()
                    }
                    ResourceOverview(model: model, settings: settings)
                    Divider()
                    ProcessListView()
                        .environment(\.palStatsPanelVisible, model.isVisible)
                    if model.snapshot.battery != nil || !model.snapshot.sensors.isEmpty {
                        Divider()
                        HardwareInfoView(snapshot: model.snapshot)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
            }
            Divider()
            CacheActionView().padding(.horizontal, 14).padding(.vertical, 7)
        }
        .frame(width: PopoverPanelController.size.width, height: PopoverPanelController.size.height)
        .background(.regularMaterial)
    }
}

private struct DiskSpaceView: View {
    let space: DiskSpace
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Label("系统盘", systemImage: "internaldrive").fontWeight(.medium)
                Spacer()
                if space.level != .normal { Text("空间" + space.level.title).foregroundStyle(color) }
                Text("可用 " + Format.diskBytes(space.available)).fontWeight(.semibold)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule().fill(color).frame(width: proxy.size.width * space.usedPercent / 100)
                }
            }.frame(height: 5)
            HStack {
                Text("已用 \(Format.diskBytes(space.used)) · \(Format.percent(space.usedPercent))")
                Spacer()
                Text("共 " + Format.diskBytes(space.total))
            }.foregroundStyle(.secondary)
        }.font(.system(size: 12).monospacedDigit()).accessibilityElement(children: .combine)
            .help("按启动盘数据卷统计，不额外计入可清除空间。")
    }
}

/// 一条横向曲线只显示一种量纲。点击摘要数字切换；测点消失时回退到可用项。
private struct ResourceOverview: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var settings: AppSettings

    private struct Reading: Identifiable {
        let id: PanelModel.Series
        let marker: String
        let value: String
        var ceiling: Double? = nil
        var title: String { id.rawValue }

        func format(_ value: Double) -> String {
            switch id {
            case .cpu, .memory: return Format.percent(value)
            case .download, .upload, .read, .write: return Format.bytesPerSecond(value)
            case .temperature: return String(format: "%.1f°C", value)
            case .fan: return "\(Int(value)) RPM"
            }
        }
    }

    private var readings: [Reading] {
        let sample = model.snapshot
        var list: [Reading] = []
        if let cpu = sample.cpu {
            list.append(Reading(id: .cpu, marker: "CPU", value: Format.percent(cpu.overallPercent), ceiling: 100))
        }
        if let memory = sample.memory {
            list.append(Reading(id: .memory, marker: "内存", value: Format.percent(memory.usedPercent), ceiling: 100))
        }
        if let net = sample.network {
            list.append(Reading(id: .download, marker: "↓", value: Format.bytesPerSecond(net.rxBytesPerSec)))
            list.append(Reading(id: .upload, marker: "↑", value: Format.bytesPerSecond(net.txBytesPerSec)))
        }
        if let disk = sample.disk {
            list.append(Reading(id: .read, marker: "R", value: Format.bytesPerSecond(disk.readBytesPerSec)))
            list.append(Reading(id: .write, marker: "W", value: Format.bytesPerSecond(disk.writeBytesPerSec)))
        }
        if let cpu = sample.sensors.cpuTemperature {
            list.append(Reading(id: .temperature, marker: "温度", value: String(format: "%.1f°C", cpu.value), ceiling: 120))
        }
        if let fan = sample.sensors.fastestFan {
            list.append(Reading(id: .fan, marker: "风扇", value: "\(Int(fan.value)) RPM"))
        }
        return list
    }

    var body: some View {
        let items = readings
        if let current = items.first(where: { $0.id == model.selection }) {
            let columns = min(4, (items.count + 1) / 2)
            LazyHGrid(rows: [GridItem(.fixed(17)), GridItem(.fixed(17))], spacing: 6) {
                ForEach(items) { item in
                    Button { model.select(item.id) } label: {
                        HStack(spacing: 3) {
                            Text(item.marker).fontWeight(.semibold)
                            Spacer(minLength: 0)
                            Text(item.value).monospacedDigit()
                        }
                        .font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: (PopoverPanelController.size.width - 28 - CGFloat(columns - 1) * 6) / CGFloat(columns), height: 17)
                        .foregroundColor(current.id == item.id ? .accentColor : .primary)
                        .background(current.id == item.id ? Color.accentColor.opacity(0.16) : .clear,
                                    in: RoundedRectangle(cornerRadius: 4))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).help("查看\(item.title)趋势")
                        .accessibilityLabel("\(item.title) \(item.value)")
                        .accessibilityAddTraits(current.id == item.id ? .isSelected : [])
                }
            }.frame(height: 42)
            if current.id == .cpu, let cpu = model.snapshot.cpu, !cpu.cores.isEmpty {
                CoreLoadView(load: cpu, showGroups: settings.showPECores)
            } else if settings.showPECores, let cpu = model.snapshot.cpu,
               let p = cpu.pClusterPercent, let e = cpu.eClusterPercent,
               let pc = cpu.pCoreCount, let ec = cpu.eCoreCount {
                let labels = CoreLabels.system
                CoreSummary(efficiency: labels.caption(.efficiency, count: ec, percent: e),
                            performance: labels.caption(.performance, count: pc, percent: p), labels: labels)
                    .foregroundStyle(.secondary)
            }
            TrendChartView(title: "\(current.title) · 最近 \(Format.window(settings.trendDurationSeconds))",
                           points: model.points, window: TimeInterval(settings.trendDurationSeconds),
                           currentValue: current.value, yMax: current.ceiling, formatter: current.format)
            if current.id == .download || current.id == .upload {
                let totals = model.snapshot.traffic
                HStack {
                    Text("今日运行期间")
                    Spacer()
                    Text("↓ \(Format.bytes(totals.download))   ↑ \(Format.bytes(totals.upload))")
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .help("仅统计 PalStats 今日运行期间的有效网络增量，不含离线时段。")
            }
        }
    }
}
