#!/bin/bash
# Takes a picture of the app with the developer options, in a debug copy with preferences of its own:
#   scripts/snapshot.sh out.png --folder DIR [--dark] [...]     see DevTools.swift
# Builds first, unless BUILD=no. `--real --active` shows the window as it is in use, and takes the keyboard for a moment.
OUT="$(cd "$(dirname "${1:?where to}")" && pwd)/$(basename "$1")"
shift
source "$(dirname "$0")/env.sh"
if [[ "${BUILD:-yes}" == yes ]]; then scripts/build.sh --debug --out .build-look > /dev/null; fi
# macOS lets only apps started with `open` come to the front.
if [[ " $* " == *" --active "* ]]; then open -n -W ".build-look/$APP_NAME.app" --args --snapshot "$OUT" "$@"
else ".build-look/$APP_NAME.app/Contents/MacOS/FXer" --snapshot "$OUT" "$@"; fi
