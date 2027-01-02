#!/bin/bash
# Takes the same pictures with the last release and with this version, and says which ones differ.
#
#   scripts/pictures.sh            compares with the last release: the newest v… tag, or the one before when this is exactly that release
#   scripts/pictures.sh REF        compares with that commit
#
# It judges nothing: a change can be the very thing that was wanted. Look at every CHANGED one before a release. Left is before, right is now.
# Both sets are taken on this Mac, one after the other, so that another macOS or display changes both. No picture is kept in the repository.
source "$(dirname "$0")/env.sh"

OUT=.build-pictures
REF="${1:-}"
if [[ -z "$REF" ]]; then
  # The number in Info.plist can't decide this: right after a release it is still the released one, and that is what to compare with.
  FROM=HEAD
  if git describe --tags --exact-match --match 'v*' HEAD > /dev/null 2>&1 && git diff --quiet HEAD; then FROM='HEAD^'; fi
  REF="$(git describe --tags --abbrev=0 --match 'v*' "$FROM" 2> /dev/null || true)"
fi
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
# One project with nothing to commit, and one with a conflict, for the pictures behind the window.
plain_git() { git -C "$1" -c user.name=Sample -c user.email=sample@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "${@:2}"; }
for name in clean conflict; do
  mkdir "$DIR/$name"
  plain_git "$DIR/$name" init -q -b main
  for file in notes.md plan.md; do echo one > "$DIR/$name/$file"; done
  plain_git "$DIR/$name" add -A
  plain_git "$DIR/$name" commit -qm one
done
plain_git "$DIR/conflict" checkout -qb other
echo two > "$DIR/conflict/notes.md"; plain_git "$DIR/conflict" commit -qam two
plain_git "$DIR/conflict" checkout -q main
echo three > "$DIR/conflict/notes.md"; plain_git "$DIR/conflict" commit -qam three
plain_git "$DIR/conflict" merge -q other > /dev/null 2>&1 || true
find "$DIR/clean" "$DIR/conflict" -path '*/.git' -prune -o -exec touch -h -t 202501021030 {} +
GIT_AUTHOR_DATE="2025-01-02T10:30:00" GIT_COMMITTER_DATE="2025-01-02T10:30:00" scripts/long-names.sh "$DIR/long" > "$DIR/long.path"
LONG="$(cat "$DIR/long.path")"
LONG_SRC="$LONG/packages/authentication-and-authorisation-service-with-single-sign-on-and-audit-log/src"
LONG_FILE=verify-single-sign-on-tokens-and-write-every-decision-to-the-audit-log.integration.test.ts
find "$DIR/long" -path '*/.git' -prune -o -exec touch -h -t 202501021030 {} +

