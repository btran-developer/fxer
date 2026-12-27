#!/bin/bash
# Versions in progress live in one place: a folder for each branch in fxer-versions, beside the main folder.
#
#   scripts/version.sh new BRANCH [FROM]   makes a version of its own for BRANCH: a new branch from GitHub's main, or from FROM, or a branch that is there already
#   scripts/version.sh list                all of them, with what is unsaved, unpushed or not in main yet
#   scripts/version.sh done BRANCH         moves the folder to the Trash, only when all of it is committed, pushed and in main
#
# The folder is named after the branch, and a slash becomes a dash. "done" keeps the branch, and never touches a folder outside of fxer-versions.
# To go on with one later, use "new" with the same branch. What git had left out is still in the folder in the Trash.
set -euo pipefail

refuse() { echo "$1" >&2; exit 1; }
usage() { sed -n '4,6s/^#  *//p' "$SELF" >&2; exit 2; }
SELF="$(cd "$(dirname "$0")" && pwd -P)/$(basename "$0")"
cd "$(dirname "$SELF")/.."
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

# Git names the main folder first, wherever this is run from.
MAIN="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
[[ -n "$MAIN" && -d "$MAIN/.git" ]] || refuse "There is no main folder with a repository of its own."
PLACE="$MAIN-versions"

# Without a network, what was fetched last has to do. It can only make "done" refuse more.
refresh() { git fetch -q origin 2> /dev/null || echo "GitHub can't be reached, so this goes by the last fetch." >&2; }

folder_for() {
  case "$1" in ""|-*|.*|/*|*..*) refuse "“$1” is not the name of a branch." ;; esac
  git check-ref-format "refs/heads/$1" || refuse "“$1” is not the name of a branch."
  echo "$PLACE/${1//\//-}"
}

is_worktree() { git worktree list --porcelain | grep -Fx "worktree $1" > /dev/null; }
is_in() { git merge-base --is-ancestor "$1" "$2" 2> /dev/null; }
is_pushed() { [[ -n "$(git for-each-ref --contains "$1" --count=1 refs/remotes/origin)" ]]; }
changes() { git -C "$1" status --porcelain --untracked-files=all | wc -l | tr -d ' '; }

new() {
  local branch="$1" from="${2:-}" folder
  folder="$(folder_for "$branch")"
  [[ ! -e "$folder" && ! -L "$folder" ]] || refuse "$folder is there already. Nothing was changed."
  refresh
  mkdir -p "$PLACE"
  if git show-ref -q --verify "refs/heads/$branch"; then
    [[ -z "$from" ]] || refuse "The branch $branch is there already, so it can't begin at $from."
    git worktree add -q "$folder" "$branch"
  elif git show-ref -q --verify "refs/remotes/origin/$branch"; then
    [[ -z "$from" ]] || refuse "The branch $branch is on GitHub already, so it can't begin at $from."
    git worktree add -q --track -b "$branch" "$folder" "origin/$branch"
  else
    git worktree add -q --no-track -b "$branch" "$folder" "${from:-origin/main}"
  fi
  echo "$folder"
}

list() {
  refresh
  local folder branch state count
  while IFS= read -r folder; do
    [[ "$folder" != "$MAIN" ]] || continue
    if [[ ! -d "$folder" ]]; then echo "$folder: the folder is gone"; continue; fi
    branch="$(git -C "$folder" branch --show-current)"
    count="$(changes "$folder")"
    state=""
    [[ "$count" == 0 ]] || state="$count uncommitted, "
    if is_in "$(git -C "$folder" rev-parse HEAD)" origin/main; then state+="in main"
    elif is_pushed "$(git -C "$folder" rev-parse HEAD)"; then state+="pushed, not in main"
    else state+="NOT PUSHED"; fi
    [[ "$folder" == "$PLACE"/* ]] || state+=", outside of $(basename "$PLACE")"
    printf '%6s  %s: %s, %s\n' "$(du -sh "$folder" 2> /dev/null | cut -f1 | tr -d ' ')" "$folder" "${branch:-no branch}" "$state"
  done < <(git worktree list --porcelain | sed -n 's/^worktree //p')
}

finish() {
  local folder head count users kept
  folder="$(folder_for "$1")"
  [[ "$folder" != "$MAIN" && "$(dirname "$folder")" == "$PLACE" ]] || refuse "$folder is not in $PLACE."
  [[ -d "$folder" && ! -L "$folder" ]] || refuse "There is no version $folder."
  is_worktree "$folder" || refuse "$folder is not a version of this repository."
  ! git worktree list --porcelain | awk -v f="worktree $folder" '/^worktree /{ here = ($0 == f) } here && /^locked/{ found = 1 } END { exit !found }' || refuse "$folder is locked by git."
  count="$(changes "$folder")"
  [[ "$count" == 0 ]] || refuse "$folder has $count uncommitted changes. Nothing was changed."
  refresh
  head="$(git -C "$folder" rev-parse HEAD)"
  is_pushed "$head" || refuse "$folder has commits that are not on GitHub. Nothing was changed."
  is_in "$head" origin/main || refuse "$folder is not in main yet. Nothing was changed."
  # Somebody at work there would lose the ground under their feet.
  users="$(lsof -a -d cwd -Fcn 2> /dev/null | awk -v f="$folder" '/^c/{ c = substr($0, 2) } /^n/{ n = substr($0, 2); if (n == f || index(n, f "/") == 1) print c }' | sort -u | tr '\n' ' ' || true)"
  [[ -z "$users" ]] || refuse "Still at work in $folder: $users. Nothing was changed."
  # What git leaves out and no build makes, such as pictures for a report. It goes along, so say so.
  kept="$(git -C "$folder" status --porcelain --ignored | sed -n 's/^!! //p' | grep -vE '^(\.build(-(bench|check|edge|look|pictures|tests|ui))?|build|\.swiftpm)/$|(^|/)(\.DS_Store|__pycache__/)$' | tr '\n' ' ' || true)"
  # First the Trash, then git: if the first fails, everything is as it was.
  if [[ -n "${FXER_PRETEND_TRASH:-}" ]]; then mv "$folder" "$FXER_PRETEND_TRASH/"; else /usr/bin/trash -s "$folder"; fi
  [[ ! -e "$folder" ]] || refuse "$folder could not be moved to the Trash."
  git worktree remove --force "$folder"
  echo "$folder is in the Trash."
  [[ -z "$kept" ]] || echo "With it went what git leaves out: $kept"
}

case "${1:-}" in
  new) [[ $# -eq 2 || $# -eq 3 ]] || usage; new "$2" "${3:-}" ;;
  list) [[ $# -eq 1 ]] || usage; list ;;
  done) [[ $# -eq 2 ]] || usage; finish "$2" ;;
  *) usage ;;
esac
