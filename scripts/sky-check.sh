#!/bin/bash
# Checks the weather, the contrast of text on it, and that nothing moves by itself. Needs no keyboard.
source "$(dirname "$0")/env.sh"
if [[ "${BUILD:-yes}" == yes ]]; then scripts/build.sh --debug --out .build-look > /dev/null || { echo "it does not build: see scripts/build.sh --debug"; exit 1; }; fi
DIR="$(mktemp -d /private/tmp/fxer-sky-check.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT
# A list with rows and without behave differently.
for i in {1..60}; do : > "$DIR/file$i.txt"; done
".build-look/$APP_NAME.app/Contents/MacOS/FXer" --sky-check --folder "$DIR"
