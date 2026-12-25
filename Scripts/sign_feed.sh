#!/bin/bash
# bash Scripts/sign_feed.sh v1.0.3 4（先运行 sparkle_tools.sh 和 --release 打包）
set +x
set -euo pipefail
: "${SPARKLE_PRIVATE_KEY:?需要设置 SPARKLE_PRIVATE_KEY}"
: "${SPARKLE_PUBLIC_KEY:?需要设置 SPARKLE_PUBLIC_KEY}"
# 不让 Swift 编译器或签名工具继承私钥；仅通过管道传递。
export -n SPARKLE_PRIVATE_KEY
cd "$(dirname "$0")/.."
pattern='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
if [[ $# != 2 || ! ${1:-} =~ $pattern || ! ${2:-} =~ ^[1-9][0-9]*$ ]]; then
    echo '需要版本标签 vX.Y.Z 和正整数构建号' >&2
    exit 2
fi
printf '%s\n' "$SPARKLE_PRIVATE_KEY" | swift Scripts/SignFeed.swift "$1" "$2"
