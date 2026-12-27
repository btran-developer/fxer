# What only a person can check

The tests drive the real window with key events, but not with a mouse, a real disk or iCloud.
Try these once with files that don't matter. Everything should also be undone by ⌘Z.

## Mouse and trackpad

- [ ] Drag files onto a folder, onto the sidebar, and out to another app. Option copies.
- [ ] Drag files in from Finder, Mail and a browser.
- [ ] Rest over a folder while dragging. Drop between two columns.
- [ ] Drag the line between two columns, and the left edge of the preview. Double-click each.
- [ ] Move the pointer slowly over each side and corner of the window. It turns into resize arrows just inside the edge, and dragging there works.
- [ ] Drag the window's corner as wide as the screen, in list and columns, with the preview open and closed.
- [ ] Drag a folder between two places in the sidebar. Drag places into another order. Remove one, then ⌘Z.
- [ ] Set System Settings ▸ Appearance ▸ Show scroll bars to Always, and try that again.
- [ ] Press ⌥⌘S, ⌃⌘S, 🌐F and ⌃⌘F. If one does nothing, try ⌃⌘S and ⌃⌘F in Finder: if they do nothing there either,
      macOS or another app takes them.
- [ ] Swipe through long lists and wide columns. Rows glide after ⌘Z and after a click on a column title.

## The storage view

- [ ] ⌘4 on the disk under Volumes. macOS asks nothing. Click Count Them Too: macOS asks once for each folder, and after a restart of FXer not again. Compare the number above with Finder's.
- [ ] Click Made by tools, choose something you can do without, Move to Trash, ⌘Z.
- [ ] Empty the Trash, here and once in Finder. The words about the Trash at the bottom go away.
- [ ] Click and press the arrow keys, Space, Escape and Tab. Go into a folder and back.

## New in 0.6.0

- [ ] ⌘1: click, drag a frame around several, drag one onto a folder, click slowly twice on a name. Move the slider.
- [ ] Double-click a zip you downloaded. Compress a folder and send it to somebody.
- [ ] ⌘I, then walk through some files with the arrow keys. Choose another app for one file and open it. ⌘Z.
- [ ] Drop a file on Trash in the sidebar, then ⌘Z.
- [ ] Empty Trash…: FXer says what macOS will ask, then macOS asks. Cancel the first time. **What you empty is gone.**
- [ ] ⌃⌘A in a project: your agent starts in your terminal, in that folder, and asks before it changes anything.

## Other apps

- [ ] FXer's own Show in Finder opens the real Finder with the file selected.
- [ ] Turn on “Show in Finder in other apps opens FXer” in Settings. Try it from your editor, browser and
      Spotlight. Some need a logout, some always use Finder. Turn it off: Finder is back.
- [ ] Set up `fxer` in Settings. In a new terminal window: `fxer`, `fxer src`, `fxer README.md`.
- [ ] Open a text file over 1 MB, and use the button above it to open it in your editor.
- [ ] Open in Terminal, and Run with a real project command, in the terminal you use.
- [ ] Copy in FXer and paste in Finder, and the other way round.

## Worktrees

`scripts/make-worktree-sample.sh FOLDER` makes a small made-up repository to try this with.

- [ ] Open its `bakery-prices`. Click the project's name beside the toolbar's arrows: four checkouts, with branch and changes. Go to another one.

## External and network disks

- [ ] Copy a large folder to an external disk. Watch the progress, then cancel one halfway: no half files stay.
- [ ] Move a folder to it and back. Unplug it while idle: the window goes somewhere sensible.
- [ ] Move something to the Trash on that disk.
- [ ] Open a network folder, then lose the network. The window must stay usable.

## iCloud Drive

- [ ] Open a folder with files that are only in iCloud. Looking at it must not download them.
- [ ] Preview, copy and move such a file.
- [ ] Rename a file here and see it on another device.

## Quitting

- [ ] Quit with several tabs and windows, and open again. All come back.
- [ ] Quit during a large copy: FXer asks first.
- [ ] Trash a file, quit, open FXer, ⌘Z: it asks, then the file comes back.
- [ ] Restart the Mac: tabs come back, and Undo is empty, on purpose.

## Accessibility

- [ ] VoiceOver (⌘F5): walk through the sidebar, list, columns, ⌘K and Settings.
- [ ] Reduce Motion: nothing glides.
- [ ] Increase Contrast, and a larger sidebar size.
