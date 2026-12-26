# Projects

FXer notices when a folder belongs to a project: when it has git, or a file such as `package.json`, `Package.swift`, `Cargo.toml`, `go.mod` or `pyproject.toml`. It reads these files and never changes them.

## The project bar
<!-- find: header, branch, git, language, ahead, behind, root -->

In a project, a slim bar above the files shows its name, what it is made with, the branch, and how many files changed. The small arrows count commits: up for those you haven’t pushed, down for those you haven’t pulled, as of the last time git fetched.

- Click the name, or press ⇧⌘↑, to go to the top folder of the project.
- Click the number of changes to see them.

FXer only reads git. To commit, pull or switch branches, use your terminal or editor.

## The weather behind your files
<!-- find: sky, scenery, clouds, rain, storm, sun, moon, background, theme, turn off, distracting -->

The sky behind the sidebar and the toolbar shows how your project is doing.

| Sky | Meaning |
| --- | --- |
| Clear, with the sun out | Nothing to commit |
| Light rain | Some changes are not committed yet |
| Storm | Files are in conflict and need your decision |
| Still, with a few clouds | This folder has no git, or git can’t tell |

In dark mode it is the same weather at night, with the moon out instead of the sun. The project bar says the same in words, such as “All clean”, “3 changes” or “1 conflict”.

If you want it calmer, choose **Soft** or **Off** under **View ▸ Scenery**.

## Go to another worktree
<!-- find: worktrees, checkout, switch branch, change branch, parallel -->

If a repository has several worktrees, the project bar says so. Click **Worktree** or the number of worktrees, or choose **Project ▸ Go to Another Worktree…** You see each one with its branch, where it is and its number of changes. One without a branch shows its commit. Worktrees that a tool or an AI agent makes appear by themselves. Pick one, and FXer goes to the same folder there, or to the closest one that exists.

Nothing is checked out and no file changes, so this is safe while an agent works in one of them.

## See what changed
<!-- find: git status, diff, staged, untracked, review, compare, modified, commit -->

Press ⌘G. Every changed file of the project is listed in one place, in groups: conflicts, staged, not staged and untracked. Press Space on a file to see the lines that were added and removed. A new file is shown whole. ⌘G or Escape takes you back.

With ⇧⌘P on, the difference stays beside the list while you move through it with the arrow keys.

In a project without git, the list shows the files from the last hour or the last day.

## Start an AI agent
<!-- find: claude code, codex, cursor, amp, gemini, grok, copilot, opencode, aider, ai, agent, assistant, open agent, add agent -->

Press ⌃⌘A (Control, Command and A). Your agent starts in your terminal, in the selected folder or in the one you are in. FXer finds the agents on your Mac and uses the one you used last. To pick another, choose **File ▸ Open In Agent**, or right-click a folder. If that one can’t be found, FXer uses another until it is back, and Settings says so.

FXer never switches off the questions an agent asks before it acts. Some, such as Amp and OpenCode, act without asking unless their own settings say otherwise. FXer tells you so before you start one of these for the first time.

If yours isn’t listed, open Settings (⌘,) and click **Add Your Own…** Give it a name and the command you would type in a terminal. FXer refuses options that it knows switch an agent’s questions off.

A few terminals, such as Warp, can’t be handed a command. The same goes if your shell is not zsh or bash. Then FXer opens the folder in your terminal and copies the command, and you paste it there.

## Work next to an AI agent
<!-- find: claude code, codex, cursor, amp, ai, agent, review, watch, assistant -->

FXer works with any agent, because it watches the files and not the tool.

1. Go to the project and press ⌃⌘A to start your agent there.
2. Keep FXer open next to it. New and changed files appear by themselves. If the project has git, a letter says what happened to them.
3. When the agent is done, press ⌘G, turn on the preview with ⇧⌘P, and go through the changes with ↓.

