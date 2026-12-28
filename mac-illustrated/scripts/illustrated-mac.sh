#!/bin/bash
# Run at the project root on an Apple silicon Mac. The caller builds the
# production web resources, VM assets and native backend before this step.
# Runtime = official v0.2.8 Apple silicon .app/Contents/Resources.
# Source = verified mihomo-v1.19.35-source.tar.gz from that same release.
set -euo pipefail
if [[ $# != 3 || "$(uname -m)" != arm64 || "$(uname -s)" != Darwin ]]; then
  echo 'usage: bash scripts/illustrated-mac.sh RUNTIME_DIR MIHOMO_SOURCE NEW_OUTPUT_DIRECTORY' >&2
  exit 1
fi
runtime="$1"
srcarchive="$2"
dest="$3"
test -x _output/bin/cage
test -s desktop/Sunflower.png
test "$(cat VERSION)" = "0.2.8"
test "$(shasum -a 256 "$srcarchive" | cut -d' ' -f1)" = e12ba99db5c0d551c32d1701e86e06827942c2e87e675570cdcffacc08fa5647
test "$(shasum -a 256 "$runtime/cloud-linux-amd64.tar" | cut -d' ' -f1)" = "$(cat "$runtime/cloud-linux-amd64.tar.sha256")"
test "$(find internal/desktopclient/web/plates -name '*.webp' -type f | wc -l | tr -d ' ')" = 8
test -s internal/desktopclient/web/index.html
test -x "$runtime/mihomo"
export COPYFILE_DISABLE=1
umask 022
mkdir "$dest"
mkdir "$dest/release"
bundle="$dest/release/Claude C++.app"
bin="$bundle/Contents/MacOS"
res="$bundle/Contents/Resources"
mkdir -p "$bin" "$res"
# The command-line bridge locates Contents/MacOS/Cage by its internal name.
xcrun swiftc -module-name ClaudeCppIllustrated -import-objc-header desktop/ProcessBridge.h -O \
  -target arm64-apple-macosx14.0 -parse-as-library -framework Cocoa -framework WebKit \
  -framework Security -framework LocalAuthentication -framework UserNotifications \
  desktop/Cage.swift desktop/InterfaceLanguage.swift desktop/MacKeyboard.swift \
  desktop/NativeInput.swift desktop/SharedClipboard.swift desktop/Updates.swift desktop/AccountDevice.swift \
  -o "$bin/Cage"
cp _output/bin/cage "$res/cage"
cp "$runtime"/cloud-linux-amd64.tar* "$runtime/mihomo" "$res/"
cp -R "$runtime/licenses" "$res/licenses"
cp "$srcarchive" "$res/licenses/mihomo/mihomo-v1.19.35-source.tar.gz"
cp desktop/Sunflower.png "$res/Sunflower.png"
cat >> "$res/licenses/NOTICE" <<'CREDITS'

Claude C++ • Illustrated Mac Edition 1
Independent adaptation of Claude Cage v0.2.8, MIT.
Upstream source https://github.com/Lee-xeo/Claude-Cage/tree/v0.2.8
This edition adds artwork, typography, controls, its own app identity,
separate data storage, and a manual update policy. It is independent of
the upstream maintainers and Anthropic. The unmodified Mihomo source
archive is included in the mihomo subdirectory of these notices.
CREDITS
chmod -R u+rwX,go+rX "$bundle"
chmod 755 "$res/cage" "$res/mihomo" "$bin/Cage"
xcrun swiftc -target arm64-apple-macosx14.0 desktop/Icon.swift -o "$dest/icon-maker"
"$dest/icon-maker" logo.png "$dest/ClaudeCpp.iconset"
iconutil -c icns "$dest/ClaudeCpp.iconset" -o "$res/ClaudeCpp.icns"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Claude C++</string>
<key>CFBundleDisplayName</key><string>Claude C++</string>
<key>CFBundleIdentifier</key><string>org.claudecpp.illustrated</string>
<key>CFBundleVersion</key><string>208.1</string>
<key>CFBundleShortVersionString</key><string>0.2.8</string>
<key>CageVersion</key><string>0.2.8</string>
<key>CFBundleExecutable</key><string>Cage</string>
<key>CFBundleIconFile</key><string>ClaudeCpp</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Claude C++ 可连接你在本地网络中配置的代理服务器。</string>
<key>NSMicrophoneUsageDescription</key><string>环境中的应用请求音频输入时，Claude C++ 才会使用麦克风。</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSHumanReadableCopyright</key><string>Claude C++ · 独立定制版，基于 Claude Cage v0.2.8（MIT）</string>
</dict></plist>
PLIST
plutil -lint "$bundle/Contents/Info.plist"
for exe in "$bin/Cage" "$res/cage" "$res/mihomo"; do
  arch="$(lipo -archs "$exe")"
  minimum="$(otool -l "$exe" | awk '$1 == "minos" {print $2}')"
  printf '%s arch=%s minos=%s\n' "$(basename "$exe")" "$arch" "$minimum"
  test "$arch" = arm64
  test -n "$minimum"
  awk -v version="$minimum" 'BEGIN {split(version,v,"."); exit !(v[1] < 14 || (v[1] == 14 && v[2] == 0 && v[3]+0 == 0))}'
done
codesign -f -s - --entitlements third_party/lima/vz.entitlements "$res/cage"
codesign -f -s - "$res/mihomo"
codesign -f -s - --entitlements packaging/macos/cage-app.entitlements "$bin/Cage"
codesign -f -s - --entitlements packaging/macos/cage-app.entitlements "$bundle"
codesign --verify --strict --deep --verbose=2 "$bundle"
for exe in "$bin/Cage" "$res/cage" "$res/mihomo"; do codesign --verify --strict "$exe"; done
"$res/cage" verify-web-assets
"$res/cage" verify-vm-assets
echo 'Compiled, sealed and verified the illustrated app.'
