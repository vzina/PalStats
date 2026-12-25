// 菜单栏控制器：NSStatusItem 生命周期、单击弹面板、右键快捷菜单、指标文字渲染。
//
// 交互（产品规格）：
// - 单击图标 → 悬浮详情面板（NSPopover，SwiftUI 承载）；
// - 右键图标 → 快捷菜单：偏好设置 / 释放缓存 / 退出；
// - 渲染跟随设置：指标开关、拖拽排序、紧凑模式；
// - 温度/风扇无传感器数据时自动不渲染（降级策略，不占位、不报错）。
//
// 用系统模板图适配菜单栏深浅色；告警时单独绘制越限项。
import AppKit
import Combine

final class StatusItemController: NSObject {

    private let statusItem: NSStatusItem
    private let engine: MonitorEngine
    private let settings: AppSettings
    private var cancellables = Set<AnyCancellable>()
    private var latestSnapshot = MetricSnapshot.empty
    private var alerts = AlertState()
    private var snapshotToken: UUID?
    private var lastStrip: MetricStrip?
    private var lastAppearance: NSAppearance.Name?
    private var renderQueued = false

    /// 弹出面板（懒创建：首次单击时才构建 SwiftUI 视图树，降低常驻开销）
    private var popoverController: PopoverPanelController?

    init(engine: MonitorEngine, settings: AppSettings) {
        self.engine = engine
        self.settings = settings
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.action = #selector(handleClick)
            button.target = self
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            // 同时监听左/右键抬起事件，在 handleClick 中按事件类型分流
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // 订阅采样快照 → 重渲染菜单栏文字（回调已在主线程）
        snapshotToken = engine.addSnapshotObserver { [weak self] snapshot in
            self?.latestSnapshot = snapshot
            self?.scheduleRender()
        }

        // 设置变化（开关/排序/紧凑模式/主题无关项）→ 重渲染。
        // objectWillChange 先于属性更新触发，延迟一个 runloop 读取新值。
        settings.objectWillChange.merge(with: AppLanguage.shared.objectWillChange)
            .sink { [weak self] _ in
                self?.scheduleRender()
            }
            .store(in: &cancellables)

        render() // 初始占位（首帧采样前）
    }

    deinit {
        if let token = snapshotToken {
            engine.removeSnapshotObserver(token)
        }
    }

    // MARK: - 点击分流

