# Lessons

For agents. Traps that cost this project a bug, a wrong release or an hour. CLAUDE.md has the rules; this file has what goes wrong and why.

**Use:** read "Always", then only the sections for what you are about to touch.
**Add:** when something surprised you, was reported by a person after the tests passed, or took a second try. Put it under what somebody would be
touching, in this form: what happens → why → **do**. (evidence: commit, file or test). Mark a guess as a guess. Correct an entry that turned out
wrong instead of adding a second one. Leave out what the code already shows, personal names and paths, and task history.

## Always

- **Fix the class of a bug, not the reported place.** 0.7.1 cured the stuck pointer at the window's edges only; the same cause was live at the sidebar,
  the columns, the headings and text, and the person found it the same day. → **Do:** name the cause, search for everything else it reaches,
  and test each of those before saying "fixed". (6c1c8c2, 1a99717, 85564a0)
- **A passing test proves only what it asks.** 0.7.0 and 0.7.1 passed every check that was run, and the person saw a fault in each the same day. → **Do:** make the new check fail
  on the old code first, and say in the report what was not tested, by name. (9ce13de, 7cbe4fe)
- **A run with a missing section looks like a pass.** One part of the self-test left without a word after the window was built differently.
  → **Do:** fail when something needed is not found, and compare the number of checks with the last run. (b4fe3d1)
- **Checks that aren't in the release list don't get run.** 0.7.0 went out with a window that couldn't get narrow, because `--edges` was not run.
  → **Do:** run `scripts/check.sh`, which has them all, and build with `scripts/release.sh`, which refuses without it. Add a new check there. (7cbe4fe)
- **An on-screen test that fails sometimes is a real fault until shown otherwise.** A lost arrow key showed in 1 run of 4, a wrong ⌘K match in 1 of 2;
  both could have hit the wrong file. → **Do:** find the timing behind it. Never rerun until green. (90a166d, f30d4f7)
- **A test that writes into the folder it was given is another test the second time.** `--edges` failed 24 checks in a new empty folder and none on the
  next run, which looked like timing: the first run had left a file there. The faults were real, over the words shown in an empty folder.
  → **Do:** put what a test needs in a place of its own, and try full, empty and missing folders by name in every run. (0.7.3, `EdgeCheck.hidden`)
- **Read what a passing test prints.** The hidden test said that the manual's grip was 5.5 points wide where 9 were meant, and passed; only the
  on-screen test noticed. → **Do:** compare the printed numbers with what you intended, and assert them. (85564a0)
- **Look at the whole picture, not only at what you took it for.** The sidebar button was grey in the README's pictures and in every release, and
  nobody saw it, because the tests pressed the keys. → **Do:** test each control by a click on itself, and ask of every grey one why. (0.7.3, `ToolbarCheck`)
  The next look found "Toggle Sidebar: Not available now" in a picture of ⌘K: a command that only a part of the window knows is lost when nothing has the keyboard.
  → **Do:** let the window's controller know every command.
- **Ask why the neighbour passed.** The preview's divider passed on the screen where the manual's failed, because no file was selected there.
  With Markdown in it, it had the same fault. → **Do:** test with the content that comes closest. (0.7.2, `ClearingTextView`)
- **Look at a recording or picture from the person frame by frame.** Stills of the second pointer report showed a fault nobody had described:
  a press with the arrows showing dragged a folder.

- **Short names hide faults, too.** Every sample had names like `tide.ts`. The first look with names of 200 letters, in three window sizes, found nine faults, one of which had widened the window since the first
  release. → **Do:** take the pictures with `scripts/long-names.sh` as well, and look at the narrowest window first. (0.10.0)
- **A nearly empty folder hides faults.** `--edges` passed with 5 files and failed with 60: the pointer was then over the names in the rows, not over the
  empty table. → **Do:** let `check.sh` make the folder. (`EdgeResizer.isInRows`)
- **A stand-in is not a choice.** Settings showed the first agent it found when the chosen one was missing, and a picker that saves on every change
  then saved it. → **Do:** keep what was chosen and what is used apart (`Choice`), and save only from the binding's `set`. (0.7.3, `SettingsCheck`)
- **A stack view that nothing holds tight may keep an empty strip.** The card above the code had 221 points of nothing below its buttons in 1 run of 3, never when its check ran alone. AppKit's own weak
  pull on a stack was all that said who gets the room. → **Do:** set the hugging priority of a stack whose height decides a neighbour's, and check where its last view ends, not only that all fit. (`AnswerCard`, `SelfTestTalk`)
- **Something hidden still counts for the least width, and so does what was hidden with it.** Leaving the focused layout left the Subfolders box of the hidden filter bar hidden, so the list could get 89 points narrower than before, and a
  window of 580 kept a sidebar that it otherwise hides. Only a check that ran after ⌘E showed it. → **Do:** after a layout that comes and goes, compare the least widths, too. (`FileListViewController.updateBars`)
- **The newest compiler lets more through.** The code built on one Mac and not with Swift 6.3. → **Do:** GitHub's run for each pull request builds with an older one; keep it green.
  It also gave up on one closure with sums and comparisons in a row, "unable to type-check". Name the parts with their types first. (`DiscardArrows.show`)

## The pointer (cursors)

- `NSCursor.current` is what the app asked for, not what is on the screen. The two can differ after a drag. → **Do:** judge by `NSCursor.currentSystem`,
  which needs the real screen; hidden tests can't show this. (9ce13de, 12b9f93)
- A tracking area with `.cursorUpdate` over the whole window receives the message that would have restored the arrow, so every leftover pointer
  stays. → **Do:** whoever owns such an area must restore the arrow for all pointers, not only its own. (85564a0, `EdgeResizer.clearLeftover`)
- `invalidateCursorRects` can bring the resize arrows back. `resetCursorRects` cures them when they are stuck, and brings them back at the upper
  corners when they aren't. → **Do:** call it only after `currentSystem` says they are still there. (9ce13de, 41c48a7)
- `mouseExited` doesn't always come: not when the pointer jumps, nor when another window or app comes in front. → **Do:** look again for as long as a
  special pointer shows. (6c1c8c2)
- The area that shows a pointer and the area that takes the click drift apart when two pieces of code decide. → **Do:** decide both by `hitTest`.
  (1a99717, `Dividing`)
- A made-up `mouseMoved` event given to a text view's `cursorUpdate(with:)` throws. Inside a Swift task the crash comes only later, when a window
  closes, and points elsewhere. → **Do:** make it with `NSEvent.enterExitEvent(with: .cursorUpdate, …)`. (1a99717)
- A text view has a tracking area of its own over all that shows of it, and sets the text pointer over a neighbour's grip after everybody else.
  → **Do:** begin its scroll view beside the grip (`ClearingTextView`), instead of setting the arrows once more. In a hidden window it ignores
  `mouseMoved`: call `updateTrackingAreas()`, then its `cursorUpdate` after your own handler. (0.7.2, `EdgeCheck.dividers`)

## Windows, split views and layout (AppKit)

