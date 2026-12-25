#!/bin/bash
# SwiftPM puts the framework alongside the executable. App bundles use Contents/Frameworks.
set -euo pipefail
app=$1
source=$2/Sparkle.framework
framework="$app/Contents/Frameworks/Sparkle.framework"
codesign --verify --strict --deep "$source"
mkdir -p "$app/Contents/Frameworks"
ditto "$source" "$framework"
cp Resources/Sparkle-LICENSE.txt "$app/Contents/Resources/"
lipo "$framework/Sparkle" -verify_arch arm64 x86_64
if [[ -n ${SPARKLE_PUBLIC_KEY:-} ]]; then
    [[ $SPARKLE_PUBLIC_KEY =~ ^[A-Za-z0-9+/]{43}=$ ]] || { echo '无效的更新公钥' >&2; exit 1; }
    plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$app/Contents/Info.plist"
fi

# Leave upstream signatures intact for ad-hoc builds. Hardened builds require the same Team ID.
if [[ -n ${3:-} ]]; then
    base="$framework/Versions/B"
    for item in "$base"/XPCServices/*.xpc "$base/Autoupdate" "$base/Updater.app" "$framework"; do
        codesign --force --options runtime --timestamp --sign "$3" "$item"
    done
fi
codesign --verify --strict --deep --all-architectures "$framework"
