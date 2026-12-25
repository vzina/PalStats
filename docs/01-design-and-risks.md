# PalStats 设计文档 · 第一轮（目录结构 / 模块职责 / 技术风险评估）

> 版本：v1.0 ｜ 日期：2026-12-25
> 环境基线：macOS 15.3.1 · Xcode 16.4 · 最低支持目标 macOS 13 Ventura（代码内可配置）
> 状态：**待用户确认后进入编码**

---

## 一、产品边界（再次确认，防止范围蔓延）

**只做**：菜单栏指标监控、悬浮详情面板（趋势图 / 进程 TOP / 内存详情 / 缓存释放 / 电池与传感器）、右键快捷菜单、阈值告警、偏好设置、本地计算零上传。

**绝不做**：截图、音乐/媒体、歌词、壁纸等任何额外小工具；不做 Stats/iStat Menus 式多标签复杂仪表盘。

---

## 二、工程目录结构

```
PalStats/
├── project.yml                     # XcodeGen 工程定义（推荐，避免手写 pbxproj）
├── Makefile                        # 便捷命令：generate / build / run / package
├── README.md                       # 构建、签名、权限、功能边界说明
├── docs/
│   ├── 01-design-and-risks.md      # 本文档
│   └── 02-permission-guide.md      # 权限引导文案（供 App 内引导与 README 引用）
│
├── PalStats/                       # ── 主 App Target（非沙盒为主，沙盒差异见注释）──
│   ├── App/
│   │   ├── PalStatsApp.swift       # @main 入口；LSUIElement=YES（无 Dock 图标）
│   │   ├── AppDelegate.swift       # AppKit 生命周期：组装各模块、启动采样引擎
│   │   ├── BuildConfig.swift       # 最低系统版本、刷新档位等编译期可配置项
│   │   └── Resources/
│   │       ├── Info.plist
│   │       └── Assets.xcassets     # 菜单栏模板图标（template image，随系统着色）
│   │
│   ├── MenuBarAgent/               # 【模块 1】菜单栏管理、图标渲染、指标编排
│   │   ├── StatusItemController.swift   # NSStatusItem 创建、单击弹面板、右键菜单
│   │   ├── MenuBarMetricsView.swift     # 菜单栏内联指标文字渲染（NSHostingView 或 NSAttributedString）
│   │   ├── MetricItem.swift             # 指标枚举（CPU/内存/网络/磁盘/温度/风扇）+ 开关与排序模型
│   │   └── CompactLayout.swift          # 紧凑模式布局策略（间距、字号、分隔符）
│   │
│   ├── MonitorService/             # 【模块 2】采样服务（纯数据层，无 UI 依赖）
│   │   ├── MonitorEngine.swift          # 统一定时调度（低/中/高档位）、生命周期、容错包装
│   │   ├── MetricSnapshot.swift         # 全量指标快照结构体（一次采样产出一份）
│   │   ├── TrendStore.swift             # 环形缓冲：2~5 分钟趋势数据（按档位计算容量）
│   │   └── Samplers/
│   │       ├── CPUSampler.swift         # host_processor_info 逐核负载；hw.perflevel0/1 区分 P/E 核
│   │       ├── MemorySampler.swift      # vm_statistics64：占用/缓存/交换
│   │       ├── NetworkSampler.swift     # getifaddrs if_data 字节计数差分 → 上下行速率
│   │       ├── DiskSampler.swift        # IOKit IOBlockStorageDriver Statistics 差分 → 读写速度
│   │       ├── SensorSampler.swift      # 通过 SharedHelper 读取温度/风扇（无 Helper 则返回 nil）
│   │       └── BatterySampler.swift     # IOKit IOPowerSources：电量、循环次数、健康
│   │
│   ├── MemoryHelper/               # 【模块 3】内存信息读取 + 缓存释放
│   │   ├── MemoryInfoReader.swift       # App 内存（proc_pid_rusage 汇总）/ 文件缓存 / swap 拆分
│   │   └── CacheReclaimer.swift         # 释放文件缓存（能力边界见风险表 #4，附诚实提示文案）
│   │
│   ├── ProcessManager/             # 【模块 4】进程列表、终止、白名单
│   │   ├── ProcessListProvider.swift    # libproc：proc_listpids + proc_pidinfo，CPU/内存排序 TOP N
│   │   ├── ProcessTerminator.swift      # kill(SIGTERM→SIGKILL 升级)、二次确认、失败静默
│   │   └── SystemProcessWhitelist.swift # 系统关键进程白名单（launchd/kernel/WindowServer 等）
│   │
│   ├── AlertService/               # 【模块 5】告警、通知、图标状态
│   │   ├── AlertEvaluator.swift         # 阈值判断（CPU/温度/内存），防抖（持续 N 次才触发）
│   │   ├── NotificationService.swift    # UNUserNotificationCenter 系统通知（默认全关）
│   │   └── IconStateBridge.swift        # 告警态 → StatusItem 图标着色/文字变色
│   │
│   ├── Settings/                   # 【模块 6】持久化配置 + 偏好设置页
│   │   ├── AppSettings.swift            # UserDefaults + ObservableObject（@Published 驱动 UI）
│   │   ├── SettingsKeys.swift           # 所有 key 集中定义，含默认值
│   │   └── SettingsWindow/
│   │       ├── SettingsView.swift       # SwiftUI TabView 分组设置窗口
│   │       ├── MenuBarSettingsTab.swift # 指标开关、拖拽排序、紧凑布局、刷新频率档位
│   │       ├── PanelSettingsTab.swift   # 图表时长（2~5 分钟）、跟随系统主题
│   │       ├── MemorySettingsTab.swift  # 内存阈值、阈值行为（仅通知/自动释放，默认仅通知）
│   │       ├── AlertSettingsTab.swift   # 各指标阈值 + 通知开关（默认全关）
│   │       └── GeneralSettingsTab.swift # 开机自启（SMAppService）、权限引导、Helper 安装入口
│   │
│   ├── PopoverView/                # 【模块 7】弹出悬浮面板
│   │   ├── PopoverPanelController.swift # NSPopover + NSHostingController 桥接
│   │   ├── DetailPanelView.swift        # 面板根视图（尺寸克制：约 320×420）
│   │   ├── TrendChartView.swift         # 轻量折线图（SwiftUI Path/Canvas，自绘，无第三方库）
│   │   ├── ProcessListView.swift        # TOP 进程列表 + 选中结束 + 二次确认
│   │   ├── MemoryDetailView.swift       # App 内存/文件缓存/交换分区 + 释放按钮 + 边界提示
│   │   ├── HardwareInfoView.swift       # 电池（循环/健康）+ 传感器（无数据即隐藏，不占位）
│   │   └── QuickActionsView.swift       # 「打开活动监视器」快捷按钮等
│   │
│   └── Support/
│       ├── PermissionGuide.swift        # 首次启动温和权限引导（通知等，非强制）
│       └── Log.swift                    # 轻量本地日志（os_log），错误静默不刷屏
│
├── SharedHelper/                   # 【模块 8】独立命令行辅助工具（传感器读取）
│   ├── main.swift                      # CLI 入口：palstats-helper sensors → 输出 JSON
│   ├── SMCSensorReader.swift           # IOKit AppleSMC 读取温度/风扇键值（含键名探测）
│   ├── HelperLauncher.swift            # （主 App 内）定位并调用 Helper、超时与容错
│   └── Info.plist
│
├── Scripts/
│   ├── sign_and_package.sh              # Developer ID 签名 + 打包 +（可选）公证
│   └── install-helper.sh                # Helper 安装/权限引导入口脚本
│
└── Tests/
    └── PalStatsTests/
        ├── TrendStoreTests.swift
        ├── WhitelistTests.swift
        └── AlertEvaluatorTests.swift
```

