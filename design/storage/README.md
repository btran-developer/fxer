# Storage: what takes up the space, and where

A fourth view beside icons, list and columns, on ⌘4, for the whole disk or any folder. The owner chose "A: Kinds and places" from `three-ways.png`; `way-a-in-use.png` shows it in use.
The pictures are the target for the looks. Their names and sizes are made up.

## What it shows

- **Above:** what is used, what is free (only for a disk), and one bar with a part for each kind.
- **Left, Kinds:** name and size of each kind there is, largest first; macOS, Everything else and Not looked into always last. A click chooses one, a second click or Escape lets go.
- **Right, Largest places:** the largest folders and files, each with a bar in the colours of its kinds. With a kind chosen, the largest things of that kind, wherever they are. The rest is one row, "14 smaller places".
- Return or double-click goes into a folder and stays in this view. The usual actions work on a chosen row: preview, Get Info, Move to Trash, Undo.
- With Made by tools chosen there is a **Move to Trash** button for the chosen rows. Moving to the Trash frees nothing until it is emptied, so the footer says so: "In the Trash. Empty it to free 21.4 GB."

## Kinds, the first that fits

1. **macOS:** the sealed system volume, and `/System` and `/private/var` as far as they can be read.
2. **Made by tools:** what `QuietFolders` finds, with the evidence it asks for, never by the name alone. Also known caches in the home folder: each folder in `Library/Caches`, `Library/Developer/Xcode/DerivedData`, `.npm`, `.cargo/registry`, `.m2/repository`, `.gradle/caches`, `.bun/install/cache`, `go/pkg/mod` and the like. Only what is made or fetched again by itself: no toolchains (`.rustup`, `.nvm`), no settings.
3. **Virtual machines:** `Library/Developer/CoreSimulator`, `.colima`, `.lima`, `.docker` and disk files such as `.qcow2`, `.vmdk`, `.utm`.
4. **Apps:** `.app` packages, `/Applications`, `Library/Application Support`.
5. **Photos and videos**, 6. **Documents:** by the file's extension.
7. **Code:** by extension, and whatever else is in a project, with its `.git`.
8. **Everything else.**

**Not looked into** is only for a disk: used, less everything counted. It holds other apps' private data, snapshots and what macOS keeps for itself. Chosen, it says that in one sentence. It is never below zero.

## Counting

- `getattrlistbulk`, a few folders at a time, cancellable, off the main thread. Room on the disk, not the length of the file. A file with several names counts once. Links are not followed, other disks not entered, nothing fetched from iCloud. A package counts as one thing.
- The startup disk is two volumes joined by firmlinks. Count each file once, and show paths as people know them (`/Users`, not `/System/Volumes/Data/Users`).
- **Never open what makes macOS ask a question again and again:** `Library/Containers` and `Library/Group Containers` ask after every launch. These and other guarded places (Mail, Messages, Safari, the Trash, the inside of a Photos library when it is refused) are left out by a list in one place, and are in Not looked into. FXer doesn't ask for Full Disk Access.
- Copies that share their room (clones) can count more than once. FXer's own copies for Review Changes are clones, so they are left out of the sum. Goes into the limits of `features.md`.
- Shows what it has while it counts, without rows jumping under the pointer. The footer says "Counting…", then "Counted just now". ⌘R counts again. Nothing is counted before somebody opens the view: a restored window comes back as a list, and FXer never counts by itself.

## Colours

In `Theme`, the same for all three themes. Light, dark. Checked with a colour-blindness check beside each other in this order, on the sheet of After the rain; `SkyCheck` has to measure them on the others.

| Kind | Light | Dark |
|---|---|---|
| Photos and videos | `2F7FD6` | `4A93E0` |
| Made by tools | `E8892B` | `D97B22` |
| Apps | `00A58E` | `0FA08A` |
| Virtual machines | `8A5BD0` | `9A78E6` |
| Documents | `E0699A` | `D9588C` |
| Code | `6B8F1F` | `7D9C2C` |
| macOS | `71879A` | `7D95A8` |
| Everything else | `A3B4C1` | `566C7E` |
| Not looked into | stripes `9FB2C0` on `E4ECF2` | stripes `4B6377` on `1C2F3F` |

The colour is never the only sign: every kind has its name beside it, and every part of the bar a tooltip and a name for VoiceOver.
