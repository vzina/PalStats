// 每个普通应用实例一行，资源包含可归属子进程；退出只针对主应用。
import SwiftUI

struct ProcessListView: View {
    @Environment(\.palStatsPanelVisible) private var panelVisible
    @StateObject private var model = ProcessListModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                sortButton(L("应用名称", "App Name"), .name)
                Button(action: model.refresh) { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).disabled(model.isLoading).help(L("刷新进程列表", "Refresh process list")).accessibilityLabel(L("刷新进程列表", "Refresh process list"))
                Spacer(minLength: 0)
                sortButton("CPU", .cpu).frame(width: 52, alignment: .trailing)
                sortButton(L("内存", "Memory"), .memory).frame(width: 64, alignment: .trailing)
            }.padding(.horizontal, 8)

            List(selection: $model.selection) {
                ForEach(model.processes) { item in
                    HStack(spacing: 8) {
                        Text(item.name)
                            .help(L("\(item.name) · 主进程 PID \(item.pid)\n已计入 \(item.childCount) 个子进程。内存为各进程占用估算之和。", "\(item.name) · Main PID \(item.pid)\nChild processes included: \(item.childCount). Memory is the sum of estimated usage across processes."))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(cpuText(item))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                        Text(Format.bytes(item.memoryBytes))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .trailing)
                    }
                    .tag(item.id)
                    .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).font(.system(size: 12))
            .environment(\.defaultMinListRowHeight, 21)
            .frame(height: 94)

            HStack {
                // 沙盒限制：App Store 版禁止 kill 进程 → 列表只读，按钮隐藏（能力差异见 AppCapabilities）
                if AppCapabilities.canTerminateProcesses {
                    Button(L("退出应用…", "Quit App…")) { model.requestTerminate() }
                        .controlSize(.small)
                        .disabled(model.selection == nil)
                    Spacer()
                    Text(L("含可归属的子进程", "Includes linked child processes"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    Text(L("沙盒版只读，仅统计可读取的进程", "Sandbox: read-only. Only accessible processes are shown."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
            }

            if let message = model.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onAppear { if panelVisible { model.start() } }
        .onChange(of: panelVisible) { visible in
            if visible { model.start() } else { model.stop() }
        }
        .onDisappear { model.stop() }
        // 二次确认弹窗（产品规格：杀掉前必须二次确认）
        .alert(L("退出「\(model.pendingItem?.name ?? "")」？", "Quit “\(model.pendingItem?.name ?? "")”?"), isPresented: $model.showConfirm) {
            Button(L("退出", "Quit"), role: .destructive) { model.terminatePending() }
            Button(L("取消", "Cancel"), role: .cancel) { model.pendingItem = nil }
        } message: {
            Text(L("这会请求整个应用退出，请先保存工作。应用可能提示你确认保存。", "Save your work first. This asks the entire app to quit. The app may prompt you to save changes."))
        }
    }

    private func sortButton(_ title: String, _ column: ProcessListProvider.SortOrder) -> some View {
        let active = model.sortOrder == column
        return Button { model.sort(by: column) } label: {
            ProcessSortLabel(title: title, active: active, ascending: model.ascending)
        }.buttonStyle(.plain).help(L("点击按\(title)排序，再次点击反转顺序", "Sort by \(title). Click again to reverse the order."))
            .accessibilityValue(active ? (model.ascending ? L("升序", "Ascending") : L("降序", "Descending")) : L("未排序", "Unsorted"))
    }

    private func cpuText(_ item: ProcessItem) -> String {
        guard let cpu = item.cpuPercent else { return "—" }  // 首次刷新无差分基准
        return String(format: cpu >= 10 ? "%.0f%%" : "%.1f%%", cpu)
    }
}

struct ProcessSortLabel: View {
    let title: String
    let active: Bool
    let ascending: Bool

    var body: some View {
        HStack(spacing: 3) {
            Text(title)
            // 保留排序箭头的槽位，切换列时只改变可见性和方向。
            Image(systemName: ascending ? "chevron.up" : "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .frame(width: 11, height: 12)
                .opacity(active ? 1 : 0)
                .accessibilityHidden(true)
        }.font(.system(size: 12, weight: .semibold)).foregroundColor(active ? .accentColor : .primary)
    }
}

/// 进程列表视图模型：刷新、排序、选中、终止流程状态机。
final class ProcessListModel: ObservableObject {

    @Published private(set) var processes: [ProcessItem] = []
    @Published private(set) var sortOrder: ProcessListProvider.SortOrder = .cpu
    @Published private(set) var ascending = false
    private var snapshot: [ProcessItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var message: String?
    @Published var selection: ProcessItem.ID?

    // 二次确认状态
    @Published var showConfirm = false
    var pendingItem: ProcessItem?

    private let makeSession: () -> ProcessScanSession
    private var session: ProcessScanSession?
    private var polling: Task<Void, Never>?
    private let terminator = ProcessTerminator()

    private let sampleDelay: UInt64
    private let refreshDelay: UInt64

    init(sampleDelay: UInt64 = 350_000_000, refreshDelay: UInt64 = 5_000_000_000,
         makeSession: @escaping () -> ProcessScanSession = { ProcessScanSession() }) {
        self.sampleDelay = sampleDelay
        self.refreshDelay = refreshDelay
        self.makeSession = makeSession
    }

    deinit { polling?.cancel() }

    func sort(by column: ProcessListProvider.SortOrder) {
        ascending = column == sortOrder ? !ascending : column == .name
        sortOrder = column
        applyOrder()
    }

    private func applyOrder() {
        // 首帧无 CPU 基准，先按内存降序展示，避免短暂显示无意义的 PID 排名。
        if sortOrder == .cpu && snapshot.allSatisfy({ $0.cpuPercent == nil }) {
            processes = ProcessListProvider.SortOrder.memory.ranked(snapshot, ascending: false)
        } else {
            processes = sortOrder.ranked(snapshot, ascending: ascending)
        }
        if let selected = selection, !processes.contains(where: { $0.id == selected }) { selection = nil }
    }

    func start() {
        guard session == nil else { return }
        session = makeSession()
        message = nil
        // 不能把上次打开时的百分比短暂显示成当前负载；保留选中项的实例标识。
        if !snapshot.isEmpty {
            snapshot = snapshot.map { item in
                ProcessItem(pid: item.pid, name: item.name, executablePath: item.executablePath,
                            memoryBytes: item.memoryBytes, cpuPercent: nil, launchDate: item.launchDate,
                            childCount: item.childCount, startTicks: item.startTicks)
            }
            applyOrder()
        }
        refresh()
    }

    func stop() {
        polling?.cancel()
        polling = nil
        session = nil
        isLoading = false
    }

    /// 首帧立即发布内存；第二帧补全 CPU，之后仅在可见时每五秒更新。
    func refresh() {
        guard let session, !isLoading else { return }
        polling?.cancel()
        isLoading = true
        polling = Task(priority: .utility) { @MainActor [weak self, sampleDelay, refreshDelay] in
            var first = true
            while !Task.isCancelled {
                let items = await session.read()
                guard !Task.isCancelled, self?.session === session else { return }
                self?.snapshot = items
                self?.applyOrder()
                let baseline = first && !items.isEmpty && items.allSatisfy { $0.cpuPercent == nil }
                first = false
                self?.isLoading = baseline
                do {
                    try await Task.sleep(nanoseconds: baseline ? sampleDelay : refreshDelay)
                } catch { return }
            }
        }
    }

    /// 请求结束选中进程：白名单前置拦截，普通进程进入二次确认
    func requestTerminate() {
        guard let selection, let item = processes.first(where: { $0.id == selection }) else { return }
        message = nil
        // 白名单/系统关键进程：直接提示，不弹确认框、不发信号
        if SystemProcessWhitelist.isProtected(
            pid: item.pid, name: item.name, executablePath: item.executablePath) {
            message = L("「\(item.name)」是系统关键进程，受保护，无法结束。", "“\(item.name)” is a critical system process and can’t be quit.")
            return
        }
        pendingItem = item
        showConfirm = true
    }

    /// 确认后执行终止（结果如实反馈，不夸大、不假设成功）
    func terminatePending() {
        guard let item = pendingItem else { return }
        pendingItem = nil
        terminator.terminate(item) { [weak self, weak session] result in
            guard let self, let session, self.session === session else { return }
            switch result {
            case .requested:
                self.message = L("已请求「\(item.name)」退出。", "Asked “\(item.name)” to quit.")
                self.selection = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak session] in
                    guard let session, self?.session === session else { return }
                    self?.refresh()
                }
                return
            case .protectedProcess:
                self.message = L("「\(item.name)」受系统保护，无法结束。", "macOS protects “\(item.name)” from being quit.")
            case .notFound:
                self.message = L("无法确认「\(item.name)」仍是原应用，请刷新后重选。", "Couldn’t verify the identity of “\(item.name)”. Refresh and select it again.")
            case .failed(let reason):
                self.message = L("结束失败：\(reason)", "Couldn’t quit: \(reason)")
            }
            self.refresh()
        }
    }
}
