#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
src="$PWD/MacLens.app"
dst=/Applications/MacLens.app
legacy=/Applications/AppLens.app
case "${1:-}" in
  "") ./build.sh ;;
  --built) ;;
  *) echo "Usage: ./install-local.sh [--built]" >&2; exit 2 ;;
esac

verify_bundle() {
  test ! -L "$1" && test -d "$1" &&
    test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist")" = com.gavince.applens &&
    codesign --verify --strict "$1"
}
verify_bundle "$src" || { echo "Invalid MacLens build" >&2; exit 1; }
if [[ -e "$dst" || -L "$dst" ]]; then
  verify_bundle "$dst" || { echo "Unexpected destination, leaving it untouched" >&2; exit 1; }
fi
if [[ -e "$legacy" || -L "$legacy" ]]; then
  verify_bundle "$legacy" || { echo "Unexpected legacy destination, leaving it untouched" >&2; exit 1; }
fi
if [[ ! -d "$dst" ]] || ! diff -qr "$src" "$dst" >/dev/null || [[ -d "$legacy" ]]; then
  mkdir -p .build/backups
  backup=$(mktemp -d "$PWD/.build/backups/MacLens.XXXXXXXX")
  stage=$(mktemp -d /Applications/.MacLens.XXXXXXXX)
  ditto "$src" "$stage/MacLens.app"
  verify_bundle "$stage/MacLens.app"
  diff -qr "$src" "$stage/MacLens.app"
  if [[ -d "$dst" ]]; then
    mv "$dst" "$backup/previous.bundle"
    echo "Backup: $backup/previous.bundle"
  fi
  if [[ -d "$legacy" ]]; then
    mv "$legacy" "$backup/legacy-AppLens.bundle"
    echo "Migrated legacy AppLens.app -> $backup/legacy-AppLens.bundle"
  fi
  if ! mv "$stage/MacLens.app" "$dst"; then
    if [[ -d "$backup/previous.bundle" && ! -e "$dst" ]]; then mv "$backup/previous.bundle" "$dst"; fi
    exit 1
  fi
  rmdir "$stage"
fi
verify_bundle "$dst"
diff -qr "$src" "$dst"
echo "Installed $dst"
if pgrep -x AppLens >/dev/null; then
  echo "MacLens or a legacy AppLens instance is running. Quit existing instances before opening the installed build."
else
  open "$dst"
fi
