#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="AppLens.app"
UNIVERSAL=0
if [ "${1:-}" = "--universal" ]; then
  UNIVERSAL=1
fi

mkdir -p .build/cache .build/tmp build
export TMPDIR="$PWD/.build/tmp"

compile_arch() {
  local arch="$1"
  local out="$2"
  swiftc -O -parse-as-library \
    -module-cache-path "$PWD/.build/cache" \
    -target "${arch}-apple-macosx14.0" \
    -framework SwiftUI -framework AppKit -framework CoreServices -framework IOKit \
    Sources/*.swift \
    -o "$out"
}

if [ "$UNIVERSAL" -eq 1 ]; then
  compile_arch "arm64" "build/AppLens-arm64"
  compile_arch "x86_64" "build/AppLens-x86_64"
  lipo -create -output build/AppLens build/AppLens-arm64 build/AppLens-x86_64
  rm -f build/AppLens-arm64 build/AppLens-x86_64
else
  compile_arch "$(uname -m)" "build/AppLens"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/AppLens "$APP/Contents/MacOS/AppLens"
cp Info.plist "$APP/Contents/Info.plist"
cp Assets/AppLens.icns "$APP/Contents/Resources/AppLens.icns"
codesign --force -s - "$APP" 2>/dev/null || echo "(codesign skipped)"
echo "built $APP$([ "$UNIVERSAL" -eq 1 ] && echo " (universal)" || echo " ($(uname -m))")"
