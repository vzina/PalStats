// 配置持久化：UserDefaults + @Published 响应式分发。
//
// 设计要点：
// - 所有模块只读消费；仅设置页（后续批次）通过下方 setter 写入；
// - 告警相关默认全部关闭（产品硬性要求）；
// - 选择 UserDefaults 而非 SwiftData：当前配置规模下更轻、无依赖。
import Foundation
import Combine
import AppKit

enum PanelTheme: String, CaseIterable {
    case system, light, dark

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum MenuPalette: String { case classic, monochrome, custom }

enum MetricStyle: String, CaseIterable {
    case numbers, pie, pieAndNumbers, ringAndNumbers, classicCPU

    static func choices(for metric: MetricID) -> [Self] {
        allCases.filter { $0 != .classicCPU || metric == .cpu }
    }

    var title: String {
        switch self {
        case .numbers: return L("纯数字", "Numbers Only")
        case .pie: return L("纯饼图", "Pie Chart Only")
        case .pieAndNumbers: return L("饼图 + 数字", "Pie Chart + Numbers")
        case .ringAndNumbers: return L("圆环 + 数字", "Ring + Numbers")
        case .classicCPU: return L("经典三色", "Classic (3 Colors)")
        }
    }
}

/// 内存超阈值行为（用户确认：默认仅通知，不自动执行）
enum MemoryThresholdBehavior: String, CaseIterable {
    case notifyOnly = "notifyOnly"
    case autoRelease = "autoRelease"
}

final class AppSettings: ObservableObject {

    static let shared = AppSettings()

    private let defaults: UserDefaults

    // MARK: 菜单栏设置
    /// 首次使用只显示经典四色内存。
    @Published private(set) var enabledMetrics: Set<MetricID>
    /// 菜单栏指标展示顺序（拖拽排序结果）
    @Published private(set) var metricOrder: [MetricID]
    @Published var stripOptions: StripOptions {
        didSet { defaults.set(try? JSONEncoder().encode(stripOptions), forKey: SettingsKeys.stripOptions) }
    }
    var compactMode: Bool { stripOptions.layout != .single }
    /// 数据刷新频率档位（低/中/高）
    @Published private(set) var refreshTier: MonitorEngine.Tier
    var showPECores: Bool { enabledMetrics.contains(.cores) }
    var visibleMetrics: [MetricID] { metricOrder.filter(enabledMetrics.contains) }
    @Published private var displayStyles: [String: String]
    @Published var diskStyle: DiskStyle {
        didSet { defaults.set(diskStyle.rawValue, forKey: SettingsKeys.diskStyle) }
    }
    @Published private var metricColors: [String: [Double]]
    @Published var menuPalette: MenuPalette {
        didSet { defaults.set(menuPalette.rawValue, forKey: SettingsKeys.menuPalette) }
    }

    func color(for metric: MetricID) -> NSColor? {
        guard metric == .cpu || metric == .memory else { return nil }
        return color(key: metric.rawValue, fallback: metric == .cpu ? UsagePalette.cpu : UsagePalette.memory)
    }

    func color(key: String, fallback: NSColor) -> NSColor {
        guard menuPalette != .classic else { return fallback }
        guard let rgb = metricColors[key], rgb.count == 3,
              rgb.allSatisfy({ (0...1).contains($0) }) else { return fallback }
        return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
    }

    func setColor(_ color: NSColor, for metric: MetricID) {
        guard metric == .cpu || metric == .memory else { return }
        setColor(color, key: metric.rawValue)
    }

    func setColor(_ color: NSColor, key: String) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        if menuPalette == .classic { menuPalette = .custom }
        metricColors[key] = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { min(1, max(0, Double($0))) }
        defaults.set(metricColors, forKey: SettingsKeys.metricColors)
    }

    var memoryPalette: [NSColor] {
        MemoryPie.keys.indices.map { color(key: MemoryPie.keys[$0], fallback: MemoryPie.colors[$0]) }
    }

    func resetMemoryPalette() {
        metricColors = metricColors.filter { !MemoryPie.keys.contains($0.key) }
        defaults.set(metricColors, forKey: SettingsKeys.metricColors)
    }

    // 组合只覆盖显示方式，不覆盖各行的独立样式。兼容旧版 classicMemory 配置。
    private var standaloneMemoryStyle: CombinedStyle {
        displayStyles["memoryMode"].flatMap(CombinedStyle.init(rawValue:)) ?? .separate
    }

    var usesClassicMemory: Bool {
        combinedStyle == .classicMemory || (!combinesUsage && combinedStyle != .separate && standaloneMemoryStyle == .classicMemory)
    }

    var memoryStyleID: String {
        get { rowStyleID(for: .memory) }
        set { setRowStyle(newValue, for: .memory) }
    }

