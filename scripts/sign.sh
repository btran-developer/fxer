#!/bin/bash
# Signs the app: with FXer's own local certificate when scripts/signing-setup.sh
# has been run, so that macOS recognises every build as the same app and keeps
# its folder permissions. Otherwise ad hoc.
set -euo pipefail
APP="$1"
DIR="$HOME/Library/Application Support/FXer Signing"
KEYCHAIN="$DIR/fxer.keychain-db"

if [[ ! -f "$KEYCHAIN" ]]; then
  codesign --force --sign - "$APP"
  echo "signed ad hoc"
  exit
fi

security unlock-keychain -p "$(cat "$DIR/password")" "$KEYCHAIN"
IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | grep -oE '[0-9A-F]{40}' | head -1)"

# codesign only finds identities in keychains on the search list. Rather than
# changing the user's list, give this one process a home folder with its own.
PRIVATE_HOME="$(mktemp -d)"
trap 'rm -rf "$PRIVATE_HOME"' EXIT
mkdir -p "$PRIVATE_HOME/Library/Preferences"
HOME="$PRIVATE_HOME" security list-keychains -d user -s "$KEYCHAIN"
HOME="$PRIVATE_HOME" codesign --force --keychain "$KEYCHAIN" --sign "$IDENTITY" "$APP"
echo "signed with FXer's local certificate"
