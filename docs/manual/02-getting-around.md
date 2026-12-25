# Getting around

## Open files and folders
<!-- find: launch, enter, double-click, return key -->

Select something and press Return, or double-click it. Folders open in the same window, and files open in their usual app. ⌘O and ⌘↓ do the same.

If you open several folders at once, each gets a tab.

To select by name, type its first letters while the list has the keyboard.

## Go back and up
<!-- find: parent, enclosing folder, history, previous, forward -->

- ⌘↑ goes to the folder around this one, with the folder you came from selected.
- ⌘[ goes back and ⌘] goes forward. Your selection and scroll position come back too.
- Click any part of the path at the bottom of the window to go there.

## Go to anything by name
<!-- find: command palette, jump, quick open, search, spotlight, path, recent folders, cmd k -->

Press ⌘K and type a few letters. They don’t have to be next to each other: `usrdat` finds `userData.ts`. You get:

- folders you use often
- files and folders of the project you are in, or of the current folder
- every command in the menus
- pages of this manual

Return opens the chosen row. ⌘Return shows it in its folder instead. Tab fills in the path, so that you can type on from there.

Three kinds of text are special:

| Type | To |
| --- | --- |
| `~/Documents/notes` | Go to a path |
| `>` | See only commands |
| `?` | See only this manual |

The list of folders you use stays on this Mac. You can clear it in Settings (⌘,) with **Forget**.

## Open a file at a line
<!-- find: compiler error, stack trace, line number, column, paste path -->

Copy something like `src/main.ts:12:5` from a compiler or a stack trace, press ⌘K, paste it, and press Return. Your editor opens the file at that line.

This works in editors that can be told a line, such as VS Code, Cursor, Zed, Xcode, Sublime Text and the JetBrains apps. In others the file opens at the top, and FXer says so.

## Find files in this folder
<!-- find: filter, search, subfolders, find file, look for, contents, text inside -->

Press ⌘F and type. The list shrinks to the names that contain every word you typed, in any order.

Tick **Subfolders** to look further down as well. Folders that tools make, such as `node_modules`, are skipped, and FXer tells you so.

Press ↓ to move into the results, and Escape to end the filter.

FXer searches names, not the text inside files. For that, press ⇧⌘E and search in your editor.

## The sidebar
<!-- find: favourites, favorites, places, disks, volumes, drives, home, desktop, downloads -->

The sidebar holds the usual folders and every connected disk. ⌃⌘S hides it or brings it back.

The Go menu has shortcuts for most of them, such as ⇧⌘H for Home and ⇧⌘D for the Desktop.

## Tabs and windows
<!-- find: new tab, new window, close, two folders, side by side -->

- ⌘T opens a tab in the folder you are in.
- ⌘N opens a new window in your home folder.
- ⌘W closes the tab, or the window if it has only one.

When you quit, FXer remembers your windows, tabs, views and selection, and brings them back next time.
