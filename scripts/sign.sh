#!/bin/bash
# Signs the app with FXer's own certificate, so that macOS recognises every build as the same app and keeps its folder permissions.
# It is in the login keychain, where scripts/signing-setup.sh puts it. Without one, the app is signed ad hoc.
set -euo pipefail
APP="$1"
CERTIFICATE="$(source "$(dirname "$0")/ship.conf" && echo "$CERTIFICATE")"
LOGIN="${FXER_LOGIN_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
# Where it was until 0.13.0. A Mac that hasn't moved it yet goes on with that.
DIR="$HOME/Library/Application Support/FXer Signing"
OLD="$DIR/fxer.keychain-db"

# From the inside out: a signature covers what is inside it.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
PARTS=("$APP")
if [[ -d "$SPARKLE" ]]; then PARTS=("$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE" "$APP"); fi

# The certificate's SHA-1, or nothing.
identity() { [[ ! -f "$1" ]] || security find-identity -p codesigning "$1" | sed -nE "s/^ *[0-9]+\) ([0-9A-F]{40}) \"$CERTIFICATE\".*/\1/p" | sort -u; }

here="$(identity "$LOGIN")"
if [[ "$here" == *$'\n'* ]]; then echo "not signed: the login keychain has more than one \"$CERTIFICATE\"" >&2; exit 1; fi
if [[ -n "$here" ]]; then
  # When macOS asks and somebody says no, this fails: never ad hoc instead.
  for part in "${PARTS[@]}"; do codesign --force --keychain "$LOGIN" --sign "$here" "$part"; done
  echo "signed with FXer's certificate from the login keychain"
  exit
fi

if [[ ! -f "$OLD" ]]; then
  for part in "${PARTS[@]}"; do codesign --force --sign - "$part"; done
  echo "signed ad hoc"
  exit
fi

security -i <<< "unlock-keychain -p \"$(cat "$DIR/password")\" \"$OLD\""
here="$(identity "$OLD")"
[[ -n "$here" ]] || { echo "not signed: no \"$CERTIFICATE\" in $OLD" >&2; exit 1; }

# codesign only finds identities in keychains on the search list. Rather than
# changing the user's list, give this one process a home folder with its own.
PRIVATE_HOME="$(mktemp -d)"
trap 'rm -rf "$PRIVATE_HOME"' EXIT
mkdir -p "$PRIVATE_HOME/Library/Preferences"
HOME="$PRIVATE_HOME" security list-keychains -d user -s "$OLD"
for part in "${PARTS[@]}"; do HOME="$PRIVATE_HOME" codesign --force --keychain "$OLD" --sign "$here" "$part"; done
echo "signed with FXer's certificate from its old place. scripts/signing-setup.sh moves it"
