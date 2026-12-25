import AppKit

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

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    @Published private(set) var checking = false

    func check() {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
            let alert = NSAlert()
            let current = AppVersion.current.version
            var page: URL?
            do {
                switch try await ReleaseCheck.latest() {
                case .available(let number):
                    alert.messageText = "发现新版本 PalStats \(number)"
                    alert.informativeText = "当前版本为 \(current)。可前往 GitHub 查看更新说明并下载安装包。"
                    page = URL(string: "https://github.com/vzina/PalStats/releases/tag/v\(number)")
                case .current:
                    alert.messageText = "已是最新正式版"
                    alert.informativeText = "PalStats \(current)"
                case .ahead(let number):
                    alert.messageText = "暂无更新"
                    alert.informativeText = "当前版本 \(current) 高于最新正式版 \(number)，无需降级。"
                case .unknown(let number):
                    alert.messageText = "最新正式版为 \(number)"
                    alert.informativeText = "无法识别当前版本，请手动核对。"
                    page = URL(string: "https://github.com/vzina/PalStats/releases")
                }
            } catch {
                alert.messageText = "无法检查更新"
                alert.informativeText = "未能获取 GitHub 正式版信息。请检查网络后重试，或直接查看发布页面。"
                page = URL(string: "https://github.com/vzina/PalStats/releases")
            }
            if page != nil { alert.addButton(withTitle: "查看发布页面") }
            alert.addButton(withTitle: page == nil ? "好" : "取消")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn, let page { NSWorkspace.shared.open(page) }
        }
    }
}
