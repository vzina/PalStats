import AppKit

enum DiskStyle: String, CaseIterable {
    case speed, free, percent, pie, pieFree, ring
    var title: String {
        switch self {
        case .speed: return "读写速度"
        case .free: return "剩余空间"
        case .percent: return "已用百分比"
        case .pie: return "容量饼图"
        case .pieFree: return "饼图 + 剩余空间"
        case .ring: return "容量圆环"
        }
    }
}

extension DiskSpace.Level {
    var title: String {
        switch self {
        case .normal: return "正常"
        case .caution: return "注意"
        case .low: return "紧张"
        }
    }
    var key: String { "diskSpace." + rawValue }
    var color: NSColor {
        switch self {
        case .normal: return MemoryPie.colors[1]
        case .caution: return MemoryPie.colors[2]
        case .low: return MemoryPie.colors[3]
        }
    }
}
