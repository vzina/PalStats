// 内存采样器：vm_statistics64 + vm.swapusage（系统公开 API）。
//
// 物理内存分类统一交给 MemoryInfoReader，面板与菜单栏共享快照。
// - swap 通过 sysctl `vm.swapusage` 读取（xsw_usage 结构）
import Foundation

final class MemorySampler {

    func sample() -> MemoryUsage? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.stride)

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let total = ProcessInfo.processInfo.physicalMemory
        guard total > 0 else { return nil }

        // swap 使用情况（读取失败时置 0，不影响主内存数据——降级容错）
        var swapUsed: UInt64 = 0
        var swapTotal: UInt64 = 0
        var usage = xsw_usage()
        var usageSize = MemoryLayout<xsw_usage>.stride
        if sysctlbyname("vm.swapusage", &usage, &usageSize, nil, 0) == 0 {
            swapUsed = usage.xsu_used
            swapTotal = usage.xsu_total
        }

        return MemoryInfoReader.usage(stats: stats, page: UInt64(vm_kernel_page_size), total: total,
                                      swapUsed: swapUsed, swapTotal: swapTotal)
    }
}
