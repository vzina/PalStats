#!/bin/bash
# 组装 PalStats.app。
#
# 用法：
#   ./Scripts/make_app.sh [debug|release] [sandbox]
#   第二参数 sandbox → 注入 App Sandbox entitlements 并以之签名（本地沙盒调试用）。
#
# 沙盒限制说明（重要）：
# - 默认产出【非沙盒】App：可执行随包 Helper（SMC 传感器）、可调用 purge、可 kill 用户进程。
# - sandbox 模式：注入 com.apple.security.app-sandbox entitlement。运行期由 AppCapabilities
#   自动探测沙盒状态并整体隐藏受限功能（Helper 传感器 / 释放缓存 / 结束进程），
#   相关代码路径均有「沙盒限制」注释标注。
# - 正式上架 App Store 还需：Provisioning Profile + App Store 签名（sign_and_package.sh 的
#   公证流程仅适用于非沙盒 Developer ID 分发；沙盒版分发流程另行扩展）。
set -euo pipefail

CONFIG="${1:-debug}"
SANDBOX="${2:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/PalStats.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/PalStats" "$APP/Contents/MacOS/PalStats"
cp "$BIN_DIR/palstats-helper" "$APP/Contents/MacOS/palstats-helper"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
bash Scripts/embed_sparkle.sh "$APP" "$BIN_DIR"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ "$SANDBOX" == "sandbox" ]]; then
    # 沙盒调试构建：注入 entitlements（ad-hoc 签名即可在本地生效；上架需正式证书+profile）
    ENTITLEMENTS="build/PalStats.entitlements"
    cat > "$ENTITLEMENTS" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key>
    <true/>
</dict>
</plist>
PLIST
    codesign --force --sign - --entitlements "$ENTITLEMENTS" "$APP"
    echo "✅ 构建完成（沙盒版）: $ROOT/$APP"
else
    # ad-hoc 签名（本地调试用）。
    # Developer ID 正式签名/公证见 Scripts/sign_and_package.sh。
    codesign --force --sign - "$APP" 2>/dev/null || true
    echo "✅ 构建完成: $ROOT/$APP"
fi

echo "✅ 构建完成: $ROOT/$APP"
