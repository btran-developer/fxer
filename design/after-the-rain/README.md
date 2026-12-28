# After the rain

FXer's look: a painted sky behind the sidebar and toolbar, with the files on a calm sheet in front of it.
The pictures here are mockups of the target. `colours.json` holds the exact values, and the SVG files hold the artwork.
All of it was drawn for FXer. Use nothing from any film, and nothing whose licence is not free.

## The window

- The sky fills the window behind the sidebar and toolbar: three stops, `sky[0]` at the top, `sky[1]` at 55 %, `sky[2]` at the bottom.
- Everything else (project bar, list or columns, preview, path bar) sits on one sheet: colour `sheet`, corner 14, a soft shadow,
  8 points from the right and bottom edges, starting under the toolbar. Behind text the sheet is opaque.
- Clouds stay in two places: bottom left, under the places, and top right, behind the toolbar. They are anchored to those corners
  and never stretched. A wider window shows more sky, and a narrow or short one lets the clouds go before they reach any text.
- With the sidebar hidden, only the toolbar shows sky. In full screen and in tabs it must look intended, too.
- An inactive window fades the scenery a little, as macOS dims its own controls.

- The clouds are painted, not flat: loose and rolling, warm white where the light comes from, soft and bluish below.
  `clouds/paint.py` paints them and replaces the flat ones in the SVG files. Light falls in soft shafts: three when it is clear, a faint one through the rain.

## The weather

| Weather | When | Button in the project bar |
|---|---|---|
| Clear | git reports nothing to commit | sun, "All clean" |
| Light rain | uncommitted changes | rain cloud, "5 changes" |
| Storm | unresolved conflicts | storm cloud, "2 conflicts" in red |
| Still | no project, no git, or git's answer isn't there yet | none, or as before |

- It crosses over in about a second, and only when the state changes. Nothing moves on its own: no falling rain, no timers.
- With Reduce Motion it changes at once. The words always say the same as the picture.
- In dark mode the same four states play at night. The storm has only light artwork here, so make its night version from the same shapes.
- "Unclear" files and "Recent files" keep the words that they have now.

## Details

- Selected row: `sel`, corner 7, inset 6, with two faint slanted glints at the right. Without the keyboard focus: the system's grey idea in this palette.
- Changed files keep their letters. Folders with changes inside get a drop in `mark` in place of the dot.
- Path bar: small drops between the folders in place of the chevrons.
- Plain folders use `folder-light.svg` and `folder-dark.svg`. Folders with an icon of their own, apps and all files keep their real icons.
  The simple file icons in the pictures are stand-ins, not a request.
- Titles (window title, What Changed, headings in empty folders and in the first launch window) use Zen Maru Gothic Bold (SIL Open Font License).
  Everything else stays in the system font. Names that the font can't show fall back to the system font.
- Empty folder: a small cloud with a ray of light, "Clear skies". Other empty states keep their words.
- Finished operation: a small sun. Progress is a round bar in `sel`.
- App icon: `app-icon.svg` was the first one. The icon in use is `scripts/app-icon.svg`, a fox, to go with Beaky and Puddle.

## Settings

"Scenery": Full, Soft or Off, Full to begin with. Soft fades the artwork to about 40 %. Off leaves plain colours, with the palette, icons and words in place.
"Increase contrast" and "Reduce transparency" in macOS act as Off.

## Must stay true

- Text at 4.5 to 1 or better on whatever is behind it, sidebar and toolbar included, in every weather, light and dark. The self-test measures it.
- No slower: opening a folder, scrolling, resizing and idle CPU stay within the numbers from before. Draw the artwork once per size and
  appearance, then keep it.

## While this branch lives beside main

- Build, test and start copies only through the repository's scripts, never by opening a test build directly: earlier test starts changed the owner's real preferences.
- The separate copy must share no preferences, saved session or undo history with the app in daily use. Check that its bundle identifier really separates all three.
- Sign through `scripts/build.sh` with the existing certificate. Never recreate or change its keychain, or macOS asks for folder permissions again.
- Leave `~/dev/fxer/build` and `~/dev/fxer/.build-release` alone: a swap to 0.5.0 may still be waiting there.
- Quit copies only by the process id you started, never by name.
- Benchmarks: 10,000 files under 150 ms, inside a project too. Run them when nothing else is building.
- Some small spacings are still in the views. Moving them into `Theme.swift` goes in commits of its own, so that fixes from main merge easily.
