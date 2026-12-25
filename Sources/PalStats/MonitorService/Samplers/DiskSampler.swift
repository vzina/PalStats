// 磁盘速率采样器：IOBlockStorageDriver "Statistics" 累计读写字节差分（IOKit 公开接口）。
//
// 限制：
// - 统计口径为块存储驱动层（NVMe/SATA 等），APFS 容器聚合层不重复计数；
// - 读取失败返回 nil，UI 对应项静默隐藏。
import Foundation
import IOKit

final class DiskSampler {

    private var previous: (read: UInt64, write: UInt64, time: Date)?

    /// 采集一次磁盘速率；首次采样（无差分基准）或读取失败返回 nil
    func sample(now: Date = Date()) -> DiskRate? {
        guard let current = Self.cumulativeCounters() else { return nil }
        defer { previous = (current.read, current.write, now) }
        guard let previous else { return nil }
        let dt = now.timeIntervalSince(previous.time)
        guard dt > 0.001 else { return nil }
        return DiskRate(
            readBytesPerSec: Double(current.read &- previous.read) / dt,
            writeBytesPerSec: Double(current.write &- previous.write) / dt)
    }

    private static func cumulativeCounters() -> (read: UInt64, write: UInt64)? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOBlockStorageDriver")
        // kIOMainPortDefault：macOS 12+ 可用（替代已废弃的 kIOMasterPortDefault）；最低支持 13，安全。
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var read: UInt64 = 0
        var write: UInt64 = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            // 所有权规则：IOIteratorNext 返回 +1，使用完毕必须 IOObjectRelease
            if let property = IORegistryEntryCreateCFProperty(
                service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
               let stats = property as? [String: Any],
               let readNumber = stats["Bytes (Read)"] as? NSNumber,
               let writeNumber = stats["Bytes (Write)"] as? NSNumber {
                read &+= readNumber.uint64Value
                write &+= writeNumber.uint64Value
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return (read, write)
    }
}
