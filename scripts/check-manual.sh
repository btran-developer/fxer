#!/bin/bash
# Compares the manual with the menus, and tries its links, its search and Cmd-K. Needs no keyboard.
source "$(dirname "$0")/env.sh"
said="$(scripts/build.sh --debug --out .build-ui 2>&1)" || { echo "$said"; exit 1; }
.build-ui/*.app/Contents/MacOS/FXer --check-manual