- A bar that can't get narrower keeps the whole window wide, even while hidden. → **Do:** let its parts give way, and run `--edges`. (7cbe4fe)
- Beside AppKit's own kind of sidebar a divider's drawn line has a place but no width, and `isEmpty` is then true. → **Do:** go by its place, and
  test how wide the grip really is. (0.7.2, `GripSplitView`)
- `textContainerInset` is one number for both sides, and AppKit rounds the origin it makes of it: half points move the text. (`ClearingTextView`)
- Two places that measure a grid's width differently invalidate its layout for ever. → **Do:** measure it once. (`IconGrid`)
- Setting one `column.width` in code after a drag can make a table wider than its view, because AppKit already gave the space to the last column.
  → **Do:** put all widths back. (0.7.2, `EdgeCheck`)
- `NSSplitViewController` denies `toggleSidebar` unless the sidebar is AppKit's own kind, so menu and keys go dead without an error.
  → **Do:** override `responds(to:)` and the validation, as `PlacesSplit` does. (637659d) That doesn't reach the toolbar: AppKit's `.toggleSidebar`
  item only looks for a sidebar of AppKit's kind and asks nobody. → **Do:** an item of our own, whose target is the window. (0.7.3, `sidebarTool`)
- SwiftUI's `onChange` runs after `body`. Whatever `body` reads from `Settings` is then still the old choice, and nothing draws it again: the
  Scenery sentence was always one choice behind. → **Do:** let `body` read only its own state, and test by using the control. (0.7.3, `SceneryPicker`)
- Hiding a view that has the keyboard hands it to the neighbour, which here opened the neighbour's folder. → **Do:** move the keyboard first. (2f2e618)
- AppKit's Tab order runs through its own passing views; when one goes, the rest can't be reached. → **Do:** see `recalculateKeyViewLoop` in
  `BrowserWindow`. (738cd2e)
- A collection view can't be its own delegate: AppKit hands the question back to it for ever. (`IconGrid.swift`)
- `NSTrackingSeparatorToolbarItem` draws a line on the sky as soon as there are tabs, and in full screen; `titlebarSeparatorStyle` doesn't reach it. It stood in our own pictures of tabs and of
  full screen since 0.5, and a person had to say so. → **Do:** use `PlacesGap`. (0.10.0, `ToolbarCheck.besideTheSidebar`)
- A toolbar measures a view of ours only when it hears of a new size outside of layout, and never makes an item narrower than a button. → **Do:** invalidate from the run loop, and hide the item where
  it should be gone. (`PlacesGap`)
- In full screen the toolbar is a window of its own, on a plain background: colours that work on the sky can fail there. (3e5a931, 738cd2e) We knew that and left it plain, and a person asked where
  the sky had gone. → **Do:** find that window by a view of ours in it (`FullScreenSky`), and never by its class.
  Its content grows when a tab is opened there, and doesn't resize what is in it: the row of tabs was black, but only for tabs that came later. → **Do:** follow its frame yourself, and let a stand-in be as unhelpful as the real one.
  In 0.10.0 the title bar was made plain on the way there and see-through again on arrival. That was a blink, and a tab opened there kept AppKit's plain layer above our sky, although the window said it was see-through. Our check
  opened a tab and then looked at the first one. → **Do:** leave `titlebarAppearsTransparent` alone, put the sky in as soon as the toolbar moves (`FolderHeader.onMove`), and look at the window that a person would see. (0.11.0)
  A tab that isn't chosen has a window that calls itself visible. → **Do:** ask the window server which are on the screen. (0.10.0, `DevTools.wholePicture`)
- A view in the toolbar that could be shorter isn't: AppKit takes the whole item away, and buttons with it, as soon as the wish doesn't fit. A long folder name emptied the toolbar of a narrow window.
  → **Do:** give it a largest width that follows the window. (0.10.0, `FolderHeader.follow`)
- Labels are moved to whole points where the display is a simple one, and count the empty space beside a letter: a slash stood a point nearer to one name than to the other. → **Do:** draw what has to be exact by where the letters
  really begin and end, and measure it in the picture. (`HeaderWords`)
- On the blue of the day's sky, `onSkySecondary` is the palest that can be read (4.6 to 1). A quieter name there was 3.1. → **Do:** make it quieter by its weight, not by its colour. (`Theme.besideTitle`)
- Room that a view in the toolbar is told only when something changes its size is missing in a window that opens and stays as it is: a long name folded the three views into a menu. → **Do:** tell it when it is made as well. (`WindowToolbar.makeRoom`)
- `width > room` was true for a sum that had been made to fit, by the last digit, and the project's name was gone with half of the toolbar free. → **Do:** compare sums of widths with a hundredth to spare, and test with widths that real letters have. (`HeaderLayout`)
- `NSSegmentedControl`, which `NSToolbarItemGroup` makes of a choice, draws a faint line between any two parts that aren't chosen, in every style. It stood in every picture beside Back and Forward, which have none, and a person had to say so.
  → **Do:** make a choice in the toolbar of `ViewButton`s: macOS puts them on one glass, and they draw the mark themselves. (0.12.0, `ViewButtonsCheck`)
- A window that is never shown is never in use, and AppKit draws some controls differently there: the chosen one of those buttons was softly grey in 59 pictures and every check, and bright blue with a white symbol on the screen. Only one real picture showed it.
  → **Do:** look at a new control in a window in use as well, with `--in-use`, and measure its colours there, not only whether something is drawn. (0.12.0, `SelfTest.drawnInUse`)
- The symbol of a lit `NSButton` was black on blue, since 0.13.0 at the latest: with a `bezelColor`, macOS paints it black as soon as `contentTintColor` is set, even to white, and white by itself when it isn't. Pictures of a window that isn't in use have a grey button and hide it.
  → **Do:** give a button with a `bezelColor` no `contentTintColor`, and look at it with `--in-use`. (0.14.0, `FocusStage.litButtons`)
- Four toolbar items side by side leave one point between the second and the third where a click does nothing, whatever their width; two and three leave none. Tries on a grid inside each button missed it. → **Do:** click across the borders as well, at every half point.
  (0.12.0, `ViewButton.hitTest`)
- Chosen rows showed only the two ends of their bar, or in Storage none of it, once they had scrolled away and back; so did a folder with files over it. A row that draws nothing by `wantsUpdateLayer` gets a layer in the table's colour
  from AppKit when it is used again, above what it draws later. It had been so since 0.5.2, and a person found it: no check looked at a bar after scrolling. → **Do:** keep `backgroundColor` of such a row clear, because the table paints the page itself,
  and try a new look of a row on one that scrolled back in, by the colour in its middle. A check that only wants the whole bar to have one colour passes when all of it is covered. (after 0.13.0, `SkyCheck.bars`)
