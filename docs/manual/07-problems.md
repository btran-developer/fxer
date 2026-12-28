# When something isn’t right

## macOS keeps a folder private
<!-- find: permission, privacy, access denied, full disk access, can't open folder, not allowed, locked -->

macOS asks before it lets an app see folders such as Desktop, Documents and Downloads. If you said no, FXer shows “macOS is keeping this folder private”.

1. Click **Open Privacy Settings** there and __allow FXer__.
2. Go back and click **Try Again**.

macOS may want to quit FXer first. __Your tabs come back__ when you open it again.

## FXer doesn’t update itself
<!-- find: update, new version, upgrade, old version, check for updates, brew, homebrew -->

FXer looks for a new version __once a week__, and puts it in __when you quit__. If you never quit, it asks you after a while.

- __To look right away__, choose **FXer ▸ Check for Updates…**.
- __If nothing ever comes__, see whether **Keep FXer up to date** is on in Settings (⌘,).
- __If FXer isn’t in **Applications**__, move it there first. macOS doesn’t let an app change itself where it was only opened from a download.
- __A copy that somebody built from the code__ never updates itself. The command is grey there.

__Your tabs, settings and permissions__ stay as they are.

## A change doesn’t show up
<!-- find: refresh, reload, network, smb, server, nas, stale, not updating, missing file -->

- __Press ⌘R__ to read the folder again. FXer notices changes by itself, but a network disk doesn’t always report them.
- __If a file is still missing__, it may be hidden. ⇧⌘. shows hidden files.

## An archive doesn’t open
<!-- find: zip, unzip, damaged, corrupt, password, encrypted, rar, 7z, extract failed -->

FXer __says why__, and leaves nothing half-unpacked behind.

- __It has a password, or is a rar or 7z file.__ FXer can’t open these. Use another app.
- __It is damaged.__ Often the download was cut short, so try it again.
- __It holds two names that differ only in capitals or accents.__ Most Macs can keep only one of them.
- __It tries to reach files outside its own folder.__ An ordinary archive doesn’t, so be careful with it.
- __What is in it doesn’t fit on the disk.__ Make some room and try again.

## A file is locked
<!-- find: locked, unlock, can't rename, can't move, can't delete, read only -->

__Select it, press ⌘I and untick **Locked**.__

If it belongs to somebody else or macOS protects it, FXer can’t change that, and the panel says so.

## Undo says it can’t
<!-- find: can't undo, has changed since, undo failed, undo empty -->

FXer only undoes a step __if the files are still as it left them__.

- __If one was edited, moved or deleted__ in the meantime, everything stays as it is and the message names the file. That step is then dropped, so ⌘Z goes on to the one before it.
- __If there is nothing to undo at all__, your Mac may have restarted. Undo doesn’t last beyond that.

## “Show in Finder” still opens Finder
<!-- find: other apps, not working, reveal, default -->

- __Log out of your Mac and in again.__ Some apps look at this setting only once.
- __Check that it is still on__ in Settings (⌘,). macOS or another app can change it back. FXer asks you about that when it starts.
- __Some apps always use Finder__, above all when they open a folder rather than show a file.

## The terminal can’t find the command
<!-- find: command not found, fxer, path, zsh -->

__Open a new terminal window first.__ An open one doesn’t notice the new command.

If Settings says that no folder of yours is on the shell’s PATH:

1. Make the folder `~/.local/bin`.
2. Add it to PATH in your shell’s settings.
3. Click **Connect** again.

An agent that you start with ⌃⌘A finds the command even without that.

## No editor or terminal found
<!-- find: missing editor, not listed, open in empty -->

FXer lists the editors and terminals it knows how to start. __If yours isn’t there:__

- Open the file from Finder.
- Or make that app the default for its kind of file. Return then opens the file in it.
