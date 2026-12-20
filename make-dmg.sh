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

APP_NAME="MacLens"
OUT="build/${APP_NAME}-${VERSION}.dmg"
STAGE=".build/dmg"

if [ -n "${APPLENS_NOTARY_PROFILE:-}" ] && [ -z "${APPLENS_SIGN_IDENTITY:-}" ]; then
  echo "Notarization requires APPLENS_SIGN_IDENTITY (Developer ID Application)." >&2
  exit 1
fi

APPLENS_BUILD_VERSION="$VERSION" ./build.sh ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}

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

if [ -n "${APPLENS_SIGN_IDENTITY:-}" ]; then
  keychain_flags=()
  if [ -n "${APPLENS_SIGN_KEYCHAIN:-}" ]; then
    keychain_flags+=(--keychain "$APPLENS_SIGN_KEYCHAIN")
  fi
  codesign --force --timestamp --sign "$APPLENS_SIGN_IDENTITY" ${keychain_flags[@]+"${keychain_flags[@]}"} "$OUT"
  if [ -n "${APPLENS_NOTARY_PROFILE:-}" ]; then
    submission=$(xcrun notarytool submit "$OUT" --keychain-profile "$APPLENS_NOTARY_PROFILE" \
      ${keychain_flags[@]+"${keychain_flags[@]}"} --wait --timeout 15m --output-format json)
    status=$(printf '%s' "$submission" | plutil -extract status raw -)
    if [ "$status" != "Accepted" ]; then
      printf '%s\n' "$submission" >&2
      exit 1
    fi
    xcrun stapler staple "$OUT"
    xcrun stapler validate "$OUT"
  fi
  codesign --verify --strict "$OUT"
else
  codesign --force -s - "$OUT"
fi

echo "built $OUT"
(cd build && shasum -a 256 "${OUT##*/}") | tee "${OUT}.sha256"
