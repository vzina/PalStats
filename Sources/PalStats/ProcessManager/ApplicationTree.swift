import Darwin

/// 只沿父子关系归属，不按名称、路径前缀或相同开发者推断。
struct ApplicationTree {
    struct Usage {
        var memory: UInt64
        var cpu: Double?
        let started: UInt64
        var children = 0
    }

    private var children: [pid_t: [pid_t]] = [:]

    init(roots: Set<pid_t>, parents: [pid_t: pid_t]) {
        // 所有应用根都断开上游边，因此每棵树互斥，环或孤儿无法进入任何根。
        for (pid, parent) in parents where parent > 1 && pid > 1 && !roots.contains(pid) {
            children[parent, default: []].append(pid)
        }
    }

    func total(for root: pid_t, read: (pid_t) -> Usage?) -> Usage? {
        guard var result = read(root) else { return nil }
        var stack = [(root, result.started)]
        while let (pid, started) = stack.popLast() {
            guard let descendants = children[pid] else { continue }
            for child in descendants {
                // 读取失败或父进程编号已复用，无法确认归属就跳过该分支。
                guard let usage = read(child), usage.started >= started else { continue }
                result.memory += usage.memory
                if let cpu = usage.cpu { result.cpu = (result.cpu ?? 0) + cpu }
                result.children += 1
                stack.append((child, usage.started))
            }
        }
        return result
    }

    /// 每次面板刷新仅抓一份当前用户进程表。系统或沙盒拒绝访问时退回主进程。
    static func currentUserParents() -> [pid_t: pid_t] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var records = Array(repeating: kinfo_proc(), count: size / stride + 32)
        size = records.count * stride
        let result = records.withUnsafeMutableBytes { sysctl(&mib, 4, $0.baseAddress, &size, nil, 0) }
        guard result == 0 else { return [:] }
        var parents: [pid_t: pid_t] = [:]
        for i in 0..<(size / stride) where records[i].kp_eproc.e_ppid > 1 {
            parents[records[i].kp_proc.p_pid] = records[i].kp_eproc.e_ppid
        }
        return parents
    }
}
