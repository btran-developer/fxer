# FXer

Native macOS file manager. Swift 6, SwiftPM, macOS 26 or later, no Xcode project. One third-party dependency: Sparkle, for updates, reached only from `Updates.swift`. Besides updates FXer goes online only when somebody asks to fetch a merge request, by `OnlineGit`.

**Before you change anything, read "Always" in `docs/lessons.md` and its section for what you will touch.** It lists what already went wrong here and why.
Known things to mend later are described in `docs/later.md`; their order is in the backlog, see below. An edge case that can happen in daily use is mended now or goes there; one with less than one chance in ten, or an extreme one, is left alone.
After a surprise, a fault found by a person, or a second try at the same thing, add it there in the same branch.

## One place for versions in progress

- Work on a branch in a folder of its own: `scripts/version.sh new BRANCH` makes it in `~/dev/fxer-versions`, named after the branch, and prints where. `list` shows all of them and what is unsaved, unpushed or not in main.
- Never clone FXer again, and never put a version in `/private/tmp`, in a scratch folder or beside `~/dev/fxer`. That folder stays on main, with the app in daily use.
- When the branch is merged, run `scripts/version.sh done BRANCH` from `~/dev/fxer`. It moves the folder to the Trash, and refuses while anything in it could be lost or somebody is at work there. Never remove a version in another way.

## The backlog

