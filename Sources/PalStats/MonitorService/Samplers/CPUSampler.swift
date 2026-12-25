import Foundation
import IOKit

/// 只在首次采样时读取硬件拓扑，不根据 P/E 核数猜测逻辑编号顺序。
enum CPUCluster: UInt8 {
    case performance = 80 // P
    case efficiency = 69  // E

    static func topology(count: Int) -> [CPUCluster]? {
        #if arch(arm64)
        // 设备树属性并非稳定的公开契约。缺失、权限受限或出现未知类型时只显示未分组数据。
        let root = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(root, "IODeviceTree", &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var ids: [Int: CPUCluster] = [:]
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue()
            }
            guard let number = property("logical-cpu-id") as? NSNumber else { continue }
            let id = number.intValue
            guard (0..<count).contains(id), ids[id] == nil,
                  let bytes = property("cluster-type") as? Data, !bytes.isEmpty,
                  let cluster = CPUCluster(rawValue: bytes[bytes.startIndex]) else { return nil }
            ids[id] = cluster
        }
        func coreCount(_ level: Int) -> Int? {
            var value: Int32 = 0
            var size = MemoryLayout<Int32>.size
            guard sysctlbyname("hw.perflevel\(level).logicalcpu", &value, &size, nil, 0) == 0 else { return nil }
            return Int(value)
        }
        let map = (0..<count).compactMap { ids[$0] }
        let p = map.filter { $0 == .performance }.count
        guard map.count == count, p > 0, p < count,
              p == coreCount(0), count - p == coreCount(1) else { return nil }
        return map
        #else
        return nil
        #endif
    }
}

final class CPUSampler {
    private var previousTicks: [Int32]?
    private var topology: [CPUCluster]?

    func reset() { previousTicks = nil }

    func sample() -> CPULoad? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var length: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &length)
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(length) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        guard cpuCount > 0, Int(length) == Int(cpuCount) * Int(CPU_STATE_MAX) else { return nil }
        let ticks = Array(UnsafeBufferPointer(start: info, count: Int(length)))
        defer { previousTicks = ticks }
        guard let previousTicks, previousTicks.count == ticks.count else {
            topology = CPUCluster.topology(count: Int(cpuCount))
            return nil
        }
        return Self.load(previous: previousTicks, current: ticks, topology: topology)
    }

    static func load(previous: [Int32], current: [Int32], topology: [CPUCluster]?) -> CPULoad? {
        let stride = Int(CPU_STATE_MAX)
        guard previous.count == current.count, current.count % stride == 0 else { return nil }
        let count = current.count / stride
        let map = topology?.count == count ? topology : nil
        var cores: [CoreLoad] = []
        cores.reserveCapacity(count)
        var user = 0.0, system = 0.0, total = 0.0
        var pBusy = 0.0, pTotal = 0.0, eBusy = 0.0, eTotal = 0.0
        var pCount = 0
        for id in 0..<count {
            // Mach 导入为有符号整数，但实际 tick 是循环递增的 32 位无符号计数器。
            func delta(_ state: Int32) -> Double {
                let i = id * stride + Int(state)
                return Double(UInt32(bitPattern: current[i]) &- UInt32(bitPattern: previous[i]))
            }
            let u = delta(CPU_STATE_USER) + delta(CPU_STATE_NICE)
            let s = delta(CPU_STATE_SYSTEM)
            let all = u + s + delta(CPU_STATE_IDLE)
            user += u
            system += s
            total += all
            let cluster = map?[id]
            cores.append(CoreLoad(cluster: cluster, user: all > 0 ? u / all : 0, system: all > 0 ? s / all : 0))
            switch cluster {
            case .performance: pCount += 1; pBusy += u + s; pTotal += all
            case .efficiency: eBusy += u + s; eTotal += all
            case nil: break
            }
        }
        guard total > 0 else { return nil }
        return CPULoad(overallPercent: (user + system) / total * 100,
                       pClusterPercent: pTotal > 0 ? pBusy / pTotal * 100 : nil,
                       eClusterPercent: eTotal > 0 ? eBusy / eTotal * 100 : nil,
                       coreCount: count, pCoreCount: map == nil ? nil : pCount,
                       eCoreCount: map == nil ? nil : count - pCount,
                       cores: cores, userPercent: user / total * 100, systemPercent: system / total * 100)
    }
}
