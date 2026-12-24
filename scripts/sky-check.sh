#!/bin/bash
# Checks the weather, the contrast of text on it, and that nothing moves by itself. Needs no keyboard.
source "$(dirname "$0")/env.sh"
if [[ "${BUILD:-yes}" == yes ]]; then scripts/build.sh --debug --out .build-look > /dev/null; fi
DIR="$(mktemp -d /private/tmp/fxer-sky-check.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT
".build-look/$APP_NAME.app/Contents/MacOS/FXer" --sky-check --folder "$DIR"
