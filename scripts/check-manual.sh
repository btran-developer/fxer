#!/bin/bash
# Compares the menus with docs/commands.txt and the manual, and tries its links, its search and Cmd-K. Needs no keyboard.
#
#   scripts/check-manual.sh --accept   after a command or its shortcut changed on purpose: writes the list anew
#
# scripts/test.sh then holds the manual, and what the app itself says, against that list, and names each place that is wrong.
source "$(dirname "$0")/env.sh"
[[ $# -eq 0 || "$*" == --accept ]] || { echo "unknown option: $*" >&2; exit 2; }
said="$(scripts/build.sh --debug --out .build-ui 2>&1)" || { echo "$said"; exit 1; }
.build-ui/*.app/Contents/MacOS/FXer --check-manual docs/commands.txt "$@"
