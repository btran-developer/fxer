#!/bin/bash
# Compares the manual with the menus, and tries its links, its search and Cmd-K. Needs no keyboard.
source "$(dirname "$0")/env.sh"
scripts/build.sh --debug --out .build-ui > /dev/null
.build-ui/*.app/Contents/MacOS/FXer --check-manual
