# FXer

Native macOS file manager. Swift 6, SwiftPM, macOS 26 or later, no third-party dependencies, no Xcode project.

## Commands

- `scripts/build.sh [--debug] [--open]`, `scripts/test.sh`, `scripts/ui-test.sh`, `scripts/bench.sh`
- Use the scripts, not bare `swift build`: with only the Command Line Tools, SwiftPM's default build system
  fails, Swift Testing is off the search path, and the SDK must be pinned to macOS 26.
- Look at the app without screen recording (debug build):
  `build/FXer.app/Contents/MacOS/FXer --snapshot out.png --folder DIR [--dark] [--select NAME] [--hidden]`.
  See `DevTools.swift` for the others.
  Glass surfaces are painted flat there, because only the window server can draw them.

## Layout

- `Sources/FXCore`: listing, order, paths, history, watching. No UI imports. Tested in `Tests/FXCoreTests`.
- `Sources/FXCore/Operations`: everything that changes files. `FileOperations` performs and reverts,
  `TreeCopy` copies to a temporary name, `Disk` holds the system calls, `Trash` is swappable for tests.
- `Sources/FXer`: the app. `OperationCenter` runs operations, asks about conflicts and keeps the undo ledger. `BrowserModel` is one tab's state; `BrowserWindowController` holds the actions;
  `FileListViewController` the rows. AppKit for the list, SwiftUI for the messages in empty folders.
- `DevTools.swift` and `SelfTest.swift` are compiled only with `DEBUG` or `FXER_TOOLS`.

## Rules for changing files

- Never overwrite: final names are taken with `Disk.rename`, which is exclusive.
- Never delete, except FXer's own `.fxer-partial-` copies (`Disk.removeOwn`) and originals after a verified
  move across disks (`TreeCopy.removeOriginal`, item by item). Everything else goes through `Trash`.
- Every change adds a step to the `OperationRecord`, so it can be undone. Undo checks before it touches anything.
- `copyfile` callbacks must quit on `COPYFILE_ERR`: "continue" retries forever on a full disk.
- After changing this code, run `scripts/test.sh`; `nothingIsEverLost` tries random histories.

## Conventions

- Never touch the disk on the main thread. Reading goes through `FolderReader`, which can be cancelled.
- Every action is in the menu bar with its shortcut.
- Tests write only in temporary folders, with their own Trash and pasteboard. Screenshots show no personal names.
- Respect Reduce Motion; give icon-only controls accessibility labels.
- Signing keys live in `~/Library/Application Support/FXer Signing`. Never commit them.