- macOS offers “Icon and Text” on a right-click on any toolbar, and nobody here had designed that. → **Do:** `showsIconsOnly()` for each new toolbar. (`ToolbarCheck.iconsOnly`)
- Closing a tab brings its neighbour up: a window that was never shown then says it is visible, and 29 checks that run only in a hidden one were left out. → **Do:** put checks with tabs last. (`SelfTestNewer`)
- So does a panel above it (`addChildWindow`): the checks of the list of branches left the window up, and more than 150 later ones were left out. `check.sh` said “ok” with 666 of 759, because `--accept` takes a lower number, too. → **Do:** read what `--accept` changed; a number may only fall when checks went on purpose. (`SelfTestBranches`)
- Two columns called each other until the stack was full: showing a folded one hid its strip, AppKit gave the keyboard to the neighbour, and that opened its own folder. The app went without a word or a crash report. Only our test got there, on a narrow display.
  → **Do:** while views are being hidden and shown, take a change of the keyboard for nobody's wish (`ColumnsView.isArranging`), and try columns folded, too (`SelfTestFolded`).
- An app that vanishes without a word may have used up its stack. → **Do:** run it hidden in `lldb --batch -o run -k bt`, with `target.process.thread.max-backtrace-depth` raised, and look for the frames that repeat.
- Git 2.54, which comes with macOS's tools, tidies in the background after a commit and deletes notes of worktrees that are only half written. A test that writes such notes itself lost one of 230 now and then, and it looked as if a listing had left it out.
  → **Do:** `maintenance.auto=false` in every repository of a test.
- A check for full screen that had never run would have looked at a sky that was still fading, at a tab whose git had not answered, and for a difference between two dark skies that a display's colours can swallow. → **Do:** before asking for the screen, read a new check with the slowest answer
  and the darkest colours in mind, and work out by how much it passes. (`ToolbarCheck.themesInFullScreen`)
- Every run of the self-test left its scripts for terminals in macOS's temporary folder, 728 of them, and it was first reported as a fault of FXer: such a script removes itself when a terminal runs it, but in a test none does. → **Do:** give whatever writes files a place that a test can choose,
  and look at what a leftover holds before saying who left it. (`Launcher.temporary`)
- Checks of columns passed without a screen and failed with one, 26 of 695, because there an earlier part had used columns, and they remember where they began. It cost the owner a second go at the screen. → **Do:** let each part of the self-test bring about what it relies on,
  and try it hidden after the state that earlier parts leave behind. (`SelfTestFolded`)
- One label that must not be cut (`.required`) widens the window to whatever it says: a message with two long names in the footer made it 2,900 points wide. → **Do:** stay below 490, and say what gives way. (`PathBar`)
- A frame you set for a label holds two points less on each side than it asked for, and "fog-horn" became "fog…rn" with room to spare. → **Do:** `frame(forAlignmentRect:)`. (`ProjectBar.layout`)
- A hidden notice kept its words, and their priority of 300 beat the 260 with which the preview keeps its width: after one long file the preview stayed wide. → **Do:** stay below 260 inside the preview, and test with
  what was shown before. (0.10.0, `CutNotice`)
- A picture that is repeated, or sinks behind an edge, repeats and cuts whatever stands in it: two doors beside the welcome sheet, and only the head of one below Trash in a small window. Every check of
  colours and sizes passed. → **Do:** look at the smallest window, the widest one and the welcome screen, and let a landmark show once and whole, or not at all. (after 0.10.0, `SkyView.arrangeStrips`)
- The large pictures of the themes sank behind the places in the sidebar, and with the sidebar hidden there were none: in a small window they stood behind the name in the toolbar. The check of contrast only knew the sidebar shown. → **Do:** try each rule
  about room with the sidebar hidden, too. And a check of `contentView` never sees the toolbar: look at `FolderHeader` by itself. (0.11.0, `ThemeCheck.header`)
- The three pictures of the themes in Settings are radio buttons that draw themselves, and most clicks on them did nothing. AppKit takes a click on a radio button or a tick box only where it would draw its own ring and title: here a strip of 8 points
  in the middle, as long as the name. `hitTest` finds the button everywhere, and the check used `performClick`, which asks nobody. A person found it. → **Do:** give a button that draws itself a cell whose `hitTest` is all of it, and check with
  `SelfTest.click`, at places all over the control. (after 0.11.0, `ThemeButton`, `ClickCheck`)
- A hidden window takes no clicks: AppKit wants it ordered in and in use, and some views want more. Half of what looked dead was that. Events out of the queue are measured by the zoom with which macOS opens a window, which never ends with the display off. And a window left ordered in made 96 later checks go away without a word.
  → **Do:** use `SelfTest.click`, which sees to it and puts the window back, and try a place that is known to work before believing one that doesn't. (`ClickCheck`)
- “39 of 45 places of a button belong to something else” came in four runs of fourteen, and never while the button's place was printed. The check had clicked the window's round corner, which AppKit resizes by, and now and then the window really grew by 60 points: every place measured before was then wrong.
  → **Do:** never click where the window's frame itself is hit, and suspect the window's size before the control. (0.13.0, `SelfTest.everyButton`)
- `SelfTest.click` saw to that only in the run without the screen. In the other one, windows that belong to a check alone aren't shown either, so six checks of the storage view failed on the screen and nowhere else.
  → **Do:** ask the window whether it is shown, not the run, and try new clicks with `asOnScreen`, too. (0.12.0, `StorageCheck`)
- Mending that sent ⌘4, ⌘⌫ and ⌘Z to another window: ordering out a window that says it is in use hands the keyboard to the next one, and an early check had left a window open that showed the real home. Nothing was selected there, so nothing happened.
  A later step then opened a file of the check in TextEdit. → **Do:** close what a check opens, give the keyboard back after a click in a hidden window, end a group of checks when what it stands on failed, and keep the checks in their folder below keys and clicks alike: `OperationCenter`
  refuses every change outside it, no file opens in another app, and keys that could mean either don't arrive elsewhere. (0.12.0, `Guarding`, `Ground`)
- Closing that window early failed the one check that needed it: “Open Tabs” in ⌘K has nothing to show with a single window, and only the run on the screen has two. → **Do:** before taking something away that a check left behind, look for what later checks see because of it, not only for what they do to it. (0.12.0, `SelfTest.flow`)
- AppKit fits a window that is larger than the display to it when it is ordered in. On GitHub's Mac, with 1024 × 768, the clicks of a check then fell beside their places, measured before. → **Do:** try checks with a window larger than the display. (`SelfTestFolded`)
- A Mac kept very busy showed two faults that no quiet run did. The word “loading” fell due just as the folder came, was told after it, and emptied the list for good. And macOS took up to 2.7 seconds to begin watching a folder, and never told what
  happened until then, so a new file stayed missing. → **Do:** when a timer's turn comes, ask whether what it was for is still so. When something begins to watch, look once more. And ask of a check that failed whether it was late or never: it now says so.
  (after 0.11.0, `BrowserModel.load`, `FolderWatcher.catchUp`, `SelfTest.check`)
- The check with the real pointer passed with two large monitors and failed on the Mac's own display. There a divider can be half a point beside the whole ones, and macOS tells the pointer's place in whole points, so the outermost place of the grip counted as outside.
  → **Do:** give the real pointer whole points only, and note which displays a run on the screen had. (`EdgeCheck.dividersOnScreen`)
