import Foundation

/// 四个分区互斥，磁盘上的交换空间不参与物理内存分配。
struct MemoryBreakdown: Equatable {
    let free: UInt64
    let cache: UInt64
    let applications: UInt64
    let wired: UInt64
    var bytes: [UInt64] { [free, cache, applications, wired] }

    init(_ memory: MemoryUsage) {
        // 使用逐项扣减而非无符号累加，系统计数短暂不一致时也不溢出。
        wired = min(memory.wiredBytes, memory.totalBytes)
        let pageable = memory.totalBytes - wired
        let compressed = min(memory.compressedBytes, pageable)
        free = min(memory.freeBytes, pageable - compressed)
        cache = min(memory.cachedBytes, pageable - compressed - free)
        applications = pageable - free - cache
    }
}

enum MemoryInfoReader {
    static func usage(stats: vm_statistics64, page: UInt64, total: UInt64,
                      swapUsed: UInt64, swapTotal: UInt64) -> MemoryUsage {
        // free_count 包含 speculative；预读文件页留在 external_page_count 一侧。
        // 不再叠加 purgeable_count，它与物理页分类可能交叉。
        let free = UInt64(stats.free_count - min(stats.free_count, stats.speculative_count)) * page
        let cache = UInt64(stats.external_page_count) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        let remaining = [wired, compressed, free, cache].reduce(total) { $0 - min($0, $1) }
        return MemoryUsage(totalBytes: total, appBytes: remaining, wiredBytes: wired,
                           compressedBytes: compressed, cachedBytes: cache, freeBytes: free,
                           swapUsedBytes: swapUsed, swapTotalBytes: swapTotal)
    }
}
