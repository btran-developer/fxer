# FXer

Native macOS file manager. Swift 6, SwiftPM, macOS 26 or later, no third-party dependencies, no Xcode project.

## Commands

- `scripts/build.sh [--debug] [--open]`, `scripts/test.sh`, `scripts/ui-test.sh`, `scripts/bench.sh`
- Use the scripts, not bare `swift build`: with only the Command Line Tools, SwiftPM's default build system
  fails, Swift Testing is off the search path, and the SDK must be pinned to macOS 26.
- Look at the app without screen recording (debug build):
  `build/FXer.app/Contents/MacOS/FXer --snapshot out.png --folder DIR [--dark] [--select NAME] [--hidden]`.
  Glass surfaces are painted flat there, because only the window server can draw them.

## Layout

- `Sources/FXCore`: listing, order, paths, history, watching. No UI imports. Tested in `Tests/FXCoreTests`.
- `Sources/FXer`: the app. `BrowserModel` is one tab's state; `BrowserWindowController` holds the actions;
  `FileListViewController` the rows. AppKit for the list, SwiftUI for the messages in empty folders.
- `DevTools.swift` and `SelfTest.swift` are compiled only with `DEBUG` or `FXER_TOOLS`.

## Conventions

- Never touch the disk on the main thread. Reading goes through `FolderReader`, which can be cancelled.
- Every action is in the menu bar with its shortcut.
- Step 1 is read-only. Code that changes files needs its own design first: undo, and Trash rather than delete.
- Tests write only in temporary folders. Screenshots show no personal names.
- Respect Reduce Motion; give icon-only controls accessibility labels.
- Signing keys live in `~/Library/Application Support/FXer Signing`. Never commit them.
