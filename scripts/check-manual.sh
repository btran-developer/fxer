#!/bin/bash
# Compares the manual with the menus: every shortcut it names exists, and every command is in it. Needs no keyboard.
source "$(dirname "$0")/env.sh"
scripts/build.sh --debug --out .build-ui > /dev/null
.build-ui/*.app/Contents/MacOS/FXer --check-manual
