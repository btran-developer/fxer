# Later

What we know doesn't work well yet, can happen on an ordinary day, and is too big to mend in passing. This file says what is wrong and why it waits; the order is in the backlog (see `CLAUDE.md`), where each entry has a row.

**Add:** something that a person would meet in daily use, with these four points. **Leave out** what is rare (less than one chance in ten) or extreme: it needs no entry.
**Take out** what is done, and set its row to Done. A real limit that people should know is also in the limits of `features.md`.

## A window with places and preview doesn't fit half a small screen

- **What happens:** with the sidebar and the preview both open, the window can't get narrower than 891 points. macOS's tiling then lets it hang over its half.
- **When:** FXer beside an editor on a 13-inch MacBook, with the preview on.
- **How likely:** common for people who tile their windows.
- **Why it waits:** something has to go by itself, and come back. Which one, and what a person who opened it thinks of that, wants trying out.

## The preview beside the list forgets the width that somebody chose

- **What happens:** a dragged width holds for this window only. A new window or tab starts with its share of the width again. The preview in columns does remember.
- **When:** after dragging it and opening another window.
- **How likely:** likely, and a small nuisance.
- **Why it waits:** one width can't be right for a small and a full-screen window. It has to be kept as a share, together with that of the columns.

## The footer counts a file twice

- **What happens:** in Not Committed, a file that is staged and changed again afterwards is in two sections, and the footer counts rows: “2,403 items” where the bar says 2,402 changes.
- **When:** staging, then going on with the same file.
- **How likely:** often for people who stage by hand.
- **Why it waits:** the footer counts rows everywhere, also for what is selected. It needs its own words in this list.

## Review Changes was never tried on files that are only in iCloud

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
- **Why it waits:** only a real full screen has it. `ToolbarCheck` prints the colours around the edge, which should tell where it comes from.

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