# Branches and a merge request, with a folder that stands for the server.
mkdir "$DIR/review"
GIT_AUTHOR_DATE="2025-01-02T10:30:00" GIT_COMMITTER_DATE="2025-01-02T10:30:00" scripts/sample-project.sh "$DIR/review" > /dev/null
GIT_AUTHOR_DATE="2025-01-02T10:30:00" GIT_COMMITTER_DATE="2025-01-02T10:30:00" scripts/sample-branches.sh "$DIR/review" > /dev/null
REVIEW="$DIR/review/projects/lighthouse"
SERVERS="$DIR/review/projects/.servers"
find "$DIR/review" -path '*/.git' -prune -o -path "$SERVERS" -prune -o -exec touch -h -t 202501021030 {} +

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
  shoot "$1" "$2" changes-focused --folder "$s" --changes --focus --select tide.ts --width 1200
  shoot "$1" "$2" changes-focused-half-dark --folder "$s" --changes --focus --select tide.ts --width 720 --height 780 --dark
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
  shoot "$1" "$2" tabs --folder "$s" --tabs
  shoot "$1" "$2" long-list --folder "$LONG"
  shoot "$1" "$2" long-list-narrow --folder "$LONG" --width 580 --height 320
  shoot "$1" "$2" long-list-wide-dark --folder "$LONG" --width 1800 --height 700 --dark
  shoot "$1" "$2" long-icons-narrow --folder "$LONG" --icons --width 580 --height 320
  shoot "$1" "$2" long-columns --folder "$LONG_SRC" --from "$LONG" --columns --select short.ts
  shoot "$1" "$2" long-columns-wide --folder "$LONG_SRC" --from "$LONG" --columns --select short.ts --width 1800 --height 700
  shoot "$1" "$2" long-preview --folder "$LONG_SRC" --side-preview --select "$LONG_FILE"
  shoot "$1" "$2" long-changes-narrow --folder "$LONG" --changes --width 580 --height 320
  shoot "$1" "$2" long-tabs --folder "$LONG" --tabs --dark
  shoot "$1" "$2" long-info --folder "$LONG_SRC" --info --select "$LONG_FILE"
  shoot "$1" "$2" long-palette-narrow --folder "$LONG" --palette single --width 580 --height 320
  # New in 0.10.0. An older version ignores what it doesn't know and shows the list, so these say CHANGED once.
  # The list of worktrees says how long ago each was used, so a few pixels there always differ.
  shoot "$1" "$2" project-menu --folder "$LONG" --project-menu
  shoot "$1" "$2" worktrees --folder "$LONG" --worktrees
  # New after 0.13.0: what a right-click offers on a changed file and on empty space, and the menu for reviewing. The apps are those of this Mac.
  shoot "$1" "$2" right-click-file --folder "$s" --changes --context-menu --select tide.ts
  shoot "$1" "$2" right-click-empty --folder "$s" --context-menu
  shoot "$1" "$2" review-menu --folder "$s" --menu Review
  # New after 0.10.0: the other themes.
  local theme
  for theme in dusk door; do
    shoot "$1" "$2" "$theme" --folder "$s" --theme $theme
    shoot "$1" "$2" "$theme-dark" --folder "$s" --theme $theme --dark
    shoot "$1" "$2" "$theme-clear-tabs" --folder "$DIR/clean" --theme $theme --tabs
    shoot "$1" "$2" "$theme-no-sidebar" --folder "$DIR/clean" --theme $theme --no-sidebar
    shoot "$1" "$2" "$theme-narrow" --folder "$s" --theme $theme --width 580 --height 320
    shoot "$1" "$2" "$theme-storm" --folder "$DIR/conflict" --theme $theme
    shoot "$1" "$2" "$theme-off" --folder "$s" --theme $theme --scenery off
    shoot "$1" "$2" "$theme-full-screen-sky" --folder "$DIR/clean" --theme $theme --as-full-screen --width 1440 --height 780
    shoot "$1" "$2" "$theme-settings-dark" --folder "$s" --theme $theme --settings --dark
    shoot "$1" "$2" "$theme-welcome" --folder "$s" --theme $theme --welcome
  done
  shoot "$1" "$2" full-screen-sky --folder "$s" --as-full-screen --width 1440 --height 780
  # New in 0.11.0, so these say CHANGED once, too.
  shoot "$1" "$2" deep --folder "$s/src/components" --point-at-name
  shoot "$1" "$2" deep-dark --folder "$s/src/components" --dark
  shoot "$1" "$2" same-tabs --folder "$s/src" --tab "$DIR/projects/tide-api/src"
  # New in 0.12.0. All others show a window that isn't in use, and some controls have another colour then.
  shoot "$1" "$2" list-in-use --folder "$s" --select README.md --in-use
  shoot "$1" "$2" list-in-use-dark --folder "$s" --select README.md --in-use --dark
  # New after 0.12.0: half of a 1,440 points wide screen. Until then the window stayed wider than that.
  shoot "$1" "$2" half-screen --folder "$s" --side-preview --select README.md --width 720 --height 780
  # The arrows that discard one change: at rest, with the pointer on one, and after a click, in a copy of its own because that changes the file.
  shoot "$1" "$2" lines --folder "$s" --changes --side-preview --select tide.ts --width 1200
  shoot "$1" "$2" lines-pointed-dark --folder "$s" --changes --side-preview --select tide.ts --width 1200 --point-at-arrow 0 --dark
  shoot "$1" "$2" lines-narrow --folder "$s" --changes --side-preview --select tide.ts --width 720 --height 780
  shoot "$1" "$2" lines-no-wrap --folder "$s" --changes --side-preview --select tide.ts --width 1000 --no-wrap
  shoot "$1" "$2" lines-bubble --folder "$s" --bubble
  shoot "$1" "$2" lines-bubble-dark --folder "$s" --bubble --dark
  # New after 0.13.0: what a branch or a merge request changes.
  local r="$REVIEW"
  shoot "$1" "$2" branch --folder "$r" --changes --branch --side-preview --select horn.ts --width 1200
  shoot "$1" "$2" branch-dark --folder "$r" --changes --branch --side-preview --select horn.ts --width 1200 --dark
  shoot "$1" "$2" branch-narrow --folder "$r" --changes --branch --width 580
  shoot "$1" "$2" branch-comments --folder "$r" --changes --branch --side-preview --select horn.ts --width 1200 --remark "And in snow?|Why not stop it?"
  shoot "$1" "$2" branches --folder "$r" --branches ""
  shoot "$1" "$2" branches-dark --folder "$r" --branches "" --dark
  shoot "$1" "$2" branches-link --folder "$r" --servers "$SERVERS" --branches "https://git.example.com/sea/lighthouse/-/merge_requests/128/diffs"
  shoot "$1" "$2" request --folder "$r" --servers "$SERVERS" --fetch 128 --side-preview --select tide.ts --width 1200 --remark "Is calm right here?"
  shoot "$1" "$2" request-focused-dark --folder "$r" --servers "$SERVERS" --fetch 128 --focus --select tide.ts --width 1000 --remark "Is calm right here?" --dark
  shoot "$1" "$2" request-missing --folder "$r" --servers "$SERVERS" --fetch 77
}
# Changes its folder, so each version gets a copy. The path is on show, so both copies are at the same place, one after the other.
# So is the minute of the change in a wide list. The focused layout has no room for dates.
discard() { # app, where to
  rm -rf "$DIR/discarding" && mkdir "$DIR/discarding" && cp -Rp "$SAMPLE" "$DIR/discarding/"
  shoot "$1" "$2" lines-discarded --folder "$DIR/discarding/lighthouse" --changes --focus --select tide.ts --width 1200 --discard 0
}

