#!/bin/bash
# Reports, doesn't judge: every command's result is printed.
unset HOMEBREW_NO_REQUIRE_TAP_TRUST HOMEBREW_REQUIRE_TAP_TRUST HOMEBREW_DEVELOPER HOMEBREW_CASK_OPTS
name=btran-developer/tap/fxer app=/Applications/FXer.app
title() { echo; echo "######## $*"; }
run() { echo "\$ $*"; "$@" 2>&1; echo "[exit $?]"; }
state() {
  if [[ -d $app ]]; then
    echo "MARK: $(xattr -p com.apple.quarantine $app 2>&1)"
    echo "MARKED FILES INSIDE: $(xattr -r $app 2>/dev/null | grep -c quarantine)"
    run codesign --verify --deep --strict $app
  else echo "NOT INSTALLED"; fi
}
launch() {
  open $app 2>&1 & sleep 8
  # A stopped app has a process, too, but "open" comes back only once it runs.
  if pgrep -x open > /dev/null; then echo "OPENS: no, macOS is asking"; elif pgrep -x FXer > /dev/null; then echo "OPENS: yes"; else echo "OPENS: no"; fi
  pkill -x FXer; pkill -x open; pkill -x CoreServicesUIAgent; sleep 1
}
title "Setup"
brew update 2>&1 | tail -3
export HOMEBREW_NO_AUTO_UPDATE=1
repo="$(brew --repository)"; latest="$(git -C "$repo" describe --tags)"
git -C "$repo" fetch -q origin refs/tags/7.0.23:refs/tags/7.0.23
sw_vers -productVersion; spctl --status; env | grep HOMEBREW
for t in $(brew tap); do case $t in homebrew/*) ;; *) brew untap --force "$t";; esac; done > /dev/null 2>&1
newcomer() {  # nothing of ours: no app, no tap, no trust
  brew uninstall --cask --force $name > /dev/null 2>&1; brew untap --force btran-developer/tap > /dev/null 2>&1
  brew untrust --cask $name > /dev/null 2>&1; rm -f ~/.homebrew/trust.json "${XDG_CONFIG_HOME:-$HOME/.config}/homebrew/trust.json"
  brew --version; run brew tap; run brew trust; [[ -d $app ]] && echo "STILL THERE"
}
terminal() {
  cat > "$RUNNER_TEMP/answer.exp" <<E
set timeout 90
spawn $*
expect {
  -re {\[y/n\]} { send "y"; exp_continue }
  timeout { puts "TIMED OUT"; exit 9 }
  eof
}
exit [lindex [wait] 3]
E
  run expect "$RUNNER_TEMP/answer.exp"
}
title "1a. One command, new user, newest Homebrew, in a terminal"
newcomer; terminal brew install --cask $name; state

title "2. The new block, with a real mark"
cask="$(brew --repository btran-developer/tap)/Casks/fxer.rb"; cp "$cask" "$RUNNER_TEMP/old.rb"
perl -0pe 's/  postflight do.*?\n  end\n/  postflight_steps do\n    run "\/usr\/bin\/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}\/FXer.app"]\n  end\n/s' "$RUNNER_TEMP/old.rb" > "$RUNNER_TEMP/new.rb"
sed -n '/postflight/,/^  end/p' "$RUNNER_TEMP/new.rb"
title "2a. From the old block to the new one"
cp "$RUNNER_TEMP/new.rb" "$cask"; run brew reinstall --cask $name < /dev/null; state
title "2b. Fresh with the new one"
run brew uninstall --cask --force $name; run brew install --cask $name < /dev/null; state; launch
title "2c. Style"
run brew style "$cask"
title "2d. The new one on 7.0.23"
git -C "$repo" checkout -q 7.0.23; brew --version
run brew uninstall --cask --force $name; run brew install --cask $name < /dev/null; state

cp "$RUNNER_TEMP/old.rb" "$cask"
title "1b. One command, new user, 7.0.23, in a script"
newcomer; run brew install --cask $name < /dev/null; state
title "1c. One command, new user, 7.0.23, in a terminal"
newcomer; terminal brew install --cask $name; state
title "1d. Tapped, not trusted, 7.0.23: short name, then full name"
newcomer; run brew tap btran-developer/tap; run brew install --cask fxer < /dev/null; run brew install --cask $name < /dev/null; state
title "1e. The same for Puddle, 7.0.23, in a terminal"
newcomer; terminal brew install --cask btran-developer/tap/puddle

git -C "$repo" checkout -q "$latest"
title "3. Control: no block, the mark must be there and macOS must ask"
newcomer; brew tap btran-developer/tap > /dev/null 2>&1
perl -0pi -e 's/  postflight do.*?\n  end\n//s' "$cask"
run brew install --cask $name < /dev/null; state; launch
true
