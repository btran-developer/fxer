# Working with files

__FXer never overwrites a file.__ Whatever it replaces or removes goes to the Trash, so you can try things without worry.

Only **Empty Trash…** deletes for good, and it asks first.

## Copy and move
<!-- find: cut, paste, duplicate, drag, transfer, option -->

| To | Press |
| --- | --- |
| Copy | ⌘C, then ⌘V in the other folder |
| Move | ⌘X, then ⌘V in the other folder |
| Move what you copied | ⌥⌘V instead of ⌘V |
| Make a copy right here | ⌘D |

Files you cut turn pale but __stay where they are until you paste__. Escape cancels.

__With the mouse__, drag files onto a folder, a column or the sidebar:

- On the same disk, that __moves__ them. To another disk, it __copies__ them.
- Hold Option to copy, or Command to move.
- Rest over a folder while dragging and it opens.

## When a name is already taken
<!-- find: conflict, already exists, replace, overwrite, merge, keep both, skip -->

FXer asks what to do, and shows __which of the two is newer__.

- **Keep Both** gives the new one another name.
- **Merge Folders** puts the contents together. You see it only when both are folders.
- **Replace** moves the existing one to the Trash first.
- **Skip** leaves it out.
- **Cancel** stops here.

Tick the box in the question to give __the same answer to all others__ like it.

## Rename
<!-- find: change name, extension, F2, return -->

__Press F2__, or click the name of a selected file once more, slowly. The name is selected without its extension.

Return keeps the new name, and Escape cancels.

## New folders and files
<!-- find: create, make, mkdir, touch, new file, path, nested -->

- ⇧⌘N makes __a new folder__, ready to be named.
- ⌥⌘N makes __a file from a path__. Type `src/utils/date.ts`, and FXer makes the file and any folder on the way that is missing. End with `/` to make only folders.

## Compress and extract
<!-- find: zip, unzip, archive, unpack, pack, tar, gz, tgz, 7z, rar, password, download, make smaller, send -->

__To make a zip file__, select something and choose **File ▸ Compress**, or right-click it. One item gives the zip its name. Several become `Archive.zip`.

__To open an archive__, select it and press Return, or double-click it. This works for zip, tar, gz, bz2 and xz.

- FXer unpacks it right beside the archive, in a folder of its own if it holds more than one thing.
- The archive stays.
- To look inside first, press Space.
- ⌘Z moves the new zip file, or what was unpacked, to the Trash.

__An archive can’t reach your other files.__ FXer leaves out links that lead out of it, and tells you. If an archive tries to write anywhere else, FXer doesn’t unpack it at all.

## Get Info
<!-- find: information, details, properties, size of a folder, folder size, dimensions, created, permissions, chmod, executable, lock, unlock, open with, default app, checksum, sha256, hash -->

__⌘I opens a small panel__ beside the window, and closes it again. It follows your selection, so you can walk through files with the arrow keys.

What you see:

- The size, the place and the dates. Folders are counted while you watch.
- For a picture, its width and height.
- For a file in a project with git, its last commit.
- With nothing selected, the folder you are in.

What you can change, and ⌘Z takes each of them back:

- **Opens in** chooses another app for this one file. To go back, choose the one marked “usual”.
- **Permissions** says who may read or change the item. **Can be run as a program** is for scripts.
- **Locked** protects the item. It can’t be changed, moved or deleted until you unlock it.

__To check a download__, click **Calculate** beside **SHA-256**, and compare it with the one on the download page. It is a fingerprint: if both are the same, you have the same file.

## Delete files
<!-- find: trash, remove, bin, recycle, put back, restore -->

__⌘⌫ moves the selection to the Trash.__ You can also drop files on **Trash** in the sidebar.

FXer doesn’t ask, because __⌘Z brings them back__.

macOS shows what is in the Trash only to apps that may read everything on your Mac, and FXer doesn’t ask for that. When you click Trash in the sidebar, it offers to open the Trash in Finder instead.

## Empty the Trash
<!-- find: empty trash, delete for good, delete permanently, free space, finder control, automation -->

> __These files are gone for good. ⌘Z can’t bring them back.__

1. Choose **File ▸ Empty Trash…**, or right-click **Trash** in the sidebar.
2. FXer says how many items there are and how much space they take.
3. Click **Empty Trash** to go on. __Return and Escape both cancel.__

If something else gets into the Trash meanwhile, FXer asks again.

__The first time, macOS asks whether FXer may control Finder__, because Finder does the emptying. If you said no, you can change it in System Settings, under **Privacy & Security ▸ Automation**, or empty the Trash in Finder.

## Undo and redo
<!-- find: revert, mistake, restore, oops, history, bring back, accident -->

__⌘Z undoes the last thing you did to your files__, and ⇧⌘Z does it again. The Edit menu says which step is next.

You can undo:

- a move, a copy or a rename
- a new folder
- a zip file made or unpacked
- a change in Get Info
- a trip to the Trash

Good to know:

- FXer remembers up to 100 steps.
- __It also works after you quit__ and open FXer again. It then asks first, and tells you when the step happened.
- After your Mac restarts, the steps are gone.
- If a file has changed since, FXer leaves everything as it is and tells you which file it was.

## Large copies
<!-- find: progress, cancel, stop, external disk, usb, slow, disk full -->

If a copy takes longer than half a second, its progress appears with a button to stop it.

__Nothing half-copied is left behind__, also when a disk fills up. When you stop, what is finished stays, and the file or folder that was on its way is taken back out.

If you quit during a copy, FXer asks first.
