# When something isn’t right

## macOS keeps a folder private
<!-- find: permission, privacy, access denied, full disk access, can't open folder, not allowed, locked -->

macOS asks before it lets an app see folders such as Desktop, Documents and Downloads. If you said no, FXer shows “macOS is keeping this folder private”.

Click **Open Privacy Settings** there and allow FXer. Then go back and click **Try Again**. macOS may want to quit FXer first. Your tabs come back when you open it again.

## FXer doesn’t update itself
<!-- find: update, new version, upgrade, old version, check for updates, brew, homebrew -->

FXer looks for a new version once a week, and puts it in **when you quit**. If you never quit, it asks you after a while.

- To look right away, choose **FXer ▸ Check for Updates…**.
- If nothing ever comes, see whether **Keep FXer up to date** is on in Settings (⌘,).
- If FXer isn’t in Applications, move it there first. macOS doesn’t let an app change itself where it was only opened from a download.
- A copy that somebody built from the code never updates itself. The command is grey there.

Your tabs, settings and permissions stay as they are.

## A change doesn’t show up
<!-- find: refresh, reload, network, smb, server, nas, stale, not updating, missing file -->

FXer notices changes by itself, but a network disk doesn’t always report them. Press ⌘R to read the folder again.

If a file is still missing, it may be hidden. ⇧⌘. shows hidden files.

## An archive doesn’t open
<!-- find: zip, unzip, damaged, corrupt, password, encrypted, rar, 7z, extract failed -->

FXer says why, and leaves nothing half-unpacked behind.

- **It has a password, or is a rar or 7z file.** FXer can’t open these. Use another app.
- **It is damaged.** Often the download was cut short, so try it again.
- **It holds two names that differ only in capitals or accents.** Most Macs can keep only one of them.
- **It tries to reach files outside its own folder.** An ordinary archive doesn’t, so be careful with it.
- **What is in it doesn’t fit on the disk.** Make some room and try again.

## A file is locked
<!-- find: locked, unlock, can't rename, can't move, can't delete, read only -->

Select it, press ⌘I and untick **Locked**. If it belongs to somebody else or macOS protects it, FXer can’t change that, and the panel says so.

## Undo says it can’t
<!-- find: can't undo, has changed since, undo failed, undo empty -->

FXer only undoes a step if the files are still as it left them. If one was edited, moved or deleted in the meantime, everything stays as it is and the message names the file. That step is then dropped, so ⌘Z goes on to the one before it.

If there is nothing to undo at all, your Mac may have restarted. Undo doesn’t last beyond that.

## “Show in Finder” still opens Finder
<!-- find: other apps, not working, reveal, default -->

- Log out of your Mac and in again. Some apps look at this setting only once.
- Check that it is still on in Settings (⌘,). macOS or another app can change it back. FXer asks you about that when it starts.
- Some apps always use Finder, above all when they open a folder rather than show a file.

## The terminal can’t find the command
<!-- find: command not found, fxer, path, zsh -->

Open a new terminal window first, because an open one doesn’t notice the new command.

If Settings says that no folder of yours is on the shell’s PATH, make the folder `~/.local/bin`, add it to PATH in your shell’s settings, and click **Connect** again. An agent that you start with ⌃⌘A finds the command even without that.

## No editor or terminal found
<!-- find: missing editor, not listed, open in empty -->

FXer lists the editors and terminals it knows how to start. If yours isn’t there, open the file from Finder, or make that app the default for its kind of file. Return then opens the file in it.