To tell an agent about a file, [let it see your selection](#let-an-agent-see-what-you-selected), or press ⇧⌘C and paste the path. **Edit ▸ Copy As ▸ Path in Project** gives the short one.

⌘Z in FXer undoes only what you did in FXer. To take back what an agent did, use [Since You Looked](#see-what-changed-since-you-looked), the agent or git.

## See what changed since you looked
<!-- find: since you looked, seen, unseen, mark as seen, review, restore, put back, undo, take back, rewind, checkpoint, snapshot, history, backup, version, agent, ai, claude code, codex, cursor, amp, keep track -->

An agent worked on your files, and you want to know what it did since you last checked. FXer can show just that, and put any of it back. It works with every agent, and with everything else that changes files. It doesn’t need git, and it also covers files that git leaves out, such as `.env`.

1. Go to the project **before** the agent starts, and press ⌥⌘G. Click **Keep Track of This Folder**. From now on, everything in it counts as seen.
2. Let the agent work. FXer can be closed meanwhile.
3. Press ⌥⌘G again. You see each file that is new, changed or deleted. Press Space to see the lines that differ, or turn on the preview with ⇧⌘P and go through them with ↓.
4. Fine as it is? Press ⇧⌘M, **Mark as Seen**. The file leaves the list, and returns only when it changes again. **Mark All as Seen** takes the whole list at once.
5. Not what you wanted? Right-click it and choose **Put Back as Last Seen**. A changed or deleted file returns as it was, and a new one goes to the Trash. So does a folder that now stands where the file was, with everything in it. ⌘Z undoes that.

If you marked something too early, choose **Project ▸ Take Back Mark as Seen**. It takes back the last mark.

FXer remembers the state you last marked as seen, and not the steps in between. If an agent changes a file five times before you look, you can go back to the start, but not to the third version. So mark what is good before you ask for the next thing.

Your files are copied inside your Mac only, where no other user can read them. The copies take almost no space at first, because they share it with your files until those change. This includes files with secrets, such as `.env`. **Project ▸ Stop Keeping Track of This Folder…** deletes the copies and leaves your files alone. Settings (⌘,) lists all folders that FXer keeps track of.

This doesn’t replace a backup: the copies are on the same disk as your files.

## Let an agent see what you selected
<!-- find: fxer selection, fxer show, hand over, give files, AGENTS.md, CLAUDE.md, instructions, claude code, codex, cursor, amp, ai, prompt, screenshot -->

Select files in FXer, go to your agent and say “look at what I selected in FXer”. It works with any agent that can run commands on your Mac. Set it up once:

1. Add the [`fxer` command](06-other-apps.md#open-fxer-from-the-terminal) in Settings (⌘,).
2. Choose **Project ▸ Copy Note for Agents**, and paste the note into the file where your agent keeps your instructions. That is `~/.claude/CLAUDE.md` for Claude Code and `~/.codex/AGENTS.md` for Codex. Most others read an `AGENTS.md` in the project. FXer never changes these files itself.

The agent then runs `fxer selection` and gets the full path of each selected file. With `fxer show report.md` it can bring a file up in FXer for you. Some agents ask you before they run a command for the first time.

For a chat that can’t run commands, select the files, press ⇧⌘C and paste. For a picture of your screen, choose **Edit ▸ Copy Path of Latest Screenshot**, or type “screenshot” in ⌘K.

## The letters beside files
<!-- find: M, A, U, R, D, badge, status, marks, dot, drop, question mark, colours, symbols -->

| Mark | Meaning |
| --- | --- |
| M | Changed since the last commit |
| A | Added, and will be part of the next commit |
| U | New, and git doesn’t know it yet |
| R | Renamed |
| D | Deleted. You see these in What Changed |
| ! | In conflict, and needs your decision |
| Drop of rain | Something inside this folder changed |
| ? | FXer can’t tell. This happens with some Git LFS files |

In a folder full of projects, each project has a small badge for its main language, such as JS, Py or Rs. **JS +1** means there is one more. Point at the badge to read them all.

## Run a project’s commands
<!-- find: npm, scripts, make, just, cargo, test, build, start, dev server, terminal -->

Press ⌥⌘R, or click **Run** in the project bar. You see the project’s own commands, such as the scripts in `package.json` or the targets in a Makefile, exactly as they will run. Pick one, and it starts in your terminal. A few terminals, such as Warp, can’t be handed a command. The same goes if your shell is not zsh or bash. Then FXer opens the folder in your terminal and copies the command, and you paste it there.

Nothing in a project ever runs by itself.

## node_modules and other generated folders
<!-- find: quiet folders, dist, build, target, .venv, hide, fold, clean up, free space, disk space -->

Folders that tools make, such as `node_modules`, `dist` or `.venv`, are folded into one quiet row at the end of the list, with their size. Click that row, or press → on it, to unfold it. **View ▸ Quiet Folders in Projects** turns this off.

To free up space, choose **Project ▸ Move Generated Folders to Trash…** FXer lists those of the folder you are in, with their sizes, and warns you if git tracks anything in them. Installing or building makes them again, and ⌘Z brings them back.
