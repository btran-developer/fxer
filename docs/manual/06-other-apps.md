# Working with other apps

## Open in your editor or terminal
<!-- find: vs code, cursor, zed, xcode, iterm, ghostty, warp, open with, default editor -->

- ⇧⌘E opens the selected files __in your editor__, or this folder if nothing is selected.
- ⇧⌘T opens __your terminal__ in the selected folder, or in this one if nothing is selected.

FXer finds the editors and terminals on your Mac and starts with the first one.

- __To choose your own__, open Settings (⌘,).
- __For a one-time choice__, use **File ▸ Open In**. With a right-click, **Open In** has your agents and Finder, too.

## Copy a path
<!-- find: pathname, clipboard, relative path, shell, markdown link, github link, url, quote, escape -->

__⇧⌘C copies the full path.__ **Edit ▸ Copy As** has other forms, and so does a right-click on the file:

| Choose | To get |
| --- | --- |
| Path in Project | `src/main.ts` |
| Path for the Shell | A path with quotes where a shell needs them |
| File Name | `main.ts` |
| Markdown Link | A link, ready for a README |
| GitHub Link | The file’s page on GitHub |

## Open FXer from the terminal
<!-- find: fxer command, fx, command line, cli, shell, path, install -->

1. Open Settings (⌘,) and click **Connect**.
2. __Open a new terminal window__, and type one of these:

| Type | To |
| --- | --- |
| `fxer` | Open the current folder |
| `fxer src` | Open a folder |
| `fxer main.ts` | Show a file, selected in its folder |
| `fxer selection` | Print the full path of each item selected in FXer |
| `fxer review` | Print your [comments](05-projects.md#comment-on-lines-for-your-agent) on the project here, for your agent. They then count as handed over |
| `fxer answer 2 'Rounds up now.'` | For agents: show an answer with your comment 2, in [Answers](05-projects.md#check-the-answers) |
| `fxer manual rename` | Print the pages of this manual about something. `fxer manual` alone lists all pages |
| `fxer show main.ts` | The same as `fxer main.ts`, spelled out for scripts and [AI agents](05-projects.md#let-an-agent-see-what-you-selected) |

__What this adds:__ one link to the command, where your terminal looks for commands, and a [skill for AI agents](05-projects.md#let-an-agent-see-what-you-selected). Settings then says where both are. **Remove** takes both away again.

A folder or file that is itself called `selection`, `review`, `answer`, `manual` or `show` opens with `fxer ./selection`, `fxer ./review` and so on.

If you set up `fx` in FXer 0.5.0, FXer offers once to replace it.

## Open FXer from other apps
<!-- find: show in finder, reveal, default file manager, replace finder, browser downloads -->

Many apps have a command called “Show in Finder”. __It can bring you to FXer instead:__ open Settings (⌘,) and turn on **“Show in Finder” in other apps opens FXer**.

- Some apps notice the change only __after you log out and in again__.
- A few always use Finder, and FXer can’t change that.
- Turning it off puts back what you had before.

You can also __drop a folder on FXer’s icon__ in the Dock.

## Go to the real Finder
<!-- find: show in finder, apple finder -->

Choose **File ▸ Show in Finder**. Finder opens __with the file selected__.

Use this for the few things FXer doesn’t do yet. They are listed under [What FXer can’t do yet](../features.md#what-fxer-cant-do-yet).