- `CALayer.render(in:)` puts a flipped view upside down into a picture. → **Do:** count places in the coordinates of the view whose layer it is, not in the window's. (`ThemeCheck.amount`)
- `NSSplitView.didResizeSubviewsNotification` names a divider also when nobody dragged one. → **Do:** compare the widths before and after `mouseDown`. (`GripSplitView.onDrag`)
- After a part of a split view came back, one `layoutIfNeeded` left the split view 7 points wider than the window, although all of it had room. `Sides` believed that and hid the sidebar and the preview both, in windows 876 to 882 wide.
  Jumping from one width to another never showed it, only going there in steps of 3 points. → **Do:** before hiding something for want of room, ask for the layout once more (`Sides.settle`), and try every width on the way, not only the ends. (after 0.12.0, `SelfTest.halfScreen`)
- Behind a locked screen the sidebar's slide never ends. `Sides` waited for its end, so a window made narrow in the meantime kept content 38 points wider than itself, and the toolbar dropped the folder's name. Only the sky check, run on a locked Mac, showed it.
  Breaking the slide off by setting `isCollapsed` back and forth left a broken sidebar. → **Do:** don't begin a movement where nobody can see it (`occlusionState`), instead of ending it early. (after 0.12.0, `PlacesSplit.toggleSidebar`)
- That guard had a gap: hidden while the window could be seen, and shown again a moment later when it couldn't, the sidebar came at once, and the end of the first slide took it away. The sky check failed so in every run for an hour, and then passed: most likely another window
  lay differently over the one that nobody sees. → **Do:** let a movement that has begun also do what is asked for next, whatever changed since. When a check depends on the hour, print `occlusionState` first. (after 0.13.0, `PlacesSplit.toggleSidebar`)
- The code jumped to another line when its file was written again or a change was discarded, and far down in 20,000 lines the numbers stood beside other lines. `allowsNonContiguousLayout` guesses how high the lines are that nobody has seen, never corrects that by itself,
  and AppKit keeps the height and not the line. Seen as a check that failed on GitHub's slow Mac every few runs. Switched off, or asked for a part of the text, macOS needed 26 seconds for 50,000 lines. → **Do:** lay out all of it at once (`ensureLayout(for:)`) as soon as
  somebody scrolls, and keep the line, not the height. (after 0.13.0, `CodeView.layOut`, `NSTextView.keepPlace`)
- And keeping the line meant its number: thirty lines more above it, and somebody read another one. The checks had only ever written the same number of lines again. → **Do:** find the line by its words and those around it, and let a check add lines above.
  (after 0.13.0, `SameLine`)
- Fetch Again emptied the list for a moment before it filled it again, so the preview went to the first file, and to its top. A check of the first file alone never shows that. → **Do:** when there is news for what is on show, put the new rows in place of the old ones; and in a check,
  select something other than the first row. (after 0.13.0, `BrowserModel.fetch`)
- The preview noted a file as shown when it began to read it. Asked again before it was there, it kept the place of the file before. → **Do:** note what is on show when it is. (after 0.13.0, `PreviewView.keyOnShow`)
- For 150 ms after another width the code stood hundreds of lines away, and ⌘E or a check that asked for the place then got that guess. → **Do:** ask `CodeView.place`, which knows the line that is meant, never the text itself. (after 0.13.0)
- Right after Undo the difference from before was still on show. The change below had moved up into the place of the one that was brought back, so a click on its arrow was about lines that had moved, and nothing was discarded.
  → **Do:** what acts on lines on show waits after a change of files until they are read again. (`PreviewView.filesDidChange`)
- That wait stopped the reading of a file chosen in the same moment. In a folder nobody asked for it again, because its rows were the same, and the preview kept showing the file before. → **Do:** whoever cancels makes sure that somebody begins anew. (`PreviewView.isListed`)
- The same instant without a file made it a deleted one in To Review, and back again it began at its top. And a comment whose reading was stopped once was shown at the top of its file, not at its lines. → **Do:** what is known about a file on show counts from when it is there, and not from when it was asked for.
  (`PreviewView.show`)
- The first check for that passed here and failed at GitHub, and GitHub was right. In a difference each line can be there twice, removed and added, and only the added one goes away with the file. The check scrolled to a part of a height that macOS had only guessed,
  so here it read the removed line, by luck. → **Do:** a check of a place says which row it is about, and lays the text out first. And what was shown for a moment in between is no measure of what somebody read. (`CodeView.beforeGone`)
- The repair of that failed now and then, for two more reasons. The list can still say “changed” while the file it reads is already gone. → **Do:** go by what was read, and not by the row. (`PreviewView.display`)
- And `NSTextView.string` isn't always a copy. In a long text it is macOS's own buffer (`NSBigMutableString`), and read after new text came, it was a mixture of both, with as many letters as before. So a line was looked for among lines that never were.
  → **Do:** copy it before the text changes, and don't believe a right count of letters. (`NSTextView.ownText`)
- Discarding and Undo put another file in place of the first, and for an instant there is none. Read just then, the file was in the group of deleted ones, where its row has another key, and nothing was selected afterwards. → **Do:** a row that changed its group is still the same file. (`Pane.selectedKeys(in:)`)
- Stop Tracking waited for the look at the folder that was under way, and with it for the rest after it, which is twice as long as the look. On a slow Mac nothing happened for more than ten seconds. → **Do:** before waiting for a task, cancel it, so that its pauses end. (`Looking.remove`)
- macOS notes the widths of columns a moment after they change, and reads that note when `autosaveTableColumns` is switched on. Leaving the focused layout could so bring back older widths. → **Do:** switch it on first, then set the widths. (`FileListViewController.restore`)
- Opening the preview in the narrowest window made that wider, and opening the sidebar there did nothing: it was hidden again at once for want of room. → **Do:** when two things take turns, try each command for both. (`Sides.didToggle`)
- The filter bar takes 417 points also while it is hidden, because its field wishes 260 at a priority of 600. The least width of 380 given to the list never counts, and the preview alone needs 698 instead of 661.
  → **Do:** measure what a part really needs, and print it in the check. (`FilterBar`, `PreviewShare.leastForList`)
- Three things looked right in the code of the focused layout and wrong in its first pictures. Without a header the table's own cover still lay over the first group. Bars that were only hidden went on holding the narrow list wide.
  And a footer with two wishes for its height took half of the window, in one width only. → **Do:** take a bar out of the hierarchy instead of hiding it, give each height one winner, and look at every new layout in two widths before writing its checks.
  (after 0.13.0, `QuietScrollView.cover`, `FolderBars.isNarrow`, `PathBar.isNarrow`)
- A third part on the switch above a list of changes didn't fit in the focused layout, and “To Review” turned into an eye there, also for whoever never looks at a branch. Every check passed. Only the pictures of the old scenes showed it.
  → **Do:** when a bar gets one more part, the new one gives way first. And look at every old picture that changed, not only at the new ones. (`ChangesTabs`)
- Each button above the narrow list was right by itself, and together they were five rows with ragged ends, and one of them held only Done. It took a person to see it. → **Do:** look at a bar with everything on show at once.
  Tidied into columns, it mixed words and symbols, and the same person asked why one list is a word and its neighbour a sign. → **Do:** say all of one kind in words, and put what has no room into a menu with its name. What can be done is below the list, where it may come and go without moving a file.
  `focus: around a list …` measures that for all it can show, in four widths. (`ChangesTabs`, `ReviewFoot`)
