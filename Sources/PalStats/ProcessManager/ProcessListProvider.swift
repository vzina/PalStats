// 每个常规应用实例一行，汇总可读的同用户子进程；退出目标仍然只取主进程。
//
// 口径说明（诚实标注）：
// - 内存为各进程 phys_footprint 之和，不等同于去重后的物理内存；
// - CPU% = rusage user+system 时间差分 / 墙钟差分 × 100（多核进程可超 100%，与活动监视器一致）；
//   首次读取无差分基准 → cpuPercent 为 nil，UI 显示"—"。
//
// 仅在面板可见时按需刷新，不进常驻采样循环。
// 容错：单个进程读取失败（刚退出/权限）静默跳过，不报错。
import Foundation
import Darwin
import AppKit

/// 单个进程条目（面板进程列表数据源）
struct ProcessItem: Identifiable, Hashable {
    let pid: pid_t
    let name: String
    let executablePath: String?
    let memoryBytes: UInt64
    let cpuPercent: Double?   // nil = 暂无差分基准
    var launchDate: Date? = nil
    var childCount = 0
    var startTicks: UInt64 = 0
    // 列表与选中项只绑定应用实例，不能绑定会随采样变化的 CPU / 内存值。
    struct ID: Hashable {
        let pid: pid_t
        let launchDate: Date?
        let executablePath: String?
        let startTicks: UInt64
    }
    var id: ID { ID(pid: pid, launchDate: launchDate, executablePath: executablePath, startTicks: startTicks) }
}

/// 一次打开对应一个采样会话。串行访问基准，关闭后不复用上次 CPU 累计值。
actor ProcessScanSession {
    private let scan: () -> [ProcessItem]

    init(scan: @escaping () -> [ProcessItem] = ProcessListProvider().scan) {
        self.scan = scan
    }

    func read() -> [ProcessItem] {
        guard !Task.isCancelled else { return [] }
        return scan()
    }
}

final class ProcessListProvider {

    enum SortOrder: Hashable {
        case name, cpu, memory

        func ranked(_ items: [ProcessItem], ascending: Bool, limit: Int = 100) -> [ProcessItem] {
            let sorted = items.sorted { a, b in
                switch self {
                case .name:
                    let order = a.name.localizedStandardCompare(b.name)
                    if order != .orderedSame { return order == (ascending ? .orderedAscending : .orderedDescending) }
                case .cpu:
                    // 缺测值不等同于空闲，升序和降序都置底。
                    if let x = a.cpuPercent, let y = b.cpuPercent {
                        if x != y { return ascending ? x < y : x > y }
                    } else if (a.cpuPercent == nil) != (b.cpuPercent == nil) {
                        return a.cpuPercent != nil
                    }
                case .memory:
                    if a.memoryBytes != b.memoryBytes {
                        return ascending ? a.memoryBytes < b.memoryBytes : a.memoryBytes > b.memoryBytes
                    }
                }
                return a.pid < b.pid
            }
            return Array(sorted.prefix(max(0, limit)))
        }
    }

    /// 进程重启后即使 PID 复用也要重新建立基准。
    private var previousCpu: [pid_t: (ticks: UInt64, start: UInt64, time: UInt64, owner: pid_t)] = [:]

    /// 排序只针对可读取的主进程。
    func refresh(sortBy: SortOrder, limit: Int = 100) -> [ProcessItem] {
        sortBy.ranked(scan(), ascending: sortBy == .name, limit: limit)
    }

    func scan() -> [ProcessItem] {
        let applications = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier > 1
        }
        let roots = Set(applications.map(\.processIdentifier))
        let tree = ApplicationTree(roots: roots, parents: ApplicationTree.currentUserParents())
        var items: [ProcessItem] = []
        var next = previousCpu
        next.removeAll(keepingCapacity: true)
        func read(_ pid: pid_t, owner: pid_t) -> ApplicationTree.Usage? {
            guard !Task.isCancelled else { return nil }
            var info = rusage_info_current()
            // proc_pid_rusage 形参为 rusage_info_t?（指针重解释后传入）；
            // 读取失败静默跳过——降级容错，不假设一定成功。
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, $0)
                }
            }
            guard result == 0 else { return nil }

            // rusage 的 CPU 时间与 mach_absolute_time 使用相同的 Mach 时间单位。
            let now = mach_absolute_time()
            let busy = info.ri_user_time &+ info.ri_system_time
            var cpuPercent: Double?
            if let previous = previousCpu[pid], previous.start == info.ri_proc_start_abstime, previous.owner == owner,
               busy >= previous.ticks, now > previous.time {
                cpuPercent = Double(busy - previous.ticks) / Double(now - previous.time) * 100
            }
            next[pid] = (busy, info.ri_proc_start_abstime, now, owner)
            return .init(memory: info.ri_phys_footprint, cpu: cpuPercent, started: info.ri_proc_start_abstime)
        }
        var seen = Set<pid_t>()
        for app in applications {
            guard !Task.isCancelled else { return [] }
            let pid = app.processIdentifier
            guard let url = app.executableURL, seen.insert(pid).inserted,
                  let usage = tree.total(for: pid, read: { read($0, owner: pid) }), !app.isTerminated else { continue }
            items.append(ProcessItem(
                pid: pid,
                name: app.localizedName ?? url.lastPathComponent,
                executablePath: url.path,
                memoryBytes: usage.memory,
                cpuPercent: usage.cpu, launchDate: app.launchDate, childCount: usage.children,
                startTicks: usage.started))
        }
        previousCpu = next
        return items
    }

}
