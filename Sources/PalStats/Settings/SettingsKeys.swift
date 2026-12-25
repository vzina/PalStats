// UserDefaults 键集中定义：所有 key 与默认值单点管理，避免散落字符串。
import Foundation

enum SettingsKeys {
    // 菜单栏设置
    static let enabledMetrics = "settings.menubar.enabledMetrics"
    static let displayStyles = "settings.menubar.displayStyles"
    static let diskStyle = "settings.menubar.diskStyle"
    static let combinedStyle = "settings.menubar.combinedStyle"
    static let combinedNumbers = "settings.menubar.combinedNumbers"
    static let metricColors = "settings.menubar.metricColors"
    static let menuPalette = "settings.menubar.palette"
    static let metricOrder = "settings.menubar.metricOrder"
    static let compactMode = "settings.menubar.compactMode"
    static let stripOptions = "settings.menubar.stripOptions"
    static let refreshTier = "settings.menubar.refreshTier"
    /// P/E 核分栏展示（Apple Silicon 专属；默认关）
    static let showPECores = "settings.menubar.showPECores"

    // 面板设置
    static let trendDurationSeconds = "settings.panel.trendDurationSeconds"
    static let followSystemTheme = "settings.panel.followSystemTheme"
    static let panelTheme = "settings.panel.theme"

    // 内存设置
    static let memoryThresholdPercent = "settings.memory.thresholdPercent"
    static let memoryThresholdBehavior = "settings.memory.thresholdBehavior"

    // 告警设置（默认全关）
    static let alertsMasterEnabled = "settings.alerts.masterEnabled"
    static let cpuAlertEnabled = "settings.alerts.cpu.enabled"
    static let cpuAlertThreshold = "settings.alerts.cpu.threshold"
    static let temperatureAlertEnabled = "settings.alerts.temp.enabled"
    static let temperatureAlertThreshold = "settings.alerts.temp.threshold"
    static let memoryAlertEnabled = "settings.alerts.memory.enabled"
    static let memoryAlertThreshold = "settings.alerts.memory.threshold"
    static let diskAlertEnabled = "settings.alerts.disk.enabled"
    static let diskAlertUnit = "settings.alerts.disk.unit"
    static let diskAlertPercent = "settings.alerts.disk.percent"
    static let diskAlertGB = "settings.alerts.disk.gb"

    // 通用设置
    static let launchAtLogin = "settings.general.launchAtLogin"
}

/// 默认值单点定义（产品要求：告警默认全部关闭）。
enum SettingsDefaults {
    static let compactMode = false
    static let refreshTierRaw = 1 // 中档 2s
    static let showPECores = false
    static let trendDurationSeconds = 180 // 3 分钟（可配 120~300）
    static let followSystemTheme = true
    static let memoryThresholdPercent = 85
    static let memoryThresholdBehaviorRaw = "notifyOnly"
    static let alertsMasterEnabled = false
    static let cpuAlertEnabled = false
    static let cpuAlertThreshold = 90.0
    static let temperatureAlertEnabled = false
    static let temperatureAlertThreshold = 90.0
    static let memoryAlertEnabled = false
    static let memoryAlertThreshold = 85.0
    static let diskAlertEnabled = false
    static let diskAlertPercent = 10
    static let diskAlertGB = 20
    static let launchAtLogin = false
}
