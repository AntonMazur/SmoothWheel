#!/bin/zsh
set -eu
cd "${0:A:h}/.."
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/smoothwheel-clang-cache"
swift build --disable-sandbox --build-system native --manifest-cache local -c release --scratch-path .build-release >&2
BIN_DIR=$(swift build --disable-sandbox --build-system native --manifest-cache local -c release --scratch-path .build-release --show-bin-path)
BENCH_DIR=$(mktemp -d "${TMPDIR:-/tmp}/smoothwheel-benchmark.XXXXXX")
trap 'rm -rf "$BENCH_DIR"' EXIT
# Swift can emit shared type metadata in any object of its module.
# Use the current product's link inputs to exclude stale build products.
objects=()
while IFS= read -r object; do
  case "$object" in
    */ScrollCore.build/*.swift.o|*/ScrollEvents.build/*.swift.o) objects+=("$object") ;;
  esac
done < "$BIN_DIR/SmoothWheel.product/Objects.LinkFileList"
swiftc -O -module-cache-path "$CLANG_MODULE_CACHE_PATH" -I "$BIN_DIR/Modules" scripts/benchmark-scroll.swift \
  "${objects[@]}" -o "$BENCH_DIR/benchmark"
"$BENCH_DIR/benchmark"
