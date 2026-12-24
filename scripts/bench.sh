#!/bin/bash
# Times opening a folder of 10,000 files in the real window, optimised build.
source "$(dirname "$0")/env.sh"
FLAGS=(-c release --scratch-path .build-bench -Xswiftc -DFXER_TOOLS "${SWIFT_FLAGS[@]}")
swift build --product FXer "${FLAGS[@]}"
BIN="$(swift build --show-bin-path "${FLAGS[@]}" 2>/dev/null)/FXer"

DIR="$(mktemp -d /private/tmp/fxer-bench.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT
mkdir "$DIR/files"
EXTENSIONS=(txt swift ts json png md log yml)
for i in $(seq 1 "${COUNT:-10000}"); do : > "$DIR/files/File $i.${EXTENSIONS[$((i % 8))]}"; done
"$BIN" --measure --folder "$DIR/files"
mkdir "$DIR/empty"
"$BIN" --measure-palette "${NAMES:-100000}" --folder "$DIR/empty"
