#!/bin/bash
# PalStats 正式发布打包：universal 双架构 + Developer ID 签名 + 公证（notarization）。
#
# 用法：
#   仅构建验证（不签名，本地/CI 可用）：
#       ./Scripts/sign_and_package.sh --build-only
#   完整签名 + 公证：
#       export PALSTATS_SIGN_ID="Developer ID Application: Your Name (TEAMID)"
#       export PALSTATS_NOTARY_PROFILE="palstats-notary"   # notarytool 凭证 profile（创建见 README）
#       ./Scripts/sign_and_package.sh
#
# 沙盒差异说明（重要）：
# - 本脚本产出【非沙盒】App：可执行随包 Helper（SMC 传感器）、可调用 purge、可 kill 用户进程；
# - App Store 沙盒版禁止以上全部能力，需另建沙盒 target 并按代码内注记逐处降级隐藏；
# - 公证要求 hardened runtime（--options runtime）；本 App 无特殊 entitlements（最小权限原则）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUILD_ONLY=0
if [[ "${1:-}" == "--build-only" ]]; then
    BUILD_ONLY=1
fi

APP="build/PalStats.app"

echo "==> [1/5] 构建 universal 双架构（arm64 + x86_64，release）"
# 说明：Intel 兼容要求 → 必须双架构。Xcode 工具链支持在 arm64 主机交叉编译 x86_64。
swift build -c release --arch arm64
swift build -c release --arch x86_64

ARM64_BIN=".build/arm64-apple-macosx/release"
X86_BIN=".build/x86_64-apple-macosx/release"
for product in PalStats palstats-helper; do
    lipo -create -output "build/${product}.universal" \
        "${ARM64_BIN}/${product}" "${X86_BIN}/${product}"
done

echo "==> [2/5] 组装 .app bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/PalStats.universal "$APP/Contents/MacOS/PalStats"
cp build/palstats-helper.universal "$APP/Contents/MacOS/palstats-helper"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
chmod +x "$APP/Contents/MacOS/PalStats" "$APP/Contents/MacOS/palstats-helper"

if [[ "$BUILD_ONLY" == "1" ]]; then
    echo "✅ build-only 完成: ${ROOT}/${APP}（未签名）"
    exit 0
fi

: "${PALSTATS_SIGN_ID:?必须设置 PALSTATS_SIGN_ID（Developer ID Application 证书名）}"

echo "==> [3/5] 签名（先内层 Helper，后外层 App；hardened runtime + 安全时间戳）"
codesign --force --options runtime --timestamp \
    --sign "$PALSTATS_SIGN_ID" \
    "$APP/Contents/MacOS/palstats-helper"
codesign --force --options runtime --timestamp \
    --sign "$PALSTATS_SIGN_ID" \
    "$APP"

echo "==> [4/5] 校验签名与 Gatekeeper 评估"
codesign --verify --deep --strict --verbose=2 "$APP"
spctl --assess --type execute --verbose=2 "$APP" || {
    echo "⚠️  spctl 评估未通过（公证前属预期；公证并 staple 后应通过）"
}

echo "==> [5/5] 公证 + staple"
ZIP="build/PalStats-notarize.zip"
ditto -c -k --keepParent "$APP" "$ZIP"

: "${PALSTATS_NOTARY_PROFILE:?必须设置 PALSTATS_NOTARY_PROFILE（notarytool 凭证 profile，创建方式见 README）}"
xcrun notarytool submit "$ZIP" \
    --keychain-profile "$PALSTATS_NOTARY_PROFILE" \
    --wait
xcrun stapler staple "$APP"
rm -f "$ZIP" build/PalStats.universal build/palstats-helper.universal

echo "✅ 发布包就绪: $ROOT/$APP"