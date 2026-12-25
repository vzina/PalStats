// ProcessManager 单元测试：白名单拦截规则 + 进程列表读取冒烟。
// 注意：终止逻辑不在单测中真实杀进程，仅验证白名单前置拦截路径。
import XCTest
import AppKit
@testable import PalStats

final class ProcessManagerTests: XCTestCase {

    // MARK: 白名单

    func testCriticalNamesAreProtected() {
        XCTAssertTrue(SystemProcessWhitelist.isProtected(pid: 123, name: "launchd", executablePath: nil))
        XCTAssertTrue(SystemProcessWhitelist.isProtected(pid: 123, name: "kernel_task", executablePath: nil))
        XCTAssertTrue(SystemProcessWhitelist.isProtected(pid: 123, name: "WindowServer", executablePath: nil))
    }

    func testLowPidsAreProtected() {
        // pid 0/1 数字兜底：即使名称伪装也不放行
        XCTAssertTrue(SystemProcessWhitelist.isProtected(pid: 0, name: "weird", executablePath: "/tmp/weird"))
        XCTAssertTrue(SystemProcessWhitelist.isProtected(pid: 1, name: "weird", executablePath: "/tmp/weird"))
    }

    func testSelfProcessIsProtected() {
        // 禁止自杀式终止
        XCTAssertTrue(SystemProcessWhitelist.isProtected(
            pid: getpid(), name: "PalStats", executablePath: "/anything/PalStats"))
    }

    func testSystemPathPrefixesAreProtected() {
        XCTAssertTrue(SystemProcessWhitelist.isProtected(
            pid: 500, name: "foo", executablePath: "/usr/libexec/foo"))
        XCTAssertTrue(SystemProcessWhitelist.isProtected(
            pid: 501, name: "bar", executablePath: "/System/Library/PrivateFrameworks/x.framework/bar"))
    }

    func testUserAppsAreNotProtected() {
        // 用户级普通进程允许结束（含 /System/Applications 下的用户 App）
        XCTAssertFalse(SystemProcessWhitelist.isProtected(
            pid: 900, name: "Safari", executablePath: "/Applications/Safari.app/Contents/MacOS/Safari"))
        XCTAssertFalse(SystemProcessWhitelist.isProtected(
            pid: 901, name: "Calculator", executablePath: "/System/Applications/Calculator.app/Contents/MacOS/Calculator"))
    }

    // MARK: 进程列表

    func testColumnSorting() {
        typealias Column = ProcessListProvider.SortOrder
        let rows = [
            ProcessItem(pid: 3, name: "Beta", executablePath: nil, memoryBytes: 8, cpuPercent: nil),
            ProcessItem(pid: 2, name: "App 10", executablePath: nil, memoryBytes: 4, cpuPercent: 170),
            ProcessItem(pid: 1, name: "App 2", executablePath: nil, memoryBytes: 4, cpuPercent: 0)
        ]
        XCTAssertEqual(Column.name.ranked(rows, ascending: true).map(\.pid), [1, 2, 3])
        XCTAssertEqual(Column.name.ranked(rows, ascending: false).map(\.pid), [3, 2, 1])
        XCTAssertEqual(Column.cpu.ranked(rows, ascending: true).map(\.pid), [1, 2, 3])
        XCTAssertEqual(Column.cpu.ranked(rows, ascending: false).map(\.pid), [2, 1, 3])
        XCTAssertEqual(Column.memory.ranked(rows, ascending: false).map(\.pid), [3, 1, 2])
        XCTAssertEqual(Column.memory.ranked(rows, ascending: true, limit: 1).map(\.pid), [1])
        let many = (1...110).map { ProcessItem(pid: pid_t($0), name: "x", executablePath: nil, memoryBytes: UInt64($0), cpuPercent: nil) }
        let top = Column.memory.ranked(many, ascending: false)
        XCTAssertEqual(top.count, 100)
        XCTAssertEqual(top.first?.pid, 110)
    }