    func rowStyleID(for metric: MetricID) -> String {
        if combinesUsage { return combinedStyle.rawValue }
        if metric == .memory && usesClassicMemory { return CombinedStyle.classicMemory.rawValue }
        return style(for: metric).rawValue
    }

    func setRowStyle(_ id: String, for metric: MetricID) {
        guard metric == .cpu || metric == .memory else { return }
        if let mode = CombinedStyle(rawValue: id), mode != .classicMemory && mode != .separate {
            guard enabledMetrics.isSuperset(of: [.cpu, .memory]) else { return }
            if combinedStyle == .classicMemory || combinedStyle == .separate {
                displayStyles["memoryMode"] = combinedStyle.rawValue
                defaults.set(displayStyles, forKey: SettingsKeys.displayStyles)
            }
            combinedStyle = mode
        } else if metric == .memory && id == CombinedStyle.classicMemory.rawValue {
            combinedStyle = .classicMemory
        } else if let style = MetricStyle(rawValue: id), MetricStyle.choices(for: metric).contains(style) {
            let restoreClassic = combinedStyle == .classicMemory || (combinedStyle != .separate && standaloneMemoryStyle == .classicMemory)
            combinedStyle = metric == .cpu && restoreClassic ? .classicMemory : .separate
            setStyle(style, for: metric)
        }
    }

    func resetColors() {
        metricColors = [:]
        defaults.removeObject(forKey: SettingsKeys.metricColors)
    }
    @Published var combinedStyle: CombinedStyle {
        didSet { defaults.set(combinedStyle.rawValue, forKey: SettingsKeys.combinedStyle) }
    }
    @Published var combinedNumbers: Bool {
        didSet { defaults.set(combinedNumbers, forKey: SettingsKeys.combinedNumbers) }
    }
    var combinesUsage: Bool {
        combinedStyle != .separate && combinedStyle != .classicMemory && enabledMetrics.isSuperset(of: [.cpu, .memory])
    }

    // MARK: 面板设置
    /// 趋势图时长（秒，120~300，即 2~5 分钟）
    @Published private(set) var trendDurationSeconds: Int
    @Published var panelTheme: PanelTheme {
        didSet { defaults.set(panelTheme.rawValue, forKey: SettingsKeys.panelTheme) }
    }

    // MARK: 内存设置
    @Published private(set) var memoryThresholdPercent: Int
    @Published private(set) var memoryThresholdBehavior: MemoryThresholdBehavior

    // MARK: 告警设置（默认全关）
    @Published private(set) var alertsMasterEnabled: Bool
    @Published private(set) var cpuAlertEnabled: Bool
    @Published private(set) var cpuAlertThreshold: Double
    @Published private(set) var temperatureAlertEnabled: Bool
    @Published private(set) var temperatureAlertThreshold: Double
    @Published private(set) var memoryAlertEnabled: Bool
    @Published private(set) var memoryAlertThreshold: Double
    @Published var diskAlertEnabled: Bool {
        didSet { defaults.set(diskAlertEnabled, forKey: SettingsKeys.diskAlertEnabled) }
    }
    @Published var diskAlertUnit: DiskAlertThreshold.Unit {
        didSet { defaults.set(diskAlertUnit.rawValue, forKey: SettingsKeys.diskAlertUnit) }
    }
    @Published private var diskAlertPercent: Int
    @Published private var diskAlertGB: Int
    var diskAlertValue: Int {
        get { diskAlertUnit == .percent ? diskAlertPercent : diskAlertGB }
        set {
            switch diskAlertUnit {
            case .percent:
                diskAlertPercent = min(99, max(1, newValue))
                defaults.set(diskAlertPercent, forKey: SettingsKeys.diskAlertPercent)
            case .gigabytes:
                diskAlertGB = min(1000, max(1, newValue))
                defaults.set(diskAlertGB, forKey: SettingsKeys.diskAlertGB)
            }
        }
    }
    var diskAlertRule: DiskAlertThreshold? {
        guard alertsMasterEnabled && diskAlertEnabled else { return nil }
        return DiskAlertThreshold(unit: diskAlertUnit, value: diskAlertValue)
    }

    // MARK: 通用设置
    /// 开机自启（SMAppService 注册在后续批次落地，此处先持久化开关状态）
    @Published private(set) var launchAtLogin: Bool

