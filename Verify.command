#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo "Requires Apple silicon macOS and Xcode Command Line Tools."; exit 69; }
xcrun --find swiftc >/dev/null
work=$(mktemp -d)
export CODEX_BIN="$work/mock-codex"
cp fixture.zsh "$CODEX_BIN"
chmod 700 "$CODEX_BIN"
framework=${SPARKLE_DIR:-"$PWD/vendor"}
[[ -d "$framework/Sparkle.framework" ]] || framework="$HOME/Codex/2026-12-26/new-chat-3/vendor"
[[ -d "$framework/Sparkle.framework" ]] || { echo "Set SPARKLE_DIR to the original folder containing Sparkle.framework."; exit 66; }
codesign --verify --deep --strict "$framework/Sparkle.framework"
xcrun swiftc -swift-version 5 -target arm64-apple-macosx13.0 -D QA -parse-as-library -F "$framework" -framework Sparkle -Xlinker -rpath -Xlinker "$framework" Usage.swift QA.swift -o "$work/qa"
for scenario in both weekly fallback empty error invalid expired closed timeout; do
 TZ=America/New_York CASE=$scenario "$work/qa"
done
mkdir -p screenshots
RENDER_DIR="$PWD/screenshots" TZ=America/New_York CASE=both "$work/qa"
TZ=Asia/Kathmandu CASE=both "$work/qa"
SPARKLE_DIR="$framework" zsh Build.command
