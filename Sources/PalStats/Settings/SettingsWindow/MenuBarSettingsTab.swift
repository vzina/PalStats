import SwiftUI

/// 首页只负责布局、开关和排序。详细样式独立展示，避免挤压可拖动区域。
struct MenuBarSettingsTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var showAppearance = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if settings.visibleMetrics.contains(where: { [.network, .cores, .temperature, .fan].contains($0) || ($0 == .disk && settings.diskStyle == .speed) }) {
                Picker(L("布局", "Layout"), selection: $settings.stripOptions.layout) {
                    Text(L("标准单行", "Single Row")).tag(StripOptions.Layout.single)
                    Text(L("紧凑双行", "Two Rows")).tag(StripOptions.Layout.stacked)
                    Text(L("自定义", "Custom")).tag(StripOptions.Layout.custom)
                }.pickerStyle(.segmented)
            }
            HStack {
                Text(L("显示指标", "Metrics")).font(.headline)
                Text(L("拖动调整顺序", "Drag to reorder")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("外观细节…", "Appearance…")) { showAppearance.toggle() }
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
            Picker(L("磁盘样式", "Disk Style"), selection: $settings.diskStyle) {
                ForEach(DiskStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().controlSize(.small).frame(width: 168)
                .help(L("容量图表示系统盘已用比例", "Charts show the percentage of space used on the startup disk."))
        }
        if metric == .cpu || metric == .memory {
            if settings.combinesUsage && metric == .cpu {
                Toggle(L("显示百分比", "Show %"), isOn: $settings.combinedNumbers).controlSize(.small)
            }
            Picker(L("\(metric.displayName)样式", "\(metric.displayName) Style"), selection: Binding<String>(
                get: { settings.rowStyleID(for: metric) },
                set: { settings.setRowStyle($0, for: metric) }
            )) {
                if metric == .memory {
                    Text(L("经典四色", "Classic (4 Colors)")).tag(CombinedStyle.classicMemory.rawValue)
                }
                ForEach(MetricStyle.choices(for: metric), id: \.self) { Text($0.title).tag($0.rawValue) }
                if settings.enabledMetrics.isSuperset(of: [.cpu, .memory]) {
                    Divider()
                    ForEach([CombinedStyle.pieRing, .rings, .halves], id: \.self) { style in
                        Text(L("合并 · \(style.title)", "Combined · \(style.title)")).tag(style.rawValue)
                    }
                }
            }.labelsHidden().controlSize(.small).frame(width: 186)
                .help(L("选择独立样式，或将 CPU 和内存合并显示", "Choose a separate style or show CPU and memory together."))
        }
        if settings.stripOptions.layout == .custom,
           metric == .network || (metric == .disk && settings.diskStyle == .speed) || (metric == .temperature && settings.enabledMetrics.contains(.fan)) || metric == .cores {
            let key = metric == .cores ? MetricID.cpu.rawValue : metric.rawValue
            Picker(L("排列", "Arrangement"), selection: Binding(get: { settings.stripOptions.stacks(metric) }, set: { stacked in
                if stacked { settings.stripOptions.inlineGroups.remove(key) }
                else { settings.stripOptions.inlineGroups.insert(key) }
            })) {
                Text(L("单行", "Single Row")).tag(false)
                Text(L("双行", "Two Rows")).tag(true)
            }.labelsHidden().controlSize(.small).frame(width: 106)
                .help(metric == .temperature ? L("温度与风扇排列", "Temperature and fan layout") : L("\(metric.displayName)排列", "\(metric.displayName) layout"))
        }
    }
}

private struct AppearanceOptions: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("外观细节", "Appearance")).font(.headline)
                Spacer()
                if settings.menuPalette == .custom {
                    Button(L("重置全部配色", "Reset All Colors"), action: settings.resetColors).buttonStyle(.link).font(.caption)
                }
            }
            HStack {
                Toggle(L("等宽数字", "Monospaced Digits"), isOn: $settings.stripOptions.monospaced)
                Toggle(L("固定宽度", "Fixed Width"), isOn: $settings.stripOptions.fixedWidth)
            }
            Picker(L("菜单栏配色", "Menu Bar Colors"), selection: $settings.menuPalette) {
                Text(L("经典彩色", "Classic")).tag(MenuPalette.classic)
                Text(L("系统单色", "Monochrome")).tag(MenuPalette.monochrome)
                Text(L("自定义", "Custom")).tag(MenuPalette.custom)
            }.labelsHidden().pickerStyle(.segmented)
            if settings.menuPalette == .custom && settings.usesClassicMemory && settings.enabledMetrics.contains(.memory) {
                Divider()
                HStack {
                    Text(L("内存分类", "Memory Categories")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Button(L("仅重置内存", "Reset Memory Colors"), action: settings.resetMemoryPalette).buttonStyle(.link).font(.caption)
                }
                HStack(spacing: 12) {
                    // 示意比例固定，不启动额外采样；使用与菜单栏一致的扇区顺序。
                    Image(nsImage: MemoryPie.preview(palette: settings.memoryPalette))
                        .accessibilityHidden(true).help(L("配色预览，非实时占用", "Color preview only, not live memory usage."))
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
                            Text(metric == .cores ? L("P/E 核", "P/E Cores") : metric.displayName)
                                .font(.system(size: 12, weight: .medium)).frame(width: 90, alignment: .leading)
                            if metric == .cpu && settings.rowStyleID(for: .cpu) == MetricStyle.classicCPU.rawValue {
                                Text(L("绿：用户　红：系统　灰：空闲", "Green: User   Red: System   Gray: Idle")).font(.caption).foregroundStyle(.secondary)
                            } else if metric == .disk && settings.diskStyle != .speed {
                                ForEach(DiskSpace.Level.allCases, id: \.self) { level in
                                    swatch(level.title, key: level.key, fallback: level.color)
                                }
                            } else if metric == .cpu || metric == .memory {
                                swatch(L("图标", "Icon"), key: metric.rawValue, fallback: metric == .cpu ? UsagePalette.cpu : UsagePalette.memory)
                            } else {
                                ForEach(StripMarker.markers(for: metric), id: \.self) { marker in
                                    swatch(marker.title, key: marker.rawValue, fallback: marker.color)
                                }
                            }
                        }
                    }
                }
            }
        }.padding(16).frame(width: 438, alignment: .leading)
    }

    private func swatch(_ title: String, key: String, fallback: NSColor) -> some View {
        HStack(spacing: 6) {
            ColorPicker(title, selection: Binding<Color>(
                get: { Color(nsColor: settings.color(key: key, fallback: fallback)) },
                set: { settings.setColor(NSColor($0), key: key) }
            ), supportsOpacity: false).labelsHidden().controlSize(.small).help(L("选择\(title)颜色", "Choose a color for \(title)"))
            Text(title).font(.system(size: 12)).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
