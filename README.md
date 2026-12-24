# FXer

A native macOS file manager for developers: the Finder that understands projects.

![FXer in light mode](docs/screenshots/light.png)

It browses, copies, moves, renames and creates. Every change can be undone, nothing is ever
overwritten, and what gets replaced or removed goes to the Trash.

**⌘K goes to anything**: folders you use, files of the project, every command, or a path.
Paste `src/main.ts:12:5` from a compiler and your editor opens at that line.

![The ⌘K palette](docs/screenshots/palette.png)

**⌘F filters** the folder as you type, and its subfolders too if you like. `.git`, `node_modules` and
other generated folders are left out, and it says so.

![Filtering, with subfolders](docs/screenshots/filter.png)

**Copy As** gives you the path in the project, a path that is safe for the shell, a Markdown link or a
GitHub link. **Open In** knows the editors and terminals on your Mac; choose yours in Settings.

## Build and run

Needs macOS 26 and the Command Line Tools. Xcode is not required.

```bash
scripts/build.sh --open
```

The app is `build/FXer.app`. `FXer /some/folder` starts in that folder.

| Script | What it does |
| --- | --- |
| `scripts/build.sh` | Release build. `--debug` adds the developer launch options, `--open` starts it. |
| `scripts/test.sh` | Unit tests. |
| `scripts/ui-test.sh` | Drives the real window with key events. FXer comes to the front for a few seconds. |
| `scripts/bench.sh` | Times opening a folder of 10,000 files, and each letter typed in ⌘K over 100,000 names. |
| `scripts/signing-setup.sh` | Once per Mac: a local signing certificate, so macOS keeps folder permissions between builds. |

## Keys

| Action | Shortcut |
| --- | --- |
| Open | Return, ⌘O, ⌘↓ |
| Rename | F2, or a slow second click on the name |
| New folder | ⇧⌘N |
| New file or folder by path, such as `src/utils/date.ts` | ⌥⌘N |
| Copy, cut, paste | ⌘C ⌘X ⌘V |
| Paste by moving | ⌥⌘V |
| Duplicate | ⌘D |
| Move to Trash | ⌘⌫ |
| Undo, redo | ⌘Z ⇧⌘Z |
| Enclosing folder | ⌘↑ |
| Back, forward | ⌘[ ⌘] |
| Quick Look | Space, ⌘Y |
| Go to anything: folder, file, command, path | ⌘K, ⇧⌘G |
| Show a result in its folder | ⌘Return |
| Filter | ⌘F |
| Open in editor, in terminal | ⇧⌘E ⇧⌘T |
| Copy path | ⇧⌘C |
| Hidden files | ⇧⌘. |
| Refresh | ⌘R |
| New tab, new window | ⌘T ⌘N |
| All shortcuts | ⌘/ |

Prefer Finder's Return-renames? Choose it in Settings (⌘,).
