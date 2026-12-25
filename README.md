# PalStats

PalStats 是一款常驻 macOS 菜单栏的系统监控工具。你可以在菜单栏查看实时指标，单击展开趋势和资源用量。监控数据仅在本机处理，无需登录，不上传用户数据。

**系统要求：** macOS 13 Ventura 或更高版本，支持 Apple Silicon 和 Intel Mac。

[下载版本](https://github.com/vzina/PalStats/releases) · [报告问题](https://github.com/vzina/PalStats/issues) · [发布指南](docs/releasing.md)

## 安装与启动

在 GitHub Releases 中选择一个版本，下载名称带有 `Universal` 的安装包。两种格式包含相同的应用，任选一种即可：

- **DMG**：打开磁盘映像，将 PalStats 拖到 `Applications`，然后推出磁盘映像。
- **ZIP**：解压后，将 PalStats 拖到「应用程序」文件夹。

从「应用程序」打开 PalStats。应用不显示 Dock 图标，请在屏幕顶部的菜单栏查看指标。

> 自动发布的安装包使用临时签名（ad-hoc），未经 Apple 公证。macOS 可能阻止打开。请确认下载来源；对来源有疑问时不要运行。可按[发布指南](docs/releasing.md)核对文件完整性，或从源码构建。

## 使用方法

| 操作 | 用途 |
| --- | --- |
| 单击菜单栏指标 | 查看 CPU、内存、网络、磁盘、进程和可用的硬件信息 |
| 单击面板中的实时读数 | 切换趋势图，显示最近 2～5 分钟的数据 |
| 右键单击菜单栏指标 | 打开偏好设置、释放文件缓存或退出 |
| 偏好设置 → 菜单栏 | 开关指标、拖动排序、选择数字或图形样式、调整颜色 |
| 偏好设置 → 告警 | 设置 CPU、内存和温度阈值。告警默认关闭 |
| 偏好设置 → 通用 | 设置开机自启、主题和刷新间隔（1、2 或 5 秒，默认 2 秒） |

## 如何理解读数

- **CPU**：支持在 Apple Silicon 上分开显示性能核与能效核负载。无法获取分组数据时显示总负载。
- **内存**：经典四色图中，绿色表示空闲，蓝色表示文件缓存，黄色表示 App 与其他占用，红色表示固定内存。黄色是扣除其余三类后的估算值，含压缩器的物理占用，不等同于「活动监视器」的 App 内存。占用率和告警按黄色与红色之和计算，交换空间单列。CPU 和内存同时开启时可合并图标。
- **系统盘**：菜单栏可显示读写速度、剩余空间、已用百分比或容量图。图形表示已用比例，颜色按剩余比例判断：超过 20% 为正常，10%～20% 为注意，低于 10% 为紧张。
- **温度和风扇**：辅助程序 `palstats-helper` 仅读取 AppleSMC，不控制风扇。M 系列分别显示可读 CPU、GPU 测点的平均温度；Intel 按优先级选择可用测点。菜单栏和温度告警仅使用 CPU 温度。风扇摘要显示最高转速，硬件区按风扇列出。读不到数据时隐藏对应项，缺测不等于 0 RPM。
- **电池**：有可用数据时显示电量、循环次数和健康度。没有内置电池的 Mac 不显示这一栏。

## 权限与操作范围

常规监控不需要管理员权限。以下操作由用户主动开启或确认：

| 操作 | 权限与限制 |
| --- | --- |
| 指标告警 | 连续 3 次越限后菜单栏标红。允许系统通知后可接收提醒；拒绝通知不影响标红。临时签名版本的通知投递可能受限 |
| 释放文件缓存 | 手动操作时由系统请求管理员授权，允许取消。只执行 `/usr/sbin/purge`，不保存密码，不释放 App 内存，也不保证提速。后台不会弹出提权请求 |
| 结束进程 | 仅限当前用户的普通进程，需二次确认。受保护的系统进程不可结束。操作前请保存工作 |
| 开机自启 | 可在偏好设置中关闭，也可在 macOS 的登录项设置中管理 |

## 从源码构建

需要 macOS、Xcode 和 Swift 5.9 或更高版本。项目使用 Swift Package Manager、SwiftUI 和 AppKit，不依赖第三方 Swift 包。

```bash
git clone https://github.com/vzina/PalStats.git
cd PalStats
swift test --jobs 4
make run
```

`make run` 会构建并打开本机架构的调试版。只构建应用可运行 `make app`；使用 Xcode 开发可运行 `open Package.swift`。部分测试使用真实系统接口，建议在已登录的 macOS 桌面会话中运行。

| 目录 | 内容 |
| --- | --- |
| [Sources/PalStats](Sources/PalStats) | 菜单栏、详情面板、采样、告警、进程与偏好设置 |
| [Sources/palstats-helper](Sources/palstats-helper) | 温度和风扇读取工具 |
| [Tests/PalStatsTests](Tests/PalStatsTests) | 单元测试和系统接口测试 |
| [Scripts](Scripts) | 开发构建、通用包组装、签名与公证 |

维护者请参阅[发布指南](docs/releasing.md)，了解如何推送版本标签、验证安装包或使用 Developer ID 签名。
