import Foundation

struct DiskSpace: Equatable {
    enum Level: String, CaseIterable { case normal, caution, low }
    let total: Int64
    let available: Int64
    // 同一容量可能连续多次被读到；缓存复用保留标识，数值相等不受采样时间影响。
    fileprivate(set) var sampleID = UUID()
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.total == rhs.total && lhs.available == rhs.available
    }
    var used: Int64 { total - available }
    var usedPercent: Double { 100 * Double(used) / Double(total) }
    var level: Level {
        let fraction = Double(available) / Double(total)
        return fraction < 0.10 ? .low : (fraction <= 0.20 ? .caution : .normal)
    }

    init?(total: Int64, available: Int64) {
        guard total > 0, available >= 0, available <= total else { return nil }
        self.total = total
        self.available = available
    }
}

/// 仅在引擎的串行采样队列上使用。失败也限频，避免权限不足时频繁重试。
final class DiskSpaceSampler {
    private let read: () -> DiskSpace?
    private var lastRead: Date?
    private var cached: DiskSpace?

    init(read: @escaping () -> DiskSpace? = DiskSpaceSampler.systemVolume) {
        self.read = read
    }

    func sample(now: Date, opening: Bool = false) -> DiskSpace? {
        if let lastRead {
            let age = now.timeIntervalSince(lastRead)
            if age >= 0 && age < (opening ? 10 : 60) { return cached }
        }
        lastRead = now
        cached = read()
        cached?.sampleID = UUID()
        return cached
    }

    private static func systemVolume() -> DiskSpace? {
        // macOS 13+ 启动盘的可写数据卷；APFS 共享空间只读一次，不累加各卷。
        // 使用当前可用容量，不预先算入可清除文件，可能与 Finder 的估算不同。
        let url = URL(fileURLWithPath: "/System/Volumes/Data", isDirectory: true)
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
              let total = values.volumeTotalCapacity, let free = values.volumeAvailableCapacity else { return nil }
        return DiskSpace(total: Int64(total), available: Int64(free))
    }
}
