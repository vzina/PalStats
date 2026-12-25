// AppSettings 单元测试：P/E 核分栏开关等配置的默认值与持久化。
// 使用独立 UserDefaults suite，避免污染真实配置域。
import XCTest
@testable import PalStats

final class AppSettingsTests: XCTestCase {

    private let suiteName = "com.palstats.tests.settings"
    private var suite: UserDefaults!
    private var settings: AppSettings!

    override func setUp() {
        super.setUp()
        suite = UserDefaults(suiteName: suiteName)
        suite.removePersistentDomain(forName: suiteName)
        settings = AppSettings(defaults: suite)
    }

    override func tearDown() {
        suite.removePersistentDomain(forName: suiteName)
        suite = nil
        settings = nil
        super.tearDown()
    }

    func testOrderPersistsAfterDrag() {
        settings.moveMetric(from: IndexSet(integer: 2), to: 0)
        let reloaded = AppSettings(defaults: suite)
        XCTAssertEqual(reloaded.metricOrder.first, .network)
        XCTAssertEqual(reloaded.metricOrder, settings.metricOrder)
    }

    func testMergedPagesKeepExistingPreferences() {
        suite.set("classicMemory", forKey: SettingsKeys.combinedStyle)
        suite.set(150, forKey: SettingsKeys.trendDurationSeconds)
        suite.set(92, forKey: SettingsKeys.memoryThresholdPercent)
        suite.set(78.0, forKey: SettingsKeys.memoryAlertThreshold)
        suite.set("autoRelease", forKey: SettingsKeys.memoryThresholdBehavior)
        let saved = AppSettings(defaults: suite)
        XCTAssertEqual(saved.combinedStyle, .classicMemory)
        XCTAssertEqual(saved.trendDurationSeconds, 150)
        XCTAssertEqual(saved.memoryThresholdPercent, 92)
        XCTAssertEqual(saved.memoryAlertThreshold, 78)
        XCTAssertEqual(saved.memoryThresholdBehavior, .autoRelease)
        saved.setMemoryThresholdBehavior(.notifyOnly)
        XCTAssertEqual(saved.memoryAlertThreshold, 78)
        XCTAssertFalse(saved.alertsMasterEnabled)
    }

    func testLocalizedStylesKeepPersistedIdentifiers() {
        suite.set(["disk", "memory"], forKey: SettingsKeys.metricOrder)
        suite.set(["disk", "memory"], forKey: SettingsKeys.enabledMetrics)
        suite.set("pieFree", forKey: SettingsKeys.diskStyle)
        let saved = AppSettings(defaults: suite)
        XCTAssertEqual(saved.visibleMetrics, [.disk, .memory])
        XCTAssertEqual(saved.diskStyle.title, L("饼图 + 剩余空间", "Pie Chart + Free Space"))
        XCTAssertEqual(saved.visibleMetrics.map(\.displayName), [L("磁盘", "Disk"), L("内存", "Memory")])
        saved.diskStyle = .percent
        XCTAssertEqual(suite.string(forKey: SettingsKeys.diskStyle), "percent")
    }

    func testWindowLabel() {
        XCTAssertEqual(Format.window(150), L("2 分钟 30 秒", "2 min 30 sec"))
        XCTAssertEqual(Format.window(300), L("5 分钟", "5 min"))
    }

    func testShowPECoresDefaultOff() {
        XCTAssertFalse(settings.showPECores, "P/E 分栏默认关闭")
    }

    func testSetShowPECoresPersists() {
        settings.setShowPECores(true)
        XCTAssertTrue(settings.showPECores)
        // 从同一 defaults 重新加载 → 写入已持久化
        let reloaded = AppSettings(defaults: suite)
        XCTAssertTrue(reloaded.showPECores)
    }

    func testDefaultIsClassicMemoryOnly() {
        XCTAssertEqual(settings.visibleMetrics, [.memory])
        XCTAssertEqual(settings.combinedStyle, .classicMemory)
        XCTAssertFalse(settings.combinesUsage)
    }

    #if arch(arm64)
    func testIndependentCoresSurviveRestart() {
        settings.setMetricEnabled(.cores, true)
        let saved = AppSettings(defaults: suite)
        XCTAssertEqual(saved.visibleMetrics, [.memory, .cores])
        XCTAssertEqual(saved.combinedStyle, .classicMemory)
        saved.setMetricEnabled(.memory, false)
        XCTAssertEqual(AppSettings(defaults: suite).visibleMetrics, [.cores])
        saved.setMetricEnabled(.cpu, true)
        saved.setMetricEnabled(.cpu, false)
        XCTAssertEqual(saved.visibleMetrics, [.cores])
    }

    func testLegacyCoresCanBeTurnedOff() {
        suite.set(true, forKey: SettingsKeys.showPECores)
        let saved = AppSettings(defaults: suite)
        XCTAssertTrue(saved.showPECores)
        saved.setMetricEnabled(.cores, false)
        XCTAssertEqual(AppSettings(defaults: suite).visibleMetrics, [.memory])
    }
    #endif

    func testAlertsDefaultAllOff() {
        // 产品硬性要求：告警默认全部关闭
        XCTAssertFalse(settings.alertsMasterEnabled)
        XCTAssertFalse(settings.cpuAlertEnabled)
        XCTAssertFalse(settings.temperatureAlertEnabled)
        XCTAssertFalse(settings.memoryAlertEnabled)
    }
}
