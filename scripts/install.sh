#!/bin/bash
# Installs what scripts/release.sh built, and keeps the app it replaces as the one backup.
#
#   scripts/install.sh VERSION   puts .build-release/staged-VERSION/FXer.app into build/ of the main folder
#
# Only when FXer's owner says so. It never quits FXer: with the app open it refuses. The app that was there becomes .build-release/previous-ITS-VERSION.app
# in the main folder. When the new one is in its place, and not before, older backups and staged builds go to the Trash, so that they don't pile up.
set -euo pipefail

refuse() { echo "not installed: $1" >&2; exit 1; }
HERE="$(cd "$(dirname "$0")/.." && pwd -P)"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
# Git names the main folder first, also from a version in progress.
MAIN="$(git -C "$HERE" worktree list --porcelain | sed -n '1s/^worktree //p')"
[[ -n "$MAIN" && -d "$MAIN/.git" ]] || refuse "there is no main folder with a repository of its own"

[[ $# -eq 1 && "$1" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { sed -n '4s/^#  *//p' "$0" >&2; exit 2; }
version="$1"
app="$MAIN/build/FXer.app"
kept="$MAIN/.build-release"
staged="$HERE/.build-release/staged-$version/FXer.app"
fresh="$MAIN/build/.FXer-$version.app"

says() { plutil -extract "$2" raw "$1/Contents/Info.plist"; }
# Its version, its name for macOS, and a signature that fits what is in it.
is_whole() { [[ -d "$1" && ! -L "$1" ]] && [[ "$(says "$1" CFBundleShortVersionString)" == "$2" && "$(says "$1" CFBundleIdentifier)" == dev.btran.fxer ]] && codesign --verify --deep --strict "$1" 2> /dev/null; }
away() { if [[ -n "${FXER_PRETEND_TRASH:-}" ]]; then mv "$1" "$FXER_PRETEND_TRASH/"; else /usr/bin/trash -s "$1"; fi; }

[[ -d "$staged" ]] || refuse "there is no $staged. scripts/release.sh builds it"
is_whole "$staged" "$version" || refuse "$staged is not FXer $version with a good signature"
running="$(ps -axo command=)"
! grep -Fq "$app/Contents/MacOS/" <<< "$running" || refuse "FXer is open. Its owner quits it with ⌘Q"
[[ ! -e "$fresh" ]] || refuse "$fresh is left from another try. Look at it first"

backup=""
if [[ -e "$app" ]]; then
  old="$(says "$app" CFBundleShortVersionString)" || refuse "$app has no version"
  [[ "$old" != "$version" ]] || refuse "$version is installed already"
  backup="$kept/previous-$old.app"
  [[ ! -e "$backup" ]] || refuse "$backup is there already"
fi

# The copy is made and looked at while the old app is still in its place.
mkdir -p "$MAIN/build" "$kept"
ditto "$staged" "$fresh"
is_whole "$fresh" "$version" || refuse "the copy $fresh is not whole. The app that was there is untouched"
[[ -z "$backup" ]] || mv "$app" "$backup"
if ! mv "$fresh" "$app"; then
  [[ -z "$backup" ]] || mv "$backup" "$app"
  refuse "the new app could not take its place. The old one is back"
fi
echo "FXer $version is installed in $app."
[[ -n "$backup" ]] || exit 0
echo "The one before it is $backup."

# Only now, and only what has our own names. An app that stays behind is no reason to call the installation failed.
shopt -s nullglob
for one in "$kept"/previous-*.app "$kept"/staged-* "$HERE/.build-release"/staged-*; do
  [[ "$one" != "$backup" && -e "$one" ]] || continue
  if away "$one"; then echo "In the Trash: $one"; else echo "Could not be moved to the Trash: $one" >&2; fi
done
