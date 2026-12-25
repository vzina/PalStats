// 进程列表区块：按 CPU / 内存排序的 TOP 进程；选中后可结束进程。
//
// 交互链路（用户确认的策略）：
// 1. 选中进程 → 点「结束进程」；
// 2. 白名单/系统关键进程 → 直接提示"受保护"，不弹确认框、不发信号；
// 3. 普通进程 → 二次确认弹窗（.alert，明示后果）→ 终止 → 如实反馈结果；
// 4. EPERM 等系统保护错误 → 提示"受系统保护"，不强行尝试。
import SwiftUI

struct ProcessListView: View {
    @StateObject private var model = ProcessListModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                sortButton("进程名称", .name)
                Button(action: model.refresh) { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).disabled(model.isLoading).help("刷新进程列表").accessibilityLabel("刷新进程列表")
                Spacer(minLength: 0)
                sortButton("CPU", .cpu).frame(width: 52, alignment: .trailing)
                sortButton("内存", .memory).frame(width: 64, alignment: .trailing)
            }.padding(.horizontal, 8)

            List(selection: $model.selection) {
                ForEach(model.processes) { item in
                    HStack(spacing: 8) {
                        Text(item.name)
                            .help("\(item.name) · PID \(item.pid)")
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
                    .tag(item)
                    .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).font(.system(size: 12))
            .environment(\.defaultMinListRowHeight, 21)
            .frame(height: 94)

            HStack {
                // 沙盒限制：App Store 版禁止 kill 进程 → 列表只读，按钮隐藏（能力差异见 AppCapabilities）
                if AppCapabilities.canTerminateProcesses {
                    Button("结束进程") { model.requestTerminate() }
                        .controlSize(.small)
                        .disabled(model.selection == nil)
                    Spacer()
                    Text("仅可结束你自己的普通进程")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    Text("沙盒版：进程列表只读（系统限制）")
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
        .onAppear { model.refresh() }
        // 二次确认弹窗（产品规格：杀掉前必须二次确认）
        .alert("结束「\(model.pendingItem?.name ?? "")」？", isPresented: $model.showConfirm) {
            Button("结束", role: .destructive) { model.terminatePending() }
            Button("取消", role: .cancel) { model.pendingItem = nil }
        } message: {
            Text("该进程将被终止，其未保存的内容可能丢失。系统关键进程受保护，无法结束。")
        }
    }

    private func sortButton(_ title: String, _ column: ProcessListProvider.SortOrder) -> some View {
        let active = model.sortOrder == column
        return Button { model.sort(by: column) } label: {
            ProcessSortLabel(title: title, active: active, ascending: model.ascending)
        }.buttonStyle(.plain).help("点击按\(title)排序，再次点击反转顺序")
            .accessibilityValue(active ? (model.ascending ? "升序" : "降序") : "未排序")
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
    @Published var selection: ProcessItem?

    // 二次确认状态
    @Published var showConfirm = false
    var pendingItem: ProcessItem?

    private let provider = ProcessListProvider()
    private let terminator = ProcessTerminator()

    func sort(by column: ProcessListProvider.SortOrder) {
        ascending = column == sortOrder ? !ascending : column == .name
        sortOrder = column
        applyOrder()
    }

    private func applyOrder() {
        processes = sortOrder.ranked(snapshot, ascending: ascending)
        if let selected = selection, !processes.contains(selected) { selection = nil }
    }

    /// 后台刷新进程列表（全进程扫描有开销，不进采样循环）
    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        DispatchQueue.global(qos: .utility).async { [weak self, provider] in
            var items = provider.scan()
            // 首次打开只补采一次，建立 CPU 差分，不启动常驻进程扫描。
            if !items.isEmpty && items.allSatisfy({ $0.cpuPercent == nil }) {
                Thread.sleep(forTimeInterval: 0.35)
                items = provider.scan()
            }
            DispatchQueue.main.async { [weak self, items] in
                guard let self else { return }
                self.snapshot = items
                self.applyOrder()
                self.isLoading = false
            }
        }
    }

    /// 请求结束选中进程：白名单前置拦截，普通进程进入二次确认
    func requestTerminate() {
        guard let item = selection else { return }
        message = nil
        // 白名单/系统关键进程：直接提示，不弹确认框、不发信号
        if SystemProcessWhitelist.isProtected(
            pid: item.pid, name: item.name, executablePath: item.executablePath) {
            message = "「\(item.name)」是系统关键进程，受保护，无法结束。"
            return
        }
        pendingItem = item
        showConfirm = true
    }

    /// 确认后执行终止（结果如实反馈，不夸大、不假设成功）
    func terminatePending() {
        guard let item = pendingItem else { return }
        pendingItem = nil
        terminator.terminate(item) { [weak self] result in
            guard let self else { return }
            switch result {
            case .terminated:
                self.message = "「\(item.name)」已退出。"
            case .forceTerminated:
                self.message = "「\(item.name)」未响应优雅退出，已强制结束。"
            case .protectedProcess:
                self.message = "「\(item.name)」受系统保护，无法结束。"
            case .notFound:
                self.message = "「\(item.name)」已不在运行。"
            case .failed(let reason):
                self.message = "结束失败：\(reason)"
            }
            self.refresh()
        }
    }
}
