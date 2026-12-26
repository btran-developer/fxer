# Working with other apps

## Open in your editor or terminal
<!-- find: vs code, cursor, zed, xcode, iterm, ghostty, warp, open with, default editor -->

- ⇧⌘E opens the selected files in your editor, or this folder if nothing is selected.
- ⇧⌘T opens your terminal in the selected folder, or in this one if nothing is selected.

FXer finds the editors and terminals on your Mac and starts with the first one. Choose your own in Settings (⌘,). For a one-time choice, use **File ▸ Open In**.

## Copy a path
<!-- find: pathname, clipboard, relative path, shell, markdown link, github link, url, quote, escape -->

⇧⌘C copies the full path. **Edit ▸ Copy As** has other forms, and so does a right-click on the file:

| Choose | To get |
| --- | --- |
| Path in Project | `src/main.ts` |
| Path for the Shell | A path with quotes where a shell needs them |
| File Name | `main.ts` |
| Markdown Link | A link, ready for a README |
| GitHub Link | The file’s page on GitHub |

## Open FXer from the terminal
<!-- find: fxer command, fx, command line, cli, shell, path, install -->

Open Settings (⌘,) and click **Connect**. FXer adds one link to the command where your terminal looks for commands, and a [skill for AI agents](05-projects.md#let-an-agent-see-what-you-selected). Settings then says where both are. In a new terminal window:

| Type | To |
| --- | --- |
| `fxer` | Open the current folder |
| `fxer src` | Open a folder |
| `fxer main.ts` | Show a file, selected in its folder |
| `fxer selection` | Print the full path of each item selected in FXer |
| `fxer review` | Print your [comments](05-projects.md#comment-on-lines-for-your-agent) on the project here, for your agent. They count as handed over then |
| `fxer show main.ts` | The same as `fxer main.ts`, spelled out for scripts and [AI agents](05-projects.md#let-an-agent-see-what-you-selected) |

A folder or file that is itself called `selection`, `review` or `show` opens with `fxer ./selection`, `fxer ./review` and `fxer ./show`.

**Remove** in Settings takes both away again. If you set up `fx` in FXer 0.5.0, FXer offers once to replace it.

## Open FXer from other apps
<!-- find: show in finder, reveal, default file manager, replace finder, browser downloads -->

Many apps have a command called “Show in Finder”. Turn on **“Show in Finder” in other apps opens FXer** in Settings (⌘,), and those files are shown here instead. Turning it off puts back what you had before.

Some apps notice the change only after you log out and in again. A few always use Finder, and FXer can’t change that.

You can also drop a folder on FXer’s icon in the Dock.

## Go to the real Finder
<!-- find: show in finder, apple finder -->

Choose **File ▸ Show in Finder**. Finder opens with the file selected. Use this for the few things FXer doesn’t do yet. They are listed under [What FXer can’t do yet](../features.md#what-fxer-cant-do-yet).
