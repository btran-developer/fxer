# FXer

A native macOS file manager for developers: the Finder that understands projects.

![FXer in light mode](docs/screenshots/light.png)

It browses, copies, moves, renames and creates. Every change can be undone, nothing is ever
overwritten, and what gets replaced or removed goes to the Trash.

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
| `scripts/bench.sh` | Times opening a folder of 10,000 files. |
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
| Go to any path | ⇧⌘G |
| Copy path | ⇧⌘C |
| Hidden files | ⇧⌘. |
| Refresh | ⌘R |
| New tab, new window | ⌘T ⌘N |

Prefer Finder's Return-renames? Choose it in Settings (⌘,).