- Features, ideas, bugs and upkeep are in one sheet, [FXer backlog](https://claude.ai/artifact/7YvJY4tjj3o4r8Hhd1Lp4j). FXer's owner puts it in order and writes in "Your notes", so read it again before you go by it, and take work from the top.
  It says what comes first. It is no go-ahead for using the screen, installing, merging or releasing.
- An item keeps its number for good, and a new one gets the next free number. Whoever starts one sets it to `Now`, and whoever released it sets it to `Done`. Leave the rest of the order to the owner.
- Write there what an owner who doesn't read code can judge: what it means for them. A fault's details stay in `docs/later.md`. A new entry there gets a row in the sheet, and a mended one goes from the file and is `Done` in the sheet.
- If you can't reach the sheet, say in your report what belongs in it.

## Commits and pull requests

By [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/). Older commits stay as they are, and nobody rewrites a branch for this.

    fix(preview): remember the width that somebody chose

    Why, and what a reader of the change should know.

    Backlog: 7

- `type(scope): what it does`, in small letters, as an order ("add", not "added"), without a full stop, 72 letters at most. Everything else goes into the body.
- **Types:** `feat` something new for the person, `fix` a fault that a person could meet, `perf` faster, `refactor` nothing changes for the person, `test` only checks, `docs` manual, features or notes, `build` scripts and packaging, `ci` GitHub's checks, `chore` the rest.
  A feature with its manual page and its checks is one `feat`.
- **Scope** is optional: one word for the part, such as `list`, `columns`, `icons`, `preview`, `storage`, `git`, `review`, `agents`, `search`, `sidebar`, `toolbar`, `themes`, `files`, `settings`.
- `!` before the colon marks what takes something away or changes a habit, such as another shortcut: `feat(review)!: open all changes with ⌘G`. The body says what people do instead.
- `Backlog: 7` at the end names the item, if there is one. Never write `[skip ci]`: GitHub then waits for checks that never begin, and the pull request can't be merged.
- A pull request's title has the same form, and so does the first line of the commit that merges it. Bringing main or another branch into yours keeps git's own "Merge …".
- A pull request that changes what somebody sees shows a picture of before and one of after, taken of the same thing: `scripts/pictures.sh` makes such pairs, `scripts/snapshot.sh` single ones. The page “What changed” has only the scenes of `pictures.sh`, so what those don't show still needs its own pair.
- A release is `chore(release): 0.12.0`. Its pull request stays a draft until nothing more is meant to change. `scripts/ship.sh` opens one by itself when the number is still the old one. A `feat` in it raises the middle number, and only `fix` and the like the last one.

## Names of branches

    feat/storage-view    fix/toolbar-divider    docs/manual-easy-to-scan    chore/release-0.12.0

- `type/short-name`: a type from the list above, a slash, and two to four words that say what the branch is about, in small letters with hyphens. No thread id, no person's or agent's name.
- One branch for each piece of work, made with `scripts/version.sh new fix/toolbar-divider`. Its folder is `fix-toolbar-divider`. Branches from before this rule keep their names.
- **From a session on the Mac:** it works on the properly named branch too, and pushes that. Some of these sessions may push only to a `claude/project-thread-…` branch of their own. Then that one is only a way to GitHub:
  the session says which commit it pushed, and the cloud thread that sent it brings the commit to the real branch at once, with
  `git fetch origin claude/project-thread-ID && git push origin FETCH_HEAD:refs/heads/fix/toolbar-divider`.
  Git refuses that if the real branch has something else by now: then merge, and never force it. A pull request always comes from the real branch.
- **After merging** the branch goes, and so does a temporary one once `git merge-base --is-ancestor` says that all of it is in main. Claude Code's own proxy keeps cloud threads from deleting branches (403), so don't try another way:
  name what can go in the last report, and the repository's owner deletes it on GitHub's page of branches. `scripts/version.sh done` puts only the folder on the Mac away.

## Commands

- `scripts/build.sh [--debug] [--open]`, `scripts/test.sh`, `scripts/ui-test.sh`, `scripts/bench.sh`
- `scripts/check.sh` runs every check, and fails when one makes fewer checks than `scripts/checks.txt` says. `--without-screen` leaves out what needs the Mac to itself;
  names of steps run only those. A step that passed counts for exactly that version, whenever it ran, and `--left` runs the rest: so the Mac's owner is needed only for `screen` and `edges-on-screen`. A new kind of check becomes a step there, and `--accept` notes new numbers. GitHub runs `unit`, `manual` and `hidden` for every pull request, drafts too, and again for each push to it, on a Mac of its own with an older Swift. Merge only when that run is green.
  When GitHub has no Mac free, `restart-checks.yml` starts the run again by itself, four times at most. Never start a run again that failed for another reason.
- `scripts/release.sh` builds the app to install into `.build-release/staged-VERSION`, only from what passed all of `scripts/check.sh` unchanged. Never build into `build/`: that app is in daily use.
- `scripts/install.sh VERSION` installs that, only when its owner says so, and refuses while FXer is open. The app that was there stays as the one backup, `.build-release/previous-VERSION.app` in the main folder,
  and older backups and staged builds go to the Trash. Then tag the commit `vVERSION`. Never install by hand.
- `scripts/ship.sh` is the one command for a version that other people get: it raises the number by a pull request, and once that is merged runs the checks, builds through `scripts/release.sh`, and saves a draft on GitHub. Nothing pushes to main. It publishes only after a yes: `docs/release.md`.
  Never run `--publish` without the owner's own yes for that version. What is about FXer alone is in `scripts/ship.conf`, so that Beaky and Puddle can use the same script.
- With `FXER_UNSEEN=1` a debug or tools build shows none of its windows, so checks and flat pictures don't disturb anybody at the Mac. `check.sh` sets it.
- `scripts/pictures.sh [REF]` takes the same pictures with the last release and with this version. Look at every CHANGED one before a release: each must be something you meant.
- **Each pull request gets a page, “What changed”**, by `.github/workflows/what-changed.yml` and `scripts/what-changed.py`: pictures that differ from main, tests added, edited or removed, GitHub's checks and the risky places, all for exactly that version.
  A comment leads to it, and FXer's owner reads it before a merge. So read the comment first, or the page where you can open it, and explain in the pull request whatever is there and wasn't asked for. Its words for a picture are in `scripts/pictures.txt`: a new scene needs a line there.
  A new place where a fault would cost much goes into `RISKS`.
- `scripts/ui-test.sh --without-keyboard` runs the checks of `SelfTestNewer.swift` in a window that is never shown, also while the Mac is locked.
- Use the scripts, not bare `swift build`: with only the Command Line Tools, SwiftPM's default build system
  fails, Swift Testing is off the search path, and the SDK must be pinned to macOS 26.
- Look at the app without screen recording: `scripts/snapshot.sh out.png --folder DIR [--dark] [--select NAME] [--hidden] [--real]`.
  See `DevTools.swift` for the others, such as `--soak`. An unknown option is refused, so that no test starts with the real preferences.
  Glass surfaces are painted flat there, because only the window server can draw them. `--real` asks it for our own window; the Mac must not be locked.
- **After changing `fxer review`, comments, Answers or the words for agents** (`AgentSkill`), and before a release: `scripts/build.sh --debug --out .build-agent`, then `node ../agent-test-runner/run.ts scenarios/review-comments`, with the path as it is
  from your folder. A real Claude Code works through four made-up comments, one with a reply to an earlier answer, three times, and FXer (`ReviewStage.swift`, unseen) says what became of each. It uses about $1 of the plan at most for each run. Never beside `check.sh` or a test of Puddle or Beaky.
  `scenarios/ask-manual` asks it a question about FXer instead, which it should look up with `fxer manual`. Run that one after changing `AgentSkill` or `fxer manual`; `scenarios/fxer-commands.js` reads for both which commands were run.
  Put the result in the pull request, such as "review comments: 3 of 3". The runner isn't public. A change to it is agreed with Puddle first, whose scenarios use it too.
- `scripts/sky-check.sh`: weather, scenery setting and contrast on the actual picture. Needs no keyboard.

## Layout

- `Sources/FXCore`: listing, order, paths, history, watching. No UI imports. Tested in `Tests/FXCoreTests`.
- `Sources/FXCore/Operations`: everything that changes files. `FileOperations` performs and reverts,
  `TreeCopy` copies to a temporary name, `Disk` holds the system calls, `Trash` is swappable for tests.
  `Compression` and `Extraction` run macOS's `tar` through `ToolRun`; `ArchiveFormat` recognises an archive by its bytes.
- `Sources/FXCore/Info`: what Get Info shows: `ItemInfo` (at once), `FolderContents` (counted), `Checksum` (on request). `Preview/Thumbnails` is for the icon view.
- `Sources/FXCore/Storage`: what takes up the room, by `design/storage/README.md`. `StorageCounter` counts with `StorageFolder` (`getattrlistbulk`), `StorageRules` says the kind on the way down, `StoragePlaces` has every place known by its path
  and the one list of what is never opened. `StorageCount` is the result, which a view only shows; it also follows Move to Trash without a new count. `StorageLayout` (tested) says what gives way in a narrow window.
- `StorageView` in the app shows a count: `StorageBar`, `StorageRows`. It counts nothing and says by closures what somebody does. `StorageCheck` has its pictures (`FXer --storage out.png --state tools`) and checks (`--storage-check`), with made-up counts.
- `StoragePlace` is its turn in the window (⌘4): it counts, keeps the counts of where a tab has been, and follows the ledger of Undo. `Storing` has the window's actions. While it shows, the list behind it has no rows, so that no action can reach a hidden selection: always ask `list.selectedItems`.
  It is never what a window, tab or restored session begins with. `SelfTestStorage` checks it in a window. With `Settings.isEphemeral` it never counts the real home or a folder around it.
- `Sources/FXCore/Launch/Agent.swift`: coding agents as plain data, found by looking and never by starting them; `LoginPath` asks the login shell for its PATH.
  `Choice`: what somebody chose and what is used while that is missing. Only a person's pick changes the first.
- `Sources/FXCore/Search`: `FuzzyIndex` (ranking), `TreeWalker` (skips generated folders), `PaletteSearch` (all of ⌘K), `SubfolderSearch` (⌘F).
- `Sources/FXCore/Projects`: `ProjectInfo` (what a folder belongs to, from marker files), `RunCommand`, `QuietFolders` (generated folders need evidence).
- `Sources/FXCore/Keeping`: To Review, called Since You Looked until 0.7 and Review Changes until 0.13. `KeptCopies` holds one folder as it was last seen, in copy-on-write copies, and finds changes by comparing;
  `KeptFolders` says which folders are kept, and since when one is gone (`FolderPresence`, also for comments: in doubt nothing goes). After 30 days its copies go with the daily look. `Looking` in the app shares them between tabs. `Reviewing` is the window's part. Only two moments count, the start and when a change is kept (`markSeen`), so nothing depends on noticing a change in time.
- `Sources/FXCore/Review`: comments and the one message made of them, for any agent. `Answer` finds what became of each by comparing files: that is never stored, and only a person settles a comment. Each comment is a conversation (`ReviewComment.talk`): its first text and its number never change, `reply` waits until the next round, and `prompt` gives an agent all of it.
  `CommentStore` has one file for each folder, and 0.13.0's preferences are moved there once. A comment that an agent got goes when it is settled, 30 days after its last message, or when its folder was gone for 30 days: `Comments.tidy` looks once a day, and never takes one that is on show.
  `AnswerText` reads what an agent wrote: bold, code and lists, and nothing that can be clicked, loaded or run. Don't widen that.
  Copying comments begins a round in `KeptCopies`: a second moment to compare with, which only holds what differs from the first and never counts as Keep Change. `Answers` in the app is the window's part. `Comments` in the app keeps them, and writes on a queue of its own; `AnswerCard` shows one with `ConversationView` and takes a reply in `ReplyField`, or `CommentEditor` does without a preview. `PreviewView` and the numbers of `CodeView` take them.
- `Sources/FXCore/Preview`: languages, `Highlighter`, `PreviewText`, and `SameLine`, which finds the line somebody reads again after the text changed. Shown by `PreviewView`, `CodeView` and `Markdown` in the app; no web views.
- `Sources/FXCore/Git`: `Git` runs git; `GitStatus`, `GitDiff`, `GitHubLink`, `LastCommit`, `Worktree` (read from git's files, without git). `Repository` in the app watches one and shares its status between tabs. `Sources/FXCore/Launch`: how each editor and terminal is started.
  `Branches` lists them and says what a branch usually goes into; `BranchChanges` is what a branch changes there, by its commits. `BranchFile` reads a file from git and not from the folder: ask `FileItem.isAway` before anything touches a path.
- `Sources/FXCore/Git/Fetching`: the only way online besides updates. `OnlineGit` runs git for `ReviewStore`, and that only when somebody chose Fetch and Review or Fetch Again. It works in a bare repository of FXer's own, never in the project's, so it reads
  nothing of what the project's config says; `RemoteSettings` hands on only what is set for this person or this Mac. `RemoteAddress` takes https and ssh, nothing else. `FetchProblem` never shows what git said, because an address can hold a password.
  Tests and pictures use folders as servers (`PretendServers`), which is not compiled into a release.
- `BranchLook` in the app is the branch or merge request that a tab looks at, `BranchLine` its two names, `BranchList` the panel to choose one, `BranchReviewing` the window's actions. `SearchPanel` is what `BranchList` and `WorktreeList` have in common.
  Comments on what isn't in the folder go by `AwaySubject`, never by a folder, so that no agent gets them; `ShownLines` says where a comment belongs in a commit's version of a file. `scripts/sample-branches.sh` makes branches and a merge request for pictures.
  The first row could one day be “About This MR”, written by an agent. Nothing is there for it yet.
- `Sources/FXCore/System`: what reaches outside FXer: `FileViewerSetting` (NSFileViewer), `ShellCommand` (the `fxer` link), `AgentSkill` (what tells agents about it), `RevealPlan`,
  `SharedSelection` (the file behind `fxer selection`, written by `SelectionSharing` in the app; `scripts/fxer` knows its place and format) and `Screenshots`.
  `SharedComments` is the same for `fxer review`, written by `CommentSharing`. Reading them can't be noticed, so the script leaves a request in a temporary folder and waits: only then a round begins. `fxer answer` leaves one with an agent's words about a comment (`ReviewComments.say`), which are shown and change nothing else.
  An agent can ask for comments and speak about each, and nothing else. It never settles, keeps or discards: that is for a person.
  `fxer manual` reads the pages inside the app by itself, without FXer, so it finds words more simply than `Manual.search` does. `theManual` in `SystemTests` prints every page by its title and by its link.
- `Sources/FXer`: the app. A `Pane` is one table: the list, or one column. The pane in use shows the tab's `BrowserModel`; other columns have small ones of their own. `OperationCenter` runs operations, asks about conflicts and keeps the undo ledger. `BrowserModel` is one tab's state; `BrowserWindowController` holds the actions,
  with a file of its own for each topic that can stand alone: `Previewing`, `Reviewing`, `Answers`, `CopyingAs`, `OpeningElsewhere`, `GoingToWorktrees`, `Storing`. Each says there why its actions can't run, and `obstacle(to:)` asks it. `WindowToolbar` is the toolbar, which knows only what to send, with `PlacesGap` above the sidebar's divider;
  `FileListViewController` the rows. AppKit for the list, SwiftUI for the messages in empty folders.
- `FileListViewController` only says when each part has its turn. The parts don't know it: `TableRows` answers all tables (cells, sorting, dragging), `IconsPlace` has the icons, `ColumnBrowser` which columns there are
  and the way between them, `FolderBars` the bars above, `FolderMessage` what an empty folder says. What a pane's rows are and how they are marked is in `PaneRows`.
  Another way to show the same rows adopts `RowsView`, gets a part of its own and is named in `seen`, `setStyle` and `FolderStyle`. Put nothing into the others for it.
- A view asks the window for something through `ReviewActions` or a closure, never by the window's name. `circlesStaySmall` in `RuleTests` measures which files all lead to each other:
  a type that several files use has a file of its own.
- `EdgeResizer` makes the window's edges easy to take, by `WindowEdges` (core, tested). `FXer --edges` checks it without showing a window; `--edges-on-screen` moves the real pointer.
  Run both before a release: only the second sees the pointer that macOS really shows. Cursor rectangles are applied anew only when the arrows are still on the screen.
  macOS doesn't always say that the pointer left, so while its arrows show, it looks for itself. Run `--edges` after changing anything that takes width: a bar that can't get narrower keeps the whole window wide, even when hidden.
- One rule for the pointer at dividers: `EdgeResizer` shows the arrows exactly where a click would reach a `Dividing` view, so AppKit's own cursor rectangles are off in `GripSplitView`.
  AppKit still does the dragging. A new divider conforms to `Dividing`, and a window with dividers is a `ResizingWindow` with `edges.attach()`. Both checks above try every divider.
  It also brings the arrow back after text, links and the borders of titles, because macOS tells only its tracking area. A view that shows another pointer by a cursor rectangle must be known to `hasOwnPointer`.
  Text that begins at a divider is a `ClearingTextView`, whose scroll view starts beside the grip. `--edges` measures every grip: nine points.
- `FolderHeader` is the name in the toolbar: project and folder on show, one button with the project's menu. `HeaderSteps` and `HeaderLayout` (core, tested) say which names and what gives way. AppKit's words for toolbar buttons are off everywhere (`showsIconsOnly`).
  `TabNaming` gives a window its title, by `TabNames` (core, tested): two tabs with the same name also say what differs. Never set a browser window's title elsewhere.
- `ProjectBar` shows only what is needed all the time, beginning with the branch, placed by `ProjectBarLayout` (core, tested). The rest is in the menu on the name, made in `GoingToWorktrees`; `WorktreeChoice` (core, tested) says which worktrees it shows and what each
  is called, `WorktreeList` is the list of all, and `WorktreeCounts` asks git, three at a time and only for those on show.
- `Sides` hides the sidebar or the preview where a window is too narrow for both, and brings it back, by `RoomForSides` (core, tested). It measures: the split view may be wider than the window until something gave way.
  So never hold the window wide with a least width; what doesn't fit is found by `places.view` being wider than the window.
  It also holds the focused layout of a list of changes (⌘E): what was there before is kept in `Sides.Before` and in `PreviewWidth`, never in the settings. The window's part is in `Previewing`; `isNarrow` of the list, its bars and the footer is their form for it.
  There `ChangesTabs` has the names of the lists, by `TabFit` (core, tested), never as symbols, and `ReviewFoot`, inside `PathBar`, what can be done. The buttons are `ChangesBar`’s own in both forms.
  Whatever ends a list of changes ends it, by `changesDidChange`. `SelfTestFocus` checks it.
- In full screen the toolbar is in a window of AppKit's. `FullScreenSky` lays a second `SkyView` in it, and both paint their part of one sky (`SkyView.part`).
- `ListColumns` leaves out columns of the list that have no room (`ListFit`), `PreviewWidth` gives the preview beside the list its share, the usual one or what somebody chose by dragging (`PreviewShare` in the core, for the columns, too), `PreviewHeading` its line of words.
- `IconGrid` shows the same rows as the hidden table behind it, which keeps the selection: ask `list.hasKeyboard` and `list.keyboardView`, never the table. `IconLayout` (core, tested) places the tiles.
- `FittedWindow` is a window as high as its content, or as the screen allows, and then it scrolls, also by keys: Settings and the list of shortcuts. `WindowFit` (core, tested) says how high and where.
- `InfoPanel` is one for all windows and follows the one in front. `Agents` finds coding agents; `Agent` in FXCore says how each is started.
- `TrashPlace` is the Trash as a place. Every request passes `TrashPlace.proper`, so nothing is ever plainly moved or copied into it.
- Columns never scroll sideways: `ColumnLayout` (core, tested) decides what gets narrower, folds to a strip or goes.
- `Places` is the sidebar's favourites, with undo of its own until the next change of files.
- The window, from back to front: `SkyView` (painted sky, clouds from `Resources/Clouds`, placed by `Artwork`), the sidebar, and the sheet that holds everything else. `WindowScene.swift` puts them together. `Weather` in FXCore says what the sky shows.
- `scripts/identity.sh`, where it exists, makes this copy a trial: another name, bundle identifier, preferences and undo folder. Delete the file to build FXer itself.
- `DevTools.swift`, `SelfTest.swift`, `ToolbarCheck.swift`, `ViewButtonsCheck.swift`, `Guarding.swift`, `SettingsCheck.swift`, `ThemeCheck.swift`, `SelfTestLooks.swift`, `SelfTestLines.swift`, `SelfTestHeader.swift`, `SelfTestFolded.swift`, `SelfTestStorage.swift`, `SelfTestSides.swift`, `SelfTestFocus.swift`, `SelfTestTabs.swift`, `SelfTestBranches.swift`, `SelfTestFetching.swift`, `SelfTestTalk.swift`, `SelfTestComments.swift`, `SelfTestPlace.swift`, `StorageCheck.swift`, `BarCheck.swift`, `ReviewStage.swift`, `FullScreenEdge.swift`, `ClickCheck.swift` and `SkyCheck.swift` are compiled only with `DEBUG` or `FXER_TOOLS`.

## Rules for changing files

- Never overwrite: final names are taken with `Disk.rename`, which is exclusive.
- Never delete, except through Empty Trash, FXer's own `.fxer-partial-` copies (`Disk.removeOwn`), copies kept for Review Changes (`Disk.removeKept`), what was fetched for a review (`Disk.removeFetched`) and originals after a verified
  move across disks (`TreeCopy.removeOriginal`, item by item). Everything else goes through `Trash`.
- Say that a kept file is deleted only when `lstat` says so. One that can't be read, or is left out this time, is not.
- Every change adds a step to the `OperationRecord`, so it can be undone. Undo checks before it touches anything.
- `copyfile` callbacks must quit on `COPYFILE_ERR`: "continue" retries forever on a full disk.
- `UndoStore` keeps the ledger across launches, tied to this start of the Mac, because disks can be numbered anew after a restart.
  Undoing something from an earlier launch asks first. `Disk.fingerprint` must therefore stay the same from one launch to the next.
- After changing this code, run `scripts/test.sh`; `nothingIsEverLost` tries random histories.

- The Trash is emptied by Finder, never by FXer: `EmptyTrash` takes a `Consent`, which only a person's answer to its `Question` gives.
  Cancel is the default button, and there is no shortcut. Tests play Finder with a folder; never run its scripts from a test.
- Archives are hostile. Give `tar` only what `ArchiveFormat.detect` recognised (it knows a format that takes in files of this Mac), unpack
  under a temporary name, and let `Extraction.finish` look at everything before it gets its real name.

- `Opener` notes the app for one file as macOS does, in an extended attribute, as a step like any other.
- Empty Trash is the one thing that deletes for good, and Finder does it. It needs a `Consent`, which only an answered `Question` gives. No shortcut, Cancel on Return and Escape.
  Tests bring a pretend Finder: `EmptyTrash.system` and the real Trash are never used in one.

## Rules for running other programs

- Git only through `Git.run`, except for fetching a merge request, which is `OnlineGit`'s alone and guarded by `aHostileProjectRunsNothingWhenFetching`: it switches off fsmonitor, hooks, helpers and the network, so that looking at an
  untrusted repository can't run its code. `aHostileRepositoryRunsNothing` guards this; extend it with any new git command.
- Anything that compares contents (status, diff) goes through `withoutFilters()`, because repositories can name filter programs.
- Arguments always as an array. Never build a shell string. The one exception is `RunPlan.script`, for commands the user picked:
  every word is quoted by `PathFormats.quote`, and the terminal is given only the script's path. `namesStayNames` runs hostile names through real shells.
- A project's commands run only when somebody picks one. Nothing in a project runs by itself, ever.
- Agents start as interactive sessions, with nothing that makes them ask less: `Agent.skipsQuestions`. Check a command's name in its own documentation.
- Never show or copy a remote's address: it can hold a password. `GitHubLink.repository` keeps the owner and name only.

## Rules for settings outside FXer

- `NSFileViewer`, the `fxer` link and the skill for agents (`AgentSkill`) change only when somebody clicks. Nothing for agents is ever written into a project. Never overwrite what is there; put back what was.
- A debug build is `dev.btran.fxer.debug`, with preferences of its own. Never start a release build to try something: it uses the real ones, and setting HOME does not change that.
- Tests use a preferences domain and a home of their own. Never set the real `NSFileViewer` from a test or a script.
- FXer's own Show in Finder uses Finder's service, which does not look at `NSFileViewer`, so it can't lead back here.

## Conventions

- Names can be 200 letters long. Whatever shows one is shortened in the middle, has all of it in a tooltip, and never holds the window wide. `scripts/long-names.sh` makes a project of them, `SelfTestLooks` measures.
- A new toolbar button goes into `ToolbarCheck.swift`, which clicks what AppKit made of it. It must not be grey when its action could run.
- Check what people click with `SelfTest.click` (`ClickCheck.swift`), which works in a hidden window, and not with `performClick`: that never asks where a control can be hit. A new control goes into its sweep.
- Select a row in a check with `await SelfTest.pick(browser, name)`, which waits for it. A slow Mac shows rows later than the model knows of them.
- `Tests/FXCoreTests/RuleTests.swift` holds the rules of this file that can be read off the source: who may delete, start programs, name the window or the app, and
  how long a file may get. Its lists should only get shorter. A new rule of that kind goes there, too.
- An action that can't run says why: add its reason to `BrowserWindowController.obstacle(to:)`. Menus, palette and toolbar all use it.
- The palette and the shortcuts window read the menu bar. Add an action to `MainMenu` and it is in both. A right-click has only what can be done there (`ContextMenus`): nothing in it is grey, and nothing in it is missing from the menu bar.
- The in-app test needs the keyboard. It waits when another app takes it, and ends with `STOPPED` (exit 2) if that app keeps it. So do both checks on the screen when the display is asleep or the Mac is locked.

- Rows need no Tab stops: `autorecalculatesKeyViewLoop` is off, because it costs a third of the time a folder takes to show.
  So call `recalculateKeyViewLoop` whenever views that take the keyboard come or go. `BrowserWindow` ties them to each other.
- Never touch the disk on the main thread. Reading goes through `FolderReader`, which can be cancelled.
- Every action is in the menu bar with its shortcut.
- Tests write only in temporary folders, with their own Trash and pasteboard. Screenshots show no personal names.
- The manual is `docs/manual/*.md` and `docs/features.md`, copied into the app by `scripts/build.sh`. Change it with the app.
  `##` starts a topic, `<!-- find: … -->` below it holds words people may search for, and links go to `file.md#topic`.
  How-to goes in a chapter, a line about each feature in `features.md`, and every limit only in its two topics about limits.
  People scan it. Begin with the answer, keep a paragraph to two short sentences, and give several things a list, steps numbers, and choices a table.
  `**Name**` is only for a name on the screen, letter by letter. `__what matters__` looks the same on the page and marks the few words to catch while scanning. `>` is for a warning. `ManualSyncTests` holds all of that, too.
  `docs/commands.txt` lists every command with its shortcut and the other words the manual has for it. `scripts/check-manual.sh` compares it with the real menus, and tries the links,
  the search and ⌘K; it needs no keyboard. `ManualSyncTests` then holds the manual, and the app's own tips and messages, against that list, and against the buttons, settings, limits and `scripts/fxer`.
  After changing a command or shortcut: `scripts/check-manual.sh --accept`, then mend every place that `scripts/test.sh` names. Say what a shortcut does wherever one is written.
  No check can tell whether a page is clear, or still true when only behaviour changed. So whoever changes behaviour reads its page and follows the steps in the app, before the pull request.
- Colours, fonts, sizes, icons and timing live in `Theme.swift`, and nowhere else. `SkyCheck` measures contrast: add a new pair of text and background there.
- The weather follows git, only changes when that does, and always agrees with the words in the project bar. Nothing in the sky moves by itself. Clouds get their colours once and then are only moved, never stretched.
  `design/after-the-rain/clouds/paint.py` paints them, in grey; to change one, change the script, run it, and copy the places it prints to `Artwork`.
- Three themes (`WindowTheme` in FXCore): each has colours of its own in `Theme` and says the same `Weather` with its own pictures. Those of `dusk` and `door` are `Resources/Scenes`, drawn by `design/more-themes/paint.py`; `rain` is painted from clouds.
  A colour of the theme is one object that answers differently after a change, so `Repainting` draws everything again. A view that keeps something made from such a colour, such as a `cgColor` or a picture, is `Repaintable`;
  one that tables or tabs keep and show again goes through `Repainting.returning`. In SwiftUI ask `Theme.paint(…)`, never `Color(nsColor:)`. No film is named anywhere.
- In a storm by day the window's appearance is dark and the sheet's is light. Ask `SkyView.isNight` for the Mac's own.
- Movement goes through `Motion`: everything is in its final place at once, and only the drawing catches up. Input never waits.
- Respect Reduce Motion; give icon-only controls accessibility labels.
- Scroll views are `QuietScrollView`: bars only while scrolling, and a fade where there is more.
- The app's own checks change files only below the folder they are given (`Ground` in the core, `Guarding`): `OperationCenter` refuses every other `run`, `undo` and `redo` while they run, and no file opens in another app.
  Never go around that, and add a menu command that changes or opens files to `Guarding`'s list of keys.
- A check that hands a key straight to the app proves little about the keyboard. Use `press(…, queued: true)` and `dragCorner` for what people do with their hands.
- The certificate that signs FXer is in the login keychain, by `scripts/signing-setup.sh`; until it was moved, in `~/Library/Application Support/FXer Signing`. Only its owner runs that script, because macOS asks for passwords.
  Never commit, copy or print a signing key. Try changes with `scripts/signing-test.sh`, never with the real certificate.
