#!/bin/bash
# Every check there is, in one command. A release needs a full pass of exactly what is released: scripts/release.sh asks for it.
#
#   scripts/check.sh                  everything. The Mac must be unlocked and left alone: the real pointer and keyboard are used
#   scripts/check.sh --without-screen what needs neither. Its windows can't be seen, except those of the last release for the pictures
#   scripts/check.sh --left           what has not passed yet on exactly this version, so that the screen is needed only for what needs it
#   scripts/check.sh --missing        runs nothing: names what --left would run
#   scripts/check.sh unit edges       only these steps
#   scripts/check.sh --accept         also notes the new numbers of checks in scripts/checks.txt, after some were added or taken away on purpose
#
# Each step that passes is noted for the version it passed on, and a release needs all of them for one version, whenever they ran.
# The numbers in scripts/checks.txt are not part of the version: noting them after a run doesn't undo it.
#
# A step that needs the screen ends with STOPPED when the display goes to sleep, the Mac is locked or another app comes to the front. Then run it again.
#
# A step fails when it ends badly, when it prints FAIL, or when it made fewer checks than scripts/checks.txt says:
# a part of a test that quietly leaves out half of itself looks like a pass otherwise.
source "$(dirname "$0")/env.sh"

ALL=(unit manual hidden edges sky pace pictures screen edges-on-screen)
STEPS=() ACCEPT=no
EXPECTED=scripts/checks.txt
LOGS=.build-check
TREE="$(scripts/release.sh --tree)"
left() { for step in "${ALL[@]}"; do [[ "$TREE" != changed && "$(cat "$LOGS/passed/$step" 2>/dev/null)" == "$TREE" ]] || echo "$step"; done; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --without-screen) STEPS=(unit manual hidden edges sky pace pictures) ;;
    --left) STEPS=($(left)); if [[ ${#STEPS[@]} -eq 0 ]]; then echo "everything has passed on this version"; exit; fi ;;
    --missing) left; exit ;;
    --accept) ACCEPT=yes ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) [[ " ${ALL[*]} " == *" $1 "* ]] || { echo "no such step: $1. There are: ${ALL[*]}" >&2; exit 2; }; STEPS+=("$1") ;;
  esac
  shift
done
if [[ ${#STEPS[@]} -eq 0 ]]; then STEPS=("${ALL[@]}"); fi

mkdir -p "$LOGS/passed"
# Numbers, because the letters of a random name can match what a check types into ⌘K.
DIR=/private/tmp/fxer-check.$$
mkdir -m 700 "$DIR"
trap 'rm -rf "$DIR"' EXIT

# Every window clear as air, so that somebody can go on working.
unseen() { FXER_UNSEEN=1 "$@"; }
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
    sky) unseen scripts/sky-check.sh ;;
    pace) unseen scripts/bench.sh | limits ;;
    pictures) unseen scripts/pictures.sh ;;
    screen) scripts/ui-test.sh ;;
    edges-on-screen)
      scripts/build.sh --debug --out .build-ui
      # Through `open`, because macOS lets only apps started that way come to the front. How it ended is then known by its last line alone.
      # And the display must stay awake: a pointer that a check moves doesn't count as somebody at the Mac.
      caffeinate -d open -n -W --stdout "$DIR/pointer" --stderr "$DIR/pointer" ".build-ui/$APP_NAME.app" --args --edges-on-screen --folder "$(edges_folder screen)" -ApplePersistenceIgnoreState YES
      cat "$DIR/pointer"
      if tail -1 "$DIR/pointer" | grep -q "^STOPPED"; then exit 2; fi
      tail -1 "$DIR/pointer" | awk '$1 != $3 || !/right, with the real pointer/ { exit 1 }' ;;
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
  # The Mac was locked, asleep or in use: neither passed nor failed.
  stopped="$(grep '^STOPPED' "$log" | tail -1 || true)"
  if [[ -n "$stopped" ]]; then state=STOP
  elif [[ $status -ne 0 ]]; then state=FAIL why="ended with $status"
  elif grep -qE '^FAIL' "$log"; then state=FAIL why="$(grep -cE '^FAIL' "$log") failed"
  elif [[ $made -lt $least && "$ACCEPT" == no ]]; then state=FAIL why="only $made of $least checks were made"
  elif [[ $made -eq 0 ]]; then state=FAIL why="nothing was checked"
  fi
  printf '%-5s %-16s %5s checks  %4s s  %s\n' "$state" "$step" "$made" "$((SECONDS - began))" "$why"
  # Whoever changes something while a step runs has tested neither the one nor the other. Fewer checks than noted are never enough for a release.
  if [[ $state == ok && $made -ge $least && "$TREE" != changed && "$(scripts/release.sh --tree)" == "$TREE" ]]; then echo "$TREE" > "$LOGS/passed/$step"; else rm -f "$LOGS/passed/$step"; fi
  if [[ $state == STOP ]]; then
    wrong=$((wrong + 1))
    echo "        $stopped"
  elif [[ $state == FAIL ]]; then
    wrong=$((wrong + 1))
    awk '/^FAIL|error:|recorded an issue|unbound/ && !seen[$0]++ && ++n <= 20 { print "        " $0 }' "$log"
    echo "        all of it: $log"
  elif [[ $made -gt $least || "$ACCEPT" == yes ]]; then
    if [[ "$ACCEPT" == yes ]]; then
      { grep -vE "^$step " "$EXPECTED" || true; echo "$step $made"; } > "$DIR/checks" && cp "$DIR/checks" "$EXPECTED"
    else echo "        more than the $least noted: scripts/check.sh --accept $step"; fi
  fi
done

if [[ $wrong -gt 0 ]]; then echo "$wrong of ${#STEPS[@]} steps failed or were stopped"; exit 1; fi
echo "all ${#STEPS[@]} steps passed"
if grep -qE '^CHANGED|^NEW' "$LOGS/pictures.log" 2>/dev/null && [[ " ${STEPS[*]} " == *" pictures "* ]]; then echo "look at what changed on the pictures: $LOGS/pictures.log"; fi
if [[ "$TREE" == changed ]]; then echo "not noted for a release: commit everything first"; exit; fi
rest="$(left | tr '\n' ' ')"
if [[ -n "$rest" ]]; then echo "still needed for a release of this version: $rest"; else echo "this version may be released with scripts/release.sh"; fi
