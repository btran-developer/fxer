#!/bin/bash
# Takes the same pictures with the last release and with this version, and says which ones differ.
#
#   scripts/pictures.sh            compares with the newest v… tag that isn't this version
#   scripts/pictures.sh REF        compares with that commit
#
# It judges nothing: a change can be the very thing that was wanted. Look at every CHANGED one before a release. Left is before, right is now.
# Both sets are taken on this Mac, one after the other, so that another macOS or display changes both. No picture is kept in the repository.
source "$(dirname "$0")/env.sh"

OUT=.build-pictures
REF="${1:-$(git describe --tags --abbrev=0 --match 'v*' --exclude "v$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)" 2>/dev/null || true)}"
[[ -n "$REF" ]] || { echo "nothing to compare with: name a commit" >&2; exit 2; }
COMMIT="$(git rev-parse --verify "$REF^{commit}")"
echo "comparing with $REF ($(git rev-parse --short "$COMMIT"))"

BEFORE="$OUT/before/$COMMIT"
DIR="$(mktemp -d /private/tmp/fxer-pictures.XXXXXX)"
trap 'rm -rf "$DIR"; git worktree prune' EXIT
if [[ ! -d "$BEFORE/$APP_NAME.app" ]]; then
  git worktree add --detach "$DIR/source" "$COMMIT" > /dev/null 2>&1
  mkdir -p "$BEFORE"
  "$DIR/source/scripts/build.sh" --debug --out "$PWD/$BEFORE" > "$DIR/build.log" 2>&1 || { cat "$DIR/build.log"; exit 1; }
fi
scripts/build.sh --debug --out "$OUT/now" > "$DIR/build.log" 2>&1 || { cat "$DIR/build.log"; exit 1; }

# Get Info tells the age of the last commit, to the second when it is fresh.
GIT_AUTHOR_DATE="2025-01-02T10:30:00" GIT_COMMITTER_DATE="2025-01-02T10:30:00" scripts/sample-project.sh "$DIR" > /dev/null
SAMPLE="$DIR/projects/lighthouse"
# Dates and ages are on show. A day long past reads the same whenever the pictures are taken.
find "$DIR/projects" -path '*/.git' -prune -o -exec touch -h -t 202501021030 {} +
mkdir "$DIR/empty"

shoot() { # app, where to, name, options
  local app="$1" out="$2/$3.png"; shift 3
  "$app/Contents/MacOS/FXer" --snapshot "$out" "$@" > "$out.log" 2>&1 || rm -f "$out"
}
scenes() { # app, where to
  local s="$SAMPLE"
  shoot "$1" "$2" list --folder "$s"
  shoot "$1" "$2" list-dark --folder "$s" --dark
  shoot "$1" "$2" narrow --folder "$s" --width 580 --height 320
  shoot "$1" "$2" no-sidebar --folder "$s" --no-sidebar
  shoot "$1" "$2" hidden-files --folder "$s" --hidden --expand
  shoot "$1" "$2" columns --folder "$s/src/lib" --from "$DIR/projects" --columns --select tide.ts
  shoot "$1" "$2" columns-dark --folder "$s/src/lib" --from "$DIR/projects" --columns --select tide.ts --dark
  shoot "$1" "$2" icons --folder "$s" --icons
  shoot "$1" "$2" preview --folder "$s" --side-preview --select README.md --width 1200
  shoot "$1" "$2" preview-code-dark --folder "$s/src/lib" --side-preview --select tide.ts --width 1200 --dark
  shoot "$1" "$2" changes --folder "$s" --changes
  shoot "$1" "$2" info --folder "$s" --info --select package.json
  shoot "$1" "$2" palette --folder "$s" --palette tide
  shoot "$1" "$2" filter --folder "$s" --filter ts --subfolders
  shoot "$1" "$2" empty --folder "$DIR/empty"
  shoot "$1" "$2" scenery-soft --folder "$s" --scenery soft
  shoot "$1" "$2" scenery-off --folder "$s" --scenery off
  shoot "$1" "$2" settings --folder "$s" --settings
  shoot "$1" "$2" shortcuts --folder "$s" --shortcuts
  shoot "$1" "$2" welcome --folder "$s" --welcome
  shoot "$1" "$2" manual --folder "$s" --manual rename
}

rm -rf "$OUT/pictures"
mkdir -p "$OUT/pictures/before" "$OUT/pictures/now" "$OUT/pictures/changed"
scenes "$BEFORE/$APP_NAME.app" "$OUT/pictures/before" &
scenes "$OUT/now/$APP_NAME.app" "$OUT/pictures/now" &
wait
swift scripts/compare-pictures.swift "$OUT/pictures"
