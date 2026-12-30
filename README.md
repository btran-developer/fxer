# FXer

A native macOS file manager for developers: the Finder that understands projects.

![A project in FXer, ⌘K, what changed, columns, storage and the three themes](docs/screenshots/film.webp)

It browses, copies, moves, renames and creates. Every change can be undone, nothing is ever
overwritten, and what gets replaced or removed goes to the Trash. [Install it](#install).

**It knows when you are in a project.** A slim bar shows what it is made with, the branch and what changed,
and **Run** starts the project's own commands in your terminal, only when you pick one. Generated folders
fold into one quiet row with their size. Small letters show what git thinks of each file.

**The window shows how the project is doing**, each of the three themes in its own way. Settings can soften the picture or turn it off.

| Theme | Nothing to commit | Changes | Conflict |
| --- | --- | --- | --- |
| **After the rain**, the usual one | The sky is clear | It rains | A storm |
| **Before nightfall** | A comet crosses | Clouds and a loose thread | The comet breaks apart |
| **Beyond the door** | The door is shut | The door stands ajar | The door is wide open, with a red glow |

![Before nightfall, with changes](docs/screenshots/dusk.png)

![Beyond the door, with changes](docs/screenshots/door.png)

**⌘G shows what changed**, and Space or the preview beside the list (⇧⌘P) shows the difference.
Space also shows code in colour, Markdown as a page and JSON laid out.

![What changed, with the preview beside it](docs/screenshots/changes.png)

**⌘K goes to anything**, and so does the magnifying glass in the toolbar: folders you use, files of the project, every command, or a path.
Paste `src/main.ts:12:5` from a compiler and your editor opens at that line.

![The ⌘K palette](docs/screenshots/palette.png)

**⌘F filters** the folder as you type, and its subfolders too if you like. `.git`, `node_modules` and
other generated folders are left out, and it says so.

![Filtering, with subfolders](docs/screenshots/filter.png)

**⌘3 shows columns**, as wide as their names need, with the preview in a fixed place at the end. Deep down,
earlier columns fold into slim strips, so nothing scrolls sideways. ⌘2 is the list again.

![Columns](docs/screenshots/columns.png)

**⌘1 shows icons**, with pictures as large as you like: a slider at the bottom right, or ⌘+ and ⌘−.

![Icons](docs/screenshots/icons.png)

**⌘4 shows what takes up the space**, in a folder or on the whole disk: by kind, and the largest places. What your tools can make again is
one click away from the Trash, and ⌘Z brings it back.

![What takes up the space](docs/screenshots/storage.png)

**⌘I is Get Info**: a small panel that follows what you select, with size, app, permissions and lock.

![Get Info](docs/screenshots/info.png)

**It picks up where you left off.** Windows, tabs and selection come back, and what you did before quitting can still be
undone, until the Mac restarts. FXer asks first, and touches nothing that has changed since.

**Copy As** gives you the path in the project, a path that is safe for the shell, a Markdown link or a
GitHub link. **Open In** knows the editors and terminals on your Mac; choose yours in Settings.

**It works with the rest of the Mac**, if you want it to. Settings can make “Show in Finder” in other apps open FXer, and
add an `fxer` command for the terminal: `fxer`, `fxer src`, `fxer src/main.ts`. Both are off until you choose them, and leave no trace when removed.

[Everything FXer does](docs/features.md) is listed with its shortcut and limits.

## Install

Needs macOS 26 or later and a Mac with Apple silicon (M1 or newer). FXer is free.

**With Homebrew**, in Terminal:

```bash
brew install --cask btran-developer/tap/fxer
```

Homebrew asks once whether you trust it: press **y**. That is all. It also takes off the mark that makes macOS stop apps Apple hasn't checked.

**Without Homebrew:**

1. Download the newest `.dmg` from [Releases](https://github.com/btran-developer/fxer/releases/latest), open it, and drag FXer onto Applications.
2. Open FXer. macOS says it could not check it. Click **Done**, not Move to Trash.
3. Open System Settings ▸ Privacy & Security, scroll down to Security, and click **Open Anyway** beside FXer.
   The button is there for about an hour.
4. Enter your password, and click **Open**.

You do this once. macOS asks because Apple checks apps only for makers who pay a yearly fee, and FXer doesn't.

**Updates** come by themselves: FXer looks once a week and puts a new version in when you quit. Settings can turn that off.
Besides that, FXer goes online only to fetch a merge request or pull request, when you ask for it.

## Build it yourself

Needs macOS 26 and the Command Line Tools. Xcode is not required.

```bash
scripts/build.sh --open
```

The app is `build/FXer.app`. `FXer /some/folder` starts in that folder.

| Script | What it does |
| --- | --- |
| `scripts/build.sh` | Release build. `--debug` adds the developer launch options, `--open` starts it. |
| `scripts/test.sh` | Unit tests. |
| `scripts/ui-test.sh` | Drives the real window with key events. FXer comes to the front for a few minutes. `--without-keyboard` runs a part of it in a hidden window. |
| `scripts/sky-check.sh` | Checks the weather, and the contrast of text on it. Needs no keyboard. |
| `scripts/snapshot.sh` | Takes a picture of the app, in a debug copy with preferences of its own. |
| `scripts/make-worktree-sample.sh` | A small made-up repository with four worktrees, to try the worktree menu with. |
| `scripts/bench.sh` | Times opening a folder and a repository of 10,000 files, and each letter typed in ⌘K over 100,000 names. |
| `scripts/sample-project.sh` | Makes a small made-up project, for screenshots. |
| `scripts/ship.sh` | A new version for everybody, in one command: [how](docs/release.md). `--trial` makes one that is sent nowhere. |
| `scripts/signing-setup.sh --new` | Once per Mac: a local signing certificate, so macOS keeps folder permissions between builds. Without it, builds are signed ad hoc. |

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
| Icons, list, columns, storage | ⌘1 ⌘2 ⌘3 ⌘4 |
| Larger, smaller icons | ⌘+ ⌘− |
| Get Info | ⌘I |
| Preview, Quick Look | Space, ⌘Y |
| Preview beside the list | ⇧⌘P |
| What changed in the project | ⌘G |
| Run a command of the project | ⌥⌘R |
| Project root | ⇧⌘↑ |
| Go to anything: folder, file, command, path | ⌘K, ⇧⌘G |
| Show a result in its folder | ⌘Return |
| Filter | ⌘F |
| Open in editor, in terminal | ⇧⌘E ⇧⌘T |
| Start your coding agent here | ⌃⌘A |
| Copy path | ⇧⌘C |
| Hidden files | ⇧⌘. |
| Refresh | ⌘R |
| New tab, new window | ⌘T ⌘N |
| All shortcuts | ⌘/ |

Prefer Finder's Return-renames? Choose it in Settings (⌘,).

## License

[MIT](LICENSE). The font of the titles, Zen Maru Gothic, has [a license of its own](Resources/Fonts/OFL.txt).
