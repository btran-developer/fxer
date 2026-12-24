#!/bin/bash
# Builds build/FXer.app.
#
#   scripts/build.sh           release build
#   scripts/build.sh --debug   debug build, with the developer launch options
#   scripts/build.sh --open    also start it
source "$(dirname "$0")/env.sh"

CONFIG=release
OPEN=no
for arg in "$@"; do
  case "$arg" in
    --debug) CONFIG=debug ;;
    --open) OPEN=yes ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

swift build -c "$CONFIG" --product FXer "${SWIFT_FLAGS[@]}"
BIN="$(swift build -c "$CONFIG" --show-bin-path "${SWIFT_FLAGS[@]}" 2>/dev/null)/FXer"

APP=build/FXer.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/FXer"
cp scripts/Info.plist "$APP/Contents/Info.plist"
scripts/sign.sh "$APP"
echo "built $APP ($CONFIG)"

if [[ "$OPEN" == yes ]]; then open "$APP"; fi