- A message in place of the buttons at the foot would take Keep away from under the pointer each time that somebody clicks it. → **Do:** let a message have a line of its own above them. (`PathBar.settle`)
- A colour read from a picture by `cacheDisplay` has the numbers of the display and says that it is calibrated, so it is never equal to the one in `Theme`. → **Do:** paint the wanted colour into another picture of the same kind, and compare those. (`SelfTestTabs.colours`)
- “The same line at the top” failed although the code was right: long text is laid out only where somebody looks, so the height above is a guess, and the same 3,000 points were another line a moment later.
  → **Do:** remember a letter and not a height, and in a check lay all of the text out before scrolling. (after 0.13.0, `TextPlace`)
  Going to a letter had the same fault: the code landed some rows off, and only "exactly the same place" in a second file showed it, because the first check allowed for the whole wrapped line.
  → **Do:** lay out everything above a letter before scrolling to it. That took a sixth of a second at most, 470,000 letters down.
- "Tab leads there" failed in the whole run and never alone, and nothing was wrong with Tab: the check gave up after 60 views, and the way had become 61 long.
  → **Do:** end a search when it comes round, not after a number that was large enough once, and let the check say what it counted. (`SelfTestHeader`)
- The arrows beside changed lines covered the code below them with a background of their own. In every picture with wrapped lines that couldn't be seen, and with wrapping off it stood as a tile in the fade at the edge, with half a letter behind it.
  → **Do:** put what covers content in a `QuietScrollView` right above its `contentView`, below the fades, and take the picture with `--no-wrap`, too. (`DiscardArrows.Ground`)
- A cell's `textField` is restyled by AppKit, too faint in dark mode. → **Do:** use a label of your own. (`SidebarViewController`)

- Settings grew by a line or two with each new setting, to 906 points and a title bar, and could neither scroll nor be made smaller: on a display 900 points high the newest setting was below its edge. Every check passed, because each looked at one part in a window of its own,
  and the pictures have no display around them. → **Do:** a window that is as high as its content is a `FittedWindow`, and has a check with a pretend screen that is too short. The list of shortcuts was higher still, 928 points, and nobody had looked. (after 0.11.1, `SettingsCheck.shortScreen`)
- That check of Settings passed once and failed twice on the same version: its pretend screen began at 0, and the window had opened on a second display, 970 points left of it. → **Do:** let a pretend screen decide only what is being checked, here the height. (after 0.12.0, `SettingsCheck.shortScreen`)
- Tab does nothing in a window that isn't in use, not even in a plain one of SwiftUI's. → **Do:** compare with a plain window before looking for a fault, hand the keyboard to each view instead, and say that Tab itself is untried. (`SettingsCheck.shortScreen`)

- `NSApp.target(forAction:)` finds no window while another app is in front, and a right-click works there all the same. The context menu then kept
  what it had hidden the last time, so a person beside a busy terminal never saw "Put Back". → **Do:** give a menu its window, and never ask the app who
  is in front. That this was the cause is a guess: it wasn't seen happening. (`menuNeedsUpdate`)

- macOS adds a copy of our Full Screen item to the View menu, with our identifier. The menus compared as sets were equal, and `check-manual.sh --accept` still wrote the command twice.
  → **Do:** after a tool wrote a file, run what reads it, and run the tool once more: nothing may change. (`ManualCheck.listed`)

## Keyboard and timing

- Keys arrive faster than the disk answers. A key that acts on "what is selected" may then act one folder higher, and ⌘⌫ trashes the wrong thing.
  → **Do:** queue the step until the rows are there, and select nothing in between. Test with queued keys and a slow reader. (90a166d, f3e492e)
- In a search with late results, Return may open a row that only just took the place of another. → **Do:** tie Return to what was shown when it was
  pressed. (ead9bfa, 6291545)
- After a discard nothing was selected, once, on a slow Mac: the folder was read after the list of changes, and looked for a name where rows have other keys.
  It had been so since 0.7.0. → **Do:** when two loads end in the same list, try both orders. (`BrowserModel.wantedSelection`)
- Letters strewn over a long path beat a real name. → **Do:** rank by the name itself, and test with long temporary paths. (f30d4f7)
- macOS keeps ⌘? for the Help menu and takes it from any menu item that has it, silently. → **Do:** press new shortcuts through the queue
  (`queued: true`) in the self-test. (e576fe9)
- `--edges` failed one of 1639 checks in 1 of 8 runs, just as a display woke up: 0.12 s was too short a wait for a look every 0.04 s. Not proven to be that.
  → **Do:** wait longer for what must happen and print how late it was. A `late` line in many runs is a fault to look for, not noise. (`EdgeCheck`)
- Ten checks of `--edges` failed because one drag back had missed: it pressed on the toolbar's gap before that had followed the sidebar, and every width after it was 40 points off.
  → **Do:** check that a test's own tidying up worked, or the failure shows somewhere else. (0.10.0, `EdgeCheck.follow`)
- An open menu gives its badges no more room than they had at the start: "…" became "2" instead of "2 changes". A larger `minimumWidth` made it worse, and the drawn sketch of the menu showed nothing of it.
  → **Do:** put text that comes later into the item's words, behind a tab with its place from the start, and look at the real menu. (0.10.0, `NSMenuItem.show(count:)`)
- With the display off nothing slides, so checks that wait for the end of a slide fail: `hidden` failed 3 of 300 for that reason on a locked Mac, and 2 of 344 when the display went off in the middle. → **Do:** look at when the display went off before looking for a fault (`pmset -g log`).
  A run that begins on a locked Mac is without movement and says so (`runHidden`): run it again before a release if it does.
- A button that opens a panel can't close it with a second click by asking whether it is visible: pressing the mouse already takes the keyboard from the panel, which closes it, and the same press then opens it again as it comes up.
  A hidden window never loses the keyboard, so a check of two plain clicks passed. Read in the code and tried with a made-up loss of the keyboard, not on the screen. → **Do:** remember which press closed it. (`Palette.wasClosed`, `ToolbarCheck`)
- An alert's button called Cancel gets only Escape; Return does nothing until its key is set. (`TrashPlace`)

## Files

- A name that only changes its case is the same file for the disk, a different one for a string comparison. (da9cb0d)
- A file can keep changing while it is copied, and a folder can take a file's place. → **Do:** compare fingerprints before and after, and report
  what couldn't be done. (da9cb0d, e14e3f2)
