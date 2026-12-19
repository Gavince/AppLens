#!/bin/bash
# Cut a release: bump version, build, commit, tag, push.
# CI (.github/workflows/release.yml) then builds the DMG and publishes it.
#
#   ./release.sh 1.2.0            full release
#   ./release.sh 1.2.0 --dry-run  build a versioned app without changing the source plist
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-}"
DRY_RUN="${2:-}"
if [ -z "$VERSION" ] || [ "$#" -gt 2 ] || [[ -n "$DRY_RUN" && "$DRY_RUN" != "--dry-run" ]]; then
  echo "usage: ./release.sh <major.minor.patch> [--dry-run]" >&2
  exit 1
fi
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "version must look like 1.2.3 (got: $VERSION)" >&2
  exit 1
fi

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "not a git repository" >&2; exit 1; }

if [ "$DRY_RUN" != "--dry-run" ]; then
  if [ -n "$(git status --porcelain)" ]; then
    echo "working tree is not clean — commit or stash first:" >&2
    git status --short >&2
    exit 1
  fi
  if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
    echo "tag v$VERSION already exists" >&2
    exit 1
  fi
fi

APPLENS_BUILD_VERSION="$VERSION" ./build.sh

if [ "$DRY_RUN" = "--dry-run" ]; then
  echo "dry run ok for v$VERSION"
  exit 0
fi

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" Info.plist

git add Info.plist
if ! git diff --cached --quiet; then
  git commit -m "发布 MacLens v$VERSION"
fi
git tag "v$VERSION"
git push --atomic origin HEAD "v$VERSION"

echo "pushed v$VERSION; release pending CI"
echo "CI: https://github.com/Gavince/AppLens/actions"
echo "asset will appear at: https://github.com/Gavince/AppLens/releases/tag/v$VERSION"
