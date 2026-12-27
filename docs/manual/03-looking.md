# Looking at files

## Preview a file
<!-- find: quick look, space, peek, view, markdown, json, code, image, pdf -->

Press Space to look inside the selected file. The arrow keys move to the next one while the preview stays open. Space or Escape closes it.

- **Code** is shown in colour. Long lines wrap, unless you turn that off with the button above the code.
- **Markdown** is shown as a page. Switch to **Source** at the top to see it as written.
- **JSON** is laid out so that you can read it.
- **Archives**, such as zip files, show a list of what is in them. Nothing is unpacked.
- **Everything else**, such as pictures and PDFs, uses Apple’s Quick Look. ⌘Y uses it for any file.

To keep the preview open beside the list, press ⇧⌘P.

## Previews of very large files
<!-- find: 1 MB, big file, truncated, cut off, partial, log file, iCloud -->

FXer shows the first 1 MB of a text file. A coloured bar above it says how much you see, with a button to open the whole file in your editor. Very long lines are cut too, which is also noted. The file itself is never changed.

A file that is only in iCloud is not downloaded for a preview. Open it to download it.

## Icons, list or columns
<!-- find: view, icon view, thumbnails, pictures, photos, bigger icons, icon size, grid, column view, list view, miller, gallery -->

| Press | To see |
| --- | --- |
| ⌘1 | Icons: pictures of your files, good for photos and designs |
| ⌘2 | A list with dates and sizes |
| ⌘3 | Columns: each folder opens to the right, and a file shows its preview at the end |

Among icons, all four arrow keys move the selection. Drag a frame around several items to select them. ⌘+ and ⌘- make the pictures larger or smaller, and so does the slider at the lower right. FXer keeps the size you choose. Icons stand in the order you sort by.

In columns, → goes into a folder and ← goes back. The preview has a fixed place at the right. When you go deep, earlier folders shrink to slim strips with their names. Click a strip to open it again.

To change a width, drag the line between two columns or the left edge of the preview. Double-click the line to fit the names.

Each tab remembers its own view.

There is a fourth view, for what takes up the space: ⌘4, As Storage.

## What takes up the space
<!-- find: storage, disk full, disk space, free up space, size of folders, largest files, large files, clean up, caches, node_modules, how much, gigabytes, GB, disk usage, as storage -->

Press ⌘4, As Storage, in any folder to see how much is in it, and what. For the whole disk, click your disk under Volumes in the sidebar first. FXer counts only when you ask for this view.

- The bar at the top has a colour for each kind: photos and videos, apps, code, what tools made, and so on. Point at a part to read its name and size.
- **Kinds**, on the left, lists the same with their sizes. Click one to see its largest things, wherever they are. Click it again to go back to all.
- **Largest places**, on the right, lists the largest folders and files. Double-click a folder to look into it. ⌘[ goes back.

### Folders that macOS asks about

macOS asks you before an app may read some folders, such as Desktop, Documents, Downloads, Pictures and iCloud Drive. FXer leaves them out at first, and a row under the bar says how many. Click **Count Them Too** to count them as well (**Count It Too** if there is only one). macOS then asks once for each and remembers your answer, and FXer counts them from then on. A folder you don’t allow stays out. To change an answer, open System Settings ▸ Privacy & Security ▸ Files & Folders.

You can also open such a folder yourself and press ⌘4 there. That counts it alone.

### While it counts

Counting a whole disk can take a minute, longer if there are millions of small files. The largest places come early, the numbers grow as it goes, and the bar at the bottom says how much is counted. ⌘R, Refresh, counts again.

New folders, pasting, renaming and the filter need the list: press ⌘2, As List.

## Make room on the disk
<!-- find: free up space, clean up, delete large files, disk full, caches, node_modules, made by tools, build folders -->

Press ⌘4, As Storage, in your home folder or on the whole disk.

1. Click **Made by tools**. These are build folders, packages and caches in your projects and your home folder, and your tools make them again when they need them.
2. Choose what can go, and click **Move to Trash**. ⌘Z brings it back.
3. Empty the Trash. Only then the space is free.

You can move other files to the Trash here too, with ⌘⌫. Space shows a preview first. To see a file among its neighbours, press ⌘↩, Show in Enclosing Folder.

## Not looked into
<!-- find: private data, containers, missing space, system data, full disk access, snapshots -->

FXer doesn’t open the private data of other apps, because macOS would ask you about it again and again. For a whole disk, that room is in **Not looked into**, with the folders that macOS asks about until you click **Count Them Too**, those you didn’t allow, what is in the Trash, and snapshots.

Finder and System Settings can show other numbers. They often count space as free that macOS can clear when it is needed, and FXer doesn’t.

In a folder, FXer says how many folders it didn’t open.

## Sort the list
<!-- find: order, sort by date, newest, size, kind, arrange -->

In the list, click a title to sort by it, and click again to reverse the order. In the icons and columns too, the same works from the keyboard, with Control and Command held down:

| Press | To sort by |
| --- | --- |
| ⌃⌘1 | Name |
| ⌃⌘2 | Date modified |
| ⌃⌘3 | Size |
| ⌃⌘4 | Kind |

By name and by kind, folders come before files. By date and by size they are mixed, so that the newest or largest item is on top. To keep folders on top there too, turn on **View ▸ Folders First**.

## Hidden files
<!-- find: dotfiles, invisible, .env, .git, .github, show hidden -->

⇧⌘. shows or hides them, in every window.

Inside a project, the hidden files you are likely to need, such as `.env`, `.gitignore` and `.github`, always show. They hide with the others if you turn off **View ▸ Quiet Folders in Projects**.
