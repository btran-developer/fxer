# Working with files

FXer never overwrites a file and never deletes one for good. Whatever it replaces or removes goes to the Trash, so you can try things without worry.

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

## Delete files
<!-- find: trash, remove, bin, recycle, empty trash, put back, restore -->

⌘⌫ moves the selection to the Trash. FXer doesn’t ask, because ⌘Z brings it back.

## Undo and redo
<!-- find: revert, mistake, restore, oops, history, bring back, accident -->

⌘Z undoes the last thing you did to your files: a move, a copy, a rename, a new folder or a trip to the Trash. ⇧⌘Z does it again. The Edit menu says which step is next, and FXer remembers up to 100.

Undo also works after you quit and open FXer again. It then asks first and tells you when the step happened. After your Mac restarts, the steps are gone.

If a file has changed since, FXer leaves everything as it is and tells you which file it was.

## Large copies
<!-- find: progress, cancel, stop, external disk, usb, slow, disk full -->

If a copy takes longer than half a second, its progress appears with a button to stop it. When you stop, what is finished stays, and the file or folder that was on its way is taken back out. So nothing half-copied is left behind. The same goes for a disk that fills up.

If you quit during a copy, FXer asks first.
