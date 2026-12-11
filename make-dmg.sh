#!/bin/bash
# Build a distributable disk image: ./make-dmg.sh [version] [--universal]
set -euo pipefail
cd "$(dirname "$0")"

VERSION=""
BUILD_FLAGS=()
for arg in "$@"; do
  if [ "$arg" = "--universal" ]; then
    BUILD_FLAGS+=(--universal)
  elif [ -z "$VERSION" ]; then
    VERSION="$arg"
  fi
done
VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)}"

APP_NAME="AppLens"
OUT="build/${APP_NAME}-${VERSION}.dmg"
STAGE=".build/dmg"

./build.sh "${BUILD_FLAGS[@]}"

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "${APP_NAME}.app/Contents/Info.plist"
codesign --force -s - "${APP_NAME}.app" 2>/dev/null || true

rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "${APP_NAME}.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$OUT"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE" \
  -fs HFS+ \
  -format UDZO \
  -ov \
  "$OUT" >/dev/null

codesign --force -s - "$OUT" 2>/dev/null || true

echo "built $OUT"
shasum -a 256 "$OUT" | tee "${OUT}.sha256"
