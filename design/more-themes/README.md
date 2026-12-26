# Two more themes

"Before nightfall" (`dusk`) and "Beyond the door" (`door`), beside "After the rain" (`rain`), which stays the default. The owner chose to build both as previewed.
`before-nightfall.png`, `beyond-the-door.png` and `settings.png` show the target, `colours.json` has the exact colours, `paint.py` draws the pictures in `Resources/Scenes`.
All of it was drawn for FXer. The names shown in the app are ours: never name a film in the app, the manual or a picture.

`app/` has pictures of the app itself, taken with `scripts/snapshot.sh` once both were built.

## What each shows

| | Before nightfall | Beyond the door |
|---|---|---|
| Clear | a comet | the door is shut |
| Rain | clouds and a loose thread | the door is ajar |
| Storm | the comet breaks apart | the door is wide open, with a red glow |
| Still | a quiet evening | only the meadow |

`Weather` stays as it is, and so do the words in the project bar. A storm by day darkens the window as today (`isDark` for every night and every storm).

## The pictures

Three for each theme, weather and appearance, in their final colours and at twice the size. Points:

- `air`, 640 x 320: bottom left, behind the ground. Never repeated.
- `ground`, 640 x 172: bottom left, repeated to the right as often as the window is wide. Its right end continues its left one.
  The door shows once: beside the welcome sheet the meadow goes on with the still picture, and in a window so small that only its head would show, the meadow is left out.
- `top`, 620 x 56: top right. Follows the rule of today's top clouds: it moves out to the right for the title, or goes.

Low ones follow the rule of today's low clouds, each for itself: the top edge is at `max(height - own height, end of the places + gap)`, so they sink behind the window's edge instead of reaching text.
Soft and an inactive window fade them as today. Off hides them and shows `plainSky`. No sun, streaks or beams in these two.

## Colours

A theme brings its own values for the names in `colours.json`; everything else in `Theme` (git, code, warm, notice) is the same in all.
The cloud in empty folders is not in the file: it has the cloud colours of the clear sky in `paint.py`. All of them hold also with the scenery off. The colours in the file pass 4.5 to 1 on page and panel, by calculation; `SkyCheck` has to measure the rest.

## Small signs

- In place of the drop (folders with changes inside, and between the folders in the path bar): a small comet, or a keyhole. In a box of 8 x 11, y downwards:
  comet: a dot of radius 1.9 at (2.3, 8) and a round-ended line of 1.4 from (3.4, 5.8) to (7.2, 1.6).
  keyhole: a dot of radius 2.7 at (4, 3.5) and a foot from (2.7, 5.9), (5.3, 5.9) to (6.1, 10.2), (1.9, 10.2).
- In the button for changes, in place of sun, rain cloud and storm cloud. See the previews: comet, loop of thread, two comets; door shut, ajar, open.

## Settings and menu

- Settings: "Theme" with three small pictures to click, named below, above "Scenery" with Full, Soft and Off. Each picture shows its theme in the Mac's light or dark, and as faint as the chosen scenery.
  The chosen one has a ring in the accent colour and a bold name. It is one group of radio buttons for the keyboard and VoiceOver.
- View > Theme has the same three, above View > Scenery. So they are in Command-K, too. No shortcuts.
- The sentence below Scenery belongs to the theme:
  - dusk: "An evening sky behind the window. Clouds and a loose thread drift in while a project has changes to commit, and a comet crosses when it has none."
  - door: "A meadow with a door behind the window. The door stands ajar while a project has changes to commit, and is shut when it has none."
  - Soft: "The same picture, much fainter." Off: "A plain background in the colours of the theme."
- A choice shows at once in every window, tab, panel and in full screen, without a restart.
