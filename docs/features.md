# Everything FXer does (0.6.0)

Work through this at your own pace, with files that don't matter first. Written from the app's menus and code.

**How each part was tested**

- 🤖 Checked by the automatic test in the real window, with real key presses.
- ✋ Never tried by a person, or only checked in part: a real mouse, another app, or a real drive is needed. Please look at these closely.

Every shortcut is also in the menus, in ⌘K, and in Help ▸ Keyboard Shortcuts (⌘/). An action that can't run is dimmed; ⌘K says why.

## Finding your way

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Open | Return, double-click, ⌘O, ⌘↓ | Folders open here, files in their app. Several folders each get a tab. | 🤖 keys, ✋ mouse and other apps |
| Enclosing folder | ⌘↑, the ↑ button | Goes up, with the folder you came from selected. | 🤖 |
| Back, forward | ⌘[ ⌘], the arrow buttons | Selection and scroll position come back. | 🤖 |
| Jump by typing | Type a few letters | Selects the first name that starts like that. | 🤖 |
| Sidebar | Click; Tab moves there and back | Your favourites, all disks and the Trash. Hide it with ⌥⌘S; ⌃⌘S works too, unless macOS or another app takes it. | 🤖 keys, ✋ mouse, disks |
| Your own places | Drag a folder between two places; ⌃⌘T or right-click ▸ Add to Sidebar | It appears there and in the Go menu. Nothing on the disk moves. | 🤖 simulated, ✋ mouse |
| Arrange places | Drag them; right-click ▸ Move Up, Move Down, Remove from Sidebar | ⌘Z takes it back. Right-click the empty part to add this folder, or restore the standard places. | 🤖 menu, ✋ dragging |
| Places | Go menu: ⇧⌘H Home, ⇧⌘D Desktop, ⇧⌘O Documents, ⇧⌘L Downloads (⌥⌘L too), ⇧⌘A Applications | Goes there, also when it is not in the sidebar. | ✋ |
| Path at the bottom | Click any part; drops of rain stand between them | Goes there. In a narrow window the first parts become “…”. The right side counts items and selected size. | ✋ |
| Tabs and windows | ⌘T, ⌘N, ⌘W | A new tab shows the same folder. | 🤖 |
| Moving between tabs | ⌃⇥ and ⌃⇧⇥, or ⇧⌘] and ⇧⌘[ | Next and previous, around the ends. ⌘K lists the open tabs by name. | 🤖 |
| Live updates | Change files elsewhere | They appear by themselves; selection and scroll position stay. ⌘R reads again. | 🤖 |

**Limits:** places are folders, not files, and can't be renamed or grouped. A place on a disk that isn't there hides until it is. Network disks may need ⌘R.

## Views

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Icons | ⌘1, or the picker at the top right | Pictures of your files, with the same marks, filter, folded folders, keys and dragging as the list. Arrow keys go in all four directions. | 🤖, ✋ mouse and trackpad |
| Size of icons | ⌘+ and ⌘−, or the slider at the lower right | From 48 to 256 points, kept from then on. | 🤖 keys, ✋ the slider |
| List | ⌘2, or the picker at the top right | Name, date, size, kind. Click a title to sort, or ⌃⌘1 to ⌃⌘4; again reverses. By name and kind, folders come first. By date and size they mix with the files, so the newest or largest is on top. | 🤖 keys, ✋ mouse |
| Folders first | View ▸ Folders First | Folders on top by date and size as well. Off by default. | 🤖 |
| Columns | ⌘3 | Each folder opens a column to the right. The preview has a fixed place at the end. → goes in, ← goes back. | 🤖 |
| Many levels | Go deep, or make the window narrow | Earlier columns shrink to slim strips with their names. Click one, or press ←, to open it. Nothing scrolls sideways. In a very narrow window the first strips go; the path at the bottom still has them. | 🤖 |
| Preview's width | Drag its left edge; double-click it | Kept from then on. A wider window gives it the spare room. | 🤖 simulated, ✋ mouse |
| Column width | Drag the line between columns; double-click it | As wide as the names, within limits; dragging sets it, double-clicking fits it. The line has its own strip, so a scroll bar can't cover it. | 🤖 simulated, ✋ mouse |
| Hidden files | ⇧⌘. | Shows or hides them everywhere. In projects, useful ones such as `.github` and `.env` always show. | 🤖 |
| Resize the window | Drag a side or a corner; double-click one to reach the edge of the screen; hold ⌥ to resize from the middle | The pointer turns into arrows from 5 points inside a side and 16 inside a lower corner. The Space preview does the same. | 🤖 dragging, without showing the window, ✋ the pointer |
| Full screen | 🌐F or ⌃⌘F | The sky fills the screen beside and below the list; the toolbar has a plain background there. macOS shows the first shortcut in the menu. | 🤖 simulated, ✋ real keys |
| Scroll bars | Scroll | They show only while scrolling, unless System Settings says Always. A soft fade at an edge means there is more. | 🤖 |

Each tab remembers its view. What Changed and subfolder results are always a list.
**Limits:** no gallery view. Icons stand in the order of the list and can’t be placed by hand. Widths of single columns last until the tab is closed.

## Working with files

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Copy, paste | ⌘C ⌘V | Pasting in the same folder makes a copy. | 🤖, ✋ with Finder |
| Cut, move | ⌘X ⌘V, or ⌘C then ⌥⌘V | Cut files are dimmed and move only on paste. Escape cancels. | 🤖 |
| Duplicate | ⌘D | | 🤖 |
| Rename | F2, or a slow second click on the name | The name is selected without its extension. Return keeps, Escape cancels. | 🤖 F2, ✋ click |
| New folder | ⇧⌘N | Appears, ready to be named. | 🤖 |
| New file by path | ⌥⌘N | `src/utils/date.ts` makes the file and missing folders; end with `/` for a folder. | 🤖 |
| Compress | File menu, right-click, ⌘K | Makes a zip beside the selection: one item gives its name, several become `Archive.zip`. | 🤖 |
| Open an archive | Return, double-click, or Extract | Unpacks beside the archive, in a folder of its own unless it holds only one thing. Works for zip, tar, gz, bz2 and xz. | 🤖 keys, ✋ mouse |
| What was left out | Extract an archive with unsafe parts | Anything that would land outside its folder is left out, and FXer says what. An archive with a password is refused. | 🤖 |
| Move to Trash | ⌘⌫ or drop on Trash in the sidebar | No question, because undo brings it back. | 🤖 test Trash, ✋ in daily use |
| Trash | Click Trash in the sidebar | macOS shows what is in it only to apps with Full Disk Access. FXer doesn’t ask for that, says so, and opens the Trash in Finder for you. | 🤖 test Trash, ✋ the real one |
| Empty Trash | File ▸ Empty Trash…, or right-click Trash | Says how many items and how much, and that it is for good. Return and Escape cancel. Finder does the emptying, so the first time macOS asks whether FXer may control Finder. | 🤖 with a pretend Finder, ✋ the real one |
| Undo, redo | ⌘Z ⇧⌘Z | Up to 100 steps. The menu names the step. Refused if something has changed since, and it says what. | 🤖 |
| Name already there | Paste or drop | Keep Both, Merge Folders, Replace, Skip or Cancel, for one or for all. Replaced files go to the Trash. | 🤖 answers, ✋ the dialog |
| Drag and drop | Drag to a folder, column, sidebar or other app | Moves on the same disk, copies to another one. Option copies, Command moves. Holding over a folder opens it. | 🤖 simulated, ✋ mouse |
| Long operations | Copy something large | Progress and a stop button appear after half a second. A small sun says when it is done. Stopping leaves no half files. | 🤖 on disk images, ✋ real drives |
| Several files | Select several | All of the above works on all of them. | 🤖 |

**FXer never overwrites or deletes for good.** What it replaces or removes goes to the Trash, and only Empty Trash, after its question, ends there.
**Limits:** if something else gets into the Trash after the question, FXer asks again. That can’t cover the last instant, while Finder begins, nor a change inside a folder that is already in the Trash. With more than 3,000 items FXer compares only their number, because asking Finder for all of them takes too long. No batch rename, no tags and no Put Back. Archives with a password, 7z and rar need another app. Undoing an extraction moves what it made to the Trash.

## Get Info (⌘I)

A light panel beside the window. It follows the selection, and with nothing selected it shows the folder you are in.

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Facts | ⌘I, right-click ▸ Get Info | Size, place, dates, where a link leads, size of a picture, and in a project the last commit. Folders are counted while you watch. | 🤖 |
| Several items | Select several | Their number and size together. | 🤖 |
| Opens in | The menu in the panel | Another app for this one file. “Usual” goes back. ⌘Z works. | 🤖, ✋ opening it |
| Permissions | The three menus | You, the group, everyone else, in words, with `rw-r--r--` and `644` beside. “Can be run as a program” is the `+x` of the terminal. ⌘Z works. | 🤖 |
| Locked | Tick it | The file can’t be changed, moved or deleted until it is unlocked. Works for several. ⌘Z works. | 🤖 |
| SHA-256 | Calculate | Only when you click. Large files show progress and can be stopped. Copy puts it on the clipboard. | 🤖 |

**Limits:** changes apply to the item itself, not to what is in a folder. Owner and group can’t be changed, and what belongs to somebody else can only be looked at. The usual app for a whole kind of file is still set in Finder.

## Preview

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Preview | Space | Code in colour, Markdown as a page (Read or Source), JSON laid out. Arrow keys move on while it is open. Other files use Quick Look. | 🤖 |
| Wrapped lines | The ↵ button above the code | Long lines go on below. Off, the code scrolls sideways. Kept from then on. | 🤖 |
| Large files | Look at a text file over 1 MB | A coloured bar says how much is shown, out of how much, and opens the file in your editor. | 🤖, ✋ the editor |
| Archives | Space on a zip or tar | Lists what is in it, without unpacking anything. | 🤖 |
| Beside the list | ⇧⌘P | Stays there and follows the selection. | 🤖 |
| Quick Look | ⌘Y | Apple's own preview, for any file. | ✋ |

**Limits:** text is shown up to 1 MB. Lines over 2,000 letters are cut, and very large files have no colours. Files that are only in iCloud are not downloaded for a preview.

## Finding things

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Go to anything | ⌘K, ⇧⌘G | Folders you use, files of this project, every command, or a path. `>` shows commands only. | 🤖 |
| A path with a line | ⌘K, paste `src/main.ts:12:5` | Opens your editor at that line. | 🤖 the request, ✋ the editor |
| Show in its folder | ⌘Return, in ⌘K or in results | Goes to the folder with the file selected. | 🤖 |
| Filter | ⌘F | Filters as you type, with a count. ↓ goes to the list, Escape ends. | 🤖 |
| Subfolders | Tick Subfolders in the filter | Finds names below this folder, skips generated folders and says so. | 🤖 |

**Limits:** searches names, not contents. Up to 200,000 files in ⌘K and 5,000 results in the filter.

## In a project

A slim bar appears in any folder with git or a project file: Node, Swift, Rust, Go, Python, Java, Ruby, .NET, Docker Compose, Make, just.

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Project bar | Open a project | Name, what it is made with, branch, commits ahead or behind, and the weather: “All clean”, “5 changes”, or “2 conflicts” in red. | 🤖 |
| Project root | ⇧⌘↑ | | 🤖 |
| Marks beside files | Look at the letters | M changed, A added, U new, R renamed, D deleted, ! conflict, a drop of rain for changes inside a folder. ? means FXer can't tell, for some Git LFS files. | 🤖 |
| What changed | ⌘G, or click the number | Conflicts, Staged, Not Staged, Untracked. Without git: files from the last hour or day. | 🤖 |
| The difference | Space or ⇧⌘P in What Changed | Added and removed lines, in colour. | 🤖 |
| Generated folders | Look at the last row | `node_modules`, `dist` and the like fold into one quiet row with their size. → or Return unfolds it. View ▸ Quiet Folders turns it off. | 🤖 |
| Clean up | Project ▸ Move Generated Folders to Trash… | Asks first, with sizes, and warns about files git tracks. Undo works. | 🤖 |
| Run | Run button, ⌥⌘R | Shows the exact commands. Yours runs in your terminal, only when you pick one. | 🤖 the request, ✋ the terminal |
| Marks on folders | Look at a folder of projects | A small badge such as JS, from the project file at the top. `JS +2` means two more languages, there or one folder down. Point at it to read them all. | 🤖 |
| Worktrees | Click Worktree, or “3 worktrees”, above the list; Project ▸ Go to Another Worktree… | Lists every checkout with its branch, or its commit when it has none, where it is, and its number of changes. Wherever a tool or an agent made it, and as soon as it is made. Choosing one goes to the same folder there. | 🤖, ✋ the menu |

**Limits:** FXer only reads git. It doesn't stage, commit, pull or switch branches, and it neither makes nor removes worktrees.

## Editors, terminals and paths

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Open in editor | ⇧⌘E | Your chosen editor, with the selection or this folder. | 🤖 the request, ✋ the app |
| Open in terminal | ⇧⌘T | Your chosen terminal, in this folder. | 🤖 the request, ✋ the app |
| Coding agent | ⌃⌘A, right-click ▸ Open In Agent | Starts it in your terminal, in the selected folder or the one you are in, with its usual questions before it acts. FXer remembers the one used last. | 🤖 the request, ✋ the terminal |
| Agents that ask little | Start one for the first time | FXer says once that it may act without asking, and you decide. | 🤖 |
| Your own agent | Settings ▸ Add Your Own… | A name and a command, as you would type it. Options that switch an agent’s questions off are refused. | 🤖 |
| Another one | File ▸ Open In | Every known editor and terminal on this Mac. | 🤖 the request, ✋ the app |
| Copy path | ⇧⌘C | The full path. | 🤖 |
| Copy As | Edit ▸ Copy As, or right-click | Path in the project, path for the shell, name, Markdown link, GitHub link. | 🤖, ✋ a real GitHub link |

## With the rest of the Mac

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Show in Finder | File menu, right-click | The real Finder opens with the file selected. | ✋ never run |
| Other apps open FXer | Settings, off by default | “Show in Finder” in other apps selects the file in FXer. Turning it off puts back what was there. If macOS resets it, FXer asks at launch. | 🤖 the switch and requests, ✋ real apps |
| `fxer` | Settings ▸ Set Up… | Says where the link goes, then adds it. `fxer`, `fxer src`, `fxer README.md`. Remove takes it away. | 🤖 the script, ✋ setting it up |
| From `fx` to `fxer` | Open FXer after 0.5.0 | If FXer 0.5.0 made an `fx` link, it offers once to replace it. Any other `fx` is left alone. | 🤖 the link, ✋ the question |
| Dock icon | Drop a file or folder on it | Opens it like `fxer`. | ✋ |

**Limits:** some apps always use Finder, above all when they open a folder rather than show a file. Some need a logout.

## Starting and quitting

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Welcome | First start, Help ▸ Welcome to FXer | One screen: Return key, editor, terminal, a folder with code if it finds one, and the two options above. Return or Escape closes it. | 🤖 |
| Where you left off | Quit and open again | Windows, tabs, view, selection and scroll position come back. A folder that is gone becomes the nearest one there is. | 🤖 |
| Quitting while busy | ⌘Q during a copy | Asks first. Finished items stay, unfinished ones are left as they were. | 🤖 stopping, ✋ the question |
| Undo from last time | ⌘Z after opening again | Asks first and says when it was. Works until the Mac restarts. | 🤖 |

**Limits:** redo is not kept. Undo ends with a restart because macOS can number disks differently, and FXer could no longer be sure.

## Settings (⌘,)

| Setting | Default |
| --- | --- |
| Scenery: Full, Soft or Off | Full |
| Return key: opens, or renames as in Finder | Opens |
| Editor (⇧⌘E), Terminal (⇧⌘T), Agent (⌃⌘A) | The first one found |
| “Show in Finder” in other apps opens FXer | Off |
| Command `fxer` | Not set up |
| Recent folders: Forget | Remembered, on this Mac only |

## Different from Finder, on purpose

- Return opens. Settings can make it rename.
- ⌘X cuts files. Finder only moves with ⌥⌘V, which works here too.
- Folders come before files by name and kind, not by date and size.
- ⌘K goes to anything. In Finder it connects to a server.
- ⌘G shows what changed. ⇧⌘T opens the terminal, and ⇧⌘P the preview.
- Space shows FXer's own preview for text, and Quick Look for the rest (⌘Y always).
- Generated folders fold together, and useful dotfiles show in projects.
- “Replace” keeps the old file in the Trash.

## The weather

The sky behind the sidebar and the toolbar shows the state of the project you are in. It says nothing that the words in the project bar don't say, too.

| Sky | What git says | In the project bar |
| --- | --- | --- |
| Clear, with the sun out | Nothing to commit | A sun, “All clean” |
| Light rain | Changes that are not committed yet | A rain cloud, “5 changes” |
| Storm | Files in conflict, which need your decision | A storm cloud, “2 conflicts” in red |
| Still, a few clouds | No project, no git, or git can't tell | None, or its own words |

| Feature | How | What should happen | |
| --- | --- | --- | --- |
| Change of weather | Change a file, commit it | The sky crosses over in a second. Otherwise nothing in it ever moves, and with Reduce Motion it changes at once. | 🤖, ✋ how it feels |
| Night | Dark mode | The same weather at night, with a pale moon when it is clear. | 🤖 |
| Clouds and text | Make the window small, hide the sidebar | Clouds make way for names and never cross them. Text stays readable in every weather, by day and by night. | 🤖 measured, ✋ how it looks |
| Scenery | Settings, or View ▸ Scenery | Full, Soft (fainter) or Off (plain colours; the words and small icons stay). Off by itself while the Mac increases contrast or reduces transparency. | 🤖, ✋ the Mac's own settings |

All of it was drawn for FXer. The font of the titles is Zen Maru Gothic, under the SIL Open Font License, which is inside the app.

## Look, feel and access

- Light and dark follow the Mac. Rows glide after sorting, undo and live changes. Reduce Motion turns that off. 🤖 the movement, ✋ how it feels
- Everything usable has a name for VoiceOver, and every colour of text is measured for contrast where it is used, on the sky as well. 🤖, ✋ with VoiceOver itself

What needs a real mouse, drive, network or iCloud is listed step by step in [daily-use-checklist.md](daily-use-checklist.md).
