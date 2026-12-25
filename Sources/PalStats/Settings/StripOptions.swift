import AppKit

struct StripOptions: Codable {
    enum Layout: String, Codable { case single, stacked, custom }
    var layout: Layout = .stacked
    var inlineGroups: Set<String> = []
    var monospaced = true
    var fixedWidth = true
    var monochrome = false

    func stacks(_ metric: MetricID) -> Bool {
        // 旧版把 P/E 排列保存在 CPU 键下。
        if metric == .cores { return stacks(.cpu) }
        let key = metric == .fan ? MetricID.temperature.rawValue : metric.rawValue
        return layout == .stacked || (layout == .custom && !inlineGroups.contains(key))
    }
}

enum StripMarker: String {
    case download, upload, read, write, temperature, fan, performance, efficiency
    var title: String {
        switch self {
        case .download: return L("下载", "Download")
        case .upload: return L("上传", "Upload")
        case .read: return L("读取", "Read")
        case .write: return L("写入", "Write")
        case .temperature: return L("温度", "Temperature")
        case .fan: return L("风扇", "Fan")
        case .performance: return L("性能核", "Performance")
        case .efficiency: return L("能效核", "Efficiency")
        }
    }
    var color: NSColor {
        switch self {
        case .performance: return .systemIndigo
        case .efficiency: return .systemTeal
        case .download: return MemoryPie.colors[1]
        case .upload: return .systemOrange
        case .read: return MemoryPie.colors[0]
        case .write: return .systemPurple
        case .temperature: return MemoryPie.colors[3]
        case .fan: return .systemCyan
        }
    }
    static func markers(for metric: MetricID) -> [Self] {
        switch metric {
        case .network: return [.download, .upload]
        case .disk: return [.read, .write]
        case .temperature: return [.temperature]
        case .fan: return [.fan]
        case .cores: return [.performance, .efficiency]
        case .cpu, .memory: return []
        }
    }
}