- An unreadable or half-read list must never pass for an empty one: something is then "deleted" or overwritten. (da9cb0d, `Disk`)
- Just reading a file that is only in iCloud downloads it. → **Do:** check `SF_DATALESS` and set the thread's I/O policy, as `Disk` and `SmallFile` do.
- Looking into Documents, Desktop or Downloads makes macOS ask for permission. → **Do:** leave them out where nobody asked, as `TreeWalker` does.
- Swift joins an accent with the character before it, also a slash or a space. → **Do:** cut paths and git's output by bytes. (`PathTools`, `GitStatus`)
- `/` and `/System/Volumes/Data` give the same `st_dev`, so staying on one disk by that number counts the startup disk's files twice. → **Do:** leave `/System/Volumes` out by name. (`StoragePlaces`)
- `du` and `fts` without changing folders give up on paths beyond 1,024 bytes, and their sum is then too small. → **Do:** walk them in pieces with `openat`. (`StorageFolder`)
- Disk events carry real paths: `/private/tmp`, never `/tmp`. → **Do:** compare by `PathTools.realPath`. (`FolderWatcher`, `Worktree`)

## Shell scripts and other programs

- In POSIX `sh`, a failed redirection on `exec` ends the script at once, without a word. → **Do:** use `command exec` and check the result. (2380927)
- An app started from the Dock knows only macOS's own PATH. → **Do:** ask through `LoginPath`.
- `tar` gets names with accents wrong without a UTF-8 `LC_ALL`. (`ToolRun`)
- The rehearsal of updates offered a stranger's update to a second made-up app, which never looked: it had the preferences of the first one, and Sparkle notes there when it last looked, for a week. Only the line "it never looked, so this proves nothing" kept that from passing as a refusal.
  → **Do:** clear the made-up preferences in between, and let every check of a refusal first prove that there was something to refuse. (`rehearse.sh`)
- `git log … | grep -q` in a script with `pipefail` says "not found" for something it found: `grep -q` stops at the first match, and git, still writing, fails. A version with something new now and then got the number of a mere fix, and the test of it failed in 1 run of 4.
  → **Do:** `| grep … > /dev/null`, which reads to the end, and give the test more text than a pipe holds, so that it fails every time. (`ship.sh`, `version.sh`, `ship-test.sh`)
- Homebrew keeps the entry that it installed an app with. `brew reinstall` and `brew uninstall` follow that one, and its `uninstall quit:` goes by the identifier, so it would also close a copy in daily use (read, not tried).
  → **Do:** try Homebrew in a folder with a prefix, home and `--appdir` of its own, with an entry that never had `quit:`. (`postflight_steps`)
- A file left by FXer can be from before a restart. → **Do:** store and compare the boot session. (2380927)
- Flags of coding agents and their names change often. → **Do:** read the agent's current documentation; never go by memory.
- `git check-ignore` refuses `--literal-pathspecs`, which `Git.run` always gives, with status 128. → **Do:** put `--no-literal-pathspecs` before the command. (`GitStatus.asking`)
- A program started with `posix_spawn` from one of macOS's background threads takes over which signals that thread holds back. git then told its helper to stop, the helper never heard it, and a failed fetch hung for ever. → **Do:** give it an empty signal mask and the usual signal handling (`POSIX_SPAWN_SETSIGMASK`, `POSIX_SPAWN_SETSIGDEF`). (`OnlineGit`)
- git fetches without a complaint when objects are missing in the repository that it borrows from by `alternates`, and only a later diff fails. → **Do:** ask with `rev-list --objects` after the fetch, and begin anew without borrowing. (`ReviewStore`)
- With `core.alternateRefsCommand` switched off for safety, git tells the server nothing about what it could borrow, and downloads everything again. → **Do:** name the project's commits by refs of FXer's own (`refs/known`) before fetching. (`ReviewStore`)

## Building and testing

- Compiling needs macOS: Linux containers have no Swift for this, so a change made there is unbuilt until a Mac has built it. Say so.
- Merging two green branches can give code that doesn't build, or lose half of a change in the window's code. → **Do:** build and run every check on
  the merge itself. (50b8977, b4fe3d1)
- `let a = f { … }!, b = f { … }!` as properties on one line: `b` runs the closure of `a`, without a warning (Swift 6.3). → **Do:** give each a line of
  its own. (`AgentSkillTests`)
- `theComments` failed once on GitHub's Mac: `fxer answer` ends when its request is gone, a moment before the listener in the test has noted the words. → **Do:** wait for what another thread notes, with a limit, and don't take the end of a program for it.
- `cancellingMidwayLeavesNothing` failed once on GitHub's Mac: the task that should cancel got its turn only after 300 MB were moved, because other tests filled the pool. → **Do:** let a test that must act in the middle of something do it from a `Thread` of its own.
- A file whose comment was settled came back as changed without a comment. The hidden check found it, the design had missed it. → **Do:** for each thing that can leave a list, ask which other list it falls into.
- GitHub counts a job that was skipped as passed. The checks skipped themselves for drafts, so as a condition for merging they would have let a change through that nothing had tried. → **Do:** no `if` on a job that a merge needs. (`noRequiredCheckSkipsItself`)
- A red run without a log: GitHub had no Mac free for 15 minutes. The job is then `cancelled` with no steps, as when somebody stops it, and only its annotation says "not acquired by Runner". A job that runs out of time is `cancelled`, too.
  → **Do:** start again only what says so, and never a run in which something else failed. (`restart-checks.sh`)
- `#require(x.mutating())` doesn't compile, because the macro holds `x` in a constant. It cost two runs on GitHub. → **Do:** call it on a line of its own and give `#require` the result.
- What the preview shows is not always what the file has: JSON is laid out afresh, long lines are cut. Comments took their numbers from there, and "Changed" was said of
  lines that nobody had compared. A review found both, after all checks had passed. → **Do:** ask `PreviewText.hasOwnLines` before using a line number, and have a state for "can't tell".
- "Only 191 of 192 checks were made" when all had passed: a message from macOS stood in the middle of an "ok" in the log. → **Do:** `setlinebuf(stdout)` in anything whose lines are counted. (`DevTools`)
- A check failed once in several runs because the random name of its folder, `oNwsyR`, matched the "one" that it typed. → **Do:** no random letters in the folder of a test. (`scripts/ui-test.sh`)
- Ask Again (Reply since the conversations) named the changed line beside the commented one: `Answer.Place.rows` are the rows to look at, and `line` is the comment's own. → **Do:** try every state that a command accepts. (`whatAskingAgainNames`)
- An agent in `.claude/worktrees/x` got the comments on the main folder, and what somebody wrote in such a worktree went to the main folder's list: both looked for the closest folder around a path, and a worktree can be inside its repository. A person with several agents asked.
  → **Do:** ask `Looking.folder(around:in:)` with the project, and try a worktree beside the repository and one inside it. (`commentsApart`, `theComments`)
- Shortcuts with three of ⌃⌥⇧⌘ were hard to press, and a person said so at a first look. → **Do:** two at most, or a button. A free combination isn't yet a good one. (`noShortcutTakesThreeModifiers`)
- A text with a higher compression resistance than the split view's holding priority (260) pushes the divider: a JSON file's long facts made the preview wider. → **Do:** keep names and facts below it. (`PreviewView`)
- The bar of changes looked right in every picture, and turned its buttons into empty pills once there were comments and kept changes as well. `--edges` had shown that very bar, but measured only the window.
  → **Do:** look at a bar with all there can be, in the narrowest window, and measure its buttons. (`SelfTestNewer.trackedAgent`)
