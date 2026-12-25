import Foundation

struct AppVersion {
    static let current = AppVersion(info: Bundle.main.infoDictionary ?? [:])
    let number: String
    var isBeta: Bool { version != number }
    let version: String
    let build: String

    init(info: [String: Any]) {
        number = info["CFBundleShortVersionString"] as? String ?? L("开发版", "Development Build")
        build = info["CFBundleVersion"] as? String ?? ""
        // Apple 的测试构建号可带 b 后缀，例如 3b2。正式构建号不加标记。
        if let suffix = build.range(of: #"b[0-9]+$"#, options: .regularExpression) {
            version = "\(number) Beta \(build[suffix].dropFirst())"
        } else {
            version = number
        }
    }

    var label: String {
        build.isEmpty ? version : L("\(version)（构建号 \(build)）", "\(version) (Build \(build))")
    }
}
