// 告警状态 → 菜单栏图标/文字着色桥接。
//
// 只标红越限指标，避免误认为其他饼图也在告警。

enum IconStateBridge {

    static func active(_ metric: MetricID, in state: AlertState) -> Bool {
        switch metric {
        case .cpu: return state.cpuActive
        case .memory: return state.memoryActive
        case .temperature: return state.temperatureActive
        case .disk: return state.diskActive
        default: return false
        }
    }
}
