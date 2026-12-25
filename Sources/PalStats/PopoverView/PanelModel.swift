import Foundation
import Combine

/// 只有面板可见时才提取当前曲线；历史数据始终由采样引擎保留。
final class PanelModel: ObservableObject {
    enum Series: String, CaseIterable {
        case cpu = "CPU", memory = "内存", download = "下载", upload = "上传"
        case read = "读取", write = "写入", temperature = "温度", fan = "转速"

        var metric: MetricID {
            switch self {
            case .cpu: return .cpu
            case .memory: return .memory
            case .download, .upload: return .network
            case .read, .write: return .disk
            case .temperature: return .temperature
            case .fan: return .fan
            }
        }

        func value(in sample: MetricSnapshot) -> Double? {
            switch self {
            case .cpu: return sample.cpu?.overallPercent
            case .memory: return sample.memory?.usedPercent
            case .download: return sample.network?.rxBytesPerSec
            case .upload: return sample.network?.txBytesPerSec
            case .read: return sample.disk?.readBytesPerSec
            case .write: return sample.disk?.writeBytesPerSec
            case .temperature: return sample.sensors.cpuTemperature?.value
            case .fan: return sample.sensors.fastestFan?.value
            }
        }
    }

    private struct Frame {
        let snapshot: MetricSnapshot
        let selection: Series
        let points: [TrendPoint]
    }
    @Published private var frame = Frame(snapshot: .empty, selection: .cpu, points: [])
    var snapshot: MetricSnapshot { frame.snapshot }
    var selection: Series { frame.selection }
    var points: [TrendPoint] { frame.points }

    private let engine: MonitorEngine
    @Published private(set) var isVisible = false
    private var snapshotToken: UUID?
    private var preferred = Series.cpu

    init(engine: MonitorEngine) { self.engine = engine }
    deinit { stop() }

    func start() {
        guard snapshotToken == nil else { return }
        isVisible = true
        engine.setPanelVisible(true)
        snapshotToken = engine.addSnapshotObserver { [weak self] _ in
            guard let self, self.snapshotToken != nil else { return }
            self.refresh()
        }
        refresh()
    }

    func stop() {
        guard let token = snapshotToken else { return }
        snapshotToken = nil
        engine.removeSnapshotObserver(token)
        engine.setPanelVisible(false)
        isVisible = false
    }

    func select(_ series: Series) {
        guard preferred != series else { return }
        preferred = series
        if snapshotToken != nil { refresh() }
    }

    private func refresh() {
        let requested = preferred
        // 在同一次读操作中取得匹配的快照和趋势，回到主线程后一次性发布。
        frame = engine.withTrend { store in
            let latest = engine.latest
            let active = requested.value(in: latest) != nil ? requested :
                (Series.allCases.first { $0.value(in: latest) != nil } ?? requested)
            return Frame(snapshot: latest, selection: active, points: store.series(metric: active.metric, active.value(in:)))
        }
    }
}