- A Swift for Linux from Docker's `swift` image can try single pieces of code that need no macOS. It can't build FXer.
- `#expect(a && try b)` doesn't compile. → **Do:** write two expectations. (e21479a)
- Show Changes selects its first row, so the footer says “1 of 2 selected” and not “2 items”. A check written without a Mac expected the second, and the app was right. → **Do:** before mending the app, print what it said, and bring about what a check relies on. (`SelfTest.footer`)
- A check gave the preview lines of its own while a file was still being read, which then took their place. Two arrows were left behind the words “Nothing selected”, counted as there, and the click on one hit the words. It showed only when the check before had failed and taken its time.
  → **Do:** `stop()` a view before giving it something made up, and count only what `isHiddenOrHasHiddenAncestor` lets be seen. (`SelfTestLines`)
- `press` in the self-test sends only keys listed in `codes`; a missing one is not sent and looks like a fault of the app. (e14e3f2)
- AppKit's mouse loops (split views, titles) return only when the drag is over. → **Do:** put the rest of the drag in the queue first, and start
  them from `RunLoop.main.perform`. (`EdgeCheck.swift`)
- A window that was never shown has no number, ignores `sendEvent` and has no real pointer. → **Do:** hand events to the view or `EdgeResizer`
  directly, and name what this leaves unproven.
- Hidden windows have no text input: Return and Escape reach a field only through `doCommand`. (`SelfTestNewer`)
- The first test with a real agent still passed without the words about `fxer review` in the agents' instructions: the agent found the command in `fxer --help`. → **Do:** break what a scenario should catch and see it fail,
  and look at what the agent did first, not only at what came of it. The first check for that passed as well, because the agent had put the command into a variable: try such a check on the saved transcripts. (`scenarios/review-comments/check`)
- With the Mac locked and the display asleep, `hidden` fails two checks of 583, also on main: a theme is pressed, the pointer is dragged off it and let go, and the theme is chosen all the same. Plain clicks pass. The cause isn't proven;
  it may be the zoom by which macOS measures events out of the queue. → **Do:** before looking for a fault in a branch, run the step on main in the same state of the Mac, and try once more with the display on. (`ClickCheck.themeClicks`)
- `scripts/env.sh` can be sourced from bash only, not from zsh.
- Crashing test copies make macOS ask the person whether to reopen their windows. The next test copy then hangs.
  → **Do:** start it with `-ApplePersistenceIgnoreState YES`, tell the person, and close only your own copies.
- An app comes to the front only when started with `open -n -W … --args`, not by its binary. (`ui-test.sh`)
- `bench.sh` and `sky-check.sh` need no keyboard, but do show windows: not while the screen is in use.
- `CGEvent.postToPid` does nothing, silently, without the Accessibility permission, so a test with it proves nothing.
- While the Mac is locked, or nothing of a window can be seen, AppKit's animations don't run: the sidebar says that it is collapsed and is still there.
  Pictures "without the sidebar" were the list once more, and passed. → **Do:** switch movement off for pictures (`Motion.isStill`). `compare-pictures.swift` refuses
  two scenes that look alike. (`pictures.sh`)
- Two versions photographed at the same moment show the same "51 seconds ago", until one is a second late. → **Do:** give everything in a sample a fixed
  date, commits too. (`pictures.sh`)
- `gh api …/logs` works here and failed on GitHub's own machine: a newer `gh` refuses text with colours unless `--allow-escape-sequences` is given, which an older one doesn't know. The page waited 45 minutes for checks that had passed.
  → **Do:** try both, and stop asking after a few answers that are no answers. (`what-changed.py`)
- A pull request that conflicts with main gets no run at all, so neither checks nor a new page, and GitHub says so nowhere but in `mergeable`. → **Do:** after a push without a run, look there first. (pull request 20)
- Of 81 pictures of the very same app, four differed on GitHub's Mac: the three of the welcome, where macOS drew the app's icon in another way for each copy, and one that showed the name of its own folder. Mended, that one differed again in one run of two: the list showed when its file was changed, to the minute. Setting the file's date back didn't help, because the list doesn't always read it again.
  → **Do:** after a change of `pictures.sh`, compare a version with itself, and let both versions show the same paths and no time of now. (`pictures.sh`, `DevTools`)
- The pictures of work done after 0.8.0 were compared with 0.7.3, because the version number is only raised at the next release. Nine differences that were
  nothing new could have hidden a real one. → **Do:** ask git which release came before, not `Info.plist`. (`pictures.sh`)
- The display went to sleep in the middle of the check with the real pointer, and 85 of 395 failed: a pointer that a check moves doesn't count as somebody at the Mac.
  → **Do:** run what needs the screen under `caffeinate -d`, and end with STOPPED when nobody could see a window. When many failures begin at one moment, look into `pmset -g log` first. (`check.sh`, `SelfTest.darkness`)
- A new check passed in a hidden window and failed on the screen: only there the sidebar slides, and a click during the slide turned it around. → **Do:** wait for `isSliding` to end. (`SelfTestSides`)
- Four parts merged after 0.12.0 had only run in hidden windows, and on the screen 64 checks failed for four mistakes of their own: Escape was sent directly after keys that waited in the queue, so it came first; widths were measured while the sidebar slid;
  a panel was closed that had never been opened; and the border of a hidden column was dragged. → **Do:** run `screen` and `edges-on-screen` before a branch with new checks is merged, not only before a release; between a queued key and the next one, check what the first did. (`SelfTestTalk`, `SelfTestFocus`, `EdgeCheck`)
- A window that was made narrow while the places slid in grew again when they were there. The change had passed on a locked Mac, where nothing slides. → **Do:** run `sky` and `screen` with the Mac awake after changing `Sides`. (`Sides.widthBefore`)
- A check pulled at the borders of two columns that were hidden: an earlier part had dragged the preview wide, and that is remembered for every window now. It had passed only while those drags failed. → **Do:** let each part of a check set what it relies on, and check first that it is there. (`EdgeCheck.leftoversOnScreen`)
- Whether the screen is locked: `CGSSessionScreenIsLocked` in `ioreg -n Root -d1`, not `IOConsoleLocked`.
- On a Mac slowed down on purpose, Undo in Storage left a row out for good: the thing had left the Trash before the ledger of Undo said so, and that was taken for "somebody emptied the Trash". → **Do:** what is read from the disk while an operation is active says nothing about it: look again when it is done.
  (after 0.13.0, `StoragePlace.trashWasEmptied`)
- A check selected a row once, before a slow Mac showed it, and asked for the preview anew every 50 ms, which each time stopped the one that was coming. It gave up, left its folder tracked, and six checks after it failed, too. → **Do:** select with `SelfTest.pick`, ask again only after a while,
  and tidy up also after giving up. A slow Mac is `taskpolicy -b` with a few busy loops beside it: that repeated GitHub's failure at the first try. (`SelfTestLines`)
