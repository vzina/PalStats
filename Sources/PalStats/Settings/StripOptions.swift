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
        case .download: return "下载"
        case .upload: return "上传"
        case .read: return "读取"
        case .write: return "写入"
        case .temperature: return "温度"
        case .fan: return "风扇"
        case .performance: return "性能核"
        case .efficiency: return "能效核"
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
