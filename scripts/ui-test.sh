#!/bin/bash
# Drives the real app in a temporary folder. FXer comes to the front for a few seconds.
source "$(dirname "$0")/env.sh"
scripts/build.sh --debug
DIR="$(mktemp -d /private/tmp/fxer-ui-test.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT
# Through `open`, because macOS only lets apps started that way come to the front.
mkdir "$DIR/files"
open -n -W --stdout "$DIR/log" --stderr "$DIR/log" build/FXer.app --args --self-test --folder "$DIR/files"
cat "$DIR/log"
tail -1 "$DIR/log" | awk '$1 != $3 || !/checks passed/ { exit 1 }'
