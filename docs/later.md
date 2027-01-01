# Later

What we know doesn't work well yet, can happen on an ordinary day, and is too big to mend in passing. This file says what is wrong and why it waits; the order is in the backlog (see `CLAUDE.md`), where each entry has a row.

**Add:** something that a person would meet in daily use, with these four points. **Leave out** what is rare (less than one chance in ten) or extreme: it needs no entry.
**Take out** what is done, and set its row to Done. A real limit that people should know is also in the limits of `features.md`.

## To Review was never tried on files that are only in iCloud

- **What happens:** unknown. By the code, such files are listed, are not downloaded, and can't be discarded.
- **When:** a tracked project in iCloud Drive, or in Documents with “Desktop & Documents Folders” on.
- **How likely:** unlikely for a repository, likely for a folder with texts.
- **Why it waits:** it needs a real iCloud account and a file that macOS took off the disk. No test can make one.

## VoiceOver was never used from beginning to end

- **What happens:** every control has a name, and each name is checked. Whether somebody finds their way with them is not known.
- **When:** for everybody who works with VoiceOver.
- **How likely:** certain for them.
- **Why it waits:** it needs somebody at the Mac, with the sound on.

## Labels under the toolbar's buttons

- **What happens:** the toolbar shows icons only. macOS's own “Icon and Text” is switched off, because it looked like an afterthought. Shelved until it has a design of its own.
- **When:** for people who would rather read what a button does than point at it.
- **How likely:** some.
- **Why it waits:** words under small icons need another height, spacing and set of names, thought through together.

## A faint edge below the toolbar in full screen

- **What happens:** just above the lower edge of the toolbar, the sky is about ten steps of 255 darker than below it.
- **When:** in full screen, in every theme, and only without tabs. 0.10.0 had it as well.
- **How likely:** certain, and hard to see.
- **Why it waits:** only a real full screen has it. `scripts/full-screen-edge.sh` takes one thing away after the other there and says with which the edge goes: about a minute, with the Mac to itself.

## The toolbar's symbols can be missing in a picture

- **What happens:** the symbols on the toolbar's buttons (sidebar, back, forward, up, view) were not in a test picture, `changes.png`. Whether the real window can show that is not known.
- **When:** only while the Mac was very busy: 2 of 100 pictures with 0.11.1, 3 of 100 with the version after it, and none of 25 with either on a quiet Mac.
- **How likely:** unknown for a person. In `scripts/pictures.sh` it shows as a CHANGED picture now and then: take that one again on a quiet Mac.
- **Why it waits:** the cause isn't found. `ToolbarCheck` asks what the buttons do and not whether their symbols were drawn.

## Rows of the storage view can't be dragged

- **What happens:** in the list and the icons a file can be dragged to another folder, to the sidebar or to another app. In the storage view it can't.
- **When:** somebody finds a large film there and wants it on another disk.
- **How likely:** likely, now and then. Copy and paste work instead.
- **Why it waits:** after a move the count has to follow, as it does with the Trash, and so far it only knows that way.

## The storage view notices Put Back in Finder only after ⌘R

- **What happens:** something moved to the Trash in the storage view and put back in Finder has no row and isn't in the numbers, until Refresh, ⌘R. Undo in FXer is followed at once.
- **When:** somebody changes their mind in Finder, and comes back to FXer.
- **How likely:** now and then.
- **Why it waits:** FXer looks whether what it moved is still in the Trash, and can't tell from that whether it was put back or deleted. It has to look at the old place as well.

## The check of the preview's share can fail in a hidden window

- **What happens:** “the preview takes its share of a wide window” failed once in `hidden`. The preview was still 280 points wide in a list and preview of 1,607, where more than 550 are asked for.
- **When:** once, while the storage view was made, in a run in which 12 checks of the header had failed before it. All whole runs since passed.
- **How likely:** unknown. Whether a real window can stay that narrow isn't known either.
- **Why it waits:** the cause isn't found, only a guess: the window had just grown, and its share comes a moment later. When it fails again, look at that moment, and don't run it until it passes.

## Count Them Too can't be taken back in FXer

- **What happens:** once clicked, every later count in Storage includes the folders that macOS asks about. FXer has no switch to leave them out again.
- **When:** somebody clicked it and would rather not have them counted.
- **How likely:** seldom. Taking the permission away in System Settings ▸ Privacy & Security leaves them out as well.
- **Why it waits:** it takes a setting of its own, with its place in the settings window and in the manual.

## A comment on an MR that lost its line is only in the message

- **What happens:** after Fetch Again, a comment whose lines changed, or can't be told apart from others, isn't shown beside the code any more. It still counts, and Copy Comments has it, but nothing in FXer shows which file it is on.
- **When:** the author changed the very lines that somebody commented on.
- **How likely:** likely in a review with more than one round.
- **Why it waits:** it needs a place to show such comments, thought through together with Answers.

## Comments on a branch don't come along when it is checked out

- **What happens:** comments written on a branch from elsewhere stay with that branch. While it is checked out FXer shows the folder's own comments, so the others seem to be gone until another branch is checked out.
- **When:** somebody reviews a branch first, and then switches to it.
- **How likely:** some.
- **Why it waits:** taking them over would hand them to an agent, which is for a person to decide. It needs a question at the right moment.

## Fetching was never tried where signing in fails

- **What happens:** the messages for a missing sign-in and an unknown server go by what git and ssh are known to say. Whether every server says it like that is not known. Neither is how a GitLab of a company's own behaves behind a VPN.
- **When:** the first fetch from such a server.
- **How likely:** some.
- **Why it waits:** it needs accounts and servers that no test has.
