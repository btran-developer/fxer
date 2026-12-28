#!/bin/bash
# Takes the pictures for the front page and its short film, with a made-up project and in windows that are never shown.
#   scripts/front-page.sh DIR     then: python3 scripts/front-page-film.py DIR
OUT="$(mkdir -p "${1:?where to}" && cd "$1" && pwd)"
source "$(dirname "$0")/env.sh"
export FXER_UNSEEN=1

if [[ "${BUILD:-yes}" == yes ]]; then scripts/build.sh --debug --out .build-look > /dev/null; fi
# Its name is on show in the path below the list.
TOP=/private/tmp/fxer-front-page
[[ ! -e "$TOP" ]] || { echo "$TOP is there already: look what it is, and put it into the Trash" >&2; exit 1; }
trap 'rm -rf "$TOP"' EXIT
scripts/sample-project.sh "$TOP" > /dev/null
P="$TOP/projects/lighthouse"

shoot() { # name, options
  local out="$OUT/$1.png"; shift
  ".build-look/$APP_NAME.app/Contents/MacOS/FXer" --snapshot "$out" --width 1080 --height 660 --in-use "$@" > "$out.log" 2>&1 || { cat "$out.log" >&2; exit 1; }
  rm "$out.log"
}
shoot list --folder "$P" --select src
# "--palette" pretends that somebody has been in these. They are only there for it, or they would have blank icons, or be in the other pictures.
mkdir -p "$TOP/projects/website/src" "$TOP/projects/design notes"
for text in t ti tid tide; do shoot "palette-$text" --folder "$P" --palette "$text"; done
rmdir "$TOP/projects/website/src" "$TOP/projects/website" "$TOP/projects/design notes"
shoot code --folder "$P/src/lib" --side-preview --select tide.ts
shoot changes --folder "$P" --changes --side-preview --select tide.ts
shoot columns --folder "$P/src/lib" --from "$TOP/projects" --columns --select tide.ts
for text in t ts; do shoot "filter-$text" --folder "$P" --filter "$text" --subfolders; done
shoot icons --folder "$P" --icons
# Somebody's whole home, a hundredth of its size.
H="$TOP/sam"
fill() { mkdir -p "$(dirname "$H/$1")"; dd if=/dev/zero of="$H/$1" bs=1m count="$2" 2> /dev/null; }
fill Movies/harbour-at-dawn.mov 74; fill Movies/regatta.mov 38; fill Pictures/lighthouse.heic 21; fill Pictures/fog.jpg 9
fill Documents/chart.pdf 17; fill Documents/logbook.pages 6; fill Downloads/buoys.zip 12; fill Downloads/tides.csv 5
for name in lighthouse tide-table; do
  fill "dev/$name/node_modules/preact/index.js" 29; fill "dev/$name/dist/main.js" 8; fill "dev/$name/src/main.ts" 7
  echo '{ "name": "sample" }' > "$H/dev/$name/package.json"
done
shoot storage --folder "$H" --as-storage "?"
shoot dark --folder "$P" --select src --dark
for theme in dusk door; do shoot "$theme" --folder "$P" --select src --theme "$theme"; done
shoot info --folder "$P" --info --select package.json
# Everything committed and pushed: the sky clears up.
git -C "$P" -c user.name=Sam -c user.email=sam@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qam "Spring tides"
git -C "$P" add -A
git -C "$P" -c user.name=Sam -c user.email=sam@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "Look at the moon"
git -C "$P" -c core.hooksPath=/dev/null push -q origin HEAD:main
git -C "$P" fetch -q
shoot clear --folder "$P" --select src
for theme in dusk door; do shoot "$theme-clear" --folder "$P" --select src --theme "$theme"; done
ls "$OUT"
