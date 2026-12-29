#!/bin/bash
# Reports, doesn't judge: every command's result is printed.
want="$1" mode="$2"
unset HOMEBREW_NO_REQUIRE_TAP_TRUST HOMEBREW_REQUIRE_TAP_TRUST HOMEBREW_DEVELOPER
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
  open $app 2>&1; sleep 8
  if pgrep -x FXer > /dev/null; then echo "OPENS: yes"; else echo "OPENS: no"; fi
  pkill -x FXer; sleep 1
}
title "Setup"
brew update 2>&1 | tail -3
if [[ "$want" != latest ]]; then
  git -C "$(brew --repository)" fetch -q origin "refs/tags/$want:refs/tags/$want"
  git -C "$(brew --repository)" checkout -q "$want" || echo "NO SUCH VERSION"
fi
export HOMEBREW_NO_AUTO_UPDATE=1
brew --version; sw_vers -productVersion; spctl --status; env | grep HOMEBREW
for t in $(brew tap); do case $t in homebrew/*) ;; *) brew untap --force "$t";; esac; done
rm -f ~/.homebrew/trust.json "${XDG_CONFIG_HOME:-$HOME/.config}/homebrew/trust.json"
run brew tap; run brew trust

title "1. The front page's one command, as a new user ($mode)"
if [[ "$mode" == terminal ]]; then
  cat > "$RUNNER_TEMP/answer.exp" <<E
set timeout 300
spawn brew install --cask $name
expect {
  -re {\[y/n\]} { send "y"; exp_continue }
  timeout { puts "TIMED OUT"; exit 9 }
  eof
}
exit [lindex [wait] 3]
E
  run expect "$RUNNER_TEMP/answer.exp"
else run brew install --cask $name < /dev/null; fi
state; run brew trust; run brew tap
launch

cask="$(brew --repository btran-developer/tap)/Casks/fxer.rb"
[[ -f "$cask" ]] || { echo "NO TAP"; run brew tap btran-developer/tap; run brew trust --cask $name; }
cp "$cask" "$RUNNER_TEMP/old.rb"
again() { run brew uninstall --cask --force $name; run brew install --cask $name < /dev/null; state; launch; }

title "2. Control: without any block, the mark must be there"
perl -0pi -e 's/  postflight do.*?\n  end\n//s' "$cask"; grep -c postflight "$cask"
again

title "3. The new block"
perl -0pe 's/  postflight do.*?\n  end\n/  postflight_steps do\n    run "\/usr\/bin\/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}\/FXer.app"]\n  end\n/s' "$RUNNER_TEMP/old.rb" > "$cask"
sed -n '/postflight/,/^  end/p' "$cask"
again
title "3b. Reinstall over it"
run brew reinstall --cask $name < /dev/null; state
title "3c. Style"
run brew style "$cask"

title "4. From the old block to the new one"
cp "$cask" "$RUNNER_TEMP/new.rb"; cp "$RUNNER_TEMP/old.rb" "$cask"
again
cp "$RUNNER_TEMP/new.rb" "$cask"
run brew reinstall --cask $name < /dev/null; state

title "5. Tapped before, but not trusted"
run brew uninstall --cask --force $name; run brew untrust --cask $name; run brew trust
run brew install --cask fxer < /dev/null
run brew install --cask $name < /dev/null; state
true
