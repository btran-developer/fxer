# Features and limits

Everything FXer can do, and what it can’t do yet. __This is a list to look things up in__; the other pages explain how to use them.

__Every command is in the menus and in ⌘K.__ Help ▸ Keyboard Shortcuts (⌘/) lists their keys. Point at one there to read it in words.

The signs are ⌘ Command, ⇧ Shift, ⌃ Control, ⌥ Option, ⌫ Delete and ⇥ Tab.

## What FXer can’t do yet
<!-- find: missing, limits, limitations, not supported, gallery, tags, batch rename, put back, contents, commit, rar, 7z -->

| Not there | Until then |
| --- | --- |
| Gallery view | Icons (⌘1), with the preview beside them |
| Placing icons by hand | They stand in the order you sort by |
| Archives with a password, rar and 7z | Another app |
| Choosing the app for a whole kind of file | Finder’s Get Info. FXer’s changes one file |
| Tags | Finder |
| Renaming many files at once | Finder |
| Put Back, and seeing what is in the Trash | Finder. ⌘Z brings back what FXer moved |
| Searching the text inside files | Your editor, with ⇧⌘E |
| Committing, pulling and switching branches | Your terminal, with ⇧⌘T |

**File ▸ Show in Finder** takes you to the same file there.

## Known limits
<!-- find: restrictions, maximum, how many, 1 MB, network, icloud, external disk, undo limit -->

### Looking at files

| About | Limit |
| --- | --- |
| Sidebar | Holds folders, not files. They can’t be renamed or grouped there |
| Columns | Widths you set last until the tab is closed. The preview’s share of the window is kept |
| List | In a narrow window it leaves out the kind, then the size, then the date. They come back with the room |
| Preview beside the list | In half a small screen only this or the sidebar has room. The one opened last stays, and the other comes back with the room. The narrowest window has neither |
| Storage | Lists the 200 largest places, and the 200 largest things of each kind. The rest is one number |
| Storage and the Trash | What you move there takes up space until you empty it. That can free less than it says: copies often share their space, and each is counted in full |
| Storage, left out | The private data of other apps. Folders that macOS asks about, such as Desktop and Pictures, until Count Them Too or until you open them there |
| Storage, when it counts | Only when you ask. Other changes show after a Refresh, ⌘R. New windows and tabs never begin with it |
| Text preview | The first 1 MB. Colours up to 400 KB. Lines over 2,000 letters are cut |
| Differences in a list of changes | The first 2 MB of what differs. Colours up to 5,000 lines |
| ⌘K | Up to 200,000 names in one project |
| Filter with subfolders | Up to 5,000 results |
| Latest screenshot | Pictures only, in the folder where macOS saves them now |

### Changing files

| About | Limit |
| --- | --- |
| Undo | 100 steps, until the Mac restarts. Redo ends when you quit |
| Get Info | Changes the item itself, not what is in a folder. Only for items that are yours. Owner and group stay as they are |
| Empty Trash | It can’t be undone. Finder does it, and macOS asks once whether FXer may control Finder |
| Empty Trash, last moment | Something added just then, or to a folder already in the Trash, goes too |

### Git and worktrees

| About | Limit |
| --- | --- |
| Not Committed | Up to 5,000 files |
| Branch | Up to 5,000 files. Only commits. Needs the commit where the branch began, which a clone of only the latest commits doesn’t have |
| Git LFS | A ? means FXer can’t tell whether the file changed |
| Worktrees | FXer lists them, up to 2,000, and takes you there. It doesn’t make or remove them |

### Reviewing an agent’s work

| About | Limit |
| --- | --- |
| Review Changes | Goes back to what you last kept, not to steps in between |
| Its size | Up to 50,000 files in a folder on the Mac’s own disk, and 5,000 in the list |
| What it leaves out | Git’s own files, other worktrees, empty folders and what tools make, such as `node_modules` |
| How long copies stay | Until you choose Stop Tracking Changes, or 30 days after the folder is gone |
| What it lists but can’t discard | Files over 1 GB, and those that were only in iCloud |
| Discarding lines | Only in changed text files. Not in new, deleted or staged ones, over 20 MB, or where only the beginning of the difference is shown |
| What it doesn’t notice | A name that only changed between small and capital letters, and a change of permissions alone |
| Comments | On lines only in text, on a whole file always |
| Comments on lines | Not where FXer shows other lines than the file has, as in JSON formatted for reading. Its differences take them |
| Comments and branches | They belong to the folder and stay when you switch its branch. Your agent is told on which one you wrote them |
| Comments on another branch or an MR | Kept by themselves. No agent gets them and there are no answers. They go 30 days after you last copied them, or when you remove them |
| MR or PR | From https and ssh, by GitHub’s and GitLab’s numbers. One that was merged shows no files. What was fetched goes 30 days after you last opened it |
| Comments, once more | The last ones can be handed over again until there are new ones |
| How long comments stay | Until you settle them. One that your agent got goes after 30 days in which nobody said anything, and so do those in a folder that was gone for 30 days |
| What an answer shows | Bold words, lists and code. Everything else stays plain text |
| Check the Answers | Only in tracked folders. Tells that lines changed, not that they are right |
| What counts as changed | Not lines that only moved. Nearby means that at most one unchanged line is in between |
| When it can’t tell | Files that Review Changes leaves out or can’t copy, text over 20 MB, and lines that had changed already when your agent got the comments |

