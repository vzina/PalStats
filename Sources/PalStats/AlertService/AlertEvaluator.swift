// 告警评估器：阈值判断 + 防抖（连续 N 次越限才触发，跌破滞回带才恢复）。
//
// 设计：
// - 纯函数式评估：阈值以参数传入（nil = 该指标告警关闭），不依赖 AppSettings 单例，
//   便于单元测试与「迭代告警」时扩展更多指标；
// - 防抖：避免指标在阈值附近波动时告警闪烁/通知刷屏；
// - 滞回：恢复需跌破「阈值 - 2 个百分点」，与触发条件错开；
// - 产品要求：告警默认全部关闭（由调用方传 nil 实现），不做阻塞弹窗。
import Foundation

/// 当前告警状态（驱动菜单栏图标着色）
struct AlertState: Equatable {
    var cpuActive = false
    var memoryActive = false
    var temperatureActive = false
    var anyActive: Bool { cpuActive || memoryActive || temperatureActive }
}

final class AlertEvaluator {

    /// 连续越限采样数达到该值 → 触发告警（防抖）
    static let triggerSamples = 3
    /// 连续低于滞回带采样数达到该值 → 恢复（防抖）
    static let recoverSamples = 3
    /// 恢复滞回：跌破 阈值-2 才认定恢复，避免临界闪烁
    static let recoverHysteresis = 2.0

    private var cpuOver = 0, cpuUnder = 0
    private var memoryOver = 0, memoryUnder = 0
    private var tempOver = 0, tempUnder = 0
    private var lastTemperatureSample: Date?

    private(set) var state = AlertState()

    /// 单次评估产生的边沿事件（上升沿 → 发通知；下降沿 → 仅状态复位）
    struct Events {
        var cpuTriggered = false
        var cpuRecovered = false
        var memoryTriggered = false
        var memoryRecovered = false
        var temperatureTriggered = false
        var temperatureRecovered = false
        var hasAnyEvent: Bool {
            cpuTriggered || cpuRecovered || memoryTriggered || memoryRecovered
                || temperatureTriggered || temperatureRecovered
        }
    }

    /// 评估一份快照。阈值参数为 nil 表示该指标告警关闭（默认全关）。
    /// 数据缺失（如传感器为空）时保持当前状态不变，不误报也不误恢复。
    func evaluate(_ snapshot: MetricSnapshot,
                  cpuThreshold: Double?,
                  memoryThreshold: Double?,
                  temperatureThreshold: Double?) -> Events {
        var events = Events()

        // CPU：0...100 百分比
        if let threshold = cpuThreshold, let value = snapshot.cpu?.overallPercent {
            evaluateChannel(value: value, threshold: threshold,
                            over: &cpuOver, under: &cpuUnder, active: &state.cpuActive)
            if state.cpuActive && cpuOver == Self.triggerSamples { events.cpuTriggered = true }
            if !state.cpuActive && cpuUnder == Self.recoverSamples { events.cpuRecovered = true }
        } else if cpuThreshold == nil {
            resetChannel(&cpuOver, &cpuUnder, active: &state.cpuActive)
        }

        // 内存：usedPercent
        if let threshold = memoryThreshold, let value = snapshot.memory?.usedPercent {
            evaluateChannel(value: value, threshold: threshold,
                            over: &memoryOver, under: &memoryUnder, active: &state.memoryActive)
            if state.memoryActive && memoryOver == Self.triggerSamples { events.memoryTriggered = true }
            if !state.memoryActive && memoryUnder == Self.recoverSamples { events.memoryRecovered = true }
        } else if memoryThreshold == nil {
            resetChannel(&memoryOver, &memoryUnder, active: &state.memoryActive)
        }

        // 只统计独立的 CPU 读数；GPU 或缓存重复推送不参与超温防抖。
        if let threshold = temperatureThreshold,
           let value = snapshot.sensors.cpuTemperature?.value {
            guard lastTemperatureSample != snapshot.sensors.sampledAt else { return events }
            lastTemperatureSample = snapshot.sensors.sampledAt
            let wasActive = state.temperatureActive
            evaluateChannel(value: value, threshold: threshold,
                            over: &tempOver, under: &tempUnder, active: &state.temperatureActive)
            events.temperatureTriggered = !wasActive && state.temperatureActive
            events.temperatureRecovered = wasActive && !state.temperatureActive
        } else {
            lastTemperatureSample = nil
            resetChannel(&tempOver, &tempUnder, active: &state.temperatureActive)
        }

        return events
    }

    /// 单指标通道状态机：越限计数 / 恢复计数 / 激活态
    private func evaluateChannel(value: Double, threshold: Double,
                                 over: inout Int, under: inout Int, active: inout Bool) {
        if value >= threshold {
            over += 1
            under = 0
            if over >= Self.triggerSamples { active = true }
        } else if value <= threshold - Self.recoverHysteresis {
            under += 1
            over = 0
            if under >= Self.recoverSamples { active = false }
        } else {
            // 处于滞回带内：计数清零，状态保持
            over = 0
            under = 0
        }
    }

    private func resetChannel(_ over: inout Int, _ under: inout Int, active: inout Bool) {
        over = 0
        under = 0
        active = false
    }
}