> 说明：用户规格中的 `SharedHelper` 即上表模块 8（独立 CLI 传感器工具）；主 App 内 `HelperLauncher` 负责调用与容错。

---

## 三、模块职责清单

| # | 模块 | 职责 | 关键 API / 技术 | 依赖方向 |
|---|------|------|----------------|----------|
| 1 | MenuBarAgent | NSStatusItem 生命周期；单击→Popover，右键→快捷菜单；菜单栏指标文字/图标渲染；紧凑模式 | AppKit：NSStatusItem、NSPopover、NSHostingView | → MonitorService（只读快照）、→ AlertService（图标状态） |
| 2 | MonitorService | 唯一定时源；按档位（低 5s/中 2s/高 1s，可配）采样；产出 MetricSnapshot；维护 2~5 分钟趋势环形缓冲；单采样器异常不影响整体 | host_processor_info、vm_statistics64、getifaddrs、IOKit | 纯数据层，不 import SwiftUI |
| 3 | MemoryHelper | 内存三分（App 内存 / 文件缓存 / 交换）；释放文件缓存 | proc_pid_rusage、vm_statistics64、purge(受限时降级) | → MonitorService 数据 |
| 4 | ProcessManager | 进程 TOP 列表（CPU/内存排序）；终止进程（SIGTERM→SIGKILL）；白名单拦截；二次确认由 UI 层负责 | libproc（proc_listpids/proc_pidinfo）、kill(2) | → 白名单常量 |
| 5 | AlertService | 阈值评估（防抖）；系统通知；图标告警态；默认全关 | UserNotifications、Combine | → Settings、→ MenuBarAgent |
| 6 | Settings | UserDefaults 持久化 + @Published 响应式分发；五个分组设置页 | UserDefaults、SMAppService（开机自启，macOS 13+） | 被所有模块读取 |
| 7 | PopoverView | 悬浮面板：趋势图、进程、内存详情、硬件信息、快捷按钮；数据只经 MonitorService 快照流入 | SwiftUI（Path 自绘折线图） | → MonitorService、ProcessManager、MemoryHelper |
| 8 | SharedHelper | 独立 CLI：读取 SMC 温度/风扇，JSON 输出；主 App 以子进程调用，失败即隐藏相关 UI | IOKit AppleSMC（键名探测，见风险 #1） | 独立进程，与主 App 解耦 |

