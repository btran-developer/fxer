#!/bin/bash
# Builds the app to install, but only from what passed every check of scripts/check.sh.
#
#   scripts/release.sh             builds .build-release/staged-VERSION/FXer.app
#   scripts/release.sh --tree [C]  says what is checked out, or commit C: the id of its contents, or "changed" when something isn't committed
#
# It installs nothing, and never touches build/: the app there is in daily use. To install, keep the app that is replaced, so that a bad release
# can be taken back, and then tag the commit: the next release compares its pictures with the newest tag.
source "$(dirname "$0")/env.sh"

# The numbers of checks are about the checks, not about the app.
NUMBERS=scripts/checks.txt
tree() {
  if [[ $# -eq 0 && -n "$(git status --porcelain -- . ":!$NUMBERS")" ]]; then echo changed; return; fi
  git ls-tree -r "${1:-HEAD}" | grep -v "$(printf '\t')$NUMBERS\$" | git hash-object --stdin
}
if [[ "${1:-}" == --tree ]]; then tree ${2:+"$2"}; exit; fi
if [[ $# -gt 0 ]]; then echo "unknown option: $1" >&2; exit 2; fi

refuse() { echo "no release: $1" >&2; exit 1; }
now="$(tree)"
[[ "$now" != changed ]] || refuse "something isn't committed"
[[ "$APP_IS_TRIAL" == no ]] || refuse "scripts/identity.sh makes this copy a trial"
missing="$(scripts/check.sh --missing | tr '\n' ' ')"
[[ -z "$missing" ]] || refuse "not passed on this version: $missing"

version="$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)"
tag="v$version"
if at="$(git rev-parse -q --verify "refs/tags/$tag^{commit}")"; then
  [[ "$(tree "$at")" == "$now" ]] || refuse "$version is out already. Give this one another number in scripts/Info.plist"
fi

staged=".build-release/staged-$version"
scripts/build.sh --out "$staged"
echo "$version is ready in $staged. It is not installed, and not tagged."
