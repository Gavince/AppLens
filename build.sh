#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="MacLens.app"
UNIVERSAL=0
if [ "${1:-}" = "--universal" ]; then
  UNIVERSAL=1
fi

# Verify bundled third-party resources before starting the Swift build.
python3 Assets/ModelLogos/prepare.py
(cd .build/ModelLogos && shasum -a 256 -c ../../Assets/ModelLogos/SHA256SUMS --quiet)
mkdir -p .build/cache .build/tmp build
export TMPDIR="$PWD/.build/tmp"

compile_arch() {
  local arch="$1"
  local out="$2"
  swiftc -O -whole-module-optimization -parse-as-library \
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

rm -rf "$APP" AppLens.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/AppLens "$APP/Contents/MacOS/AppLens"
cp Info.plist "$APP/Contents/Info.plist"
if [ -n "${APPLENS_BUILD_VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APPLENS_BUILD_VERSION" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $APPLENS_BUILD_VERSION" "$APP/Contents/Info.plist"
fi
mkdir -p "$APP/Contents/Resources/ModelLogos"
while read -r digest asset; do
  cp ".build/ModelLogos/$asset" "$APP/Contents/Resources/ModelLogos/"
done < Assets/ModelLogos/SHA256SUMS
cp Assets/AppLens.icns "$APP/Contents/Resources/AppLens.icns"
if [ -n "${APPLENS_SIGN_IDENTITY:-}" ]; then
  signing_flags=()
  if [ -n "${APPLENS_SIGN_KEYCHAIN:-}" ]; then
    signing_flags+=(--keychain "$APPLENS_SIGN_KEYCHAIN")
  fi
  codesign --force --timestamp --options runtime --sign "$APPLENS_SIGN_IDENTITY" ${signing_flags[@]+"${signing_flags[@]}"} "$APP"
  codesign --verify --strict "$APP"
else
  codesign --force -s - "$APP"
fi
echo "built $APP$([ "$UNIVERSAL" -eq 1 ] && echo " (universal)" || echo " ($(uname -m))")"