# Its author changes lines with comments on the server, which both versions ask. So one after the other, and then it is as it was.
rewrites() { # app, where to
  local server="$SERVERS/git.example.com/sea/lighthouse.git" asked=(--folder "$REVIEW" --servers "$SERVERS" --side-preview --select tide.ts --width 1200 --next-version) one three
  one="$(git --git-dir "$server" rev-parse refs/merge-requests/128/head)" three="$(git --git-dir "$server" rev-parse refs/merge-requests/129/head)"
  shoot "$1" "$2" request-rewritten "${asked[@]}" --fetch 128 --remark "Is calm right here?"
  shoot "$1" "$2" request-rewritten-partly "${asked[@]}" --fetch 129 --remark "Who checks for null?|Why not 12.42 hours any more?|Is this still right at low tide?"
  git --git-dir "$server" update-ref refs/merge-requests/128/head "$one"
  git --git-dir "$server" update-ref refs/merge-requests/129/head "$three"
}

rm -rf "$OUT/pictures"
mkdir -p "$OUT/pictures/before" "$OUT/pictures/now" "$OUT/pictures/changed"
scenes "$BEFORE/$APP_NAME.app" "$OUT/pictures/before" &
scenes "$OUT/now/$APP_NAME.app" "$OUT/pictures/now" &
wait
discard "$BEFORE/$APP_NAME.app" "$OUT/pictures/before"
discard "$OUT/now/$APP_NAME.app" "$OUT/pictures/now"
rewrites "$BEFORE/$APP_NAME.app" "$OUT/pictures/before"
rewrites "$OUT/now/$APP_NAME.app" "$OUT/pictures/now"
swift scripts/compare-pictures.swift "$OUT/pictures"
