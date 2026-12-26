#!/bin/bash
# Builds build/FXer.app, or whatever env.sh says it is called.
#
#   scripts/build.sh           release build
#   scripts/build.sh --debug   debug build, with the developer launch options
#   scripts/build.sh --open    also start it
#   scripts/build.sh --out D   puts the app in D instead of build
source "$(dirname "$0")/env.sh"

CONFIG=release
OPEN=no
OUT=build
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift ;;
    --debug) CONFIG=debug ;;
    --open) OPEN=yes ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

swift build -c "$CONFIG" --product FXer "${SWIFT_FLAGS[@]}"
BIN="$(swift build -c "$CONFIG" --show-bin-path "${SWIFT_FLAGS[@]}" 2>/dev/null)/FXer"

APP="$OUT/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# The manual is the same text that is read on GitHub.
mkdir "$APP/Contents/Resources/Manual"
cp docs/manual/*.md docs/features.md "$APP/Contents/Resources/Manual/"
cp scripts/AppIcon.icns scripts/fxer "$APP/Contents/Resources/"
# Links made by FXer 0.5.0 lead to this name. They keep working for whoever keeps them.
cp scripts/fxer "$APP/Contents/Resources/fx"
mkdir "$APP/Contents/Resources/Fonts"
cp Resources/Fonts/* "$APP/Contents/Resources/Fonts/"
mkdir "$APP/Contents/Resources/Clouds"
cp Resources/Clouds/*.png "$APP/Contents/Resources/Clouds/"
mkdir "$APP/Contents/Resources/Scenes"
cp Resources/Scenes/*.webp "$APP/Contents/Resources/Scenes/"
cp "$BIN" "$APP/Contents/MacOS/FXer"
cp scripts/Info.plist "$APP/Contents/Info.plist"
PLIST="$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$APP_ID" "$PLIST"
plutil -replace CFBundleName -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleDisplayName -string "$APP_NAME" "$PLIST"
if [[ "$APP_IS_TRIAL" == yes ]]; then plutil -replace FXerIsTrial -bool true "$PLIST"; fi
# An identity of its own, so that a debug copy never shares preferences with the FXer in daily use, or gets its requests.
if [[ "$CONFIG" == debug ]]; then plutil -replace CFBundleIdentifier -string "$APP_ID.debug" "$PLIST"; fi
scripts/sign.sh "$APP"
echo "built $APP ($CONFIG)"

if [[ "$OPEN" == yes ]]; then open "$APP"; fi
