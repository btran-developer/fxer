# As built

Pictures of the real app, in light and dark, taken with `scripts/snapshot.sh` and made half as large.
FXer draws them itself, without coming to the front. So they show a window that isn't in use, with grey buttons and a grey chosen row, and flat paint in place of glass.
The project in them is made up. `list` is rain (changes to commit), `storm` is conflicts, `clear` is a clean project.

What 0.5.1 added: `strips` are columns folded to a strip, `large-file` the bar above a file that is only shown in part,
`badges` a folder with several languages, `worktrees` the worktree button, `gone` a folder that is no longer there.
`full-screen` and `full-screen-storm` fill the screen; there macOS draws the toolbar in a window of its own, on a plain background.

`full-screen`, `full-screen-storm` and `tabs` still show the clouds from before 0.7.1: macOS draws the toolbar and the names of the tabs there, so they need
`--real --active` on an unlocked Mac that nobody is using. `settings` and `off` have no clouds and are as they were.
