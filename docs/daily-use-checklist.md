# What only a person can check

The tests drive the real window with key events, but not with a mouse, a real disk or iCloud.
Try these once with files that don't matter. Everything should also be undone by ⌘Z.

## Mouse and trackpad

- [ ] Drag files onto a folder, onto the sidebar, and out to another app. Option copies.
- [ ] Drag files in from Finder, Mail and a browser.
- [ ] Rest over a folder while dragging. Drop between two columns.
- [ ] Drag the line between two columns, and double-click it. The scroll bar never covers it.
- [ ] Set System Settings ▸ Appearance ▸ Show scroll bars to Always, and try that again.
- [ ] Swipe through long lists and wide columns. Rows glide after ⌘Z and after a click on a column title.

## Other apps

- [ ] FXer's own Show in Finder opens the real Finder with the file selected.
- [ ] Turn on “Show in Finder in other apps opens FXer” in Settings. Try it from your editor, browser and
      Spotlight. Some need a logout, some always use Finder. Turn it off: Finder is back.
- [ ] Set up `fx` in Settings. In a new terminal window: `fx`, `fx src`, `fx README.md`.
- [ ] Open in Terminal, and Run with a real project command, in the terminal you use.
- [ ] Copy in FXer and paste in Finder, and the other way round.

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