### Other apps and disks

| About | Limit |
| --- | --- |
| `fxer selection` | Only while FXer is open, and only the window you used last. A name with a line break in it is printed in quotes |
| `fxer review` | Only while FXer is open, and in the folder of the project or below |
| `fxer review` in a sandbox | An agent that may not write to temporary folders is told to ask you to click **Copy Comments** |
| `fxer answer` | Only while FXer is open, up to 2,000 characters, and in the folder of the project or below. Your agent’s last words count |
| `fxer manual` | Finds words as the manual writes them, in English. Works while FXer is closed, too |
| “Show in Finder” in other apps | Some apps always use Finder. Some notice only after a logout |
| Network disks | Changes may need ⌘R |
| iCloud Drive, network and external disks | Little tested so far. __Keep a backup of what you move there__ |

## Getting around, in short

| Feature | How |
| --- | --- |
| Open | Return, double-click, ⌘O or ⌘↓. Several folders each get a tab |
| Go up | ⌘↑ or the ↑ button, with the folder you came from selected |
| Back and forward | ⌘[ and ⌘], with selection and scroll position |
| Jump to a name | Type its first letters |
| Go to anything | ⌘K or ⇧⌘G: folders, files, commands, paths, manual |
| FXer Manual | ⌥⌘/, or start with `?` in ⌘K |
| Open at a line | `src/main.ts:12:5` in ⌘K |
| Show in its folder | ⌘Return, in ⌘K or in results |
| Filter | ⌘F, with Subfolders to look deeper |
| Sidebar | Your folders, all disks and the Trash |
| Hide the sidebar | ⌥⌘S or the button above it, and again to bring it back. ⌃⌘S does the same, unless macOS or another app uses it |
| Your own places | ⌃⌘T, or drag a folder into the sidebar. Right-click to move or remove one |
| Places | ⇧⌘H Home, ⇧⌘D Desktop, ⇧⌘O Documents, ⇧⌘L Downloads, ⇧⌘A Applications |
| Path at the bottom | Click any part. It also counts items and the selected size |
| Tabs and windows | ⌘T, ⌘N, ⌘W. They come back after you quit. Two tabs with the same name also say their branch or folder |
| Switch tabs | ⌃⇥ and ⌃⇧⇥, or ⇧⌘] and ⇧⌘[. ⌘K lists the open tabs too |
| Live updates | Changes from other apps appear by themselves. ⌘R reads the folder again |

## Views and previews, in short

| Feature | How |
| --- | --- |
| Icons | ⌘1. Pictures of your files. ⌘+ and ⌘- or the slider change their size: Larger Icons, Smaller Icons |
| List | ⌘2. Name, date, size and kind |
| Columns | ⌘3. Earlier folders shrink to strips, and the preview stays at the right |
| Storage | ⌘4. What takes up the space in a folder or on a disk, by kind and by place. Move to Trash works there, and ⌘R, Refresh, counts again |
| Column widths | Drag the line between columns or the edge of the preview. Double-click to fit, or for the preview’s usual width |
| Sort | Click a title, or ⌃⌘1 name, ⌃⌘2 date, ⌃⌘3 size, ⌃⌘4 kind |
| Folders First | In the View menu. Keeps folders on top when you sort by date or size |
| Hidden files | ⇧⌘. |
| Preview | Space: code in colour, Markdown as a page, JSON laid out, archives as a list of what is in them |
| Long lines | Wrapped. The button above the code turns that off |
| Large text files | A coloured bar says how much is shown, and opens the file in your editor |
| Preview beside the list | ⇧⌘P. Drag its edge for another share of the window. FXer keeps that for every window and tab, in columns, too |
| Quick Look | ⌘Y, for any file |
| Resize the window | Drag a side or a corner. Double-click one to reach the edge of the screen. Hold Option to resize from the middle |
| Full screen | fn F or ⌃⌘F, or the green button |

## Files, in short

| Feature | How |
| --- | --- |
| Copy and paste | ⌘C and ⌘V, also to and from Finder |
| Move | ⌘X and ⌘V, or ⌘C and ⌥⌘V |
| Duplicate | ⌘D |
| Drag and drop | Moves on the same disk, copies to another. Option copies, Command moves |
| Name already taken | Keep Both, Merge Folders, Replace, Skip or Cancel, for one or for all |
| Rename | F2, or a slow second click on the name |
| New folder | ⇧⌘N |
| New file or folder by path | ⌥⌘N |
| Compress | File menu or right-click. Makes a zip beside the selection |
| Extract | Return or double-click on a zip, tar, gz, bz2 or xz file. Unpacks beside it |
| Unsafe archives | Links that lead elsewhere are left out, and an archive that writes elsewhere is refused |
| Get Info | ⌘I. Size, dates, picture size, last commit. Follows the selection |
| Change in Get Info | The app for one file, permissions, lock. ⌘Z takes it back |
| Check a download | SHA-256 in Get Info |
| Move to Trash | ⌘⌫, or drop on Trash in the sidebar |
| Empty Trash | File menu, or right-click Trash in the sidebar. Always asks first |
| Undo and redo | ⌘Z and ⇧⌘Z, also after you quit |
| Large copies | Progress and a stop button. Stopping leaves nothing half-copied |

## Projects, in short

Known by git, or by the files of Node, Swift, Rust, Go, Python, Java, Ruby, .NET, Docker Compose, Make and just.

| Feature | How |
| --- | --- |
| Project’s name | Beside the toolbar’s arrows, with the folder you are in, such as “harbor / src” |
| Menu on the name | Click it for the project’s folder, its worktrees and what it is made with |
| Project bar | Branch, commits ahead or behind, number of changes, and Run |
| Go to Project Root | ⇧⌘↑, or in the menu on the name |
| Marks beside files | M changed, A added, U new, R renamed, D deleted, ! conflict, a drop of rain for changes inside a folder (a comet or a keyhole in another theme) |
| Badges on folders | The languages of each project, such as JS or JS +1. Point at one to read them |
| Go to Another Worktree | In the menu on the project’s name: the five used last |
| All worktrees | From that menu or the Project menu, to search by typing. Shows each one’s branch, place, changes and when it was last used |
| Show Changes | ⌘G. One place with a switch: **Not Committed**, **To Review**, **Answers** and **Branch** |
| What ⌘G opens | The list of changes, at **Not Committed** or **To Review**: whichever you used last, or the other when that one is empty |
| Not Committed | Everything since the last commit, your own work and your agent’s. Without git, **Recent** has the files from the last hour or day |
| Review a Branch or MR… | **Branch** in the switch. Every file a branch would change in its target, with the number of lines. Also for branches you aren’t on |
| Review an MR or PR | Type its number or paste its link in the list of branches. Your branches and files stay as they are |
| Fetch the MR Again | **Fetch Again** beside the names, or ⌘R in the list of branches. Gets the latest version of an MR or PR |
| Choose Target Branch… | Where the branch would go. FXer begins with the remote’s main branch and remembers what you choose |
| Difference | Space or ⇧⌘P in any list of changes |
| Focused Layout | ⌘E in any list of changes, or the arrows above the code. The code gets nearly all of the window, beside a narrow list of files, with the other lists above it and what you can do below it. Escape leaves it |
| Review Changes | ⌥⌘G, or **To Review** in the switch. What is new, changed or deleted since you last chose Keep, whoever did it. With or without git |
| Track Changes Here | Starts it by hand. By itself it starts with an agent in a project. **Stop Tracking Changes** deletes FXer’s copies |
| Keep Change | ⇧⌘M. **Keep All Changes** takes the whole list, and **Review Kept Changes Again** lists the last ones again |
| Discard Change | Project menu or right-click, wherever the file is listed. Brings the file back as you last kept it. ⌘Z takes that back |
| Discard one change | The arrow beside it in the preview. **Undo** is right below |
| Discard Selected Lines | Drag over their numbers in the preview and click **Discard Lines**, or select their text and use the Project menu |
| Comment | ⌃⌘C, or click a line number in the preview |
| Comment on File | Right-click, or ⌃⌘C when no lines are on show. For “Remove this”, also for pictures and deleted files |
| Just Asking | Below the words of a comment. The agent is told to answer and to change nothing |
| Let an agent read your comments | Say “go through my FXer comments”. The agent runs `fxer review` |
| Copy Comments for Agent | **Copy Comments** above the changes, or below them in Focused Layout. All comments as one message, with files and lines. For agents that aren’t connected |
| Remove Comments… | **Remove…** above the files of an MR, or of a branch that you aren’t on. Takes away all you wrote about it, and asks first |
| Check the Answers | ⌃⌘G, or **Answers** in the switch above the changes. What became of each comment your agent got, with its lines before and after, and what else changed |
| Your agent’s own answer | Below your comment in **Check the Answers**, once your agent is connected. The agent runs `fxer answer`. It never settles a comment |
| Settle Comment | ⌃⌘M when it is fine |
| Settle All Comments | **Settle All** above the answers, below them in Focused Layout, or in the Project menu. Every comment that was answered or whose lines changed |
| Reply | ⌃⌘R, or **Reply…** above the file. Each comment is a conversation, and your agent gets all of it |
| Generated folders | Folded into one row with their size. View ▸ Quiet Folders in Projects turns it off |
| Clean up | Project ▸ Move Generated Folders to Trash |
| Run | ⌥⌘R. The project’s own commands, in your terminal, only when you pick one. Warp gets it on the clipboard |

## Other apps, in short

| Feature | How |
| --- | --- |
| Open in Editor | ⇧⌘E |
| Open in Terminal | ⇧⌘T |
| Open Agent Here | ⌃⌘A. Starts your AI agent in your terminal, in this folder |
| Open In Agent | File menu or right-click: every known agent on this Mac |
| Add Your Own… | Settings: another agent, by name and command |
| Let an agent see your selection | Say “look at what I selected in FXer”. The agent runs `fxer selection` |
| Ask your agent about FXer | Say “how do I … in FXer?” The agent runs `fxer manual` and answers from this manual |
| Let an agent show you a file | It runs `fxer show report.md` |
| Connect AI Agents | Settings ▸ Connect. Adds the command and a skill, both outside your projects |
| Copy Note for Agents | Project menu. The same as a text, for an agent without skills |
| Copy Path of Latest Screenshot | Edit menu, or type “screenshot” in ⌘K |
| Open In | File menu or right-click: every known editor and terminal on this Mac |
| Copy the full path | ⇧⌘C |
| Copy As | Path in Project, Path for the Shell, File Name, Markdown Link, GitHub Link |
| Show in Finder | File menu or right-click |
| The `fxer` command | Settings ▸ Connect |
| “Show in Finder” in other apps | Settings. Off until you turn it on |
| Dock icon | Drop a folder on it |

## Settings, in short
<!-- find: preferences, options, defaults, configure -->

Open them with ⌘,

| Setting | At first |
| --- | --- |
| Return key: opens, or renames as in Finder | Opens |
| Editor and terminal | The first one found |
| Theme: After the rain, Before nightfall or Beyond the door | After the rain |
| Scenery: Full, Soft or Off | Full |
| “Show in Finder” in other apps opens FXer | Off |
| AI agents and the terminal | Not connected |
| Track changes in a project when an agent starts there | On |
| AI agent | The first one found, then the one used last |
| Recent folders | Remembered, on this Mac only. **Forget** clears them |
| Keep FXer up to date | On, in a copy from the download page |

If the editor, terminal or agent you chose can’t be found, FXer uses another and says so in Settings. Your choice is kept.

The choices for Return, editor and terminal are also on the screen under Help ▸ Welcome to FXer.

## Updates, in short
<!-- find: update, new version, upgrade, latest, internet, privacy, version number -->

| Feature | How |
| --- | --- |
| Updates | Once a week FXer looks for a new version on its download page, and puts it in when you quit. **Keep FXer up to date** in Settings turns that off |
| Check for Updates | FXer menu. Looks right away. Not in a copy that somebody built from the code |
| Internet | Besides updates, only to fetch an MR or PR, and only when you ask for it. FXer sends nothing about you or your files |

## The weather, in short
<!-- find: sky, scenery, clouds, rain, storm, sun, moon, comet, door, background, wallpaper, theme, colours, look -->

| Feature | How |
| --- | --- |
| Sky | Behind the sidebar and the toolbar. In After the rain it is clear when there is nothing to commit, with rain for changes and a storm for conflicts |
| Theme | View ▸ Theme, or Settings: After the rain, Before nightfall or Beyond the door. Each has its own colours, and its own pictures for changes and conflicts |
| Scenery | View ▸ Scenery, or Settings: Full, Soft or Off |

The words in the project bar say the same as the picture, so you miss nothing with the scenery off.

## Look and accessibility
<!-- find: dark mode, light mode, theme, voiceover, reduce motion, contrast -->

- __Light and dark__ follow your Mac.
- __The sky__ doesn’t show while **Increase contrast** or **Reduce transparency** is on in System Settings. FXer’s Settings then say which one it is.
- __Movement:__ rows glide when their order changes. **Reduce Motion** in System Settings turns that off.
- __VoiceOver:__ everything you can use has a name for it. A full pass with VoiceOver itself is still to be done.
- __Contrast:__ FXer’s own colours are measured for it.
- __The font__ of the titles is Zen Maru Gothic, under the SIL Open Font License, which comes with the app.
