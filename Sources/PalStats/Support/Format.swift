// 格式化工具：字节/速率的统一显示口径（菜单栏与图表共用，保证视觉一致）。
import Foundation

enum Format {
    static func diskBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .decimal)
    }

    static func window(_ seconds: Int) -> String {
        let minutes = "\(seconds / 60) \(L("分钟", "min"))"
        return seconds % 60 == 0 ? minutes : "\(minutes) \(seconds % 60) \(L("秒", "sec"))"
    }

    /// 速率短格式（菜单栏用）："950B" / "1.2M" / "340K"
    static func rateShort(_ bytesPerSec: Double) -> String {
        let units = ["B", "K", "M", "G"]
        var value = max(0, bytesPerSec)
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        if index == 0 { return "\(Int(value))B" }
        return value >= 100 ? String(format: "%.0f%@", value, units[index])
                            : String(format: "%.1f%@", value, units[index])
    }

    /// 速率完整格式（图表用）："950 B/s" / "1.2 MB/s"
    static func bytesPerSecond(_ bytesPerSec: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var value = max(0, bytesPerSec)
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        if index == 0 { return "\(Int(value)) B/s" }
        return String(format: "%.1f %@", value, units[index])
    }

    /// 字节容量："512 B" / "1.5 GB"
    static func bytes(_ byteCount: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(byteCount)
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        if index == 0 { return "\(byteCount) B" }
        return String(format: "%.1f %@", value, units[index])
    }

    /// 百分比："12%" / "45.3%"
    static func percent(_ value: Double) -> String {
        value >= 100 ? "100%" : String(format: value >= 10 ? "%.0f%%" : "%.1f%%", value)
    }
}
