#!/bin/bash
# Makes a small made-up repository with four worktrees, to try FXer's worktree menu with.
#
#   scripts/make-worktree-sample.sh FOLDER        scripts/playground.sh has the same sample, with more around it
#
# bakery                 the main folder, on main
# bakery-opening-hours   a worktree without changes
# bakery-new-menu        one with changes: edited, new and staged files
# bakery-prices          one in the middle of a merge, with a conflict
# bakery/.claude/worktrees/bakery
#                        one as agents make them: inside the repository, named after it, and with a commit instead of a branch
#
# No remote, no hooks, and nobody's own git settings. To be rid of it, move the folder to the Trash.
set -euo pipefail

[[ $# -eq 1 && -n "$1" ]] || { echo "usage: scripts/make-worktree-sample.sh FOLDER" >&2; exit 2; }
if [[ -e "$1" || -L "$1" ]]; then echo "$1 is there already. Nothing was changed." >&2; exit 1; fi
mkdir -p "$(dirname "$1")"
mkdir "$1"
cd "$1"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME="Sample" GIT_AUTHOR_EMAIL="sample@example.com" GIT_COMMITTER_NAME="Sample" GIT_COMMITTER_EMAIL="sample@example.com"

git init -q --template= -b main bakery
cd bakery
mkdir -p src orders/src
cat > README.md <<'TEXT'
# Bakery

A made-up project. Nothing in here is real, so try whatever you like.
TEXT
cat > package.json <<'TEXT'
{ "name": "bakery", "private": true, "scripts": { "hello": "echo Fresh bread" } }
TEXT
cat > src/menu.js <<'TEXT'
export const menu = [
  { name: "Sourdough", price: 6 },
  { name: "Croissant", price: 3 },
  { name: "Cinnamon roll", price: 4 },
];
TEXT
echo 'export const hours = "7 to 15";' > src/hours.js
printf '[package]\nname = "orders"\nversion = "0.1.0"\nedition = "2021"\n' > orders/Cargo.toml
echo 'fn main() { println!("One croissant, please"); }' > orders/src/main.rs
git add .
git commit -qm "Open the bakery"

git worktree add -q -b opening-hours ../bakery-opening-hours
git worktree add -q -b new-menu ../bakery-new-menu
git worktree add -q -b prices ../bakery-prices
mkdir -p .git/info
echo ".claude/worktrees/" >> .git/info/exclude
git worktree add -q --detach .claude/worktrees/bakery
echo "Rye bread on Mondays." >> .claude/worktrees/bakery/README.md

# Changes of each kind.
cd ../bakery-new-menu
echo 'export const special = "Plum cake";' > src/special.js
echo "Plum cake on Fridays." >> README.md
echo 'export const hours = "6 to 15";' > src/hours.js
git add src/hours.js

# The same line changed in two ways.
cd ../bakery-prices
sed -i '' 's/"Croissant", price: 3/"Croissant", price: 3.5/' src/menu.js
git commit -qam "Butter got dearer"
cd ../bakery
sed -i '' 's/"Croissant", price: 3/"Croissant", price: 2.5/' src/menu.js
git commit -qam "Croissants on offer"
cd ../bakery-prices
git merge -q main > /dev/null 2>&1 && { echo "expected a conflict, got none" >&2; exit 1; }

echo "Made $1 with bakery and four worktrees. In FXer, open bakery-prices and click “Worktree” above the list."
