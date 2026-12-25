#!/bin/bash
# Use the matching official release tools, not a mutable latest download.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/sparkle-tools
cd .build/sparkle-tools
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
  https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz -o release.tar.xz
echo 'd1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  release.tar.xz' | shasum -a 256 -c -
tar -xf release.tar.xz bin/sign_update
codesign --verify --strict bin/sign_update