    func testRepeatedHeaderClickReversesOrder() {
        let model = ProcessListModel()
        XCTAssertFalse(model.ascending)
        model.sort(by: .cpu)
        XCTAssertTrue(model.ascending)
        model.sort(by: .memory)
        XCTAssertFalse(model.ascending)
        model.sort(by: .name)
        XCTAssertTrue(model.ascending)
        model.sort(by: .name)
        XCTAssertFalse(model.ascending)
    }

    func testProcessListProviderReturnsData() {
        let provider = ProcessListProvider()
        // 取全量（limit 足够大），避免 TOP-N 截断
        let memorySorted = provider.refresh(sortBy: .memory, limit: 100_000)
        XCTAssertFalse(memorySorted.isEmpty, "本机应能读到进程列表")
        // 按内存降序
        for (first, second) in zip(memorySorted, memorySorted.dropFirst()) {
            XCTAssertGreaterThanOrEqual(first.memoryBytes, second.memoryBytes)
        }
        XCTAssertEqual(Set(memorySorted.map(\.pid)).count, memorySorted.count)
        XCTAssertFalse(memorySorted.contains { $0.pid == getpid() })
        // 口径：只收录当前桌面会话的常规应用主进程。swift test 的 xctest 进程是命令行工具，
        // 不属于 .regular 应用，因此不能断言自身 PID 在列表中；应校验返回项都来自常规应用。
        let regularPids = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .map(\.processIdentifier))
        XCTAssertTrue(regularPids.isSuperset(of: memorySorted.map(\.pid)),
                      "列表应只包含常规应用主进程")
    }

    func testCpuSortProducesPercentAfterBaseline() {
        let provider = ProcessListProvider()
        _ = provider.refresh(sortBy: .cpu, limit: 20)   // 首次：建立基准
        usleep(300_000)
        let second = provider.refresh(sortBy: .cpu, limit: 20)
        let values = second.compactMap(\.cpuPercent)
        XCTAssertFalse(values.isEmpty)
        XCTAssertEqual(values, values.sorted(by: >))
        XCTAssertTrue(values.allSatisfy { $0.isFinite && $0 >= 0 })
    }

    func testReusedPIDCannotTargetNewInstance() {
        struct App: RunningApplicationIdentity {
            var processIdentifier: pid_t = 123
            var isTerminated = false
            var activationPolicy: NSApplication.ActivationPolicy = .regular
            var launchDate: Date? = Date(timeIntervalSince1970: 100)
            var executableURL: URL? = URL(fileURLWithPath: "/Applications/Example.app/Contents/MacOS/Example")
        }
        let app = App()
        let item = ProcessItem(pid: app.processIdentifier, name: "Example", executablePath: app.executableURL?.path,
                               memoryBytes: 0, cpuPercent: nil, launchDate: app.launchDate)
        XCTAssertTrue(ProcessTerminator.matches(item, application: app))
        XCTAssertFalse(ProcessTerminator.matches(item, application: App(isTerminated: true)))
        XCTAssertFalse(ProcessTerminator.matches(item, application: App(activationPolicy: .accessory)))
        XCTAssertFalse(ProcessTerminator.matches(item, application: App(launchDate: nil)))
        XCTAssertFalse(ProcessTerminator.matches(item, application: App(executableURL: nil)))
        var stale = item
        stale.launchDate = item.launchDate?.addingTimeInterval(-10)
        XCTAssertFalse(ProcessTerminator.matches(stale, application: app))
        stale.launchDate = nil
        XCTAssertFalse(ProcessTerminator.matches(stale, application: app))
    }

    func testMainProcessScanPerformance() {
        let provider = ProcessListProvider()
        measure { _ = provider.scan() }
    }

    // MARK: 终止结果映射（白名单路径，不真实杀进程）

    func testTerminateWhitelistedProcessIsBlockedWithoutSignal() async throws {
        let terminator = ProcessTerminator()
        let fake = ProcessItem(pid: 1, name: "launchd", executablePath: "/sbin/launchd",
                               memoryBytes: 0, cpuPercent: nil)
        let result: TerminateResult = await withCheckedContinuation { continuation in
            terminator.terminate(fake) { continuation.resume(returning: $0) }
        }
        // pid=1 命中白名单 → 直接拦截，绝不发送信号
        XCTAssertEqual(result, .protectedProcess)
    }
}
