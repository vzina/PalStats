import SwiftUI

/// 首页只负责布局、开关和排序。详细样式独立展示，避免挤压可拖动区域。
struct MenuBarSettingsTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var showAppearance = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if settings.visibleMetrics.contains(where: { [.network, .cores, .temperature, .fan].contains($0) || ($0 == .disk && settings.diskStyle == .speed) }) {
                Picker("布局", selection: $settings.stripOptions.layout) {
                    Text("标准单行").tag(StripOptions.Layout.single)
                    Text("紧凑双行").tag(StripOptions.Layout.stacked)
                    Text("自定义").tag(StripOptions.Layout.custom)
                }.pickerStyle(.segmented)
            }
            HStack {
                Text("显示指标").font(.headline)
                Text("拖动调整顺序").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("外观细节…") { showAppearance.toggle() }
                    .controlSize(.small)
                    .popover(isPresented: $showAppearance) { AppearanceOptions(settings: settings) }
            }
            List {
                ForEach(settings.metricOrder) { metric in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(metric.displayName)
                        Spacer()
                        if settings.enabledMetrics.contains(metric) {
                            rowOptions(metric)
                        }
                        Toggle(metric.displayName, isOn: Binding(
                            get: { settings.enabledMetrics.contains(metric) },
                            set: { settings.setMetricEnabled(metric, $0) }
                        )).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }.frame(height: 24).contentShape(Rectangle())
                }.onMove(perform: settings.moveMetric)
            }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 8))
        }.padding(18)
    }

    @ViewBuilder
    private func rowOptions(_ metric: MetricID) -> some View {
        if metric == .disk {
            Picker("磁盘样式", selection: $settings.diskStyle) {
                ForEach(DiskStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().controlSize(.small).frame(width: 144)
                .help("容量图表示系统盘已用比例")
        }
        if metric == .cpu || metric == .memory {
            if settings.combinesUsage && metric == .cpu {
                Toggle("显示百分比", isOn: $settings.combinedNumbers).controlSize(.small)
            }
            Picker("\(metric.displayName)样式", selection: Binding<String>(
                get: { settings.rowStyleID(for: metric) },
                set: { settings.setRowStyle($0, for: metric) }
            )) {
                if metric == .memory {
                    Text("经典四色").tag(CombinedStyle.classicMemory.rawValue)
                }
                ForEach(MetricStyle.choices(for: metric), id: \.self) { Text($0.title).tag($0.rawValue) }
                if settings.enabledMetrics.isSuperset(of: [.cpu, .memory]) {
                    Divider()
                    ForEach([CombinedStyle.pieRing, .rings, .halves], id: \.self) { style in
                        Text("合并 · \(style.title)").tag(style.rawValue)
                    }
                }
            }.labelsHidden().controlSize(.small).frame(width: 144)
                .help("选择独立样式，或将 CPU 和内存合并显示")
        }
        if settings.stripOptions.layout == .custom,
           metric == .network || (metric == .disk && settings.diskStyle == .speed) || (metric == .temperature && settings.enabledMetrics.contains(.fan)) || metric == .cores {
            let key = metric == .cores ? MetricID.cpu.rawValue : metric.rawValue
            Picker("排列", selection: Binding(get: { settings.stripOptions.stacks(metric) }, set: { stacked in
                if stacked { settings.stripOptions.inlineGroups.remove(key) }
                else { settings.stripOptions.inlineGroups.insert(key) }
            })) {
                Text("单行").tag(false)
                Text("双行").tag(true)
            }.labelsHidden().controlSize(.small).frame(width: 144)
                .help(metric == .temperature ? "温度与风扇排列" : metric.displayName + "排列")
        }
    }
}

private struct AppearanceOptions: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("外观细节").font(.headline)
                Spacer()
                if settings.menuPalette == .custom {
                    Button("重置全部配色", action: settings.resetColors).buttonStyle(.link).font(.caption)
                }
            }
            HStack {
                Toggle("等宽数字", isOn: $settings.stripOptions.monospaced)
                Toggle("固定宽度", isOn: $settings.stripOptions.fixedWidth)
            }
            Picker("菜单栏配色", selection: $settings.menuPalette) {
                Text("经典彩色").tag(MenuPalette.classic)
                Text("系统单色").tag(MenuPalette.monochrome)
                Text("自定义").tag(MenuPalette.custom)
            }.labelsHidden().pickerStyle(.segmented)
            if settings.menuPalette == .custom && settings.usesClassicMemory && settings.enabledMetrics.contains(.memory) {
                Divider()
                HStack {
                    Text("内存分类").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("仅重置内存", action: settings.resetMemoryPalette).buttonStyle(.link).font(.caption)
                }
                HStack(spacing: 12) {
                    // 示意比例固定，不启动额外采样；使用与菜单栏一致的扇区顺序。
                    Image(nsImage: MemoryPie.preview(palette: settings.memoryPalette))
                        .accessibilityHidden(true).help("配色预览，非实时占用")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(MemoryPie.keys.indices, id: \.self) { i in
                            swatch(MemoryPie.titles[i].replacingOccurrences(of: " ≈", with: ""), key: MemoryPie.keys[i], fallback: MemoryPie.colors[i])
                        }
                    }
                }
            }
            if settings.menuPalette == .custom {
                ForEach(settings.visibleMetrics) { metric in
                    if metric != .memory || !settings.usesClassicMemory {
                        Divider()
                        HStack(spacing: 12) {
                            Text(metric == .cores ? "P/E 核" : metric.displayName)
                                .font(.system(size: 12, weight: .medium)).frame(width: 68, alignment: .leading)
                            if metric == .cpu && settings.rowStyleID(for: .cpu) == MetricStyle.classicCPU.rawValue {
                                Text("绿：用户　红：系统　灰：空闲").font(.caption).foregroundStyle(.secondary)
                            } else if metric == .disk && settings.diskStyle != .speed {
                                ForEach(DiskSpace.Level.allCases, id: \.self) { level in
                                    swatch(level.title, key: level.key, fallback: level.color)
                                }
                            } else if metric == .cpu || metric == .memory {
                                swatch("图标", key: metric.rawValue, fallback: metric == .cpu ? UsagePalette.cpu : UsagePalette.memory)
                            } else {
                                ForEach(StripMarker.markers(for: metric), id: \.self) { marker in
                                    swatch(marker.title, key: marker.rawValue, fallback: marker.color)
                                }
                            }
                        }
                    }
                }
            }
        }.padding(16).frame(width: 352, alignment: .leading)
    }

    private func swatch(_ title: String, key: String, fallback: NSColor) -> some View {
        HStack(spacing: 6) {
            ColorPicker(title, selection: Binding<Color>(
                get: { Color(nsColor: settings.color(key: key, fallback: fallback)) },
                set: { settings.setColor(NSColor($0), key: key) }
            ), supportsOpacity: false).labelsHidden().controlSize(.small).help("选择\(title)颜色")
            Text(title).font(.system(size: 12)).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
