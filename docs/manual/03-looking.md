# Looking at files

## Preview a file
<!-- find: quick look, space, peek, view, markdown, json, code, image, pdf -->

Press Space to look inside the selected file. The arrow keys move to the next one while the preview stays open. Space or Escape closes it.

- **Code** is shown in colour. Long lines wrap, unless you turn that off with the button above the code.
- **Markdown** is shown as a page. Switch to **Source** at the top to see it as written.
- **JSON** is laid out so that you can read it.
- **Everything else**, such as pictures and PDFs, uses Apple’s Quick Look. ⌘Y uses it for any file.

To keep the preview open beside the list, press ⇧⌘P.

## Previews of very large files
<!-- find: 1 MB, big file, truncated, cut off, partial, log file, iCloud -->

FXer shows the first 1 MB of a text file. A coloured bar above it says how much you see, with a button to open the whole file in your editor. Very long lines are cut too, which is also noted. The file itself is never changed.

A file that is only in iCloud is not downloaded for a preview. Open it to download it.

## List or columns
<!-- find: view, column view, list view, miller -->

⌘2 shows a list with dates and sizes. ⌘3 shows columns, where each folder opens to the right and a file shows its preview at the end.

In columns, → goes into a folder and ← goes back. The preview has a fixed place at the right. When you go deep, earlier folders shrink to slim strips with their names. Click a strip to open it again.

To change a width, drag the line between two columns or the left edge of the preview. Double-click the line to fit the names.

Each tab remembers its own view.

## Sort the list
<!-- find: order, sort by date, newest, size, kind, arrange -->

Click a column title to sort by it, and click again to reverse the order. The same works from the keyboard, with Control and Command held down:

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
