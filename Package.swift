// swift-tools-version:5.9
// PalStats 工程定义（SwiftPM）。
//
// 说明：
// - 原计划使用 XcodeGen 生成 .xcodeproj；因构建环境无法安装 xcodegen（brew 权限限制），
//   改用 SwiftPM + Scripts/make_app.sh 组装 .app（含 Info.plist / LSUIElement / ad-hoc 签名）。
// - Xcode 可直接 File > Open 打开 Package.swift 进行开发调试。
// - 最低支持 macOS 13（Ventura）；升级最低版本时同步修改 platforms 与 Resources/Info.plist 的 LSMinimumSystemVersion。
import PackageDescription

let package = Package(
    name: "PalStats",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"
        ),
        // 主 App（菜单栏应用，LSUIElement，无 Dock 图标）
        .executableTarget(
            name: "PalStats",
            dependencies: ["Sparkle"],
            path: "Sources/PalStats",
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // SharedHelper：独立命令行工具（温度/风扇传感器读取）。
        // 本批次为占位实现；完整 SMC 读取在「传感器迭代」批次完成。
        .executableTarget(
            name: "palstats-helper",
            path: "Sources/palstats-helper"
        ),
        .testTarget(
            name: "PalStatsTests",
            dependencies: ["PalStats"],
            path: "Tests/PalStatsTests"
        ),
    ]
)
