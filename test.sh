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
CORE_LIB=".build/testbin/libMacLensCore.dylib"
CORE_MOD=".build/testbin/MacLensCore.swiftmodule"

# Compile all Sources once into a testable module + dylib so each test links in <1s.
swiftc -enable-testing -parse-as-library -emit-library -emit-module \
  -module-name MacLensCore \
  -module-cache-path "$PWD/.build/cache" \
  -target "${ARCH}-apple-macosx14.0" \
  -framework SwiftUI -framework AppKit -framework CoreServices -framework IOKit \
  -Xlinker -install_name -Xlinker "@rpath/libMacLensCore.dylib" \
  "${SRCS[@]}" \
  -emit-module-path "$CORE_MOD" \
  -o "$CORE_LIB"

PASSED=0
for test_file in "${TARGETS[@]}"; do
  name="$(basename "$test_file" .swift)"
  wrapped=".build/testbin/${name}.swift"
  bin=".build/testbin/${name}"
  {
    printf '@testable import MacLensCore\n'
    cat "$test_file"
  } > "$wrapped"
  swiftc -parse-as-library \
    -module-cache-path "$PWD/.build/cache" \
    -target "${ARCH}-apple-macosx14.0" \
    -I ".build/testbin" -L ".build/testbin" -lMacLensCore \
    -Xlinker -rpath -Xlinker "$PWD/.build/testbin" \
    -framework SwiftUI -framework AppKit -framework CoreServices -framework IOKit \
    "$wrapped" \
    -o "$bin"
  "$bin"
  echo "PASS: $name"
  PASSED=$((PASSED + 1))
done

rm -rf .build/testbin
echo "All ${PASSED} test suite(s) passed."