    // 注：init 非 private——单元测试用独立 UserDefaults suite 注入，避免污染真实配置
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        diskStyle = defaults.string(forKey: SettingsKeys.diskStyle).flatMap(DiskStyle.init(rawValue:)) ?? .speed
        let savedColors = defaults.dictionary(forKey: SettingsKeys.metricColors) as? [String: [Double]] ?? [:]
        metricColors = savedColors
        let storedMetrics = defaults.stringArray(forKey: SettingsKeys.enabledMetrics)
        let previousStyle = defaults.string(forKey: SettingsKeys.combinedStyle).flatMap(CombinedStyle.init(rawValue:))
        let legacyPair = storedMetrics?.contains("cpu") == true && storedMetrics?.contains("memory") == true
        combinedStyle = previousStyle ?? (legacyPair ? .pieRing : .classicMemory)
        combinedNumbers = defaults.bool(forKey: SettingsKeys.combinedNumbers)
        displayStyles = defaults.dictionary(forKey: SettingsKeys.displayStyles) as? [String: String] ?? [:]

        // 指标顺序：首次启动使用默认全序
        // 保留用户顺序，去重并补齐新指标。沙盒下列表索引与拖动索引保持一致。
        let storedOrder = defaults.stringArray(forKey: SettingsKeys.metricOrder) ?? []
        var seen = Set<MetricID>()
        metricOrder = (storedOrder.compactMap(MetricID.init(rawValue:)) + MetricID.allCases).filter {
            #if !arch(arm64)
            if $0 == .cores { return false }
            #endif
            return (!$0.requiresHelper || AppCapabilities.canRunHelper) && seen.insert($0).inserted
        }

        var enabled = Set(storedMetrics?.compactMap(MetricID.init(rawValue:)) ?? [.memory])
        // 兼容原来的 P/E 开关，不让旧设置自动打开 CPU 总负载。
        if defaults.bool(forKey: SettingsKeys.showPECores) {
            enabled.insert(.cores)
        }
        enabledMetrics = enabled

        let options = defaults.data(forKey: SettingsKeys.stripOptions).flatMap {
            try? JSONDecoder().decode(StripOptions.self, from: $0)
        } ?? StripOptions()
        stripOptions = options
        menuPalette = defaults.string(forKey: SettingsKeys.menuPalette).flatMap(MenuPalette.init(rawValue:))
            ?? (options.monochrome ? .monochrome : (savedColors.isEmpty ? .classic : .custom))
        refreshTier = MonitorEngine.Tier(rawValue: defaults.object(forKey: SettingsKeys.refreshTier) as? Int ?? SettingsDefaults.refreshTierRaw) ?? .medium

        let storedDuration = defaults.object(forKey: SettingsKeys.trendDurationSeconds) as? Int ?? SettingsDefaults.trendDurationSeconds
        trendDurationSeconds = min(300, max(120, storedDuration)) // 钳制在 2~5 分钟
        let follow = defaults.object(forKey: SettingsKeys.followSystemTheme) as? Bool ?? SettingsDefaults.followSystemTheme
        panelTheme = defaults.string(forKey: SettingsKeys.panelTheme).flatMap(PanelTheme.init(rawValue:))
            ?? (follow ? .system : .light)

        memoryThresholdPercent = defaults.object(forKey: SettingsKeys.memoryThresholdPercent) as? Int ?? SettingsDefaults.memoryThresholdPercent
        memoryThresholdBehavior = MemoryThresholdBehavior(rawValue: defaults.string(forKey: SettingsKeys.memoryThresholdBehavior) ?? SettingsDefaults.memoryThresholdBehaviorRaw) ?? .notifyOnly

        alertsMasterEnabled = defaults.object(forKey: SettingsKeys.alertsMasterEnabled) as? Bool ?? SettingsDefaults.alertsMasterEnabled
        cpuAlertEnabled = defaults.object(forKey: SettingsKeys.cpuAlertEnabled) as? Bool ?? SettingsDefaults.cpuAlertEnabled
        cpuAlertThreshold = defaults.object(forKey: SettingsKeys.cpuAlertThreshold) as? Double ?? SettingsDefaults.cpuAlertThreshold
        temperatureAlertEnabled = defaults.object(forKey: SettingsKeys.temperatureAlertEnabled) as? Bool ?? SettingsDefaults.temperatureAlertEnabled
        temperatureAlertThreshold = defaults.object(forKey: SettingsKeys.temperatureAlertThreshold) as? Double ?? SettingsDefaults.temperatureAlertThreshold
        memoryAlertEnabled = defaults.object(forKey: SettingsKeys.memoryAlertEnabled) as? Bool ?? SettingsDefaults.memoryAlertEnabled
        memoryAlertThreshold = defaults.object(forKey: SettingsKeys.memoryAlertThreshold) as? Double ?? SettingsDefaults.memoryAlertThreshold
        diskAlertEnabled = defaults.object(forKey: SettingsKeys.diskAlertEnabled) as? Bool ?? SettingsDefaults.diskAlertEnabled
        diskAlertUnit = defaults.string(forKey: SettingsKeys.diskAlertUnit).flatMap(DiskAlertThreshold.Unit.init(rawValue:)) ?? .percent
        diskAlertPercent = min(99, max(1, defaults.object(forKey: SettingsKeys.diskAlertPercent) as? Int ?? SettingsDefaults.diskAlertPercent))
        diskAlertGB = min(1000, max(1, defaults.object(forKey: SettingsKeys.diskAlertGB) as? Int ?? SettingsDefaults.diskAlertGB))

