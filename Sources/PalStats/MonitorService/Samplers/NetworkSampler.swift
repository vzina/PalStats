// 网络速率采样器：getifaddrs 累计字节差分（系统公开 API）。
//
// 说明与限制：
// - 仅统计 up 状态的非 loopback 接口；
// - if_data 字段在 64 位平台为 UInt（u_long），统一转 UInt64 累加；
// - 不做 per-app 网络统计（需要私有 API / Endpoint Security，超出产品边界，明确不做）。
import Foundation

final class NetworkSampler {

    private var previous: (rx: UInt64, tx: UInt64, time: Date)?

    /// 采集一次网络速率；首次采样（无差分基准）或读取失败返回 nil
    func sample(now: Date = Date()) -> NetworkRate? {
        guard let current = Self.cumulativeCounters() else { return nil }
        defer { previous = (current.rx, current.tx, now) }
        guard let previous else { return nil }
        let dt = now.timeIntervalSince(previous.time)
        guard dt > 0.001 else { return nil }
        return NetworkRate(
            rxBytesPerSec: Double(current.rx &- previous.rx) / dt,
            txBytesPerSec: Double(current.tx &- previous.tx) / dt)
    }

    /// 汇总所有 up 的非 loopback 接口累计收发字节
    private static func cumulativeCounters() -> (rx: UInt64, tx: UInt64)? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }

        var rx: UInt64 = 0
        var tx: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let ifa = current.pointee
            // ifa_name 导入为非 Optional 指针，String(cString:) 直接得到 String
            let name = String(cString: ifa.ifa_name)
            if !name.hasPrefix("lo"),
               let addr = ifa.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let data = ifa.ifa_data,
               ifa.ifa_flags & UInt32(IFF_UP) != 0 {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                rx &+= UInt64(d.ifi_ibytes)
                tx &+= UInt64(d.ifi_obytes)
            }
            cursor = ifa.ifa_next
        }
        return (rx, tx)
    }
}
