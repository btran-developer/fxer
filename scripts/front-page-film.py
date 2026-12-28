#!/usr/bin/env python3
"""Puts the pictures of scripts/front-page.sh together: the film for the front page, and its smaller pictures.

  python3 scripts/front-page-film.py DIR     needs Pillow
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SHOTS, OUT = Path(sys.argv[1]), ROOT / "docs/screenshots"
WIDTH, HEIGHT, STRIP = 960, 587, 52
FONT = ImageFont.truetype(ROOT / "Resources/Fonts/ZenMaruGothic-Bold.ttf", 23)

# The picture, how long it stays in milliseconds, and the words below it. The same words twice are one scene.
SCENES = [
    ("list", 2200, "Your project, its branch and what changed"),
    ("palette-t", 260, "Command-K goes to anything"),
    ("palette-ti", 260, "Command-K goes to anything"),
    ("palette-tid", 260, "Command-K goes to anything"),
    ("palette-tide", 1500, "Command-K goes to anything"),
    ("code", 2000, "Code in colour, beside the list"),
    ("changes", 2600, "Command-G shows what changed"),
    ("columns", 2200, "Command-3 shows columns that never scroll sideways"),
    ("storage", 2600, "Command-4 shows what takes up the space"),
    ("list", 1300, "Uncommitted changes bring rain"),
    ("clear", 2200, "Commit, and the sky clears up"),
    ("dusk", 1700, "Two more themes: Before nightfall"),
    ("door", 1900, "And Beyond the door"),
]


def picture(name):
    return Image.open(SHOTS / f"{name}.png").convert("RGBA")


def rounded(image, radius):
    big = Image.new("L", (image.width * 4, image.height * 4))
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * 4, fill=255)
    image.putalpha(big.resize(image.size, Image.LANCZOS))
    return image


def frame(name, words):
    """The window, and its words on a strip of their own that reads on a light and on a dark page."""
    whole = Image.new("RGBA", (WIDTH, HEIGHT + STRIP), "#16324a")
    window = rounded(picture(name).resize((WIDTH, HEIGHT), Image.LANCZOS), 14)
    whole.alpha_composite(window)
    ImageDraw.Draw(whole).text((WIDTH / 2, HEIGHT + STRIP / 2), words, "#ffffff", FONT, "mm")
    return rounded(whole, 14)


frames, times, last = [], [], None
for name, stay, words in [*SCENES, SCENES[0]]:
    now = frame(name, words)
    if last and last[1] != words:
        for step in (0.25, 0.5, 0.75):
            frames.append(Image.blend(last[0], now, step))
            times.append(50)
    if len(times) < 1 or last:
        frames.append(now)
        times.append(stay)
    last = (now, words)
# It ends in the beginning.
frames.pop(), times.pop()
film = OUT / "film.webp"
frames[0].save(film, save_all=True, append_images=frames[1:], duration=times, loop=0, quality=82, method=4)
print(f"{film.name}: {sum(times) / 1000:.1f} s, {film.stat().st_size // 1024} KB")

for name, shown in {"list": "light", "palette-tide": "palette", "filter-ts": "filter", "changes": "changes", "columns": "columns",
                    "icons": "icons", "storage": "storage", "dusk": "dusk", "door": "door", "dark": "dark", "info": "info"}.items():
    image = picture(name)
    image = image.resize((310, image.height * 310 // image.width) if name == "info" else (1080, 660), Image.LANCZOS)
    path = OUT / f"{shown}.png"
    rounded(image, 13).save(path, optimize=True)
    print(f"{path.name}: {path.stat().st_size // 1024} KB")
