# Working with files

FXer never overwrites a file. Whatever it replaces or removes goes to the Trash, so you can try things without worry. Only **Empty Trash…** deletes for good, and it asks first.

## Copy and move
<!-- find: cut, paste, duplicate, drag, transfer, option -->

| To | Press |
| --- | --- |
| Copy | ⌘C, then ⌘V in the other folder |
| Move | ⌘X, then ⌘V in the other folder |
| Move what you copied | ⌥⌘V instead of ⌘V |
| Make a copy right here | ⌘D |

Files you cut turn pale but stay where they are until you paste. Escape cancels.

With the mouse, drag files onto a folder, a column or the sidebar. That moves them on the same disk and copies them to another one. Hold Option to copy, or Command to move. Rest over a folder while dragging and it opens.

## When a name is already taken
<!-- find: conflict, already exists, replace, overwrite, merge, keep both, skip -->

FXer asks what to do, and shows which of the two is newer.

- **Keep Both** gives the new one another name.
- **Merge Folders** puts the contents together. You see it only when both are folders.
- **Replace** moves the existing one to the Trash first.
- **Skip** leaves it out.
- **Cancel** stops here.

Tick the box in the question to give the same answer to all others like it.

## Rename
<!-- find: change name, extension, F2, return -->

Press F2, or click the name of a selected file once more, slowly. The name is selected without its extension. Return keeps the new name and Escape cancels.

## New folders and files
<!-- find: create, make, mkdir, touch, new file, path, nested -->

⇧⌘N makes a folder, ready to be named.

⌥⌘N makes a file from a path. Type `src/utils/date.ts` and FXer makes the file and any folder on the way that is missing. End with `/` to make only folders.

## Compress and extract
<!-- find: zip, unzip, archive, unpack, pack, tar, gz, tgz, 7z, rar, password, download, make smaller, send -->

To make a zip file, select something and choose **File ▸ Compress**, or right-click it. One item gives the zip its name. Several become `Archive.zip`.

To open an archive, select it and press Return, or double-click it. FXer unpacks it right beside the archive, in a folder of its own if it holds more than one thing. The archive stays. This works for zip, tar, gz, bz2 and xz.

To look inside first, press Space.

An archive can’t reach your other files. FXer leaves out links that lead out of it, and tells you. If an archive tries to write anywhere else, FXer doesn’t unpack it at all.

⌘Z moves the new zip file, or what was unpacked, to the Trash.

## Get Info
<!-- find: information, details, properties, size of a folder, folder size, dimensions, created, permissions, chmod, executable, lock, unlock, open with, default app, checksum, sha256, hash -->

⌘I opens a small panel beside the window. It follows your selection, so you can walk through files with the arrow keys. With nothing selected, it describes the folder you are in. ⌘I closes it again.

It shows the size, the place and the dates. Folders are counted while you watch. A picture shows its width and height, and a file in a project with git shows its last commit. You can also change a few things there, and ⌘Z takes each of them back:

- **Opens in** chooses another app for this one file. To go back, choose the one marked “usual”.
- **Permissions** says who may read or change the item. **Can be run as a program** is for scripts.
- **Locked** protects the item. It can’t be changed, moved or deleted until you unlock it.

**SHA-256** is a fingerprint of the file. Click **Calculate** and compare it with the one on a download page, to be sure that you have the same file.

## Delete files
<!-- find: trash, remove, bin, recycle, put back, restore -->

⌘⌫ moves the selection to the Trash. You can also drop files on **Trash** in the sidebar. FXer doesn’t ask, because ⌘Z brings them back.

macOS shows what is in the Trash only to apps that may read everything on your Mac. FXer doesn’t ask for that. When you click Trash in the sidebar, it offers to open the Trash in Finder instead.

## Empty the Trash
<!-- find: empty trash, delete for good, delete permanently, free space, finder control, automation -->

Choose **File ▸ Empty Trash…**, or right-click **Trash** in the sidebar. FXer says how many items there are and how much space they take. Return and Escape both cancel, so you have to click **Empty Trash** to go on. If something else gets into the Trash meanwhile, FXer asks again.

**These files are gone for good. ⌘Z can’t bring them back.**

Finder does the emptying. So the first time, macOS asks whether FXer may control Finder. If you said no, you can change it in System Settings, under **Privacy & Security ▸ Automation**, or empty the Trash in Finder.

## Undo and redo
<!-- find: revert, mistake, restore, oops, history, bring back, accident -->

⌘Z undoes the last thing you did to your files: a move, a copy, a rename, a new folder, a zip file made or unpacked, a change in Get Info or a trip to the Trash. ⇧⌘Z does it again. The Edit menu says which step is next, and FXer remembers up to 100.

Undo also works after you quit and open FXer again. It then asks first and tells you when the step happened. After your Mac restarts, the steps are gone.

If a file has changed since, FXer leaves everything as it is and tells you which file it was.

## Large copies
<!-- find: progress, cancel, stop, external disk, usb, slow, disk full -->

If a copy takes longer than half a second, its progress appears with a button to stop it. When you stop, what is finished stays, and the file or folder that was on its way is taken back out. So nothing half-copied is left behind. The same goes for a disk that fills up.

If you quit during a copy, FXer asks first.