**数据流（单向）**：`Samplers → MonitorEngine → MetricSnapshot → (MenuBarAgent 渲染 / PopoverView 渲染 / AlertService 评估)`，UI 不直接触碰系统 API。

---

## 四、技术风险评估表

| # | 风险项 | 等级 | 说明 | 应对 / 替代方案 |
|---|--------|------|------|----------------|
| 1 | **温度/风扇读取（核心风险）** | 🔴 高 | macOS 无公开温度/风扇 API。IOKit AppleSMC 属未文档化接口；M 系列 SMC 键数量庞大且因机型而异，键名探测可能失败；未来系统版本随时可能收紧。 | ① 独立签名 SharedHelper 子进程读取，失败超时即放弃；② 无数据时温度/风扇项**自动隐藏**，绝不崩溃；③ MVP 阶段可整体延后该能力（符合你的迭代计划）；④ 备选：若 SMC 路线被堵，只能提示用户借助外部工具，本产品不内置。 |
| 2 | **释放文件缓存能力边界** | 🔴 高 | 真正回收文件缓存的 `purge` 命令需要 root；普通权限 App 无法执行。即使用 sudo，macOS 自带内存管理也会立即回填，**不能保证加速**。 | ① 实现为"尝试性回收"：检测可用手段（如用户已授权的特权路径）执行，不可用则仅执行无害的内存压力提示；② UI 文案如实说明"仅辅助回收缓存，macOS 自带内存管理，不保证加速效果"，禁止夸大；③ 不引入 SMJobBless 特权 Helper（过度工程，且上架审核风险高）。 |
| 3 | **进程终止权限** | 🟠 中 | 非 root 只能杀**同用户**进程；系统守护进程、其他用户进程杀不掉（这是系统保护，非缺陷）。沙盒版完全禁止 kill 其他进程。 | ① 白名单拦截系统关键进程（launchd、kernel、WindowServer、loginwindow 等）；② 杀前 SIGTERM，2 秒未退出再 SIGKILL；③ 失败静默 + 列表内提示"权限不足"；④ 二次确认弹窗在 UI 层实现；⑤ 沙盒版注释标注：App Store 版该功能受限。 |
| 4 | **P/E 核分开展示** | 🟠 中 | `hw.perflevel0.logicalcpu_max` / `perflevel1` 可区分 P/E 核数量（仅 Apple Silicon）；逐核负载与 P/E 的映射需按核序推断，Intel 无此概念。 | ① 仅 Apple Silicon 显示 P/E 分组，Intel 自动回退为总负载；② 映射不精确时降级显示"大核/小核平均"；③ 设置项提供开关。 |
| 5 | **App 内存精确归因** | 🟠 中 | 遍历所有进程的 phys_footprint 需逐进程 proc_pid_rusage，进程多时有开销；部分系统进程读不到。 | ① 用 proc_pid_rusage（公开 API）汇总，控制采样频率；② 读不到的进程计入"其他"，不报错；③ 文件缓存/交换用 vm_statistics64 公开数据，口径在 UI 注明。 |
| 6 | **系统通知稳定性** | 🟡 低-中 | 未公证/临时签名的开发版通知偶发不可达；通知需用户授权。 | ① 首次启动温和引导授权（可拒绝，不阻塞）；② 开发环境用 ad-hoc 签名验证；③ 正式包走 Developer ID + 公证。 |
| 7 | **开机自启** | 🟡 低 | SMAppService.mainApp 需 macOS 13+ 且 App 需有效签名，开发版偶需手动在系统设置中确认。 | 用 SMAppService（非已废弃的 ServiceManagement 旧 API），失败时引导用户手动开启。 |
| 8 | **高频采样耗电/自占用** | 🟡 低 | 1s 档位持续采样会增加自身 CPU。 | ① 档位默认"中"（2s）；② 面板关闭时自动降频（菜单栏最低需求频率即可）；③ 单次采样全链路微秒级 C API，开销可控；④ 提供"面板关闭时暂停趋势记录"选项。 |
| 9 | **沙盒 vs 非沙盒能力差异** | 🟡 低 | App Store 沙盒版：禁 kill 其他进程、禁 purge、禁调用外部 Helper 读 SMC、禁 IOKit 部分接口。 | 主版本按**非沙盒**开发（菜单栏监控工具惯例）；如需沙盒版，以上功能按 Capability Flag 降级隐藏，代码内注释标注每一处差异。 |
| 10 | **工程文件生成方式** | 🟡 低 | 手写 .xcodeproj/pbxproj 易错且难 review。 | 用 XcodeGen（project.yml 纯文本、可 diff、可 CI）；README 写明 `brew install xcodegen && make generate`。若你偏好手建工程也可改为直接提供 pbxproj。 |
| 11 | **第三方依赖** | 🟢 无 | 图表自绘（SwiftUI Path），无 SPM 第三方包。 | 零依赖，控制体积与审计面。 |
| 12 | **深色/浅色主题跟随** | 🟢 无 | 标准能力。 | NSPopover/SwiftUI 自动跟随 NSApp.effectiveAppearance，设置项仅控制是否强制。 |

