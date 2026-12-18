#!/bin/bash
# Run unit tests in Tests/: ./test.sh [TestName ...]
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p .build/cache .build/tmp .build/testbin
export TMPDIR="$PWD/.build/tmp"

# Strip @main from Main.swift so standalone @main test files link cleanly against all Sources.
MAIN_NO_ENTRY=".build/testbin/MainNoEntry.swift"
sed 's/^@main$/\/\/ @main stripped for tests/' Sources/Main.swift > "$MAIN_NO_ENTRY"

SRCS=()
for f in Sources/*.swift; do
  if [ "$f" != "Sources/Main.swift" ]; then
    SRCS+=("$f")
  fi
done
SRCS+=("$MAIN_NO_ENTRY")

TARGETS=()
if [ "$#" -gt 0 ]; then
  for name in "$@"; do
    name="${name%.swift}"
    TARGETS+=("Tests/${name}.swift")
  done
else
  for f in Tests/*.swift; do
    TARGETS+=("$f")
  done
fi

ARCH="$(uname -m)"
PASSED=0
for test_file in "${TARGETS[@]}"; do
  name="$(basename "$test_file" .swift)"
  bin=".build/testbin/${name}"
  swiftc -parse-as-library \
    -module-cache-path "$PWD/.build/cache" \
    -target "${ARCH}-apple-macosx14.0" \
    -framework SwiftUI -framework AppKit -framework CoreServices -framework IOKit \
    "${SRCS[@]}" "$test_file" \
    -o "$bin"
  "$bin"
  echo "PASS: $name"
  PASSED=$((PASSED + 1))
done

rm -rf .build/testbin
echo "All ${PASSED} test suite(s) passed."
