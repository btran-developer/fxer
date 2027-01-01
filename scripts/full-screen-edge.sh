#!/bin/bash
# Says where the faint darker edge below the toolbar in full screen comes from: see docs/later.md. Shows FXer's test copy in full screen for about a minute.
#   scripts/full-screen-edge.sh          needs the Mac awake, unlocked and to itself
#   scripts/full-screen-edge.sh --dry    the same steps in a window that nobody sees, to try the script itself
source "$(dirname "$0")/env.sh"
scripts/build.sh --debug --out .build-ui > /dev/null 2>&1 || { echo "the build failed: scripts/build.sh --debug --out .build-ui" >&2; exit 1; }
DIR="$(mktemp -d /private/tmp/fxer-edge.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT
mkdir "$DIR/files" && echo hello > "$DIR/files/notes.md"
if [[ "${1:-}" == --dry ]]; then
  FXER_UNSEEN=1 ".build-ui/$APP_NAME.app/Contents/MacOS/FXer" --full-screen-edge --dry --folder "$DIR/files" -ApplePersistenceIgnoreState YES
  exit
fi
# Through `open`, because macOS lets only apps started that way come to the front.
caffeinate -d open -n -W --stdout "$DIR/log" --stderr "$DIR/log" ".build-ui/$APP_NAME.app" --args --full-screen-edge --folder "$DIR/files" -ApplePersistenceIgnoreState YES
cat "$DIR/log"
if grep -q "^STOPPED" "$DIR/log"; then exit 2; fi
grep -q "^RESULT" "$DIR/log"
