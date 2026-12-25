# Projects

FXer notices when a folder belongs to a project: when it has git, or a file such as `package.json`, `Package.swift`, `Cargo.toml`, `go.mod` or `pyproject.toml`. It reads these files and never changes them.

## The project bar
<!-- find: header, branch, git, language, ahead, behind, worktree, root -->

In a project, a slim bar above the files shows its name, what it is made with, the branch, and how many files changed. ↑ counts the commits you haven't pushed and ↓ those you haven't pulled, as of the last time git fetched.

- Click the name, or press ⇧⌘↑, to go to the top folder of the project.
- Click the number of changes to see them.

FXer only reads git. To commit, pull or switch branches, use your terminal or editor.

## See what changed
<!-- find: git status, diff, staged, untracked, review, compare, modified, commit -->

Press ⌘G. Every changed file of the project is listed in one place, in groups: conflicts, staged, not staged and untracked. Press Space on a file to see the lines that were added and removed. ⌘G or Escape takes you back.

With ⇧⌘P on, the difference stays beside the list while you move through it with the arrow keys.

In a project without git, the list shows the files from the last hour or the last day.

## Work next to an AI agent
<!-- find: claude code, codex, cursor, amp, ai, agent, review, watch, assistant -->

FXer works with any agent, because it watches the files and not the tool.

1. Press ⇧⌘T to open your terminal in the project, and start your agent there.
2. Keep FXer open next to it. New and changed files appear by themselves, with a letter that says what happened to them.
3. When the agent is done, press ⌘G, turn on the preview with ⇧⌘P, and go through the changes with ↓.

To tell an agent about a file, press ⇧⌘C and paste the path. **Edit ▸ Copy As ▸ Path in Project** gives the short one.

⌘Z in FXer undoes only what you did in FXer. To take back what an agent did, use the agent or git.

## The letters beside files
<!-- find: M, A, U, R, D, badge, status, marks, dot, question mark, colours, symbols -->

| Mark | Meaning |
| --- | --- |
| M | Changed since the last commit |
| A | Added, and will be part of the next commit |
| U | New, and git doesn't know it yet |
| R | Renamed |
| D | Deleted |
| ! | In conflict, and needs your decision |
| Dot | Something inside this folder changed |
| ? | FXer can't tell. This happens with some Git LFS files |

In a folder full of projects, each project has a small badge for its main language, such as JS, Py or Rs.

## Run a project's commands
<!-- find: npm, scripts, make, just, cargo, test, build, start, dev server, terminal -->

Press ⌥⌘R, or click **Run** in the project bar. You see the project's own commands, such as the scripts in `package.json` or the targets in a Makefile, exactly as they will run. Pick one, and it starts in your terminal.

Nothing in a project ever runs by itself.

## node_modules and other generated folders
<!-- find: quiet folders, dist, build, target, .venv, hide, fold, clean up, free space, disk space -->

Folders that tools make, such as `node_modules`, `dist` or `.venv`, are folded into one quiet row at the end of the list, with their size. Press → or Return on that row to unfold it. **View ▸ Quiet Folders in Projects** turns this off.

To free up space, choose **Project ▸ Move Generated Folders to Trash…** FXer lists the folders with their sizes and warns you if git tracks anything in them. Installing or building makes them again, and ⌘Z brings them back.
