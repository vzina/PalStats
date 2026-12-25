// 磁盘速率采样器：IOBlockStorageDriver "Statistics" 累计读写字节差分（IOKit 公开接口）。
//
// 限制：
// - 统计口径为块存储驱动层（NVMe/SATA 等），APFS 容器聚合层不重复计数；
// - 读取失败返回 nil，UI 对应项静默隐藏。
import Foundation
import IOKit

final class DiskSampler {

    private var baseline = CounterBaseline<UInt64>()

    func reset() { baseline.reset() }

    /// 采集一次磁盘速率；首次采样（无差分基准）或读取失败返回 nil
    func sample(now: Date = Date()) -> DiskRate? {
        sample(now: now, counters: Self.cumulativeCounters())
    }

    func sample(now: Date, counters: [UInt64: ByteCounters]?) -> DiskRate? {
        guard let delta = baseline.advance(counters, at: now) else { return nil }
        return DiskRate(readBytesPerSec: Double(delta.bytes.input) / delta.seconds,
                        writeBytesPerSec: Double(delta.bytes.output) / delta.seconds)
    }

    private static func cumulativeCounters() -> [UInt64: ByteCounters]? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOBlockStorageDriver")
        // kIOMainPortDefault：macOS 12+ 可用（替代已废弃的 kIOMasterPortDefault）；最低支持 13，安全。
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var devices: [UInt64: ByteCounters] = [:]
        var service = IOIteratorNext(iterator)
        while service != 0 {
            // 所有权规则：IOIteratorNext 返回 +1，使用完毕必须 IOObjectRelease
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
               let property = IORegistryEntryCreateCFProperty(
                service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
               let stats = property as? [String: Any],
               let readNumber = stats["Bytes (Read)"] as? NSNumber,
               let writeNumber = stats["Bytes (Write)"] as? NSNumber,
               readNumber.doubleValue >= 0, writeNumber.doubleValue >= 0 {
                devices[id] = ByteCounters(input: readNumber.uint64Value, output: writeNumber.uint64Value)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return devices.isEmpty ? nil : devices
    }
}
