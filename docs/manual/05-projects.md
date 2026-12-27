# Projects

FXer notices when a folder belongs to a project: when it has git, or a file such as `package.json`, `Package.swift`, `Cargo.toml`, `go.mod` or `pyproject.toml`. It reads these files and never changes them.

## The project’s name and the project bar
<!-- find: header, title, branch, git, language, ahead, behind, root, project bar, chevron -->

In a project, the name beside the toolbar’s arrows says which one: “harbor” at its top, “harbor / src” in a folder of it, and “harbor / … / components” further down. Point at it to read the whole path. Click it for a menu that takes you to the top folder of the project (⇧⌘↑) and to its [other worktrees](#go-to-another-worktree). At the bottom of the menu you see what the project is made with, such as “Made with Node · npm”.

The slim bar above the files begins with the branch, and says how many files changed. The small arrows count commits: up for those you haven’t pushed, down for those you haven’t pulled, as of the last time git fetched.

- Click the number of changes to see them. Without git, it says **Recent files** instead.
- Once FXer [tracks the project](#review-what-an-agent-changed), the same button also says how many changed files are still to review, such as “5 changes · 3 to review”.

FXer only reads git. To commit, pull or switch branches, use your terminal or editor.

## The weather behind your files
<!-- find: sky, scenery, clouds, rain, storm, sun, moon, comet, door, meadow, background, theme, colours, appearance, turn off, distracting -->

The picture behind the sidebar and the toolbar shows how your project is doing. At first it is a sky with clouds, sun and rain.

| Sky | Meaning |
| --- | --- |
| Clear, with the sun out | Nothing to commit |
| Light rain | Some changes are not committed yet |
| Storm | Files are in conflict and need your decision |
| Still, with a few clouds | This folder has no git, or git can’t tell |

In dark mode it is the same weather at night, with the moon out instead of the sun. The project bar says the same in words, such as “All clean”, “3 changes” or “1 conflict”.

This theme is called After the rain. Two others tell the same with other pictures. Choose one under **View ▸ Theme** or in Settings, where you see all three. The colours of the whole app change with it, at once and in every window.

| Your project | Before nightfall | Beyond the door |
| --- | --- | --- |
| Nothing to commit | A comet crosses | The door is shut |
| Changes | Clouds and a loose thread | The door stands ajar |
| Conflict | The comet breaks apart | The door is wide open, with a red glow |
| No git | A quiet evening | Only the meadow |

If you want it calmer, choose **Soft** or **Off** under **View ▸ Scenery**. The colours of the theme stay.

## Go to another worktree
<!-- find: worktrees, checkout, switch branch, change branch, parallel, recent worktrees, all worktrees, agents -->

Click the project’s name beside the toolbar’s arrows. If the repository has other worktrees, the menu lists each with its branch and its number of changes, and ticks the one you are in. One without a branch shows its folder. Point at one to see where it is. Pick one, and FXer goes to the same folder there, or to the closest one that exists.

With more than five, you see the ones used last. For the rest, choose **All 38 Worktrees…** (with your own number), or **Project ▸ Go to Another Worktree…** Type a part of a branch or a folder, move with ↑ and ↓, and press Return. Escape closes the list.

Used last means when you last opened a folder of it in FXer, or when git last wrote something down about it, such as a commit or a checkout, whichever is later. Editing a file alone doesn’t count.

Worktrees that a tool or an AI agent makes appear by themselves.

Nothing is checked out and no file changes, so this is safe while an agent works in one of them.

## See what changed
<!-- find: git status, diff, staged, untracked, review, compare, modified, commit -->

Press ⌘G, or click the number of changes above the files. A switch at the top chooses what you see, and the line below it says what that is:

| Switch | What it lists |
| --- | --- |
| **Not Committed** | Everything since your last commit: your own work and your agent’s |
| **To Review** | What changed since you last chose Keep, whoever did it. [More on this](#review-what-an-agent-changed) |
| **Answers** | What became of the comments your agent got. It is there once you have [commented](#comment-on-lines-for-your-agent) |

So a commit empties the first list, and only **Keep Change** empties the second. ⌘G opens the one of these two that you used last, or the other when that one is empty.

In **Not Committed**, the files are in groups: conflicts, staged, not staged and untracked. Press Space on a file to see the lines that were added and removed. A new file is shown whole. ⌘G or Escape takes you back.

With ⇧⌘P on, the difference stays beside the list while you move through it with the arrow keys.

In a project without git, the switch says **Recent** instead, and lists recent files. Choose **Last Hour** or **Last Day** below it. **Done** takes you back to the folder here, too.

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
3. When the agent is done, press ⌥⌘G to [review what it changed](#review-what-an-agent-changed).

To tell an agent about a file, [let it see your selection](#let-an-agent-see-what-you-selected), or press ⇧⌘C and paste the path. **Edit ▸ Copy As ▸ Path in Project** gives the short one.

⌘Z in FXer undoes only what you did in FXer. To take back what an agent did, use [Review Changes](#review-what-an-agent-changed), the agent or git.

## Review what an agent changed
<!-- find: review, review changes, keep, discard, reject, accept, restore, put back, undo, take back, rewind, checkpoint, snapshot, history, backup, version, agent, ai, claude code, codex, cursor, amp, track, keep track, since you looked, seen, mark as seen -->

You ask an agent for one thing, and it changes twelve files. Were they all meant? Git shows them mixed with your own unfinished work, and leaves out files such as `.env`. **Review Changes** lists only what changed since you last chose Keep, whoever did it. You keep or discard each file. It works with every agent, and without git, too.

1. Press ⌃⌘A in a project to start your agent. FXer tracks the project from then on. That is all there is to set up.
2. When the agent is done, press ⌥⌘G. You see each file that is new, changed or deleted.
3. Turn on the preview with ⇧⌘P, and go through them with ↓. You see the lines that differ.
4. Fine as it is? Press ⇧⌘M, **Keep Change**. The file leaves the list, and returns only when it changes again. **Keep All** takes the whole list at once.
5. Not what you wanted? Right-click it and choose **Discard Change**. That file is again as it was before the agent, and all others stay. A deleted file returns, and a new one goes to the Trash. So does a folder that now stands where the file was, with everything in it. ⌘Z takes that back.

For an agent that you start elsewhere, or a folder that is no project, go there **before** it starts and type “track” in ⌘K. **Track Changes Here** does the same by hand. FXer can’t know what was there earlier.

If you kept something too early, choose **Project ▸ Review Kept Changes Again**. It lists again what you kept last. “3 kept. Review again” above the list does the same.

FXer remembers the state you last kept, and not the steps in between. If an agent changes a file five times before you look, you can go back to the start, but not to the third version. So keep what is good before you ask for the next thing.

Your files are copied inside your Mac only, where no other user can read them. The copies take almost no space at first, because they share it with your files until those change. This includes files with secrets, such as `.env`. **Project ▸ Stop Tracking Changes…** deletes the copies and leaves your files alone. Settings (⌘,) lists all tracked folders, and there you can also turn off that tracking starts with an agent.

This doesn’t replace a backup: the copies are on the same disk as your files.

## Comment on lines for your agent
<!-- find: comment, comments, code review, review, annotate, note, feedback, line, prompt, pull request, agent, ai, claude code, codex, cursor, amp -->

Tell your agent what to change right where you see it, instead of describing the place in words.

1. In any list of [changes](#see-what-changed) (⌘G), turn on the preview with ⇧⌘P.
2. Click a line number, or drag over several. From the keyboard, ⌃⌘C comments on the text you selected, or on the first changed line. Without lines on show, it comments on the whole file.
3. Write what should change, and press Return. A bubble marks the line. Click it to change or delete the comment.
4. When you are through, go to your agent and say “go through my FXer comments”. It fetches them by itself, if you [connected it](#let-an-agent-see-what-you-selected).
   For any other agent, click **Copy Comments** above the list, and paste.
5. When the agent is done, [check the answers](#check-the-answers).

Your agent gets the file and line, the line itself, and what you wrote. FXer sends nothing by itself: the agent has to ask for the comments, or you paste them. If they got lost, let it ask again, or copy them again.

Do you only want to know why something is there? Turn on **Just asking** below your words. The message then tells the agent to answer, and to change nothing.

To say something about a whole file, such as “Remove this”, right-click it and choose **Comment on File…**. This also works for pictures and for deleted files.

You can comment on any text file in the preview, not only on changed ones. For Markdown, choose **Source** above the text first.

## Check the answers
<!-- find: answer, answers, comment, comments, round, follow up, settled, settle, resolve, resolved, ask again, done, code review, review, second look, agent, ai, claude code, codex, cursor, amp -->

Your agent says it is done. Did it do what you asked, and did it change anything else? You don’t have to read everything again to find out.

1. Press ⌃⌘G, or choose **Answers** in the switch above the changes.
2. **Your Comments** lists each comment that your agent got, and what became of its lines: *Changed*, *Changed nearby*, *Not changed*, *Deleted*, or *Back* when something removed is there again. A question says *Question*.
3. Select one with the preview on (⇧⌘P). You see your words, and the lines as they were and as they are now.
4. Fine now? Press ⌃⌘M, **Settle Comment**. Not right yet? Press ⌃⌘R, **Ask Again**, change your words if you like, and give your agent the comments once more.
5. **Also Changed, Without a Comment** lists everything else that changed since your agent got your comments. If something in there was not wanted, right-click it and choose **Discard Change**. The file goes back to how it was at that moment.

FXer compares the files on your disk, and doesn’t ask the agent. So it can tell that lines changed, but not that they are right. That is for you to say, and only you can settle a comment. For everything that is still to review, choose **To Review** in the switch above the list.

Hand over your comments when the agent has stopped. Whatever it still changes after that counts as changed since then. Handing them over keeps nothing: [Review Changes](#review-what-an-agent-changed) lists the same files as before.

This needs a tracked folder. If a project isn’t tracked yet, tracking starts when you hand over your first comments there, unless you turned that off in Settings.

## Let an agent see what you selected
<!-- find: connect, skill, skills, SKILL.md, fxer selection, fxer show, hand over, give files, AGENTS.md, CLAUDE.md, instructions, claude code, codex, cursor, amp, ai, prompt, screenshot -->

Select files in FXer, go to your agent and say “look at what I selected in FXer”. It works with any agent that can run commands on your Mac.

To set it up, open Settings (⌘,) and click **Connect**. Then start your agent anew. FXer adds two things, both outside your projects:

- The [`fxer` command](06-other-apps.md#open-fxer-from-the-terminal), which tells the agent what is selected and what you commented.
- A skill called `fxer` in your home folder, which tells the agent about the command. For Claude Code it is in `~/.claude/skills`, and for Codex, Cursor, Amp, OpenCode, Gemini and others in `~/.agents/skills`.

If Settings shows **Connect** again after an update, click it once more, so that your agents learn what is new. **Remove** takes both away. If you changed the skill yourself, FXer leaves it alone.

The agent then runs `fxer selection` and gets the full path of each selected file. With `fxer review` it reads [your comments](#comment-on-lines-for-your-agent), and with `fxer show report.md` it can bring a file up in FXer for you. Some agents ask you before they run a command for the first time.

An agent that doesn’t know skills can have the same as a text. Choose **Project ▸ Copy Note for Agents**, and paste it into the agent’s own instructions.

For a chat that can’t run commands, select the files, press ⇧⌘C and paste. For a picture of your screen, choose **Edit ▸ Copy Path of Latest Screenshot**, or type “screenshot” in ⌘K.

## The letters beside files
<!-- find: M, A, U, R, D, badge, status, marks, dot, drop, comet, keyhole, question mark, colours, symbols -->

| Mark | Meaning |
| --- | --- |
| M | Changed since the last commit |
| A | Added, and will be part of the next commit |
| U | New, and git doesn’t know it yet |
| R | Renamed |
| D | Deleted. You see these in the list of changes (⌘G) |
| ! | In conflict, and needs your decision |
| Drop of rain, or a small comet or keyhole in another theme | Something inside this folder changed |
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
