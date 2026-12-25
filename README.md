# PalStats

轻量 macOS 菜单栏系统监控工具。继承 SystemPal 5.2 的简约克制风格：菜单栏纯文字指标 + 单击悬浮详情面板，无花哨动画、无复杂仪表盘。

**所有数据均在本地计算，不上传任何用户数据，无需登录账号。**

- 最低支持：macOS 13 (Ventura)（`Package.swift` 与 `Resources/Info.plist` 中可配置）
- 架构：Apple Silicon (arm64) + Intel (x86_64) universal
- 技术栈：Swift 5.9+ / SwiftUI + AppKit 混合（菜单栏用 AppKit `NSStatusItem`，面板与设置用 SwiftUI）；零第三方依赖
- 形态：`LSUIElement` 菜单栏常驻应用，无 Dock 图标

## 功能清单

| 功能 | 说明 |
|---|---|
| 菜单栏实时监控 | CPU / 内存 / 网络上下行 / 磁盘读写；指标可开关、拖拽排序、紧凑模式；刷新频率三档（低 5s / 中 2s / 高 1s，默认中档）；**P/E 核分栏展示**（Apple Silicon 专属开关，无集群数据自动回退总负载） |
| 单击弹出详情面板 | 各指标 2~5 分钟趋势折线（时长可调；**温度/风扇趋势图**随 Helper 数据自动出现）；应用列表（按名称、汇总 CPU 或内存排序，悬停查看子进程数）；内存详情（App 内存/文件缓存/交换分区）；【释放文件缓存】按钮；电池信息（电量/循环/健康）；传感器（有数据才渲染）；打开活动监视器快捷按钮 |
| 系统盘空间 | 详情面板显示已用、可用和总量。偏好设置 → 菜单栏 → 磁盘，可选读写速度、剩余空间、已用百分比、容量饼图、饼图 + 剩余空间或容量圆环。图形显示已用比例；剩余超过 20% 为正常，10%～20% 为注意，不足 10% 为紧张。状态色可在外观细节调整。 |
| 右键快捷菜单 | 偏好设置 / 释放缓存 / 退出 |
| 告警系统 | CPU / 温度 / 内存 / 系统盘剩余空间（% 或十进制 GB）；**默认全部关闭**。连续 3 个有效样本越限后标红并提醒一次，恢复后才能再次触发。容量缓存不会被重复计数。 |
| 偏好设置 | 菜单栏：布局、开关、排序与外观细节；告警：各项通知及独立的内存操作；通用：开机自启、刷新频率、面板时长、主题及权限说明 |
| 传感器（可选） | CPU/GPU 温度、风扇转速，经随包 Helper（`palstats-helper`）读取 SMC；**读取失败/Helper 缺失时自动隐藏，不崩溃** |

## 功能边界与诚实说明（禁止夸大）

