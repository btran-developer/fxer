#!/bin/bash
# Every check there is, in one command. A release needs a full pass of exactly what is released: scripts/release.sh asks for it.
#
#   scripts/check.sh                  everything. The Mac must be unlocked and left alone: the real pointer and keyboard are used
#   scripts/check.sh --without-screen what needs neither. Windows may show for a moment. Doesn't count for a release
#   scripts/check.sh unit edges       only these steps. Doesn't count for a release
#   scripts/check.sh --accept         also notes the new numbers of checks in scripts/checks.txt, after some were added or taken away on purpose
#
# A step fails when it ends badly, when it prints FAIL, or when it made fewer checks than scripts/checks.txt says:
# a part of a test that quietly leaves out half of itself looks like a pass otherwise.
source "$(dirname "$0")/env.sh"

ALL=(unit manual hidden edges sky pace pictures screen edges-on-screen)
STEPS=() ACCEPT=no FULL=yes
while [[ $# -gt 0 ]]; do
  case "$1" in
    --without-screen) STEPS=(unit manual hidden edges sky pace pictures); FULL=no ;;
    --accept) ACCEPT=yes ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) [[ " ${ALL[*]} " == *" $1 "* ]] || { echo "no such step: $1. There are: ${ALL[*]}" >&2; exit 2; }; STEPS+=("$1"); FULL=no ;;
  esac
  shift
done
if [[ ${#STEPS[@]} -eq 0 ]]; then STEPS=("${ALL[@]}"); fi

EXPECTED=scripts/checks.txt
LOGS=.build-check
mkdir -p "$LOGS"
if [[ "$FULL" == yes ]]; then rm -f "$LOGS/passed"; fi
TREE="$(scripts/release.sh --tree)"
DIR="$(mktemp -d /private/tmp/fxer-check.XXXXXX)"
trap 'rm -rf "$DIR"' EXIT

app() { ".build-ui/$APP_NAME.app/Contents/MacOS/FXer" "$@"; }

# Something to show at the edges: rows, and a folder in a folder for the columns.
edges_folder() {
  mkdir -p "$DIR/$1/files/some/more"
  for i in {1..60}; do : > "$DIR/$1/files/file$i.txt"; : > "$DIR/$1/files/some/file$i.txt"; done
  echo "$DIR/$1/files"
}

# About twice what each took on an M1 Pro when this was written, so that only something really slower fails, not a busy Mac.
limits() {
  awk '{ print; fflush() }
    function most(what, ms) { if (match($0, /median:? [0-9.]+/)) { split(substr($0, RSTART, RLENGTH), a, " "); if (a[2] + 0 > ms) print "FAIL  " what ": " a[2] " ms, and " ms " at most" } }
    /^rows:/ { most("opening a folder", 200) }
    /a frame/ { most("a frame", 25) }
    /^palette:/ { most("a letter in the palette", 45) }'
}

run() {
  case "$1" in
    unit) scripts/test.sh ;;
    manual) scripts/check-manual.sh ;;
    hidden) scripts/ui-test.sh --without-keyboard ;;
    edges) scripts/build.sh --debug --out .build-ui && app --edges --folder "$(edges_folder hidden)" ;;
    sky) scripts/sky-check.sh ;;
    pace) scripts/bench.sh | limits ;;
    pictures) scripts/pictures.sh ;;
    screen) scripts/ui-test.sh ;;
    edges-on-screen) scripts/build.sh --debug --out .build-ui && app --edges-on-screen --folder "$(edges_folder screen)" ;;
  esac
}

# How many checks a step made, by what it prints.
count() {
  case "$1" in
    unit) grep -oE 'Test run with [0-9]+ tests' "$2" | grep -oE '[0-9]+' | tail -1 ;;
    manual) grep -oE '^[0-9]+ topics' "$2" | grep -oE '[0-9]+' ;;
    pace) grep -cE 'median|rows after' "$2" ;;
    pictures) grep -cE '^(same|CHANGED|NEW) ' "$2" ;;
    *) grep -cE '^ok ' "$2" ;;
  esac
}

wrong=0
for step in "${STEPS[@]}"; do
  log="$LOGS/$step.log" began=$SECONDS state=ok why=
  status=0; ( set -e; run "$step" ) > "$log" 2>&1 || status=$?
  made="$(count "$step" "$log" || true)"; made="${made:-0}"
  least="$(awk -v s="$step" '$1 == s { print $2 }' "$EXPECTED")"; least="${least:-1}"
  if [[ $status -ne 0 ]]; then state=FAIL why="ended with $status"
  elif grep -qE '^FAIL' "$log"; then state=FAIL why="$(grep -cE '^FAIL' "$log") failed"
  elif [[ $made -lt $least && "$ACCEPT" == no ]]; then state=FAIL why="only $made of $least checks were made"
  elif [[ $made -eq 0 ]]; then state=FAIL why="nothing was checked"
  fi
  printf '%-5s %-16s %5s checks  %4s s  %s\n' "$state" "$step" "$made" "$((SECONDS - began))" "$why"
  if [[ $state == FAIL ]]; then
    wrong=$((wrong + 1))
    awk '/^FAIL|error:|recorded an issue|STOPPED|unbound/ && !seen[$0]++ && ++n <= 20 { print "        " $0 }' "$log"
    echo "        all of it: $log"
  elif [[ $made -gt $least || "$ACCEPT" == yes ]]; then
    if [[ "$ACCEPT" == yes ]]; then
      { grep -vE "^$step " "$EXPECTED" || true; echo "$step $made"; } > "$DIR/checks" && cp "$DIR/checks" "$EXPECTED"
    else echo "        more than the $least noted: scripts/check.sh --accept $step"; fi
  fi
done

if [[ $wrong -gt 0 ]]; then echo "$wrong of ${#STEPS[@]} steps failed"; exit 1; fi
echo "all ${#STEPS[@]} steps passed"
if grep -qE '^CHANGED|^NEW' "$LOGS/pictures.log" 2>/dev/null && [[ " ${STEPS[*]} " == *" pictures "* ]]; then echo "look at what changed on the pictures: $LOGS/pictures.log"; fi
if [[ "$FULL" == no ]]; then exit; fi
# What was tested must be what is released, also while the checks were running.
if [[ "$TREE" == changed || "$(scripts/release.sh --tree)" != "$TREE" ]]; then echo "not noted for a release: commit everything first"; exit; fi
echo "$TREE" > "$LOGS/passed"
echo "noted: this version may be released with scripts/release.sh"
