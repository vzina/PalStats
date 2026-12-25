import Foundation
import Darwin

struct TrafficTotals: Codable, Equatable {
    var download: UInt64 = 0
    var upload: UInt64 = 0
    static let zero = TrafficTotals()
}

/// 采样队列独占。只存本地自然日与增量，不存网卡、地址或开机累计计数器。
final class NetworkSampler {
    private struct Day: Codable {
        let start: Date
        var totals: TrafficTotals
    }
    private static let storageKey = "monitor.traffic.daily.v1"
    private let defaults: UserDefaults?
    private let calendar: Calendar
    private var day: Day
    private var lastSave: Date
    private var dirty = false
    private var baseline = CounterBaseline<String>()
    var today: TrafficTotals { day.totals }

    // swift test 和命令行工具不应修改用户的正式统计域。
    convenience init() {
        self.init(defaults: Bundle.main.bundleURL.pathExtension == "app" && NSClassFromString("XCTestCase") == nil ? .standard : nil)
    }

    init(defaults: UserDefaults?, calendar: Calendar = .autoupdatingCurrent, now: Date = Date()) {
        self.defaults = defaults
        self.calendar = calendar
        lastSave = now
        let start = calendar.startOfDay(for: now)
        if let data = defaults?.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(Day.self, from: data), saved.start == start {
            day = saved
        } else {
            day = Day(start: start, totals: .zero)
        }
    }

    func flush() {
        guard dirty, let defaults, let data = try? JSONEncoder().encode(day) else { return }
        defaults.set(data, forKey: Self.storageKey)
        dirty = false
    }

    func reset() {
        baseline.reset()
        flush()
    }

    func sample(now: Date = Date()) -> NetworkRate? {
        sample(now: now, counters: Self.cumulativeCounters())
    }

    func sample(now: Date, counters: [String: ByteCounters]?) -> NetworkRate? {
        let start = calendar.startOfDay(for: now)
        if day.start != start {
            // 不把跨日的整段差额记到新的一天；宁可少记这一个采样区间。
            day = Day(start: start, totals: .zero)
            baseline.reset()
            lastSave = now
            dirty = true
            flush()
        }
        defer {
            if now.timeIntervalSince(lastSave) >= 60 || now < lastSave {
                flush()
                lastSave = now
            }
        }
        guard let delta = baseline.advance(counters, at: now) else { return nil }
        if delta.bytes.input > 0 || delta.bytes.output > 0 {
            day.totals.download = ByteCounters.sum(day.totals.download, delta.bytes.input)
            day.totals.upload = ByteCounters.sum(day.totals.upload, delta.bytes.output)
            dirty = true
        }
        return NetworkRate(rxBytesPerSec: Double(delta.bytes.input) / delta.seconds,
                           txBytesPerSec: Double(delta.bytes.output) / delta.seconds)
    }

    /// 按物理链路口径排除常见 VPN 隧道、虚拟桥和本地协作接口，不叠加封装前后两份流量。
    static func includes(_ name: String) -> Bool {
        !name.isEmpty && !["lo", "utun", "tun", "tap", "ipsec", "ppp", "gif", "stf", "bridge", "vmenet", "vmnet", "awdl", "llw", "anpi", "ap", "wg", "vlan", "bond"].contains { name.hasPrefix($0) }
    }

    // getifaddrs 的 if_data 在 Darwin 上仍是 32 位。NET_RT_IFLIST2 返回 if_data64。
    private static func cumulativeCounters() -> [String: ByteCounters]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = Data(count: size)
        let result = bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            sysctl(&mib, 6, raw.baseAddress, &size, nil, 0)
        }
        guard result == 0, size <= bytes.count else { return nil }
        return bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [String: ByteCounters]? in
            var devices: [String: ByteCounters] = [:]
            var offset = 0
            var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
            while offset < size {
                guard size - offset >= 4 else { return nil }
                let length = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, length <= size - offset else { return nil }
                defer { offset += length }
                guard raw[offset + 3] == UInt8(RTM_IFINFO2) else { continue }
                guard length >= MemoryLayout<if_msghdr2>.size else { return nil }
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard header.ifm_flags & IFF_UP != 0, header.ifm_flags & IFF_LOOPBACK == 0,
                      if_indextoname(UInt32(header.ifm_index), &name) != nil else { continue }
                let interface = String(cString: name)
                guard includes(interface) else { continue }
                devices["\(header.ifm_index):\(interface)"] = ByteCounters(input: header.ifm_data.ifi_ibytes,
                                                                       output: header.ifm_data.ifi_obytes)
            }
            return devices
        }
    }
}
