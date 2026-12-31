# Getting around

## Open files and folders
<!-- find: launch, enter, double-click, return key -->

Select something and __press Return__, or double-click it. ⌘O and ⌘↓ open it, too.

- __A folder__ opens in the same window.
- __A file__ opens in its usual app.
- __Several folders__ at once each get a tab.

To select by name, type its first letters while the list has the keyboard.

## Go back and up
<!-- find: parent, enclosing folder, history, previous, forward -->

- ⌘↑ goes __up__ to the folder around this one, with the folder you came from selected.
- ⌘[ goes __back__ and ⌘] goes __forward__. Your selection and scroll position come back too.
- Click any part of __the path at the bottom__ of the window to go there.

## Go to anything by name
<!-- find: command palette, jump, quick open, search, spotlight, path, recent folders, cmd k -->

__Press ⌘K__, or click the magnifying glass at the right end of the toolbar, and __type a few letters.__ They don’t have to be next to each other: `usrdat` finds `userData.ts`.

You get:

- folders you use often
- files and folders of the project you are in, or of the current folder
- your open tabs
- every command in the menus
- pages of this manual

In a narrow window the magnifying glass gives way to the folder’s name. ⌘K always works.

Then press one of these:

| Press | To |
| --- | --- |
| Return | Open the chosen row |
| ⌘Return | Show it in its folder instead |
| Tab | Fill in the path, so that you can type on from there |

Three kinds of text are special:

| Type | To |
| --- | --- |
| `~/Documents/notes` | Go to a path |
| `>` | See only commands |
| `?` | See only this manual |

The list of folders you use __stays on this Mac__. You can clear it in Settings (⌘,) with **Forget**.

## Open a file at a line
<!-- find: compiler error, stack trace, line number, column, paste path -->

1. Copy something like `src/main.ts:12:5` from a compiler or a stack trace.
2. Press ⌘K and paste it.
3. Press Return. __Your editor opens the file at that line.__

This works in editors that can be told a line, such as VS Code, Cursor, Zed, Xcode, Sublime Text and the JetBrains apps. In others the file opens at the top, and FXer says so.

## Find files in this folder
<!-- find: filter, search, subfolders, find file, look for, contents, text inside -->

__Press ⌘F and type.__ The list shrinks to the names that contain every word you typed, in any order.

- __To look further down__ as well, tick **Subfolders**. Folders that tools make, such as `node_modules`, are skipped, and FXer tells you so.
- __To move into the results__, press ↓.
- __To end the filter__, press Escape.

FXer searches __names, not the text inside files__. For that, press ⇧⌘E and search in your editor.

## The sidebar
<!-- find: favourites, favorites, places, disks, volumes, drives, home, desktop, downloads, add folder, pin, bookmark, remove, reorder -->

The sidebar holds your favourite folders, every connected disk and the Trash.

- __Add a folder:__ select it and press ⌃⌘T (Control, Command and T), or drag it between two places in the sidebar.
- __Change the order:__ drag a place up or down, or right-click it and choose **Move Up** or **Move Down**.
- __Open it in a tab:__ right-click it and choose **Open in New Tab**.
- __Remove one:__ right-click it and choose **Remove from Sidebar**. The folder itself stays where it is, and ⌘Z right afterwards brings the place back.
- __Get the usual folders back:__ right-click the empty part of the sidebar and choose **Restore Standard Places**. This takes out the folders you added. ⌘Z brings them back.

__To hide the sidebar or bring it back__, press ⌥⌘S (Option, Command and S), or click the button at the top left. ⌃⌘S (Control, Command and S) does the same, unless macOS or another app uses it.

The Go menu has shortcuts for most places, such as ⇧⌘H for Home and ⇧⌘D for the Desktop.

## Tabs and windows
<!-- find: new tab, new window, switch tab, next tab, close, two folders, side by side, resize, window size, bigger, smaller, edge, corner -->

| Press | To |
| --- | --- |
| ⌘T | Open a new tab in the folder you are in |
| ⌘N | Open a new window in your home folder |
| ⌃⇥ or ⇧⌘] | Go to the next tab |
| ⌃⇧⇥ or ⇧⌘[ | Go to the one before |
| ⌘W | Close the tab, or the window if it has only one |

- __Two tabs with the same name__ also say what differs: the branch, such as “harbor · main” and “harbor · fog-horn”, or else the folder they are in. Point at a tab to read its whole path.
- __To resize a window__, drag a side or a corner. Double-click one to reach the edge of the screen.

When you quit, FXer __remembers your windows, tabs, views and selection__, and brings them back next time.
