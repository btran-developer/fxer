# Looking at files

## Preview a file
<!-- find: quick look, space, peek, view, markdown, json, code, image, pdf -->

__Press Space__ to look inside the selected file. Space or Escape closes it.

The arrow keys move to the next file while the preview stays open.

- __Code__ is shown in colour. Long lines wrap, unless you turn that off with the button above the code.
- __Markdown__ is shown as a page. Switch to **Source** at the top to see it as written. In a list of [changes](05-projects.md#see-what-changed) it begins with the source.
- __JSON__ is laid out so that you can read it.
- __Archives__, such as zip files, show a list of what is in them. Nothing is unpacked.
- __Everything else__, such as pictures and PDFs, uses Apple’s **Quick Look**. ⌘Y uses it for any file.

__To keep the preview open beside the list__, press ⇧⌘P.

- __To make it wider or narrower__, drag its left edge. FXer __remembers the share of the window__ for every window and tab. Double-click the edge to go back to the usual width.
- __In a narrow window__, such as half a small screen, the sidebar hides while the preview is open. It comes back when there is room. Press ⌥⌘S (Option, Command and S) to have the sidebar instead.

## Previews of very large files
<!-- find: 1 MB, big file, truncated, cut off, partial, log file, iCloud -->

FXer shows the first 1 MB of a text file. __The file itself is never changed.__

- A coloured bar above the text says how much you see, with a button to open the whole file in your editor.
- Very long lines are cut too, which is also noted.
- A list of [changes](05-projects.md#see-what-changed) shows __the first 2 MB of what differs__. A new file has nothing to differ from, so there it is the first 1 MB.
- A file that is __only in iCloud__ is not downloaded for a preview. Open it to download it.

## Icons, list or columns
<!-- find: view, icon view, thumbnails, pictures, photos, bigger icons, icon size, grid, column view, list view, miller, gallery -->

| Press | To see |
| --- | --- |
| ⌘1 | Icons: pictures of your files, good for photos and designs |
| ⌘2 | A list with dates and sizes |
| ⌘3 | Columns: each folder opens to the right, and a file shows its preview at the end |
| ⌘4 | Storage: [what takes up the space](03-looking.md#what-takes-up-the-space) |

Each tab remembers its own view.

__Among icons:__

- All four arrow keys move the selection. Drag a frame around several items to select them.
- ⌘+ and ⌘- make the pictures larger or smaller, and so does the slider at the lower right. FXer keeps the size you choose.
- Icons stand in the order you sort by.

__In columns:__

- → goes into a folder, and ← goes back.
- The preview has a fixed place at the right.
- When you go deep, earlier folders shrink to slim strips with their names. Click a strip to open it again.
- To change a width, drag the line between two columns or the left edge of the preview. Double-click the line to fit the names.

## What takes up the space
<!-- find: storage, disk full, disk space, free up space, size of folders, largest files, large files, clean up, caches, node_modules, how much, gigabytes, GB, disk usage, as storage -->

__Press ⌘4__, As Storage, in any folder to see how much is in it, and what. For the whole disk, click your disk under Volumes in the sidebar first.

- __The bar at the top__ has a colour for each kind, such as photos and videos, apps or code. Point at a part to read its name and size.
- **Kinds**, on the left, lists the same with their sizes. Click one to see its largest things, wherever they are. Click it again to go back to all.
- **Largest places**, on the right, lists the largest folders and files. Double-click a folder to look into it. ⌘[ goes back.

New folders, pasting, renaming and the filter need the list: press ⌘2, As List.

### Folders that macOS asks about

macOS asks you before an app may read some folders, such as Desktop, Documents, Downloads, Pictures and iCloud Drive. __FXer leaves them out at first__, and a row under the bar says how many.

1. Click **Count Them Too**, or **Count It Too** if there is only one.
2. macOS asks once for each and remembers your answer. FXer counts them from then on.

- A folder you __don’t allow__ stays out.
- __To change an answer__, open System Settings ▸ Privacy & Security ▸ Files & Folders.
- __To count only one__ of them, open it yourself and press ⌘4 there.

### While it counts

FXer counts only when you ask for this view. __A whole disk can take a minute__, longer if there are millions of small files.

- The largest places come early, and the numbers grow as it goes.
- The bar at the bottom says how much is counted.
- ⌘R, Refresh, counts again.

## Make room on the disk
<!-- find: free up space, clean up, delete large files, disk full, caches, node_modules, made by tools, build folders -->

1. Press ⌘4, As Storage, in your home folder or on the whole disk.
2. Click **Made by tools**. These are build folders, packages and caches. Your tools make them again when they need them.
3. Choose what can go, and click **Move to Trash**. ⌘Z brings it back, and so does Put Back in Finder.
4. Empty the Trash. __Only then the space is free.__

You can do the same with any other file there:

- Space shows a preview first.
- ⌘↩, Show in Enclosing Folder, shows it among its neighbours.
- ⌘⌫ moves it to the Trash.

## Not looked into
<!-- find: private data, containers, missing space, system data, full disk access, snapshots -->

For a whole disk, **Not looked into** is room that is taken, but that FXer didn’t look into. It holds:

- __The private data of other apps.__ FXer doesn’t open it, because macOS would ask you about it again and again.
- __Folders that macOS asks about__, until you click **Count Them Too**, and those you didn’t allow.
- __What is in the Trash__, and snapshots.

In a folder, FXer says how many folders it didn’t open.

Finder and System Settings __can show other numbers__. They often count space as free that macOS can clear when it is needed, and FXer doesn’t.

## Sort the list
<!-- find: order, sort by date, newest, size, kind, arrange -->

In the list, __click a title__ to sort by it. Click again to reverse the order.

In the icons and columns too, the same works from the keyboard, with Control and Command held down:

| Press | To sort by |
| --- | --- |
| ⌃⌘1 | Name |
| ⌃⌘2 | Date modified |
| ⌃⌘3 | Size |
| ⌃⌘4 | Kind |

- __By name and by kind__, folders come before files.
- __By date and by size__ they are mixed, so that the newest or largest item is on top. To keep folders on top there too, turn on **View ▸ Folders First**.

## Hidden files
<!-- find: dotfiles, invisible, .env, .git, .github, show hidden -->

__⇧⌘. shows or hides them__, in every window.

Inside a project, the hidden files you are likely to need always show, such as `.env`, `.gitignore` and `.github`. They hide with the others if you turn off **View ▸ Quiet Folders in Projects**.
