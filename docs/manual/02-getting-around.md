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
- your open tabs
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
<!-- find: favourites, favorites, places, disks, volumes, drives, home, desktop, downloads, add folder, pin, bookmark, remove, reorder -->

The sidebar holds your favourite folders, every connected disk and the Trash. ⌥⌘S (Option, Command and S) or the button at the top left hides it or brings it back. ⌃⌘S (Control, Command and S) does the same, unless macOS or another app uses it.

- **Add a folder:** select it and press ⌃⌘T (Control, Command and T), or drag it between two places in the sidebar.
- **Change the order:** drag a place up or down, or right-click it and choose **Move Up** or **Move Down**.
- **Open it in a tab:** right-click it and choose **Open in New Tab**.
- **Remove one:** right-click it and choose **Remove from Sidebar**. The folder itself stays where it is, and ⌘Z right afterwards brings the place back.

To get the usual folders back, right-click the empty part of the sidebar and choose **Restore Standard Places**. This takes out the folders you added. ⌘Z brings them back.

The Go menu has shortcuts for most of them, such as ⇧⌘H for Home and ⇧⌘D for the Desktop.

## Tabs and windows
<!-- find: new tab, new window, switch tab, next tab, close, two folders, side by side, resize, window size, bigger, smaller, edge, corner -->

- ⌘T opens a tab in the folder you are in.
- ⌘N opens a new window in your home folder.
- ⌃⇥ (Control and Tab) goes to the next tab, and ⌃⇧⇥ (Control, Shift and Tab) to the one before. ⇧⌘] and ⇧⌘[ do the same.
- ⌘W closes the tab, or the window if it has only one.
- Two tabs with the same name also say what differs: the branch, such as “harbor · main” and “harbor · fog-horn”, or else the folder they are in. Point at a tab to read its whole path.
- To resize a window, drag a side or a corner. Double-click one to reach the edge of the screen.

When you quit, FXer remembers your windows, tabs, views and selection, and brings them back next time.
