# PalStats 发布指南

[返回项目首页](../README.md) · [查看工作流](../.github/workflows/release.yml) · [运行记录](https://github.com/vzina/PalStats/actions) · [已发布版本](https://github.com/vzina/PalStats/releases)

## 选择发布方式

| 目的 | 操作 | 结果 |
| --- | --- | --- |
| 创建 GitHub Release | 推送新的 `vX.Y.Z` 标签 | 临时签名的通用 ZIP、DMG、SHA-256 校验文件和自动生成的更新说明 |
| 本地验证安装包 | 运行 `--release` | 相同格式的文件，不创建标签，不上传 |
| 使用 Apple 开发者证书分发 | 在本机运行 Developer ID 签名与公证流程 | 签名并附加公证票据的应用，不会自动上传至 GitHub |

GitHub Release 是版本发布记录，不代表 Apple 已认证应用。自动发布不读取 Apple 证书，也不会上传本机已公证的应用。

## 配置应用内升级

首次发布前，在 GitHub Actions 配置仓库变量 `SPARKLE_PUBLIC_KEY` 和同一密钥对的仓库机密 `SPARKLE_PRIVATE_KEY`。本项目使用 Base64 编码的 32 字节 Ed25519 公钥和私钥种子。生产密钥已配置时不要重新生成。维护者请妥善备份原密钥：本机登录钥匙串的项目为 `PalStats Sparkle Updates`，账号为 `vzina/PalStats`。不要输出、提交或通过聊天传递私钥。保护版本标签和工作流写权限，仅从经过审核的提交发布。

工作流使用 [工具下载脚本](../Scripts/sparkle_tools.sh) 获取与 SwiftPM 一致的 Sparkle 2.11.1，核对 SHA-256 后使用官方 `sign_update`。仅签名步骤接触私钥；[签名脚本](../Scripts/sign_feed.sh) 验证 ZIP 和更新清单的签名，缺少密钥或验签失败均中止发布。升级框架需同步更新 SwiftPM 二进制包及工具归档的版本和校验值。

应用从 `https://github.com/vzina/PalStats/releases/latest/download/appcast.xml` 查询最新正式版。请确保新正式版的构建号严格递增，保留工作流运行编号的连续性，不要把不带签名清单的版本设为 Latest。清单或 ZIP 发布后不可修改。旧版 v1.0.2 仍需手动升级一次。首次上线前不会有可用的生产清单。

## 推送版本标签

1. 确认仓库已启用 Actions，允许使用官方 GitHub Actions，且发布任务可获得 `contents: write` 权限。工作流使用内置令牌，无需个人访问令牌。
2. 将工作流与本次计划发布的功能合入 `main`。标签必须指向包含工作流的提交。工作流不限制标签来源分支，建议用仓库规则限制谁能创建、移动和删除版本标签。
3. 更新本地分支，核对提交和远端标签。下文以 `v1.0.0` 为例，执行前替换为实际版本。

```bash
git switch main
git pull --ff-only origin main
git log -1 --oneline origin/main
git ls-remote --tags origin refs/tags/v1.0.0
```

确认最后一条命令成功且没有输出，目标提交正确，再执行以下命令。**推送成功即触发发布，无需再在网页创建 Release。**

```bash
git tag -a v1.0.0 origin/main -m 'PalStats 1.0.0'
git push origin refs/tags/v1.0.0
```

版本号由小写 `v` 和三段非负整数组成，不允许多余的前导零。`v1.0.0`、`v2.10.3` 有效；`v1.0`、`v01.0.0`、`v1.0.0-beta.1` 不会发布。推送普通分支或创建拉取请求不会触发打包。

## 检查发布结果

在 Actions 中打开 **Publish PalStats** 对应的运行记录：

1. `build` 在 macOS 上运行完整测试，分别编译 arm64 和 x86_64，再合并主程序和辅助程序。应用版本来自标签，构建号来自工作流运行编号。脚本先签辅助程序，再签应用，验证签名和安装包后上传构建产物，保留 7 天。
2. `publish` 下载产物，复核校验和及标签指向，创建 Release 并上传附件。只有这个任务需要仓库写权限。构建产物到期不影响 Release 附件。

以 `v1.0.0` 为例，将以下四个文件下载到同一目录：

```text
PalStats-1.0.0-Universal.dmg
PalStats-1.0.0-Universal.zip
appcast.xml
SHA256SUMS.txt
```

在该目录执行 `shasum -a 256 -c SHA256SUMS.txt`。两个安装包都应显示 `OK`。校验和用于检查文件是否完整，不能代替开发者身份验证或 Apple 公证。

## 本地验证

在仓库根目录运行，最后一个参数为正整数构建号：

```bash
swift test --jobs 4
bash Scripts/sign_and_package.sh --release v1.0.0 1
cd build/release/1.0.0
shasum -a 256 -c SHA256SUMS.txt
```

该模式在独立目录组装应用，不覆盖 `build/PalStats.app`。重复使用相同版本号会更新该版本目录下的安装包。

本地未设置 `SPARKLE_PUBLIC_KEY` 时不启用原位升级。要验证安装链路，在独立工作副本中执行以下操作（需要登录 macOS 图形会话、Python 3 和 Xcode）。测试创建临时密钥、应用标识和回环服务器，使用真实框架、签名脚本及专用测试入口完成替换重启，不启动或覆盖已安装的 PalStats。

```bash
bash Scripts/sparkle_tools.sh
bash Scripts/sign_and_package.sh --build-only
bash Scripts/test_sparkle_update.sh build/PalStats.app
```

## 排查失败

| 现象 | 处理方法 |
| --- | --- |
| 没有运行记录 | 确认标签已推送到正确仓库、名称符合规则、标签提交包含工作流，并检查 Actions 是否启用 |
| 测试或打包失败 | 在 `build` 中查看首个失败步骤。保留原始日志；临时环境故障可重跑失败任务，代码问题修复并测试后使用新版本号 |
| 发布权限不足 | 检查组织和仓库的 Actions 策略、令牌写权限及标签保护规则 |
| 版本已存在或上传中断 | 先检查 Releases 中的草稿和附件，避免重复发布。不要移动已发布的标签或覆盖已发布的文件 |

## Developer ID 签名与公证

以下流程独立于 GitHub Actions。先在本机钥匙串安装 Developer ID Application 证书及私钥。首次使用时，将示例账号和团队 ID 替换为实际值，在终端按提示保存凭证：

```bash
xcrun notarytool store-credentials 'palstats-notary' \
  --apple-id 'you@example.com' --team-id 'TEAMID'
```

确认[应用配置](../Resources/Info.plist)中的版本号和构建号正确，退出本地构建的应用，再运行：

```bash
export PALSTATS_SIGN_ID='Developer ID Application: Your Name (TEAMID)'
export PALSTATS_NOTARY_PROFILE='palstats-notary'
./Scripts/sign_and_package.sh
xcrun stapler validate build/PalStats.app
spctl --assess --type execute --verbose=2 build/PalStats.app
```

[打包脚本](../Scripts/sign_and_package.sh)会重建 `build/PalStats.app`，启用强化运行时并签名，提交 Apple 公证，最后附加公证票据。仅验证双架构构建可使用 `./Scripts/sign_and_package.sh --build-only`，它也会重建该应用，但不执行 Developer ID 签名或公证。不要将证书、私钥或密码提交到仓库。

## 沙盒构建

运行 `./Scripts/make_app.sh debug sandbox` 可验证沙盒下的界面。沙盒版不启动传感器辅助程序，不执行缓存释放或进程终止操作。此命令不生成 App Store 分发包；上架还需相应的签名证书和描述文件。
