// 指标快照数据结构（纯数据层，无 UI 依赖、无 AppKit/SwiftUI import）。
//
// 设计：MonitorEngine 每次采样产出一份完整快照，UI 层（菜单栏/面板/告警）只消费快照，
// 不直接触碰系统 API——采样与渲染彻底解耦。
import Foundation

// MARK: - CPU

/// 单个逻辑核的时间占比（0...1），空闲部分留白。
struct CoreLoad {
    let cluster: CPUCluster?
    let user: Double
    let system: Double
}

/// CPU 负载。overallPercent 恒有值（采样成功时）；
/// P/E 集群数据仅 Apple Silicon 且核数校验通过时非 nil（Intel 自动回退总负载）。
struct CPULoad {
    let overallPercent: Double       // 0...100
    let pClusterPercent: Double?     // 大核集群（Apple Silicon）
    let eClusterPercent: Double?     // 小核集群（Apple Silicon）
    let coreCount: Int
    let pCoreCount: Int?
    let eCoreCount: Int?
    var cores: [CoreLoad] = []
    var userPercent: Double = 0
    var systemPercent: Double = 0
}

// MARK: - 内存

/// 物理内存估算；进程共享页不能直接按进程相加。
struct MemoryUsage {
    let totalBytes: UInt64
    let appBytes: UInt64         // App 与其他未压缩占用估算
    let wiredBytes: UInt64       // 固连页
    let compressedBytes: UInt64  // 压缩器占用
    let cachedBytes: UInt64      // 文件支持页近似
    let freeBytes: UInt64
    let swapUsedBytes: UInt64
    let swapTotalBytes: UInt64

    /// 已用百分比（≈ (App + Wired + Compressed) / 总量，接近活动监视器"已用内存"口径）
    var usedPercent: Double {
        let used = Double(appBytes) + Double(wiredBytes) + Double(compressedBytes)
        return totalBytes > 0 ? min(100, used / Double(totalBytes) * 100) : 0
    }
}

// MARK: - 网络 / 磁盘

/// 网络上下行速率（字节/秒，差分计算）
struct NetworkRate {
    let rxBytesPerSec: Double
    let txBytesPerSec: Double
}

/// 磁盘读写速率（字节/秒，差分计算）
struct DiskRate {
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
}

// MARK: - 传感器 / 电池

/// 单条传感器读数（温度 °C 或风扇转速 RPM）
struct SensorReading {
    let label: String
    let value: Double
    let unit: String
}

/// 传感器组。isEmpty 时 UI 必须整体隐藏温度/风扇区块（降级策略，不占位）。
struct SensorGroup {
    let temperatures: [SensorReading]
    let fans: [SensorReading]
    // 引擎多个 tick 可能共享同一份 Helper 读数。
    let sampledAt = Date()
    var cpuTemperature: SensorReading? { temperatures.first { $0.label == "CPU" } }
    var fastestFan: SensorReading? { fans.max { $0.value < $1.value } }
    var isEmpty: Bool { temperatures.isEmpty && fans.isEmpty }
}

/// 电池信息（台式机无电池服务 → nil → UI 隐藏）
struct BatteryInfo {
    let percent: Int            // 0...100
    let isCharging: Bool
    let cycleCount: Int?        // 循环次数（读不到为 nil）
    let healthPercent: Int?
    var externalPower: Bool = false
    var remainingMinutes: Int? = nil
}

// MARK: - 快照

/// 一次采样的全量指标。各字段可选：对应采样失败/能力缺失时为 nil，UI 静默隐藏该项。
struct MetricSnapshot {
    let timestamp: Date
    let cpu: CPULoad?
    let memory: MemoryUsage?
    let network: NetworkRate?
    let disk: DiskRate?
    var sensors: SensorGroup
    let battery: BatteryInfo?
    var diskSpace: DiskSpace? = nil
    var diskAlertDue = true
    var memoryPressure: MemoryPressureLevel? = nil
    var traffic: TrafficTotals = .zero
    // UI 可复用最近一次读数，但缓存不能伪装成新的历史点。
    var reusedSamples: Set<MetricID> = []

    static var empty: MetricSnapshot {
        MetricSnapshot(
            timestamp: Date(),
            cpu: nil, memory: nil, network: nil, disk: nil,
            sensors: SensorGroup(temperatures: [], fans: []),
            battery: nil)
    }
}
