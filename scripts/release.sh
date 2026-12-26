#!/bin/bash
# Builds the app that is installed, but only from what passed every check of scripts/check.sh.
#
#   scripts/release.sh          builds build/FXer.app and tags the commit
#   scripts/release.sh --tree   says what is checked out: the id of its contents, or "changed" when something isn't committed
#
# It installs nothing. Keep the app that is replaced, so that a bad release can be taken back.
source "$(dirname "$0")/env.sh"

tree() { if [[ -n "$(git status --porcelain)" ]]; then echo changed; else git rev-parse 'HEAD^{tree}'; fi; }
if [[ "${1:-}" == --tree ]]; then tree; exit; fi
if [[ $# -gt 0 ]]; then echo "unknown option: $1" >&2; exit 2; fi

refuse() { echo "no release: $1" >&2; exit 1; }
now="$(tree)"
[[ "$now" != changed ]] || refuse "something isn't committed"
[[ "$APP_IS_TRIAL" == no ]] || refuse "scripts/identity.sh makes this copy a trial"
[[ -f .build-check/passed ]] || refuse "scripts/check.sh has not passed here"
[[ "$(cat .build-check/passed)" == "$now" ]] || refuse "something changed since scripts/check.sh passed"

version="$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)"
tag="v$version"
if at="$(git rev-parse -q --verify "refs/tags/$tag^{commit}")"; then
  [[ "$(git rev-parse "$at^{tree}")" == "$now" ]] || refuse "$version is out already. Give this one another number in scripts/Info.plist"
fi

scripts/build.sh
git rev-parse -q --verify "refs/tags/$tag" > /dev/null || git tag "$tag"
echo "$version is ready in build/. Push its tag too: git push origin $tag"