- A check clicked a button in the same moment in which the card above it got shorter. The window had not laid it out yet, so the click went to where the button had been. It failed in 10 of 20 runs on a slow Mac. → **Do:** click with `SelfTest.click`, which lays out first.
- The window of the hidden checks was unknown to the app, so nobody told it when an operation had changed files, and it looked again later than a real one. → **Do:** give a check's window what the app gives its own. (`SelfTest.runHidden`)
- Several runs at once in the background class (`taskpolicy -b`) are the best slow Mac: 20 runs of three parts, four at a time, took 25 minutes and repeated every failure that GitHub had shown.
- Stopping a test script can leave its app running. → **Do:** find it by `--self-test` and stop only that one.
- Test runs that shared the real preferences changed the saved tabs and recent folders. → **Do:** only debug builds, through the scripts.
- The manual's check passed with a shortcut that belonged to another command: it asked only whether some command has it. It also never looked at buttons, settings, limits, or the shortcuts
  in the app's own tips. → **Do:** compare the name together with the shortcut (`docs/commands.txt`), and let a test fail for each new thing until the manual or a list with a reason names it. (`ManualSyncTests`)
- macOS 26 put the icon on a grey plate at 16 and 32 points at 1x, with every margin, and whether stored as ARGB, as the older RGB with a mask, or as PNG, which also shows as coloured noise.
  → **Do:** leave those two out of the icon file, so that macOS makes them from the larger ones, and look at `NSWorkspace.shared.icon(forFile:)` in every size, not at the drawing. (`make-icon.swift`)

- **Faults put in on purpose hide each other when they are tried together.** 28 of them in five groups all looked noticed; three of a group had no failing
  check of their own, and one was a real guard that nothing tested. → **Do:** group them to save time, but name the check that belongs to each, and try
  alone what has none. (`SelfTestStorage`, a late count)
- “The preview takes its share of a wide window” failed once, and the guess written down was a window that had just grown. It was a real fault: the message of the check before, with two long names, pushed the preview to 280 of 1,607 points for its three seconds, and a check gives up after three seconds as well.
  The numbers in the note, 280 and 1,607, came out again at the first try with the version of that day. By then a person had met the fault, and it was mended for another reason. → **Do:** try a failure on the version it happened in, look for what was still on show from the check before, and check an effect while it lasts, not after it. (`SelfTest.longNames`)
- “The toolbar's symbols are missing” in a picture on a busy Mac: they were there, white on white. macOS turns glass and the symbols on it dark or light by what the window server sees behind them, and our pictures paint the glass themselves, in the window's colours. 1,000 pictures and 1,100 windows with the display off never showed it;
  one of the bad pictures, kept since, did when it was looked at closely, and turning the glass dark on purpose gave the same picture to the last point. → **Do:** keep a picture that went wrong, and look at it enlarged before trying to get another. (`PictureCheck.settleGlass`)
- Of GitHub's pictures one now and then had white pages in place of the files' icons: macOS gives those while its service for icons doesn't answer. → **Do:** wait for what is missing, with a limit, and not for a time. To see it here, take the picture under `sandbox-exec` with `iconservices` denied. (`PictureCheck.waitForIcons`)
- Terminal had an empty icon in the made-up list of apps: it isn't in `/Applications` but in `/System/Applications/Utilities`. → **Do:** give made-up data real paths, and check such a list with what the app finds by itself. (`PictureCheck`, `SelfTest.terminalIcon`)

- **A made-up home asks no questions, the real one asks many.** The storage view passed every check, and on the first real disk macOS asked about folder after folder, and one forgotten folder of 800,000 others kept
  everything large waiting. → **Do:** let a test play the question (`StorageCounter.onRead`), and look at the 20 largest things of each kind on a real disk before calling a view of it done. (`StorageKindTests`)

- **`security import -x` does nothing for a `.p12` file, and doesn't say so.** The key could be taken out of the keychain as before, and only a test that looked noticed. → **Do:** bring in the key alone as an RSA `.pem`, then the certificate,
  and read the attribute `0x10` (extractable) afterwards. (`signing-setup.sh`)
- A test tried to export a key, to show that it can't be done, and macOS put a question on the screen of somebody at work. → **Do:** read what a keychain says about a key instead of trying it, allow beforehand what a test needs, and give every call of `security` a time limit.
  A made-up `login.keychain-db` doesn't take its own password, so give it another name. (`signing-test.sh`)

## Working with the person

- Words of our own for a known thing aren't understood: "seen" and "put back" had to be explained after a whole tour, "keep" and "discard" are known from
  git and agents. A step to turn something on was missed or found tedious. → **Do:** use the known word, and let a feature start by itself where that is safe.

- The person doesn't code and tests by using the app. Give the cause in one sentence, what to try, and what wasn't tested.
- Screen, real pointer, install: each needs a go-ahead for that version. Prepare everything first, then ask once for the whole run.
- Save the replaced app, so that a bad release can be taken back at once. Every release was saved by hand and none was ever cleared, until a person found FXer apps all over the disk.
  → **Do:** install with `scripts/install.sh`, which keeps one, and put away trial builds with the work they were for. (0.12.0)
- The first `install.sh` looked for an open FXer by its path in the list of programs, and would have replaced an open one: macOS wrote `/var` where git said `/private/var`. It was written where the tests could only run with stand-ins. → **Do:** ask `lsof` for the file itself,
  and run a script's tests on a Mac before trusting it with the app in daily use. (`InstallScriptTests.whatIsWrongChangesNothing`)

- **A person said that a new file takes no comments on its lines, and by the code it did.** Its lines had no colour, no sign and narrower numbers, so it looked like something only to read, and nobody tries a click there. New Markdown even opened as a page without lines.
  → **Do:** give a new file the look of a changed one, and when somebody says that something can't be done, compare what they see with the place where they can do it. (`isWhollyNew`)

- **In a narrow preview, a click on the number of a line that wraps sometimes did nothing.** With `allowsNonContiguousLayout`, macOS answers which letters are at a place by a guess, until those lines are laid out, and the guess was a line far below. The next question got the right answer, so every look into it hid the fault.
  → **Do:** `ensureLayout` for an area before asking what is in it. A check that first asks where the line is lays it out by that, so click several times after asking once. (`SelfTestComments`, lines that wrap)
  That was not enough: right after the file changed, the area itself is at a guessed height, and a click was taken for a line up to three below.
  → **Do:** find what was clicked among all rows on show, the same way as they are drawn, and never by asking for one point.
- **In a window about 890 points wide the preview trembled for ever**, once a list of changes had been open: between two widths and with every line wrapped anew. The bars above the list need more than its usual least width. Asking for the preview's usual width made the split view wider than the window,
  macOS took that back, and both looked like another width, so it was asked for again. Every check passed; once in eleven runs a click was lost, because the text moved under it.
  → **Do:** ignore the news that one's own change makes. And a check that fails once has a cause: log what moves, instead of running it again. (`PreviewWidth`, `half a screen: … comes to rest`)

- **A message at the bottom moved the preview's edge, and moved it back two seconds later.** It didn't hold the window wide, but it was stronger than the dividers inside it, and it may only take a part of the bar, so the list had to be as wide as that asked for.
  → **Do:** give whatever shows a text of any length less resistance than every divider beside it (260), not only than the window (500). (`SelfTestNewer`, "no message moves its edge")