1. **释放文件缓存**：在面板或右键菜单中手动点击后，非沙盒版通过系统授权对话框请求执行固定命令 `/usr/sbin/purge`。可以取消，不保存密码，不以管理员身份运行主应用。仅尝试回收文件缓存，不回收 App 内存，不保证提速。
2. **温度/风扇（SMC）**：仅通过独立 Helper 只读 AppleSMC 私有接口，不控制风扇。[协议参考](https://github.com/beltex/SMCKit) · [芯片测点参考](https://github.com/exelban/stats/blob/master/Modules/Sensors/values.swift)。M 系列显示可读 CPU、GPU 测点各自的平均温度，不是最高核心温度；Intel 按优先级选择可用测点。菜单栏和告警只用 CPU 温度，不用 GPU、SSD 或未知读数替代。菜单栏及趋势展示各次采样的最高风扇转速，硬件区列出每台风扇，真实 0 RPM 与缺测分开处理。
3. **应用用量与退出**：当前会话的普通应用每个实例一行，包含最小化的应用。同一用户的子进程沿父子关系归入最近的普通应用，独立应用不重复计算。无法读取、已脱离进程树或由系统单独托管的服务可能不计入。CPU 只汇总有差分基准的进程，多核可超过 100%；内存是各进程物理占用之和，非共享页去重值。二次确认后校验系统白名单、用户、路径和启动时间，只向原应用请求正常退出，不逐个终止子进程。
4. **内存口径**：绿色为空闲页（扣除预读页），蓝色为文件支持页估算的缓存，黄色为 App 与其他占用（含压缩器物理占用），红色为固定内存。黄色按物理总量扣除其余三项估算，不等同活动监视器的 App 内存。占用率及告警使用黄、红两项之和占总量的比例。交换空间单列，不计入饼图。偏好设置 → 菜单栏 → 内存 → 经典四色，可在菜单栏显示相同图例。CPU 和内存同时开启时，可在任一行选择合并图标；重新选择独立样式即可解除合并。点击面板内的实时读数可切换横向趋势图。
5. **通知**：主动开启告警或自动回收提醒时，若尚未决定则请求通知授权。拒绝后指标告警仍驱动菜单栏变色。临时签名开发版的通知可能不可达。
6. **明确不做**：per-app 网络统计（需私有 API）、截图/音乐/媒体等无关小工具、大量传感器仪表盘。

## 采样与读数

- 面板打开后立即读取应用内存，约 350 毫秒后补上 CPU，随后每 5 秒刷新；关闭后停止扫描。排序、选中项按同一进程实例保留，应用重启后不沿用旧选择。
- 悬停趋势曲线查看最近的真实采样时间和数值，缺测处不插值。点击下载或上传查看本地自然日内、应用运行期间的收发流量。仅读取 64 位接口计数，排除常见隧道、虚拟桥及回环接口，不保证覆盖所有虚拟网络。按设备计算差分；跨日、休眠、接口重建等无效区间不计。仅在本机保存日期和合计，异常退出可能少计最后约一分钟。
- 面板关闭后，未常显的 CPU、网络和磁盘读写按约 5～6 秒的节奏保留历史，CPU 告警启用时不降低 CPU 采样频率。屏幕休眠、会话退出前台或低电量时降低非必要刷新，系统睡眠停止采样，唤醒重新建立差分基准。
- 内存压力取自系统事件，尚未收到明确状态时隐藏；不是根据已用百分比推断。电池信息约每分钟读取，健康和循环次数缓存 30 分钟。接电未充电与充电中分别展示，剩余时间只在系统能提供有效放电估算时显示。

## 工程结构

```
PalStats/
├── Package.swift                  # SwiftPM 工程（macOS 13+）
├── Makefile                       # make app / run / test / clean
├── Resources/Info.plist           # LSUIElement、最低版本
├── Scripts/
│   ├── make_app.sh                # 开发调试：组装 .app + ad-hoc 签名
│   └── sign_and_package.sh        # 正式发布：universal 双架构 + Developer ID + 公证
├── Sources/
│   ├── PalStats/
│   │   ├── App/                   # 入口与组装（PalStatsApp / AppDelegate）
│   │   ├── MenuBarAgent/          # 菜单栏：StatusItem、指标渲染、左右键分流、告警着色
│   │   ├── MonitorService/        # 采样服务：引擎 + 6 采样器 + 趋势缓冲 + HelperLauncher
│   │   │   └── Samplers/          # CPU / 内存 / 网络 / 磁盘 / 电池 / 传感器
│   │   ├── MemoryHelper/          # 内存三分读取 + purge 缓存释放
│   │   ├── ProcessManager/        # 进程列表 / 终止 / 系统白名单
│   │   ├── AlertService/          # 阈值评估（防抖+滞回）/ 通知 / 图标变色
│   │   ├── PopoverView/           # 悬浮面板：趋势图 / 内存详情 / 进程列表 / 硬件 / 快捷操作
│   │   ├── Settings/              # UserDefaults 持久化 + 五组设置页
│   │   └── Support/               # 格式化工具、沙盒能力探测（AppCapabilities）
│   └── palstats-helper/           # SharedHelper：SMC 传感器读取 CLI（JSON 输出）
└── Tests/PalStatsTests/           # 37 项单元/冒烟测试
```

数据层与视图层完全解耦：`MonitorEngine` 是唯一采样源（utility QoS 后台队列），快照经主线程观察者分发给菜单栏渲染、面板模型、告警服务；视图层不直接触碰系统 API。

## 构建与运行

### 开发调试

```bash
make app        # 编译 + 组装 build/PalStats.app（ad-hoc 签名）
make run        # 启动（菜单栏出现指标文字）
make test       # 单元测试（37 项，含本机真实系统 API 冒烟）
```

或用 Xcode：`open Package.swift`，选择 PalStats scheme 运行。

验证 Helper 传感器读取（可选）：

```bash
./.build/debug/palstats-helper sensors
# → {"ok":true,"temperatures":[{"label":"...","value":45.2,"unit":"°C"}],"fans":[...]}
```

### 正式发布（Developer ID 签名 + 公证）

前置条件：

1. 钥匙串中有 **Developer ID Application** 证书；
2. 创建 notarytool 凭证 profile（一次性）：
   ```bash
   xcrun notarytool store-credentials "palstats-notary" \
       --apple-id "you@example.com" --team-id "TEAMID"
   ```

打包：

```bash
export PALSTATS_SIGN_ID="Developer ID Application: Your Name (TEAMID)"
export PALSTATS_NOTARY_PROFILE="palstats-notary"
./Scripts/sign_and_package.sh          # universal 构建 → 签名 → 公证 → staple
./Scripts/sign_and_package.sh --build-only   # 仅构建验证（不签名）
```

脚本要点：双架构 `lipo` 合并；先签内层 Helper 再签外层 App；`--options runtime`（hardened runtime，公证要求）+ `--timestamp`；无自定义 entitlements（最小权限）。

## 权限说明

| 能力 | 权限 | 说明 |
|---|---|---|
| CPU/内存/网络/磁盘/电池统计 | **无需任何权限** | 全部系统公开 API（host_statistics64 / getifaddrs / IOKit 注册表 / IOKit 电池服务），最小权限原则 |
| 通知 | 用户授权（可选） | 仅首次开启告警时请求一次；拒绝后静默降级为仅图标变色 |
| 温度/风扇 | 无系统权限，依赖随包 Helper | SMC 私有接口读取失败自动隐藏；不装特权组件、不索取 root |
| 退出应用 | 无特殊权限 | 仅请求当前用户的普通应用正常退出 |
| 释放缓存 | 需要管理员权限（用户自行决策） | 手动操作时按需授权；启动和后台不请求提权 |
| 开机自启 | 无 | SMAppService（macOS 13+），注册失败自动恢复开关状态 |

## 沙盒（App Store）vs 非沙盒差异

| 能力 | 非沙盒版（当前） | App Store 沙盒版 |
|---|---|---|
| CPU/内存/网络/磁盘/电池 | ✅ | ✅（公开 API 不受沙盒限制） |
| 趋势图/面板/设置/告警/通知 | ✅ | ✅ |
| 温度/风扇（执行 Helper） | ✅ | ❌ 沙盒禁止执行外部进程 → 整块隐藏 |
| 释放文件缓存（purge） | ⚠️ 需管理员权限 | ❌ 沙盒禁止 → 按钮隐藏 |
| 退出应用 | ⚠️ 仅同用户普通应用 | ❌ 沙盒版列表只读 |
| 开机自启 | ✅ SMAppService | ✅（需有效签名） |

**沙盒能力开关已落地**（`Support/AppCapabilities.swift`）：运行时通过 `com.apple.security.app-sandbox` entitlement 探测沙盒状态，自动隐藏受限能力——

- 沙盒构建：`./Scripts/make_app.sh debug sandbox`（注入 entitlements 并签名）；
- 已实测：沙盒版正常启动，Helper 子进程不再拉起（温度/风扇/相关菜单项自动消失），内存详情与进程列表显示只读说明；非沙盒版 Helper 轮询正常；
- 防御性兜底：`CacheReclaimer` / `ProcessTerminator` / `HelperLauncher` 内部同样有沙盒 guard，任何调用路径都不会在沙盒下触碰受限 API。

正式上架 App Store 仍需：Provisioning Profile + App Store 分发证书签名（`sign_and_package.sh` 的公证流程适用于非沙盒 Developer ID 分发）。

## 已知限制

- **ad-hoc 开发版**：macOS 可能对未签名/自签名应用加强 Gatekeeper 拦截；通知投递可能不稳定。正式使用请走 Developer ID + 公证。
- **SMC 键名差异**：机型与系统更新可能导致部分测点失效，读取不到时隐藏。CPU 温度告警只计入独立的 Helper 读数，连续 3 次达到阈值才提醒。
- **purge 权限**：手动授权不授予后台持续权限。普通权限下自动释放仅尝试发出手动操作提醒，需要允许通知。
- **传感器趋势粒度**：仅面板可见、菜单栏显示传感器或启用温度告警时轮询，通常 15 秒，节能时 30 秒，失败退避至 120 秒。无需求时不运行辅助程序，关闭期间无温度历史；告警只计独立样本。
- **多显示器/多空间**：面板跟随点击的 StatusItem 定位，未做跨空间特殊处理。

## 测试

```bash
make test
```

覆盖：趋势缓冲裁剪、采样器真实 API 冒烟（本机）、白名单拦截规则、进程列表读取、告警防抖/滞回/默认关闭、Helper JSON 解析与合理性过滤、降级路径（Helper 缺失 → 空组）。
