import AppKit
import Combine
import Sparkle

enum ReleaseCheck {
    enum Result: Equatable {
        case available(String), current, ahead(String), unknown(String)
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    static func evaluate(_ data: Data, status: Int, installed: AppVersion) throws -> Result {
        guard status == 200 else { throw URLError(.badServerResponse) }
        let release = try JSONDecoder().decode(Release.self, from: data)
        let number = String(release.tag_name.dropFirst())
        func parts(_ value: String) -> [Int]? {
            let fields = value.components(separatedBy: ".")
            let values = fields.compactMap(Int.init)
            guard fields.count == 3, values.count == 3, values.allSatisfy({ $0 >= 0 }),
                  values.map(String.init) == fields else { return nil }
            return values
        }
        guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v"),
              let remote = parts(number) else { throw URLError(.cannotParseResponse) }
        guard let local = parts(installed.number) else { return .unknown(number) }
        if local == remote { return installed.isBeta ? .available(number) : .current }
        return local.lexicographicallyPrecedes(remote) ? .available(number) : .ahead(number)
    }

    static func latest() async throws -> Result {
        let url = URL(string: "https://api.github.com/repos/vzina/PalStats/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("PalStats", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return try evaluate(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, installed: .current)
    }
}

enum UpdateMode {
    case disabled, manual, sparkle

    static func resolve(info: [String: Any], sandboxed: Bool, testing: Bool) -> Self {
        guard !sandboxed, !testing else { return .disabled }
        // Sparkle pairs automatic downloads with automatic installation. Require explicit consent instead.
        guard info["SUAllowsAutomaticUpdates"] as? Bool == false,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              let key = info["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == 32,
              let feed = info["SUFeedURL"] as? String, let url = URL(string: feed),
              url.scheme == "https", url.host?.isEmpty == false else { return .manual }
        return .sparkle
    }
}

enum UpdateFrequency: TimeInterval {
    case daily = 86400, weekly = 604800
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    static let releases = URL(string: "https://github.com/vzina/PalStats/releases")!
    private let mode = UpdateMode.resolve(
        info: Bundle.main.infoDictionary ?? [:], sandboxed: AppCapabilities.isSandboxed,
        testing: NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.processName == "xctest"
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)
    private var controller: SPUStandardUpdaterController?
    private var observation: AnyCancellable?
    @Published private var manualCheckInProgress = false

    private var updater: SPUUpdater? { controller?.updater }
    var supportsAutomaticChecks: Bool { updater != nil }
    var checking: Bool { manualCheckInProgress || updater?.canCheckForUpdates == false }
    var lastChecked: Date? { updater?.lastUpdateCheckDate }
    var automaticChecks: Bool {
        get { updater?.automaticallyChecksForUpdates ?? false }
        set { updater?.automaticallyChecksForUpdates = newValue }
    }
    var frequency: UpdateFrequency {
        get { UpdateFrequency(rawValue: updater?.updateCheckInterval ?? 0) ?? .daily }
        set { updater?.updateCheckInterval = newValue.rawValue }
    }

    func start() {
        guard mode == .sparkle, controller == nil else { return }
        // Sparkle owns the permission prompt, schedule and persisted user preferences.
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        let updater = controller.updater
        observation = Publishers.Merge4(
            updater.publisher(for: \.canCheckForUpdates).map { _ in () },
            updater.publisher(for: \.automaticallyChecksForUpdates).map { _ in () },
            updater.publisher(for: \.updateCheckInterval).map { _ in () },
            updater.publisher(for: \.lastUpdateCheckDate).map { _ in () }
        ).sink { [weak self] in self?.objectWillChange.send() }
    }

    func check() {
        guard mode != .disabled, !checking else { return }
        if let controller {
            NSApp.activate(ignoringOtherApps: true)
            controller.checkForUpdates(nil)
            return
        }
        manualCheckInProgress = true
        Task {
            defer { manualCheckInProgress = false }
            let alert = NSAlert()
            let current = AppVersion.current.version
            var page: URL?
            do {
                switch try await ReleaseCheck.latest() {
                case .available(let number):
                    alert.messageText = L("发现新版本 PalStats \(number)", "PalStats \(number) Is Available")
                    alert.informativeText = L("当前版本为 \(current)。可前往 GitHub 查看更新说明并下载安装包。",
                                              "You’re using \(current). Visit GitHub to read the release notes and download the installer.")
                    page = URL(string: "https://github.com/vzina/PalStats/releases/tag/v\(number)")
                case .current:
                    alert.messageText = L("已是最新正式版", "You’re Using the Latest Stable Release")
                    alert.informativeText = "PalStats \(current)"
                case .ahead(let number):
                    alert.messageText = L("暂无更新", "No Updates Available")
                    alert.informativeText = L("当前版本 \(current) 高于最新正式版 \(number)，无需降级。",
                                              "Your version (\(current)) is newer than the latest stable release (\(number)). There’s no need to downgrade.")
                case .unknown(let number):
                    alert.messageText = L("最新正式版为 \(number)", "Latest Stable Release: \(number)")
                    alert.informativeText = L("无法识别当前版本，请手动核对。", "PalStats couldn’t identify your current version. Please check it manually.")
                    page = Self.releases
                }
            } catch {
                alert.messageText = L("无法检查更新", "Unable to Check for Updates")
                alert.informativeText = L("未能获取 GitHub 正式版信息。请检查网络后重试，或直接查看发布页面。",
                                          "PalStats couldn’t get release information from GitHub. Check your connection and try again, or visit the releases page.")
                page = Self.releases
            }
            if page != nil { alert.addButton(withTitle: L("查看发布页面", "View Releases")) }
            alert.addButton(withTitle: page == nil ? L("好", "OK") : L("取消", "Cancel"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn, let page { NSWorkspace.shared.open(page) }
        }
    }
}
