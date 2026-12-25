import AppKit

enum DiskStyle: String, CaseIterable {
    case speed, free, percent, pie, pieFree, ring
    var title: String {
        switch self {
        case .speed: return L("读写速度", "Read/Write Speed")
        case .free: return L("剩余空间", "Free Space")
        case .percent: return L("已用百分比", "Percent Used")
        case .pie: return L("容量饼图", "Usage Pie Chart")
        case .pieFree: return L("饼图 + 剩余空间", "Pie Chart + Free Space")
        case .ring: return L("容量圆环", "Usage Ring")
        }
    }
}

extension DiskSpace.Level {
    var title: String {
        switch self {
        case .normal: return L("正常", "Normal")
        case .caution: return L("注意", "Caution")
        case .low: return L("紧张", "Low")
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
