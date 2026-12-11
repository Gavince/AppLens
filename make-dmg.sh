#!/bin/bash
# Build a distributable disk image: ./make-dmg.sh [version]
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)}"
APP_NAME="AppLens"
OUT="build/${APP_NAME}-${VERSION}.dmg"
STAGE=".build/dmg"

./build.sh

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
