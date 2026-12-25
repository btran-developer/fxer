# Features and limits

Everything FXer can do, and what it can’t do yet. This is a list to look things up in; the other pages explain how to use them.

Every command is in the menus and in ⌘K. Help ▸ Keyboard Shortcuts (⌘/) lists their keys.

## What FXer can’t do yet
<!-- find: missing, limits, limitations, not supported, icon view, gallery, tags, get info, compress, zip, batch rename, empty trash, put back, contents, commit -->

| Not there | Until then |
| --- | --- |
| Icon view and gallery view | Use the list or columns, with the preview beside them |
| Compress and extract archives | Finder |
| Get Info, locking files, permissions | Finder |
| Tags | Finder |
| Renaming many files at once | Finder |
| Empty Trash and Put Back | Finder. ⌘Z brings back what FXer moved |
| Searching the text inside files | Your editor, with ⇧⌘E |
| Committing, pulling and switching branches | Your terminal, with ⇧⌘T |

**File ▸ Show in Finder** takes you to the same file there.

## Known limits
<!-- find: restrictions, maximum, how many, 1 MB, network, icloud, external disk, undo limit -->

| About | Limit |
| --- | --- |
| Sidebar | The folders in it are fixed |
| Columns | Widths you set last until the tab is closed |
| Text preview | The first 1 MB. Colours up to 400 KB |
| ⌘K | Up to 200,000 names in one project |
| Filter with subfolders | Up to 5,000 results |
| What Changed | Up to 5,000 files |
| Undo | 100 steps, until the Mac restarts. Redo ends when you quit |
| Git LFS | A ? means FXer can’t tell whether the file changed |
| “Show in Finder” in other apps | Some apps always use Finder. Some notice only after a logout |
| Network disks | Changes may need ⌘R |
| iCloud Drive, network and external disks | Little tested so far. Keep a backup of what you move there |

## Getting around, in short

| Feature | How |
| --- | --- |
| Open | Return, double-click, ⌘O or ⌘↓. Several folders each get a tab |
| Go up | ⌘↑ or the ↑ button, with the folder you came from selected |
| Back and forward | ⌘[ and ⌘], with selection and scroll position |
| Jump to a name | Type its first letters |
| Go to anything | ⌘K or ⇧⌘G: folders, files, commands, paths, manual |
| FXer Manual | ⌘?, or start with `?` in ⌘K |
| Open at a line | `src/main.ts:12:5` in ⌘K |
| Show in its folder | ⌘Return, in ⌘K or in results |
| Filter | ⌘F, with Subfolders to look deeper |
| Sidebar | Usual folders and all disks. ⌃⌘S hides it |
| Places | ⇧⌘H Home, ⇧⌘D Desktop, ⇧⌘O Documents, ⌥⌘L Downloads, ⇧⌘A Applications |
| Path at the bottom | Click any part. It also counts items and the selected size |
| Tabs and windows | ⌘T, ⌘N, ⌘W. They come back after you quit |
| Live updates | Changes from other apps appear by themselves. ⌘R reads the folder again |

## Views and previews, in short

| Feature | How |
| --- | --- |
| List | ⌘2. Name, date, size and kind |
| Columns | ⌘3. Drag the line between them, or double-click it to fit |
| Sort | Click a title, or ⌃⌘1 name, ⌃⌘2 date, ⌃⌘3 size, ⌃⌘4 kind |
| Hidden files | ⇧⌘. |
| Preview | Space: code in colour, Markdown as a page, JSON laid out |
| Preview beside the list | ⇧⌘P |
| Quick Look | ⌘Y, for any file |
| Full screen | fn F, or the green button |

## Files, in short

| Feature | How |
| --- | --- |
| Copy and paste | ⌘C and ⌘V, also to and from Finder |
| Move | ⌘X and ⌘V, or ⌘C and ⌥⌘V |
| Duplicate | ⌘D |
| Drag and drop | Moves on the same disk, copies to another. Option copies, Command moves |
| Name already taken | Keep Both, Merge Folders, Replace, Skip or Cancel, for one or for all |
| Rename | F2, or a slow second click on the name |
| New folder | ⇧⌘N |
| New file or folder by path | ⌥⌘N |
| Move to Trash | ⌘⌫ |
| Undo and redo | ⌘Z and ⇧⌘Z, also after you quit |
| Large copies | Progress and a stop button. Stopping leaves nothing half-copied |

## Projects, in short

Known by git, or by the files of Node, Swift, Rust, Go, Python, Java, Ruby, .NET, Docker Compose, Make and just.

| Feature | How |
| --- | --- |
| Project bar | Name, what it is made with, branch, commits ahead or behind, number of changes |
| Go to Project Root | ⇧⌘↑, or click the name |
| Marks beside files | M changed, A added, U new, R renamed, D deleted, ! conflict, a dot for changes inside a folder |
| Badges on folders | The main language of each project, such as JS or Rs |
| What Changed | ⌘G. Without git, files from the last hour or day |
| Difference | Space or ⇧⌘P in What Changed |
| Generated folders | Folded into one row with their size. View ▸ Quiet Folders in Projects turns it off |
| Clean up | Project ▸ Move Generated Folders to Trash |
| Run | ⌥⌘R. The project’s own commands, in your terminal, only when you pick one. Warp gets it on the clipboard |

## Other apps, in short

| Feature | How |
| --- | --- |
| Open in Editor | ⇧⌘E |
| Open in Terminal | ⇧⌘T |
| Open In | File menu or right-click: every known editor and terminal on this Mac |
| Copy the full path | ⇧⌘C |
| Copy As | Path in Project, Path for the Shell, File Name, Markdown Link, GitHub Link |
| Show in Finder | File menu or right-click |
| The `fxer` command | Settings ▸ Set Up… |
| “Show in Finder” in other apps | Settings. Off until you turn it on |
| Dock icon | Drop a folder on it |

## Settings, in short
<!-- find: preferences, options, defaults, configure -->

Open them with ⌘,

| Setting | At first |
| --- | --- |
| Return key: opens, or renames as in Finder | Opens |
| Editor and terminal | The first one found |
| “Show in Finder” in other apps opens FXer | Off |
| Command `fxer` | Not set up |
| Recent folders | Remembered, on this Mac only. **Forget** clears them |

The first of these are also on the screen under Help ▸ Welcome to FXer.

## Look and accessibility
<!-- find: dark mode, light mode, theme, voiceover, reduce motion, contrast -->

- Light and dark follow your Mac.
- Rows glide when their order changes. **Reduce Motion** in System Settings turns that off.
- Everything you can use has a name for VoiceOver, and FXer’s own colours are measured for contrast. A full pass with VoiceOver itself is still to be done.