### 明确不可行 / 需替代的项（按你的要求先列出）

1. **温度/风扇**：无公开 API → 只能走 SharedHelper + SMC 探测路线，且必须接受"随时可能失效"的现实；失效即隐藏。MVP 按你的指示延后。
2. **释放缓存加速**：无 root 时无法真正 purge → 实现为尽力而为 + 诚实文案，不假装有效。
3. **杀掉系统进程**：系统层面禁止 → 白名单直接拦截，UI 提示"受系统保护"。

---

## 四·五、已确认的降级策略（用户确认，2026-12-25）

1. **温度/风扇**：采用 SMC 私有接口 + 独立 Helper 作为**可选能力**；机型差异大、macOS 更新后可能失效；读取失败时对应指标**自动隐藏**。
2. **内存释放**：不做虚假"清理内存"宣传；如实现 purge 需**管理员权限**；UI 明确说明：仅释放文件缓存、不回收 App 内存、效果有限。
3. **进程终止**：允许退出用户自有普通进程；内置核心系统进程白名单做 UI 拦截；捕获 EPERM 等保护错误，提示"受系统保护"，**不强行尝试**终止受保护进程。
4. 以上三处能力全部实现降级容错，不假设一定成功。

---

## 五、关键技术决策（待确认）

| 决策点 | 建议 | 备选 |
|--------|------|------|
| 工程管理 | XcodeGen `project.yml` + Makefile | 手写 pbxproj / SwiftPM 拼装 .app |
| 最低版本 | macOS 13（Ventura），`BuildConfig.swift` 单点可改 | 14/15 |
| 菜单栏渲染 | NSStatusItem.button + NSAttributedString 文字指标（省资源） | NSHostingView（更灵活但开销略高） |
| 趋势图 | SwiftUI Path 自绘折线，2~5 分钟环形缓冲 | Swift Charts（框架，体积稍大） |
| 配置持久化 | UserDefaults + @Published（轻量） | SwiftData（对当前规模过重） |
| 采样架构 | 单引擎多采样器，统一档位调度，主线程外计算 | 每指标独立 Timer（易漂移） |
| Helper 形态 | 独立 CLI 子进程 + JSON  stdout，超时 1s 即放弃 | XPC Helper（更重，MVP 不需要） |

---

## 六、迭代路线（对齐你的指令）

- **第 1 轮（本文档）**：结构 + 职责 + 风险 → 等你确认
- **MVP**（你说"进入 MVP 开发"时）：菜单栏指标 + 内存监控 + 弹出面板 + 手动释放缓存 + 基础设置；温度/风扇/告警延后
- **迭代告警**（你说"迭代告警"时）：单独扩充 AlertService
- **传感器迭代**：SharedHelper + 面板硬件区

---

*本文档为第一轮交付物，未包含任何实现代码。确认后按模块分批输出。*