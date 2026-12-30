# Projects

FXer notices when a folder belongs to a __project__: when it has git, or a file such as `package.json`, `Package.swift`, `Cargo.toml`, `go.mod` or `pyproject.toml`.

It reads these files and __never changes them__.

## The project’s name and the project bar
<!-- find: header, title, branch, git, language, ahead, behind, root, project bar, chevron -->

__The name__ beside the toolbar’s arrows says which project you are in:

| It says | You are |
| --- | --- |
| harbor | At the top of the project |
| harbor / src | In a folder of it |
| harbor / … / components | Further down. Point at it to read the whole path |

__Click the name for a menu.__ It takes you to the top folder of the project (⇧⌘↑) and to its [other worktrees](#go-to-another-worktree). At the bottom you see what the project is made with, such as “Made with Node · npm”.

__The slim bar above the files__ is about git:

- It begins with the branch.
- The small arrows count commits: up for those you haven’t pushed, down for those you haven’t pulled, as of the last time git fetched.
- __Click the number of changes to see them.__ Once FXer [tracks the project](#review-what-an-agent-changed), it also says how many files are still to review, such as “5 changes · 3 to review”.
- Without git, it says **Recent files** instead.

FXer __only reads git__. To commit, pull or switch branches, use your terminal or editor.

## The weather behind your files
<!-- find: sky, scenery, clouds, rain, storm, sun, moon, comet, door, meadow, background, theme, colours, appearance, turn off, distracting -->

The picture behind the sidebar and the toolbar __shows how your project is doing__. At first it is a sky:

| Sky | Meaning |
| --- | --- |
| Clear, with the sun out | Nothing to commit |
| Light rain | Some changes are not committed yet |
| Storm | Files are in conflict and need your decision |
| Still, with a few clouds | This folder has no git, or git can’t tell |

In dark mode it is the same weather at night, with the moon out instead of the sun. The project bar says the same in words, such as “All clean”, “3 changes” or “1 conflict”.

__If you want it calmer__, choose **Soft** or **Off** under **View ▸ Scenery**. The colours of the theme stay.

__If you want another picture__, choose a theme under **View ▸ Theme** or in Settings, where you see all three. The colours of the whole app change with it, at once and in every window. The sky is called After the rain, and these are the other two:

| Your project | Before nightfall | Beyond the door |
| --- | --- | --- |
| Nothing to commit | A comet crosses | The door is shut |
| Changes | Clouds and a loose thread | The door stands ajar |
| Conflict | The comet breaks apart | The door is wide open, with a red glow |
| No git | A quiet evening | Only the meadow |

## Go to another worktree
<!-- find: worktrees, checkout, switch branch, change branch, parallel, recent worktrees, all worktrees, agents -->

1. __Click the project’s name__ beside the toolbar’s arrows. The menu lists the other worktrees, each with its branch and its number of changes, and ticks the one you are in.
2. Pick one. FXer goes to __the same folder there__, or to the closest one that exists.

__This is safe while an agent works in one of them__: nothing is checked out and no file changes.

A worktree without a branch shows its folder. Point at one to see where it is. Those that a tool or an AI agent makes appear by themselves.

__With more than five__, you see the ones used last. For the rest:

1. Choose **All 38 Worktrees…** (with your own number), or **Project ▸ Go to Another Worktree…**
2. Type a part of a branch or a folder.
3. Move with the arrow keys, and press Return. Escape closes the list.

Used last means when you last opened a folder of it in FXer, or when git last wrote something down about it, such as a commit or a checkout, whichever is later. Editing a file alone doesn’t count.

## See what changed
<!-- find: git status, diff, staged, untracked, review, compare, modified, commit -->

__Press ⌘G__, or click the number of changes above the files. ⌘G or Escape takes you back.

A switch at the top chooses what you see, and the line below it says what that is:

| Switch | What it lists |
| --- | --- |
| **Not Committed** | Everything since your last commit: your own work and your agent’s |
| **To Review** | What changed since you last chose Keep, whoever did it. [More on this](#review-what-an-agent-changed) |
| **Answers** | What became of the comments your agent got. It is there once you have [commented](#comment-on-lines-for-your-agent) |
| **Branch** | What a whole branch would change. [More on this](#review-a-branch) |

So __a commit empties the first list__, and __only **Keep Change** empties the second__. ⌘G opens the one of these two that you used last, or the other when that one is empty. It never begins with **Branch**.

__To see the lines that differ:__

- Press Space on a file. You see the lines that were added and removed. A new file is shown whole, with every line as added.
- With ⇧⌘P on, the difference stays beside the list while you move through it with the arrow keys.
- For more room, press ⌘E, [**Focused Layout**](#give-the-code-more-room).

In **Not Committed**, the files are in groups: conflicts, staged, not staged and untracked.

__Without git__, the switch says **Recent** instead, and lists recent files. Choose **Last Hour** or **Last Day** below it. **Done** takes you back to the folder here, too.

## Review a branch
<!-- find: branch, branches, target, base, merge, merge base, pull request, before a pull request, compare branches, remote, origin, commits, git log, diff main -->

See __everything a branch would change__ in the one it goes into, before you ask anybody to merge it.

1. Press ⌘G to see what changed, and click **Branch** in the switch.
2. You see the branch you are on, and __each file its commits change__. The letter says what happened to it, and **Lines** how much.
3. Select a file and turn on the preview with ⇧⌘P. ⌘E for [Focused Layout](#give-the-code-more-room) gives it more room.

__The line above the list__ has two names, such as `fix/tide` into `origin/main`. Click one to choose another:

| Name | What it is |
| --- | --- |
| The first | The branch to look at. **Project ▸ Review a Branch or MR…** opens the same list |
| The second | The target, where it would go. FXer begins with the main branch of the remote. **Project ▸ Choose Target Branch…** does the same |

- __Type a part of the name__, or of who wrote the last commit. Return takes the chosen row.
- FXer __remembers the target__ you choose for a branch.
- Branches of a remote are __as you last fetched them__. The bottom of the list says when that was.
- You __stay on your own branch__, whichever one you look at.

__What isn’t committed is left out.__ The line above the list says how many files that is. **Not Committed** has them.

__Comments__ on the branch you are on are the folder’s own, as in the other lists, so your agent gets them. On any other branch they [stay with that branch](#review-an-mr-or-pr).

__You only look here.__ These are commits, so there is no Keep, Discard, Rename or Move to Trash. If the branch isn’t the one you are on, its files don’t open either: your folder has other versions of them.

## Review an MR or PR
<!-- find: merge request, pull request, mr, pr, github, gitlab, fetch, download, number, link, url, somebody else, colleague, code review, internet, online, sign in, ssh, credentials, host key -->

See what somebody else’s merge request or pull request would change, __without leaving your branch__.

1. Choose **Project ▸ Review a Branch or MR…**
2. __Type its number, or paste its link__ from GitHub or GitLab.
3. Press Return on **Fetch and review**. Git gets it from the server, and its files come up as in any [branch](#review-a-branch).

- **Fetch Again** beside the names gets the latest version. In the list of branches ⌘R does, for the row that is chosen.
- FXer begins with the main branch as its target. If it goes into another one, __click the second name__ and choose that.
- **Stop** ends the fetching. Nothing is changed by that.

__To comment__, click a line’s number, as in any list of changes. **Copy Comments** takes them along as one message that begins with the MR and its author.

- __FXer posts nothing.__ You paste the message where it belongs.
- They stay after copying. **Remove…** takes them all away, and asks first. By themselves they go 30 days after you last copied them.
- __Your agent doesn’t get them__ with `fxer review`, and the message tells it to change nothing in your folder.
- After **Fetch Again**, a comment is shown only where its lines are certain. The message has all of them.

The same holds for a [branch](#review-a-branch) that isn’t the one you are on.

__Your project stays as it is.__ What was fetched is in a folder of FXer’s own, and your repository gets no branch and no commit from it. It goes by itself when you haven’t opened it for 30 days.

__Git signs in as it does in your terminal__, by ssh or with the password it has saved. FXer never asks for one. When that isn’t enough, FXer shows a command that says more.

> FXer goes online for this __only when you ask__: by **Fetch and review**, by **Fetch Again**, or by ⌘R in that list. Nothing is sent to the server but the request itself.

## Give the code more room
<!-- find: focus, focused, focused layout, full width, wide, bigger, larger, expand, maximize, zoom, pop out, side by side, code review, distraction, hide sidebar -->

__Press ⌘E__ in any list of changes, or click the arrows at the right end above the code. That is **Focused Layout**: the code gets nearly all of the window.

- The sidebar hides, and the list becomes a narrow column of file names.
- The names of the [lists](#see-what-changed) are above it. Click one, or go from one to the next with ← and → while the keyboard is on them. **More** has those without room.
- The arrow keys still go from file to file. **Keep**, **Keep All** and **Copy Comments** are below the list.
- The × above the list does what **Done** does.
- The small arrows that [discard one change](#discard-only-some-lines) are there, too.
- To make the list wider, drag the line between it and the code. Double-click the line to go back.

__To leave it__, press Escape. ⌘E for **Focused Layout** and the same button do that, too. Everything is as it was before. A second Escape takes you back to the folder.

It also works with the preview off, and ends by itself when you leave the list of changes.

## Start an AI agent
<!-- find: claude code, codex, cursor, amp, gemini, grok, copilot, opencode, aider, ai, agent, assistant, open agent, add agent -->

__Press ⌃⌘A__ (Control, Command and A). Your agent starts in your terminal, in the selected folder or in the one you are in.

- __Which agent?__ FXer finds the agents on your Mac and uses the one you used last. If that one can’t be found, it uses another until it is back, and Settings says so.
- __To pick another__, choose **File ▸ Open In Agent**, or right-click a folder.
- __If yours isn’t listed__, open Settings (⌘,) and click **Add Your Own…** Give it a name and the command you would type in a terminal.

__FXer never switches off the questions an agent asks before it acts.__ It also refuses options of your own agent that it knows switch them off.

Some agents, such as Amp and OpenCode, act without asking unless their own settings say otherwise. FXer tells you so before you start one of these for the first time.

__If your agent doesn’t start by itself__, paste the command. A few terminals, such as Warp, can’t be handed one, and the same goes if your shell is not zsh or bash. Then FXer opens the folder in your terminal and copies the command for you.

## Work next to an AI agent
<!-- find: claude code, codex, cursor, amp, ai, agent, review, watch, assistant -->

FXer __works with any agent__, because it watches the files and not the tool.

1. Go to the project and press ⌃⌘A to __start your agent__ there.
2. __Keep FXer open next to it.__ New and changed files appear by themselves. If the project has git, a letter says what happened to them.
3. When the agent is done, press ⌥⌘G to [review what it changed](#review-what-an-agent-changed).

__To tell an agent about a file__, [let it see your selection](#let-an-agent-see-what-you-selected), or press ⇧⌘C and paste the path. **Edit ▸ Copy As ▸ Path in Project** gives the short one.

__To take back what an agent did__, use [Review Changes](#review-what-an-agent-changed), the agent or git. ⌘Z in FXer undoes only what you did in FXer.

## Review what an agent changed
<!-- find: review, review changes, keep, discard, reject, accept, restore, put back, undo, take back, rewind, checkpoint, snapshot, history, backup, version, agent, ai, claude code, codex, cursor, amp, track, keep track, since you looked, seen, mark as seen -->

You ask an agent for one thing, and it changes twelve files. Were they all meant?

**Review Changes** lists __only what changed__ since you last chose Keep, whoever did it. You keep or discard each file. Git shows them mixed with your own unfinished work, and leaves out files such as `.env`.

It works with every agent, and without git, too.

1. __Start your agent__ in a project with ⌃⌘A. FXer tracks the project from then on. That is all there is to set up.
2. When the agent is done, press ⌥⌘G, **Review Changes**. You see each file that is new, changed or deleted.
3. Turn on the preview with ⇧⌘P, or give the code nearly all of the window with ⌘E, [Focused Layout](#give-the-code-more-room). Go through the files with ↓. You see the lines that differ.
4. __Fine as it is?__ Press ⇧⌘M, **Keep Change**. The file leaves the list, and returns only when it changes again. **Keep All** takes the whole list at once.
5. __Not what you wanted?__ Right-click it and choose **Discard Change**. That file is again as it was before the agent, and all others stay. ⌘Z takes that back.
6. __Only part of it is wrong?__ [Discard only those lines](#discard-only-some-lines).

__When you discard:__

- A deleted file returns.
- A new file goes to the Trash.
- So does a folder that now stands where the file was, with everything in it.

__If you start your agent elsewhere__, or the folder is no project, go there __before__ it starts and type “track” in ⌘K. **Track Changes Here** does the same by hand. FXer can’t know what was there earlier.

__If you kept something too early__, choose **Project ▸ Review Kept Changes Again**. It lists again what you kept last. “3 kept. Review again” above the list does the same.

> __Keep what is good before you ask for the next thing.__ FXer remembers the state you last kept, and not the steps in between. If an agent changes a file five times before you look, you can go back to the start, but not to the third version.

__About the copies FXer keeps for this:__

- They stay __inside your Mac only__, where no other user can read them. This includes files with secrets, such as `.env`.
- They take almost no space at first, because they share it with your files until those change.
- **Project ▸ Stop Tracking Changes…** deletes the copies and leaves your files alone.
- __If a tracked folder is gone for 30 days__, its copies go, too. Settings shows the day. A folder on a disk that isn’t connected doesn’t count as gone.
- Settings (⌘,) lists all tracked folders. There you can also turn off that tracking starts with an agent.
- __They don’t replace a backup__: they are on the same disk as your files.

## Discard only some lines
<!-- find: discard, reject, revert, undo, take back, hunk, chunk, line, lines, partial, arrow, restore, put back, agent, ai -->

Most of a file is fine, and one change in it isn’t. __Take back that one__, and keep the rest.

1. In any list of [changes](#see-what-changed) (⌘G), select the file and turn on the preview with ⇧⌘P. [Focused Layout](#give-the-code-more-room), ⌘E, gives it more room.
2. __Click the small arrow__ at the right end of a change. Those lines are again as they were.
3. __Changed your mind?__ Click **Undo** below the lines, or press ⌘Z.

__For only some lines of a change__, drag over their numbers and click **Discard Lines** in the bubble. You can also select them in the text and choose **Project ▸ Discard Selected Lines**.

A changed line counts twice: once as it was, and once as it is. __Mark both__ to put it back. With only the new one, the line goes.

__What the lines go back to:__

| In | They are again as |
| --- | --- |
| **To Review** | You last kept them |
| **Answers** | They were when your agent got your comments |
| **Not Committed** | Git has them: staged if you staged the file, else from the last commit |

- __Files you staged have no arrows__, because FXer never changes them in git.
- __If the file changes while you look__, FXer discards nothing and shows you the new lines first.
- The file as it was goes to the Trash.

## Comment on lines for your agent
<!-- find: comment, comments, code review, review, annotate, note, feedback, line, prompt, pull request, agent, ai, claude code, codex, cursor, amp -->

Tell your agent what to change __right where you see it__, instead of describing the place in words.

1. In any list of [changes](#see-what-changed) (⌘G), turn on the preview with ⇧⌘P.
2. __Click a line number__, or drag over several.
3. __Write what should change__, and press Return. A bubble marks the line. Click it to change or delete the comment.
4. When you are through, go to your agent and __say “go through my FXer comments”__. It fetches them by itself, if you [connected it](#let-an-agent-see-what-you-selected). For any other agent, click **Copy Comments** above the list, and paste.
5. When the agent is done, [check the answers](#check-the-answers).

__Other ways to comment:__

- __From the keyboard__, ⌃⌘C comments on the text you selected, or on the first changed line. Without lines on show, it comments on the whole file.
- __On a whole file__, such as “Remove this”: right-click it and choose **Comment on File…** This also works for pictures and for deleted files.
- __Only to ask__ why something is there: turn on **Just asking** below your words. The message then tells the agent to answer, and to change nothing.
- __On a new file:__ click its line numbers, as in a changed one. New Markdown begins with its lines there, and **Read** above the text makes it a page.
- __On files that didn’t change:__ any text file in the preview takes comments. For Markdown in a folder, choose **Source** above the text first.

__What your agent gets:__ the file and line, the line itself, what you wrote, and the branch you wrote it on. FXer sends nothing by itself: the agent has to ask for the comments, or you paste them.

If they got lost, let it ask again, or copy them again.

__Several agents at once?__ Each repository and each [worktree](#go-to-another-worktree) has comments of its own. An agent gets only those of the folder it works in, also when its worktree is inside the repository’s folder. Two agents in the same folder share its comments.

## Check the answers
<!-- find: answer, answers, comment, comments, round, follow up, settled, settle, settle all, resolve, resolved, done, code review, review, second look, agent, ai, claude code, codex, cursor, amp -->

Your agent says it is done. __Did it do what you asked, and did it change anything else?__ You don’t have to read everything again to find out.

1. __Press ⌃⌘G__, or choose **Answers** in the switch above the changes.
2. **Your Comments** lists each comment that your agent got, and what became of its lines. The number before it is the one that your agent has.
3. Select one with the preview on (⇧⌘P). You see your words, and the lines as they were and as they are now. If your agent is [connected](#let-an-agent-see-what-you-selected), __its own answer__ stands between them.
4. __Fine now?__ Press ⌃⌘M, **Settle Comment**.
5. __Not right yet?__ Press ⌃⌘R, and [reply to your agent](#reply-to-your-agent).
6. **Also Changed, Without a Comment** lists everything else that changed since your agent got your comments. If something in there was not wanted, right-click it and choose **Discard Change**. The file goes back to how it was at that moment.

| Beside a comment | Its lines |
| --- | --- |
| *Changed* | Are different now |
| *Changed nearby* | Are the same, but something close to them changed |
| *Not changed* | Are the same |
| *Deleted* | Are gone |
| *Back* | Were removed, and are there again |
| *Question* | Are the same, and you were only asking |
| *Answered* | The same, and your agent’s answer is there to read |
| *Waiting* | Not compared yet: your agent doesn’t have your reply |

__FXer can tell that lines changed, but not that they are right.__ It compares the files on your disk, whatever the agent says about them. That is for you to judge, and only you can settle a comment.

Good to know:

- __Fine with most of them?__ **Settle All** settles every comment that was answered or whose lines changed. It asks first. Comments with a reply that waits stay.
- __Hand over your comments when the agent has stopped.__ Whatever it still changes after that counts as changed since then.
- Handing them over keeps nothing. For everything that is still to review, choose **To Review** in the switch: it [lists the same files](#review-what-an-agent-changed) as before.
- This needs a tracked folder. If a project isn’t tracked yet, tracking starts when you hand over your first comments there, unless you turned that off in Settings.

## Reply to your agent
<!-- find: reply, answer back, ask again, conversation, chat, talk, back and forth, discussion, thread, history, message, messages, follow up, comment, comments, old comments, delete comments, agent, ai, claude code, codex, cursor, amp -->

Each comment is a small conversation. __Reply until it is right__, and your agent gets all that was said before.

1. In [Check the Answers](#check-the-answers) (⌃⌘G), select the comment.
2. __Press ⌃⌘R__, or click **Reply…** above the file.
3. __Write, and press Return.__ Option-Return starts a new line, and Escape leaves everything as it was.
4. Go to your agent and __say “go through my FXer comments”__ again.

The newest reply and its answer are always in view. Click **3 earlier messages** for what was said before.

- __While you write__, you can click in the code to look something up. Your words are saved when you choose another comment or go to another window.
- __Changed your mind?__ Until your agent has the reply, **Edit Reply…** changes it, and **Delete Reply** in there takes it back.
- __What an answer can show:__ lists, bold words, and code that scrolls sideways. Links and pictures stay plain text, so nothing in an answer can open or load anything.

__How long conversations stay:__

| When | What happens |
| --- | --- |
| You settle a comment | It goes at once, with all that was said |
| Nobody said anything for 30 days | It goes by itself. In the last week it tells you the day, and **Keep** gives it another 30 days |
| Your agent never got it | It stays until you delete it |
| The folder is gone for 30 days | Its comments go. A folder on a disk that isn’t connected doesn’t count as gone |

They are kept on this Mac only, outside your project, where no other account can read them. Your files are never touched.

## Let an agent see what you selected
<!-- find: connect, skill, skills, SKILL.md, fxer selection, fxer show, hand over, give files, AGENTS.md, CLAUDE.md, instructions, claude code, codex, cursor, amp, ai, prompt, screenshot -->

Select files in FXer, go to your agent and __say “look at what I selected in FXer”__. It works with any agent that can run commands on your Mac.

__To set it up:__

1. Open Settings (⌘,) and click **Connect**.
2. Start your agent anew.

If Settings shows **Connect** again after an update, click it once more, so that your agents learn what is new.

__What your agent can do then:__

| It runs | To |
| --- | --- |
| `fxer selection` | Get the full path of each selected file |
| `fxer review` | Read [your comments](#comment-on-lines-for-your-agent) |
| `fxer answer 2 'Rounds up now.'` | Tell you in [Check the Answers](#check-the-answers) what it did about your comment 2 |
| `fxer show report.md` | Bring a file up in FXer for you |
| `fxer manual rename` | Look something up in this manual, when you [ask how FXer works](01-start.md#ask-fxer-how-to-do-something) |

Some agents ask you before they run a command for the first time.

__What FXer adds__, both outside your projects:

- The [`fxer` command](06-other-apps.md#open-fxer-from-the-terminal), which tells the agent what is selected and what you commented.
- A skill called `fxer` in your home folder, which tells the agent about the command. For Claude Code it is in `~/.claude/skills`, and for Codex, Cursor, Amp, OpenCode, Gemini and others in `~/.agents/skills`.

**Remove** takes both away. If you changed the skill yourself, FXer leaves it alone.

__If your agent can’t do that:__

- __It doesn’t know skills:__ choose **Project ▸ Copy Note for Agents**, and paste it into the agent’s own instructions. It is the same as a text.
- __It can’t run commands__, as in a chat: select the files, press ⇧⌘C and paste the path.
- __It should see your screen:__ choose **Edit ▸ Copy Path of Latest Screenshot**, or type “screenshot” in ⌘K.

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

In a folder full of projects, __each project has a small badge for its main language__, such as JS, Py or Rs. **JS +1** means there is one more. Point at the badge to read them all.

## Run a project’s commands
<!-- find: npm, scripts, make, just, cargo, test, build, start, dev server, terminal -->

1. __Press ⌥⌘R__, or click **Run** in the project bar.
2. You see the project’s own commands, such as the scripts in `package.json` or the targets in a Makefile, exactly as they will run.
3. Pick one, and it starts in your terminal.

__Nothing in a project ever runs by itself.__

__If it doesn’t start in your terminal__, paste the command. A few terminals, such as Warp, can’t be handed one, and the same goes if your shell is not zsh or bash. Then FXer opens the folder in your terminal and copies the command for you.

## node_modules and other generated folders
<!-- find: quiet folders, dist, build, target, .venv, hide, fold, clean up, free space, disk space -->

Folders that tools make, such as `node_modules`, `dist` or `.venv`, are __folded into one quiet row__ at the end of the list, with their size.

- __To unfold it__, click that row, or press → on it.
- __To turn this off__, use **View ▸ Quiet Folders in Projects**.

__To free up space__, choose **Project ▸ Move Generated Folders to Trash…**

- FXer lists those of the folder you are in, with their sizes, and warns you if git tracks anything in them.
- Installing or building makes them again, and ⌘Z brings them back.
