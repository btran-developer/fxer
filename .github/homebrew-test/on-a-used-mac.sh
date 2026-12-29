#!/bin/bash
# The same questions on a Mac where FXer is in daily use. Homebrew, home, tap, trust and Applications are all in one folder of its own,
# which goes at the end. Never opens FXer, and never uninstalls with the real entry, because that would quit the FXer in use.
set -u
base="$(mktemp -d "$HOME/Library/Caches/fxer-homebrew-test.XXXXXX")" || exit 1
[[ "$base" == "$HOME/Library/Caches/fxer-homebrew-test."* ]] || exit 1
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
trap '[[ -d "$base/Applications/FXer.app" ]] && $lsregister -u "$base/Applications/FXer.app"; chmod -R u+w "$base"; rm -rf "$base"' EXIT
real() { stat -f '%i %m %z' /Applications/FXer.app 2>&1; pgrep -x FXer | tr '\n' ' '; echo; }
before="$(real)"
name=btran-developer/tap/fxer app="$base/Applications/FXer.app"
title() { echo; echo "######## $*"; }
b() { env -i HOME="$base/home" USER="$USER" TERM=dumb PATH="$base/brew/bin:/usr/bin:/bin:/usr/sbin:/sbin" HOMEBREW_TEMP="$base/temp" HOMEBREW_CACHE="$base/cache" HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_COLOR=1 HOMEBREW_CASK_OPTS="--appdir=$base/Applications" "$@"; }
run() { echo "\$ $*"; b "$@" 2>&1 | grep -v '#=\|^ *[0-9.]*%'; echo "[exit ${PIPESTATUS[0]}]"; }
state() {
  if [[ -d "$app" ]]; then echo "MARK: $(xattr -p com.apple.quarantine "$app" 2>&1)"; echo "MARKED FILES: $(xattr -r "$app" 2>/dev/null | grep -c quarantine)"; codesign --verify --deep --strict "$app" && echo "SIGNATURE: good"
  else echo "NOT INSTALLED"; fi
}
newcomer() {  # version of Homebrew. Nothing else is left from the case before, but its downloads.
  chmod -R u+w "$base"; rm -rf "$base/brew" "$base/home" "$base/Applications"; mkdir -p "$base/home" "$base/Applications" "$base/temp"
  git clone -q --depth 1 --branch "$1" https://github.com/Homebrew/brew "$base/brew" 2>/dev/null || echo "NO CLONE"
  b brew --version 2>&1 | tail -1; run brew trust
}
terminal() {
  printf 'set timeout 100\nspawn %s\nexpect {\n -re {\\[y/n\\]} { send "y"; exp_continue }\n timeout { puts "TIMED OUT"; exit 9 }\n eof\n}\nexit [lindex [wait] 3]\n' "$*" > "$base/answer"
  run expect "$base/answer"
}
entry() { echo "$base/brew/Library/Taps/btran-developer/homebrew-tap/Casks/fxer.rb"; }
change() {  # what to put in place of the block
  perl -0pi -e 'BEGIN { $n = shift } s/  postflight do.*?\n  end\n/$n/s; s/  uninstall quit:.*\n//' "$1" "$(entry)"; keep_open; sed -n '/postflight/,/^  end/p' "$(entry)"
}
keep_open() { perl -0pi -e 's/  uninstall quit:.*\n//' "$(entry)"; if grep -q quit: "$(entry)"; then echo "It would quit FXer"; exit 1; fi; }
new='  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/FXer.app"]
  end
'
sw_vers -productVersion
for v in 7.0.23 7.0.24; do
  title "A. One command, new user, in a terminal: $v"; newcomer $v; terminal brew install --cask $name; state
  # Homebrew keeps the entry it installed with, and a reinstall quits what that names: so without "quit" from the beginning.
  title "B. From the old block to the new one: $v"; newcomer $v; run brew tap btran-developer/tap; keep_open; run brew install --cask $name; change "$new"; run brew reinstall --cask $name; state
  title "C. Fresh with the new block: $v"; newcomer $v; run brew tap btran-developer/tap; change "$new"; run brew install --cask $name; state
done
title "D. One command, new user, in a script: 7.0.23"; newcomer 7.0.23; run brew install --cask $name < /dev/null; state
title "E. Tapped but not trusted, short name, then full name: 7.0.23"; newcomer 7.0.23; run brew tap btran-developer/tap; run brew install --cask fxer; run brew install --cask $name < /dev/null; state
title "F. Control without a block: the mark must be there"; newcomer 7.0.24; run brew tap btran-developer/tap; change ""; run brew install --cask $name; state
title "The FXer in daily use"
if [[ "$(real)" == "$before" ]]; then echo "untouched: $before"; else echo "CHANGED: $before -> $(real)"; fi
