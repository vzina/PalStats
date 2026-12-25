import Foundation

enum MemoryPressureLevel: Equatable {
    case normal, warning, critical

    init?(event: DispatchSource.MemoryPressureEvent) {
        // 合并事件不提供发生顺序，不猜测最终状态。
        switch event {
        case .normal: self = .normal
        case .warning: self = .warning
        case .critical: self = .critical
        default: return nil
        }
    }
}

/// 系统只通知压力变化；首次收到事件前状态未知，不能由内存占用百分比推算。
final class MemoryPressureMonitor {
    private let source = DispatchSource.makeMemoryPressureSource(
        eventMask: [.normal, .warning, .critical], queue: .global(qos: .utility))
    private let lock = NSLock()
    private var level: MemoryPressureLevel?

    var current: MemoryPressureLevel? {
        lock.lock()
        defer { lock.unlock() }
        return level
    }

    init() {
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let next = MemoryPressureLevel(event: self.source.data)
            self.lock.lock()
            self.level = next
            self.lock.unlock()
        }
        source.resume()
    }

    deinit { source.cancel() }
}