        launchAtLogin = defaults.object(forKey: SettingsKeys.launchAtLogin) as? Bool ?? SettingsDefaults.launchAtLogin
    }

    // MARK: - 写入接口（仅设置页调用；每次写入立即持久化）

    func style(for metric: MetricID) -> MetricStyle {
        guard metric == .cpu || metric == .memory else { return .numbers }
        guard let style = displayStyles[metric.rawValue].flatMap(MetricStyle.init(rawValue:)),
              style != .classicCPU || metric == .cpu else { return .pieAndNumbers }
        return style
    }

    func setStyle(_ style: MetricStyle, for metric: MetricID) {
        guard metric == .cpu || metric == .memory else { return }
        guard style != .classicCPU || metric == .cpu else { return }
        displayStyles[metric.rawValue] = style.rawValue
        defaults.set(displayStyles, forKey: SettingsKeys.displayStyles)
    }

    func setMetricEnabled(_ metric: MetricID, _ enabled: Bool) {
        if enabled { enabledMetrics.insert(metric) } else { enabledMetrics.remove(metric) }
        if metric == .cores { defaults.removeObject(forKey: SettingsKeys.showPECores) }
        persistMetricState()
    }

    /// 拖拽排序：把 from 移动到 to 位置（offset 语义，供 List.onMove 使用）
    func moveMetric(from source: IndexSet, to destination: Int) {
        metricOrder.move(fromOffsets: source, toOffset: destination)
        defaults.set(metricOrder.map { $0.rawValue }, forKey: SettingsKeys.metricOrder)
    }

    func setCompactMode(_ value: Bool) {
        stripOptions.layout = value ? .stacked : .single
    }

    func setRefreshTier(_ tier: MonitorEngine.Tier) {
        refreshTier = tier
        defaults.set(tier.rawValue, forKey: SettingsKeys.refreshTier)
    }

    func setShowPECores(_ value: Bool) {
        setMetricEnabled(.cores, value)
    }

    func setTrendDurationSeconds(_ seconds: Int) {
        trendDurationSeconds = min(300, max(120, seconds))
        defaults.set(trendDurationSeconds, forKey: SettingsKeys.trendDurationSeconds)
    }

    func setMemoryThreshold(percent: Int) {
        memoryThresholdPercent = min(99, max(50, percent))
        defaults.set(memoryThresholdPercent, forKey: SettingsKeys.memoryThresholdPercent)
    }

    func setMemoryThresholdBehavior(_ behavior: MemoryThresholdBehavior) {
        memoryThresholdBehavior = behavior
        defaults.set(behavior.rawValue, forKey: SettingsKeys.memoryThresholdBehavior)
    }

    func setAlertsMasterEnabled(_ value: Bool) {
        alertsMasterEnabled = value
        defaults.set(value, forKey: SettingsKeys.alertsMasterEnabled)
    }

    func setCPUAlert(enabled: Bool, threshold: Double) {
        cpuAlertEnabled = enabled
        cpuAlertThreshold = threshold
        defaults.set(enabled, forKey: SettingsKeys.cpuAlertEnabled)
        defaults.set(threshold, forKey: SettingsKeys.cpuAlertThreshold)
    }

    func setTemperatureAlert(enabled: Bool, threshold: Double) {
        temperatureAlertEnabled = enabled
        temperatureAlertThreshold = threshold
        defaults.set(enabled, forKey: SettingsKeys.temperatureAlertEnabled)
        defaults.set(threshold, forKey: SettingsKeys.temperatureAlertThreshold)
    }

    func setMemoryAlert(enabled: Bool, threshold: Double) {
        memoryAlertEnabled = enabled
        memoryAlertThreshold = threshold
        defaults.set(enabled, forKey: SettingsKeys.memoryAlertEnabled)
        defaults.set(threshold, forKey: SettingsKeys.memoryAlertThreshold)
    }

    func setLaunchAtLogin(_ value: Bool) {
        launchAtLogin = value
        defaults.set(value, forKey: SettingsKeys.launchAtLogin)
        // TODO(后续批次): SMAppService.mainApp.register()/unregister()（macOS 13+，需有效签名）
    }

    private func persistMetricState() {
        defaults.set(combinedStyle.rawValue, forKey: SettingsKeys.combinedStyle)
        defaults.set(Array(enabledMetrics).map { $0.rawValue }, forKey: SettingsKeys.enabledMetrics)
    }
}
