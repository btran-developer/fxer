#!/bin/bash
# Times opening a folder of 10,000 files in the real window, optimised build.
source "$(dirname "$0")/env.sh"
FLAGS=(-c release --scratch-path .build-bench -Xswiftc -DFXER_TOOLS "${SWIFT_FLAGS[@]}")
swift build --product FXer "${FLAGS[@]}"
BIN="$(swift build --show-bin-path "${FLAGS[@]}" 2>/dev/null)/FXer"
# Without an app around it, the program looks for the clouds and the manual beside itself. Cmd-K searches it too.
MANUAL="$(dirname "$BIN")/Contents/Resources/Manual"
mkdir -p "$MANUAL"
cp docs/manual/*.md docs/features.md "$MANUAL/"
mkdir -p "$MANUAL/../Clouds"
cp Resources/Clouds/*.png "$MANUAL/../Clouds/"
mkdir -p "$MANUAL/../Scenes"
cp Resources/Scenes/*.webp "$MANUAL/../Scenes/"

DIR="$(mktemp -d /private/tmp/fxer-bench.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT
mkdir "$DIR/files"
EXTENSIONS=(txt swift ts json png md log yml)
for i in $(seq 1 "${COUNT:-10000}"); do : > "$DIR/files/File $i.${EXTENSIONS[$((i % 8))]}"; done
"$BIN" --measure --folder "$DIR/files"
echo "as icons:"
"$BIN" --measure --icons --folder "$DIR/files"
# The same in a repository with a project in it, some changes and a generated folder.
mkdir "$DIR/project"
cp -R "$DIR/files" "$DIR/project/repo"
cd "$DIR/project/repo"
echo '{"scripts": {"dev": "x"}}' > package.json
git init -q && git add -A && git -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false commit -qm x
mkdir node_modules
for i in $(seq 1 50); do echo x > "File $i.txt"; echo x > "node_modules/$i.js"; done
cd "$OLDPWD"
"$BIN" --measure --folder "$DIR/project/repo"
"$BIN" --measure-git --folder "$DIR/project/repo"
mkdir "$DIR/empty"
"$BIN" --measure-palette "${NAMES:-100000}" --folder "$DIR/empty"
