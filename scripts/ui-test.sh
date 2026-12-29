#!/bin/bash
# Drives the real app in a temporary folder. FXer comes to the front for a few minutes.
#
#   scripts/ui-test.sh --without-keyboard   only what came with 0.6.0, in a window that is never shown
source "$(dirname "$0")/env.sh"
# Not in build/, where a copy may be in use.
scripts/build.sh --debug --out .build-ui
# Numbers, because the letters of a random name can match what a check types into ⌘K.
DIR=/private/tmp/fxer-ui-test.$$
mkdir -m 700 "$DIR"
# macOS should not take this copy for the FXer that other apps open.
FORGET=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# Without that last option, macOS asks after a crash whether to open the windows again, and an unattended run waits for the answer.
trap 'rm -rf "$DIR"; "$FORGET" -u "$PWD/.build-ui/$APP_NAME.app" > /dev/null 2>&1 || true' EXIT
# Through `open`, because macOS only lets apps started that way come to the front.
mkdir "$DIR/files"
if [[ "${1:-}" == --without-keyboard ]]; then
  ".build-ui/$APP_NAME.app/Contents/MacOS/FXer" --self-test --without-keyboard --folder "$DIR/files" -ApplePersistenceIgnoreState YES
  exit
fi
# The keys and the pointer of a check don't count as somebody at the Mac, and with the display asleep nothing is in front.
caffeinate -d open -n -W --stdout "$DIR/log" --stderr "$DIR/log" ".build-ui/$APP_NAME.app" --args --self-test --folder "$DIR/files" -ApplePersistenceIgnoreState YES
cat "$DIR/log"
# Another app took the keyboard: neither passed nor failed.
if tail -1 "$DIR/log" | grep -q "^STOPPED"; then exit 2; fi
tail -1 "$DIR/log" | awk '$1 != $3 || !/checks passed/ { exit 1 }'
