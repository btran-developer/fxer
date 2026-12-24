# FXer

A native macOS file manager for developers: the Finder that understands projects.

![FXer in light mode](docs/screenshots/light.png)

Step 1, **Browse**, is read-only: it opens and shows files, and never changes them.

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
| Enclosing folder | ⌘↑ |
| Back, forward | ⌘[ ⌘] |
| Quick Look | Space, ⌘Y |
| Go to any path | ⇧⌘G |
| Copy path | ⇧⌘C |
| Hidden files | ⇧⌘. |
| Refresh | ⌘R |
| New tab, new window | ⌘T ⌘N |