    @MainActor @objc private func handleClick() {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    /// 菜单栏应用没有常驻的应用菜单，右键提供关于入口。
    @MainActor func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        let aboutItem = NSMenuItem(title: L("关于 PalStats", "About PalStats"), action: #selector(openAbout), keyEquivalent: "")
        let settingsItem = NSMenuItem(title: L("偏好设置…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        let reclaimItem = NSMenuItem(title: L("释放文件缓存…", "Clear File Cache…"), action: #selector(releaseCache), keyEquivalent: "")
        reclaimItem.toolTip = L("由 macOS 请求管理员授权，可取消。", "macOS will ask for administrator approval. You can cancel.")
        let quitItem = NSMenuItem(title: L("退出 PalStats", "Quit PalStats"), action: #selector(quit), keyEquivalent: "q")
        // 沙盒限制：沙盒版禁止执行 purge → 「释放缓存」整体不出现（能力差异见 AppCapabilities）
        var items: [NSMenuItem] = [aboutItem]
        if !AppCapabilities.isSandboxed {
            let title = UpdateChecker.shared.checking
                ? L("正在检查更新…", "Checking for Updates…") : L("检查更新…", "Check for Updates…")
            items.append(NSMenuItem(title: title, action: #selector(checkUpdates), keyEquivalent: ""))
        }
        items.append(settingsItem)
        if AppCapabilities.canReleaseCache { items.append(reclaimItem) }
        items.append(quitItem)
        for item in items {
            item.target = self
            menu.addItem(item)
        }

        return menu
    }

    @MainActor @objc private func checkUpdates() { UpdateChecker.shared.check() }

    @MainActor private func showContextMenu() {
        let menu = makeContextMenu()
        // 临时挂菜单触发系统右键行为，展示后立即摘除，恢复左键弹面板能力
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @MainActor @objc private func openAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "PalStats",
            .init(rawValue: "Copyright"): L("PalStats — 系统监控数据仅在本机处理。", "PalStats — System metrics stay on your Mac."),
            .applicationVersion: AppVersion.current.version,
            .version: AppVersion.current.build
        ])
    }

    @MainActor @objc private func openSettings() {
        SettingsWindowController.shared.present()
    }

    @objc private func releaseCache() {
        CacheReclaimer.shared.reclaim(.manual) { result in
            guard result != .cancelled else { return }
            let alert = NSAlert()
            alert.messageText = result.message
            alert.informativeText = L("macOS 自动管理内存。此操作不回收 App 内存，不保证提速。",
                                      "macOS manages memory automatically. Clearing the cache won’t free app memory and may not improve performance.")
            alert.runModal()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Popover

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if let controller = popoverController {
            controller.toggle(relativeTo: button)
            return
        }
        // 首次单击：懒创建面板（数据模型 + SwiftUI 视图树）
        let model = PanelModel(engine: engine)
        let controller = PopoverPanelController(rootView: DetailPanelView(model: model, settings: settings))
        popoverController = controller
        controller.toggle(relativeTo: button)
    }

    // MARK: - 告警状态

    /// 告警状态变化 → 菜单栏文字着色（IconStateBridge；无告警恢复默认色）
    func applyAlertState(_ state: AlertState) {
        alerts = state
        scheduleRender()
    }

    // MARK: - 渲染

    private func scheduleRender() {
        guard !renderQueued else { return }
        renderQueued = true
        DispatchQueue.main.async { [weak self] in
            self?.renderQueued = false
            self?.render()
        }
    }

    private func render() {
        // 按用户排序过滤已启用指标；数据缺失项自动跳过（含温度/风扇无 Helper 场景）
        let visible = settings.visibleMetrics
        var parts: [MetricStrip.Part] = []
        var merged = false
        let column = SensorColumn(group: latestSnapshot.sensors, visible: visible, warning: alerts.temperatureActive)
        var placedSensors = false
        let options = settings.stripOptions
        func appendRows(_ metric: MetricID, _ rows: [ReadoutColumn.Row]) {
            parts.append(.init(column: ReadoutColumn(rows: rows).styled(metric, settings: settings)))
        }
        for metric in visible {
            if metric == .cores {
                if let cpu = latestSnapshot.cpu, let p = cpu.pClusterPercent, let e = cpu.eClusterPercent {
                    appendRows(.cores, [.init(.performance, String(format: "%.0f%%", p), "100%"),
                                        .init(.efficiency, String(format: "%.0f%%", e), "100%")])
                }
                continue
            }
            if metric == .memory, settings.usesClassicMemory {
                if let memory = latestSnapshot.memory {
                    parts.append(.init(memory: memory, alert: alerts.memoryActive, palette: settings.memoryPalette))
                }
                continue
            }
            if metric == .network {
                if let rate = latestSnapshot.network {
                    appendRows(metric, [.init(.download, Format.rateShort(rate.rxBytesPerSec), "88.8M"),
                                        .init(.upload, Format.rateShort(rate.txBytesPerSec), "88.8M")])
                }
                continue
            }
            if metric == .disk {
                if settings.diskStyle != .speed {
                    if let part = MetricStrip.Part(space: latestSnapshot.diskSpace, style: settings.diskStyle, settings: settings, alert: alerts.diskActive) {
                        parts.append(part)
                    }
                } else if let rate = latestSnapshot.disk {
                    appendRows(metric, [.init(.read, Format.rateShort(rate.readBytesPerSec), "88.8M", warning: alerts.diskActive),
                                        .init(.write, Format.rateShort(rate.writeBytesPerSec), "88.8M", warning: alerts.diskActive)])
                }
                continue
            }
            if metric.requiresHelper {
                // 双项占用排序靠前的位置；缺测项不参与定位。
                if !placedSensors, let column, metric == .temperature ? column.temperature != nil : column.rpm != nil {
                    appendRows(.temperature, column.column(compact: options.stacks(.temperature)).rows)
                    placedSensors = true
                }
                continue
            }
            if settings.combinesUsage, metric == .cpu || metric == .memory,
               let cpu = latestSnapshot.cpu, let memory = latestSnapshot.memory {
                // 合并图占用排序靠前的那一项，单项关闭或缺测时沿用独立样式。
                if merged { continue }
                merged = true
                let gauge = CombinedGauge(style: settings.combinedStyle, cpu: cpu.overallPercent,
                                          memory: memory.usedPercent, cpuAlert: alerts.cpuActive,
                                          memoryAlert: alerts.memoryActive,
                                          cpuColor: settings.color(for: .cpu) ?? UsagePalette.cpu,
                                          memoryColor: settings.color(for: .memory) ?? UsagePalette.memory)
                let caption = settings.combinedNumbers ? String(format: "C%.0f%% M%.0f%%", cpu.overallPercent, memory.usedPercent) : ""
                parts.append(.init(gauge: gauge, text: caption))
                continue
            }
            if metric == .cpu, settings.style(for: .cpu) == .classicCPU, let cpu = latestSnapshot.cpu {
                parts.append(.init(cpu: cpu, alert: alerts.cpuActive))
                continue
            }
            if let text = text(for: metric, compact: settings.compactMode) {
                let style = settings.style(for: metric)
                let value = metric == .cpu ? latestSnapshot.cpu?.overallPercent :
                    (metric == .memory ? latestSnapshot.memory?.usedPercent : nil)
                var caption = text
                if style != .numbers, let value {
                    caption = String(format: "%.0f%%", min(100, max(0, value)))
                }
                parts.append(.init(text: caption, percent: value, style: style,
                                   alert: IconStateBridge.active(metric, in: alerts), tint: settings.color(for: metric)))
            }
        }
        guard let button = statusItem.button else { return }
        if parts.isEmpty { parts.append(.init(text: "PalStats", percent: nil, style: .numbers, alert: false)) }
        if alerts.anyActive && !parts.contains(where: \.alert) {
            parts.append(.init(text: "!", percent: nil, style: .numbers, alert: true))
        }
        let appearance = button.effectiveAppearance
        let strip = MetricStrip(parts: parts, compact: settings.compactMode, monochrome: settings.menuPalette == .monochrome,
                                monoDigits: options.monospaced)
        if lastAppearance != appearance.name || lastStrip.map(strip.matchesDisplay) != true {
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            button.image = strip.image(dark: dark)
            lastStrip = strip
            lastAppearance = appearance.name
        }
        var summary = visible.compactMap { text(for: $0, compact: false, tooltip: true) }.joined(separator: "\n")
        if alerts.diskActive { summary += L("\n系统盘剩余空间低于告警阈值", "\nFree space on the startup disk is below the alert threshold.") }
        let hint = summary.isEmpty ? "PalStats" : summary
        if button.toolTip != hint {
            button.toolTip = hint
            button.setAccessibilityLabel(hint)
        }
    }

    /// 单指标文字；返回 nil 表示当前无数据 → 不渲染（降级容错）
    private func text(for metric: MetricID, compact: Bool, tooltip: Bool = false) -> String? {
        let snapshot = latestSnapshot
        switch metric {
        case .cores:
            guard let cpu = snapshot.cpu, let p = cpu.pClusterPercent, let e = cpu.eClusterPercent else { return nil }
            return String(format: L("性能核 %.0f%% · 能效核 %.0f%%", "P-cores %.0f%% · E-cores %.0f%%"), p, e)
        case .cpu:
            guard let cpu = snapshot.cpu else { return nil }
            if tooltip, !cpu.cores.isEmpty {
                return "CPU \(Format.percent(cpu.overallPercent)) · \(L("用户", "User")) \(Format.percent(cpu.userPercent))"
                    + " · \(L("系统", "System")) \(Format.percent(cpu.systemPercent))"
                    + " · \(L("空闲", "Idle")) \(Format.percent(max(0, 100 - cpu.overallPercent)))"
            }
            return compact
                ? String(format: "C%.0f%%", cpu.overallPercent)
                : String(format: "CPU %.0f%%", cpu.overallPercent)
        case .memory:
            guard let memory = snapshot.memory else { return nil }
            return compact
                ? String(format: "M%.0f%%", memory.usedPercent)
                : String(format: "MEM %.0f%%", memory.usedPercent)
        case .network:
            guard let network = snapshot.network else { return nil }
            return "\(L("下载", "Download")) \(Format.bytesPerSecond(network.rxBytesPerSec)) · \(L("上传", "Upload")) \(Format.bytesPerSecond(network.txBytesPerSec))"
        case .disk:
            if settings.diskStyle != .speed {
                guard let space = snapshot.diskSpace else { return nil }
                return "\(L("系统盘", "Startup Disk")) · \(L("已用", "Used")) \(Format.percent(space.usedPercent))"
                    + " · \(L("可用", "Available")) \(Format.diskBytes(space.available)) / \(L("共", "Total")) \(Format.diskBytes(space.total))"
            }
            guard let disk = snapshot.disk else { return nil }
            return "\(L("读取", "Read")) \(Format.bytesPerSecond(disk.readBytesPerSec)) · \(L("写入", "Write")) \(Format.bytesPerSecond(disk.writeBytesPerSec))"
        case .temperature:
            // 无传感器数据（Helper 缺失/读取失败）→ nil → 自动隐藏
            guard let cpu = snapshot.sensors.cpuTemperature else { return nil }
            return String(format: compact ? "%.0f°" : "CPU %.0f°C", cpu.value)
        case .fan:
            guard let fan = snapshot.sensors.fastestFan else { return nil }
            let label = snapshot.sensors.fans.count > 1 ? L("风扇最高转速", "Fastest Fan") : L("风扇", "Fan")
            return "\(label) \(Int(fan.value.rounded())) RPM"
        }
    }
}
