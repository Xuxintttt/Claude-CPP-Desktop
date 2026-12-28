#!/bin/sh
# Build a separate test bundle. No installation or Keychain access.
set -eu
umask 077
cd "$(dirname "$0")"
here=$(pwd -P)
test "$(uname -s)" = Darwin && test "$(uname -m)" = arm64 || { echo 'Requires an Apple silicon Mac'; exit 1; }
export MACOSX_DEPLOYMENT_TARGET=14.0
cmp -s mac/claude.pac engine/claude.pac || { echo 'PAC sources differ'; exit 2; }
work=$(mktemp -d "$here/Build.XXXXXXXX")
app="$work/Claude C++.app"
link="$app/Contents/Helpers/MiniLink.app"
bin="$link/Contents/MacOS/MiniTransport"
mkdir -p "$link/Contents/MacOS" "$app/Contents/MacOS" "$app/Contents/Resources"
case "$#" in
0)
  (cd engine && go mod verify && go test -count=3 ./... && go vet ./... && CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags '-s -w' -o "$bin" .)
  ;;
1)
  test "$1" = '--verified-engine' || exit 3
  echo 'Checking existing cross-compiled Darwin ARM64 transport'
  test -f MiniTransport && test ! -L MiniTransport
  test "$(shasum -a 256 MiniTransport | awk '{print $1}')" = '7a853fdd54d35dc5d141b9f77cd78f4fa95ced2dd14f70dfa2ebe6e923871fa4'
  cp MiniTransport "$bin"
  ;;
*) exit 3 ;;
esac
chmod 755 "$bin"
file "$bin" | grep -q 'arm64'
/usr/bin/codesign --verify --strict "$bin"
digest=$(/usr/bin/shasum -a 256 "$bin" | /usr/bin/awk '{print $1}')
/usr/bin/sed "s/__ENGINE_SHA__/$digest/g" mac/Link.swift > "$work/Prepared.swift"
/usr/bin/swiftc -O -suppress-warnings "$work/Prepared.swift" -o "$link/Contents/MacOS/MiniLink"
/bin/cp mac/Info.Link.plist "$link/Contents/Info.plist"
/usr/bin/codesign --force -s - --options runtime "$link"
/usr/bin/codesign --verify --strict --deep "$link"
test "$(/usr/bin/shasum -a 256 "$bin" | /usr/bin/awk '{print $1}')" = "$digest"
/usr/bin/clang -Wall -Wextra -Werror -O2 -std=gnu17 mac/NetworkGuard.c -framework CoreFoundation -framework SystemConfiguration -o "$app/Contents/Helpers/NetworkGuard"
/usr/bin/codesign --force -s - --options runtime "$app/Contents/Helpers/NetworkGuard"
/usr/bin/swiftc -swift-version 5 -O mac/App.swift -o "$app/Contents/MacOS/Claude C++"
/bin/cp mac/Info.plist "$app/Contents/Info.plist"
/bin/cp mac/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
/usr/bin/codesign --force -s - --options runtime "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/plutil -lint "$app/Contents/Info.plist" "$link/Contents/Info.plist"
printf 'Build verified in %s\n' "$(basename "$work")"
echo 'No installation, profile change, network session or Keychain change was performed.'

