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

1. **macOS:** `/System`, `/usr`, `/private/var` and the like as far as they can be read, and the volumes in `/System/Volumes` that share the startup disk: what it starts from, and memory put on the disk (`DiskRoom.system`).
2. **Made by tools:** what `QuietFolders` finds, with the evidence it asks for, never by the name alone. Also known caches in the home folder: each folder in `Library/Caches`, `Library/Developer/Xcode/DerivedData`, `.npm`, `.cargo/registry`, `.m2/repository`, `.gradle/caches`, `.bun/install/cache`, `go/pkg/mod` and the like. Only what is made or fetched again by itself: no toolchains (`.rustup`, `.nvm`), no settings.
   Never what came with a program: the `node_modules` of an extension or the `bin` of a compiler would break it, and nobody makes them again.
   In a repository git has the last word, as elsewhere: a folder with tracked files is never offered, and neither is any while git can't say.
3. **Virtual machines:** `Library/Developer/CoreSimulator`, `.colima`, `.lima`, `.docker` and disk files such as `.qcow2`, `.vmdk`, `.utm`.
4. **Apps:** `.app` packages, `/Applications`, and each folder in `Library`, `Library/Application Support`, `.local/share`, `.config`, `/opt`, `/opt/homebrew/Cellar` and `/usr/local`. Also every other hidden folder in the home, such as `.rustup` or `.vscode`. Many of these are repositories, and would pass for the person's own code.
5. **Photos and videos**, 6. **Documents:** by the file's extension. `.ts` is TypeScript, not video. Music, archives and disk images have no kind of their own.
7. **Code:** by extension, and whatever else is in a project, with its `.git`. The home folder is no project, and Downloads, Documents and the like only with a repository in them: a stray `package.json` makes none.
8. **Everything else.**

**Not looked into** is only for a disk: used, less everything counted. It holds other apps' private data, snapshots and what macOS keeps for itself. Chosen, it says that in one sentence. It is never below zero. While it counts there is no such row, because until then most of it is only not counted yet.

## What a row is

- **A place:** what is directly in the folder. For the startup disk what is in the home folder stands beside `Applications` and the others, instead of `Users`.
- **A thing of a kind:** the largest whole that tools, an app or macOS would know: one `node_modules`, one folder in `Library/Caches` (not all of `Caches`, as the picture has it), one `.app`, one package, one `.git`; otherwise a single file.
  A folder of an app shows only its own part, while `sizes` has everything that goes with it into the Trash.
- Each list keeps its 200 largest rows. The rest is a number. What takes no room has no row.

## Counting

- `getattrlistbulk`, a few folders at a time, cancellable, off the main thread. Room on the disk, not the length of the file. A file with several names counts once. Links are not followed, other disks not entered, nothing fetched from iCloud. A package counts as one thing.
  A file with several names belongs to the first by its path, so that two counts agree.
- The startup disk is two volumes joined by firmlinks. Count each file once, and show paths as people know them (`/Users`, not `/System/Volumes/Data/Users`).
  Both volumes give the same disk number, so comparing that is not enough: `/System/Volumes` is left out by name.
- **Used** is the disk's room less what is free, for all volumes of the startup disk. Another volume shows only its own, though it may share its room. Free is without what macOS could still clear away, so Finder may say more.
- **Ask first where macOS asks once:** Desktop, Documents, Downloads, Pictures, Music, Movies, iCloud Drive and other clouds (`StoragePlaces.asking`) are left out until somebody clicks **Count Them Too** in the row under the bar, or goes there. The click is remembered (`Settings.countsAsked`).
  There is no way to ask macOS beforehand whether an app may read a folder without setting off the question. So FXer notes which of Desktop, Documents and Downloads it has read before, and counts those without the row. In the others one answer isn't for everything, because the libraries of Photos and Music ask for themselves.
  A question stops the thread that opened the folder until it is answered. At most half of them read such places at a time, so the rest goes on.
- **Places take turns.** Each place has its own pile of folders, and the threads take from the piles in turn. With one pile a forgotten folder of 800,000 small folders kept everything large waiting for 30 seconds.
- **What was tried and saves nothing:** opening by number instead of by path, and leaving out the last call for a folder whose number of entries is known. Nearly all of the time is macOS opening and listing folders; git, sorting and drawing can't be seen beside it. More than six threads wait for each other.
  The system volume is walked all the same: it takes 4 seconds beside the others, and its own size (12.6 GB) is less than what `/System` holds, because a part of that lies on the volume with everybody's files.
- **Never open what makes macOS ask a question again and again:** `Library/Containers` and `Library/Group Containers` ask after every launch. These and other guarded places (Mail, Messages, Safari, the Trash, the inside of a Photos library when it is refused) are left out by a list in one place (`StoragePlaces`), and are in Not looked into. Opened on one of them, or inside, the view says that it doesn't look there. In a folder there is no Not looked into, so say how many folders were not opened. FXer doesn't ask for Full Disk Access.
- Copies that share their room (clones) can count more than once. FXer's own copies for Review Changes are clones, so they are left out of the sum. For the same reason, and because of files with several names, emptying the Trash can free less than the footer says: `freesLess` knows of the names, nothing knows of the clones, so write “up to”. Goes into the limits of `features.md`.
- Shows what it has while it counts, without rows jumping under the pointer. The footer says "Counting… 184.1 GB of 371.2 GB so far", then "Counted just now". ⌘R counts again. Nothing is counted before somebody opens the view: a restored window comes back as a list, and FXer never counts by itself.
- After Move to Trash and Undo the numbers change without a new count. On a disk the room is then in Not looked into, where the Trash is, until it is emptied. What somebody puts back in Finder comes back into the numbers when they return to FXer. A row that is gone from the list needs ⌘R, and so does a folder that was only known by the `package.json` that went.

## As it was built

`app/asks*.png` have the row about folders that macOS asks about. In a low window it is one short line, and the tooltip has the rest.

`app/` has pictures of every state, from `FXer --storage`. Those that begin with `window` are the real window in all three themes, with a made-up home that was counted, from `scripts/snapshot.sh … --as-storage`; `least` is its least width. What differs from the first pictures, and why:

- Numbers and paths are written as everywhere in FXer: "44 GB" and not "44.0 GB", and the path of the disk begins with "/".
- ⌘↩ goes to the folder of a row as a list. Renaming, duplicating and compressing are done there, because their results would have no row here.
- With a row chosen, the path at the bottom is that of the folder it is in, or of the folder itself.
- Up to 200 of the largest places can be scrolled, instead of nine.
- The parts of a bar are in the order of their size.
- A count of a folder says how many folders in it were not opened. In a narrow window the words beside the number get shorter.
- After a minute the footer says when it was counted.
- When there is little room, the bars in the rows go first, then the kinds move above the places. In a window that is low, too, they stay beside them, everything is closer together, long names are shortened in the middle, and Move to Trash is only its sign. A size is never left out. The bars go before the folder that a row is in, because `node_modules` is in many.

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

`SkyCheck` measures them in all themes: at least 1.9 to 1 against the sheet and a chosen row, and 1.6 for the two that are meant to be quiet.
The colour is never the only sign: every kind has its name beside it, and every part of the bar a tooltip and a name for VoiceOver.
