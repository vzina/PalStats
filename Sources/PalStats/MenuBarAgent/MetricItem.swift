// 菜单栏指标标识：开关与拖拽排序的数据模型。
//
// 说明：
// - temperature / fan 为「可选能力」：依赖 SharedHelper（SMC 私有接口），
//   Helper 缺失或读取失败时对应项自动隐藏（用户确认的降级策略），
//   因此默认不启用，且 UI 上标注"需要 Helper"。
import Foundation

enum MetricID: String, CaseIterable, Codable, Identifiable, Hashable {
    case cpu
    case memory
    case network
    case disk
    case temperature
    case fan
    case cores

    var id: String { rawValue }

    /// 设置页/菜单栏显示名
    var displayName: String {
        switch self {
        case .cpu: return L("CPU 总负载", "CPU Load")
        case .cores: return L("P/E 核负载", "P/E Core Load")
        case .memory: return L("内存", "Memory")
        case .network: return L("网络", "Network")
        case .disk: return L("磁盘", "Disk")
        case .temperature: return L("CPU 温度", "CPU Temp")
        case .fan: return L("风扇", "Fan")
        }
    }

    /// 是否依赖 SharedHelper（传感器类指标）
    var requiresHelper: Bool {
        self == .temperature || self == .fan
    }
}
