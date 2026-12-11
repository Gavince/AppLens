#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="AppLens.app"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macosx14.0"

mkdir -p .build/cache .build/tmp build
export TMPDIR="$PWD/.build/tmp"

swiftc -O -parse-as-library \
  -module-cache-path "$PWD/.build/cache" \
  -target "$TARGET" \
  -framework SwiftUI -framework AppKit -framework CoreServices \
  Sources/*.swift \
  -o build/AppLens

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/AppLens "$APP/Contents/MacOS/AppLens"
cp Info.plist "$APP/Contents/Info.plist"
cp Assets/AppLens.icns "$APP/Contents/Resources/AppLens.icns"
codesign --force -s - "$APP" 2>/dev/null || echo "(codesign skipped)"
echo "built $APP"
