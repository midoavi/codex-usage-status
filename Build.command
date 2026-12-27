#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo "Requires Apple silicon macOS."; exit 69; }
base=https://codex.gedalius.com
version=1.1.0
build=10100
work=$(mktemp -d)
echo "Preparing Sparkle and Mac build tools…"
xcrun --find swiftc >/dev/null
if [[ -n ${SPARKLE_DIR:-} ]]; then
 ditto "$SPARKLE_DIR/Sparkle.framework" "$work/Sparkle.framework"
else
/usr/bin/python3 - "$work" <<'PY'
import json,urllib.request,sys,hashlib,pathlib
root=pathlib.Path(sys.argv[1])
with urllib.request.urlopen('https://api.github.com/repos/sparkle-project/Sparkle/releases/latest') as f:
 release=json.load(f)
asset=next(a for a in release['assets'] if a['name'].startswith('Sparkle-2.') and a['name'].endswith('.tar.xz'))
with urllib.request.urlopen(asset['browser_download_url']) as f: data=f.read()
if 'sha256:'+hashlib.sha256(data).hexdigest()!=asset.get('digest'):sys.exit('Sparkle checksum unavailable or incorrect.')
(root/'sparkle.tar.xz').write_bytes(data)
PY
tar -xf "$work/sparkle.tar.xz" -C "$work"
fi
codesign --verify --deep --strict "$work/Sparkle.framework"
pub='b9XLehxmZjJ1vYzLiXhy/Gowl2cytVzcb2ozKdR7yhc='
app="$work/CodexUsageStatus.app"
mkdir -p "$app/Contents/"{MacOS,Resources,Frameworks}
ditto "$work/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$work/Usage.iconset"
xcrun swift Icon.swift "$work/Usage.iconset"
iconutil -c icns "$work/Usage.iconset" -o "$app/Contents/Resources/Usage.icns"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -parse-as-library -O -F "$work" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks Usage.swift -o "$app/Contents/MacOS/CodexUsageStatus"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.local.CodexUsageStatus.preview</string>
<key>CFBundleExecutable</key><string>CodexUsageStatus</string>
<key>CFBundleIconFile</key><string>Usage</string>
<key>CFBundleName</key><string>Codex Usage Status</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$build</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>SUFeedURL</key><string>https://localhost.invalid/appcast.xml</string>
<key>SUPublicEDKey</key><string>$pub</string>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
mkdir -p Preview
dest=$(mktemp -d "$PWD/Preview/build.XXXXXX")
ditto "$app" "$dest/CodexUsageStatus.app"
codesign --verify --deep --strict "$dest/CodexUsageStatus.app"
echo "Preview ready in $dest"
open -R "$dest/CodexUsageStatus.app"
