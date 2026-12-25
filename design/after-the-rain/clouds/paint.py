#!/usr/bin/env python3
"""Paints the clouds of FXer's sky: Resources/Clouds/*.png. Needs numpy, scipy and Pillow.

Nothing here comes from anywhere else: every cloud is a pile of round puffs, bent out of shape by noise, lit from the
upper right. A puff is crisp where the light meets it and melts away below, and smaller ones grow on its upper edge.

Each picture is grey, at twice the size, with the cloud in it twice: above how light it is, below how solid it is.
The app gives it the colours of the weather, which are in Theme.swift. Places and sizes are in Artwork.swift.

  paint.py               paints them all, and prints where each belongs
  paint.py --preview D   also puts whole skies in D, as the app arranges them
"""
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter, map_coordinates

S = 2
ROOT = os.path.dirname(os.path.abspath(__file__)) + "/../../.."
LIGHT = (0.55, -0.83)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(h, w, cell, rng, octaves=4, wrap=False):
    """Soft noise with a spread of about 1. With wrap, its left edge continues its right one."""
    out, amount, total = np.zeros((h, w), np.float32), 1.0, 0.0
    for o in range(octaves):
        size = max(2, cell / 2**o)
        columns = max(3, round(w / size)) if wrap else int(w / size) + 4
        grid = rng.standard_normal((int(h / size) + 4, columns)).astype(np.float32)
        if wrap:
            grid = np.concatenate([grid[:, -3:], grid, grid[:, :4]], 1)
        xs = np.arange(w) * (columns / w) + 3 if wrap else np.arange(w) / size + 1
        y, x = np.meshgrid(np.arange(h) / size + 1, xs, indexing="ij")
        out += amount * map_coordinates(grid, [y, x], order=3, mode="nearest")
        total += amount * amount
        amount *= 0.5
    return out / math.sqrt(total)


def body(x, y, w, h, n, rng):
    """The large puffs of one cloud: a rolling back that ends thin on both sides."""
    out = []
    for i in range(n):
        f = i / (n - 1)
        swell = math.sin(math.pi * f)
        out.append((x + (f - 0.5) * w, y - h * (0.35 * f + 0.5 * swell**1.2) + rng.uniform(-0.12, 0.12) * h,
                    max(2.6, h * 0.40 * math.sin(math.pi * min(0.97, f + 0.03)) ** 0.9 * rng.uniform(0.7, 1.1))))
    return out


def grown(puffs, rng, least=3.5):
    out = []

    def grow(x, y, r, depth):
        out.append((x, y, r, depth))
        if r * 0.5 < least or depth >= 3:
            return
        n = int((5 + rng.integers(0, 3)) * 1.1)
        for i in range(n):
            a = math.radians(-90 + (i + 0.5) / n * 230 - 115 + rng.uniform(-12, 12))
            far = r * rng.uniform(0.62, 0.9)
            grow(x + math.cos(a) * far, y + math.sin(a) * far * 0.92, r * 0.5 * rng.uniform(0.6, 1.25), depth + 1)

    for p in puffs:
        grow(*p, 0)
    # Farther up is farther back, and the large ones lie behind what grows on them.
    return sorted(out, key=lambda p: p[1] + p[2] * 0.55 - p[3] * 1.5)


def paint(w, h, puffs, base, rng, period=None):
    """How light and how solid, both from 0 to 1. With a period, the cloud goes around and can be repeated."""
    H, W = h * S, w * S
    n1, n2 = (noise(H, W, 34 * S, rng, wrap=bool(period)) for _ in range(2))
    f1, f2 = (noise(H, W, 9 * S, rng, 3, wrap=bool(period)) for _ in range(2))
    dx, dy = (n1 * 6 + f1 * 3) * S, (n2 * 6 + f2 * 3) * S
    tone, solid = np.zeros((H, W), np.float32), np.zeros((H, W), np.float32)
    puffs = grown(puffs, rng)
    top = min(p[1] - p[2] for p in puffs)
    for px, y, r, depth in puffs:
        for x in ([px - period, px, px + period] if period else [px]):
            X, Y, R = x * S, y * S, r * S
            m = R * 1.25 + 26 * S
            x0, x1, y0, y1 = int(max(0, X - m)), int(min(W, X + m)), int(max(0, Y - m)), int(min(H, Y + m))
            if x1 <= x0 or y1 <= y0:
                continue
            here = np.s_[y0:y1, x0:x1]
            yy, xx = np.mgrid[here].astype(np.float32)
            bend = min(1, 0.25 + r / 14)  # small ones would be drawn out into threads
            u, v = (xx + dx[here] * bend - X) / R, (yy + dy[here] * bend - Y) / (R * 0.94)
            edge = 5 * S / R
            a = 1 - step(1 - edge, 1 + edge * 0.4, np.sqrt(u * u + v * v))
            facing = u * LIGHT[0] + v * LIGHT[1]
            t = 0.12 + 0.88 * step(-0.75, 0.85, facing * 0.9 + n1[here] * 0.10 + f2[here] * 0.06)
            t *= 0.5 + 0.5 * min(1, max(0, (base - y) / (base - top + 1e-6))) ** 0.7
            if depth >= 2:
                t = t * 0.9 + 0.12
            a = a * (1 - step(-0.25, 0.8, -facing) * (0.35 if depth == 0 else 1))
            T, A = tone[here], solid[here]
            both = a + A * (1 - a)
            T[:] = np.where(both > 1e-4, (t * a + T * A * (1 - a)) / np.maximum(both, 1e-4), T)
            A[:] = both
    return np.clip(tone, 0, 1), np.clip(solid, 0, 1)


# Each cloud: its box, and the bodies in it (x, y, width, height, puffs). Points, y downwards. Low clouds count from the
# bottom left corner of the window, the ones behind the toolbar from the top right.
CLOUDS = {
    "rainFar": ((-40, -290, 300, 170), [(118, -168, 230, 62, 24)], 41),
    "rainNear": ((-120, -260, 400, 230), [(76, -82, 304, 104, 24)], 42),
    "rainTop": ((-450, -24, 480, 100), [(-292, 52, 250, 40, 22), (-98, 62, 250, 60, 22)], 44),
    "clearLow": ((-60, -200, 300, 150), [(88, -96, 216, 48, 22)], 45),
    "stormFar": ((-110, -350, 420, 230), [(98, -158, 310, 112, 26)], 47),
    "stormNear": ((-150, -250, 420, 250), [(56, -44, 320, 118, 26)], 48),
    "stormTop": ((-540, -40, 570, 120), [(-340, 54, 320, 48, 24), (-110, 62, 290, 66, 24)], 50),
    "stillTop": ((-250, -10, 170, 70), [(-164, 44, 118, 27, 18)], 52),
}
STRIP = (640, 74, [(110, 80, 280, 54, 20), (290, 82, 250, 36, 18), (450, 80, 260, 50, 18), (600, 82, 230, 34, 18)], 43)


def soften_box(solid):
    """Nothing may end at the edge of its picture with a line."""
    h, w = solid.shape
    y, x = np.arange(h)[:, None], np.arange(w)[None]
    return solid * step(0, 14 * S, np.minimum(np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y)))


def all_clouds():
    made = {}
    for name, ((x, y, w, h), bodies, seed) in CLOUDS.items():
        rng = np.random.default_rng(seed)
        puffs = [p for b in bodies for p in body(b[0] - x, b[1] - y, *b[2:], rng)]
        tone, solid = paint(w, h, puffs, max(b[1] for b in bodies) - y + 20, rng)
        solid = soften_box(solid)
        # Only as much as there is to see.
        rows, columns = np.where(solid.max(1) > 0.01)[0], np.where(solid.max(0) > 0.01)[0]
        a, b, c, d = rows[0] // S, rows[-1] // S + 1, columns[0] // S, columns[-1] // S + 1
        made[name] = ((x + c, y + a, d - c, b - a), tone[a * S:b * S, c * S:d * S], solid[a * S:b * S, c * S:d * S])
    w, h, bodies, seed = STRIP
    rng = np.random.default_rng(seed)
    puffs = [p for b in bodies for p in body(*b, rng)]
    tone, solid = paint(w, h, puffs, h + 12, rng, period=w)
    made["strip"] = ((0, -h, w, h), tone, solid * step(0, 8 * S, np.arange(h * S)[:, None]))
    return made


# MARK: Preview. The colours are those of Theme.swift.

def colours(text):
    return np.array([[int(c[i:i + 2], 16) for i in (0, 2, 4)] for c in text.split()], np.float32) / 255


SKY = {
    ("clear", 0): ("62AAE4 A9D6F4 FDF3D6", "82B2D8 B5D3EA E6F1F8 FFF9E8 FFFFFF"),
    ("rain", 0): ("86B7DF B9DBEF F6F2E2", "6F9CC4 A3C2DC DCE8F2 FFFAEE FFFFFF"),
    ("storm", 0): ("3C5269 486079 506980", "2C3E51 41576C 5A7288 7F97AB 9DB2C3"),
    ("still", 0): ("9CC6E6 CFE6F3 EEF4F2", "8FB6D4 BAD4E7 E4EFF6 FFFBF1 FFFFFF"),
    ("clear", 1): ("0C1A29 163248 2F6076", "143044 21465C 34637B 5F90A8 9CC6D6"),
    ("rain", 1): ("0C1A29 163248 2F6076", "143044 21465C 34637B 5F90A8 8DB9CC"),
    ("storm", 1): ("0A1119 172431 2E4150", "121D28 1D2C39 2C3F4E 435A6C 5C7486"),
    ("still", 1): ("0E1D2D 19364C 30596D", "143044 21465C 34637B 5486A0 7FAEC2"),
}
LOW = {"clear": [("clearLow", 0.9)], "rain": [("rainFar", 0.7), ("rainNear", 1)], "storm": [("stormFar", 0.8), ("stormNear", 1)], "still": [("clearLow", 0.8)]}
TOP = {"clear": None, "rain": ("rainTop", 0.95), "storm": ("stormTop", 1), "still": ("stillTop", 0.9)}


def beams(weather, w, h):
    """Middle, width, strength: shafts of light from beyond the top right corner."""
    return {"clear": [(0.20, 74, 1), (0.42, 26, 0.8), (0.63, 110, 1)], "rain": [(0.40, 120, 0.5)]}.get(weather, [])


def preview(made, weather, night, w=980, h=600, welcome=False):
    sky, ramp = (colours(c) for c in SKY[weather, night])
    at = np.linspace(0, 1, h * S)[:, None] * np.ones((1, w * S))
    image = np.stack([np.interp(at, [0, 0.55, 1], sky[:, i]) for i in range(3)], -1)

    def over(x, y, colour, amount):
        X, Y, (hh, ww) = int(x * S), int(y * S), amount.shape
        a, b, c, d = max(0, Y), min(h * S, Y + hh), max(0, X), min(w * S, X + ww)
        if a < b and c < d:
            part = amount[a - Y:b - Y, c - X:d - X, None]
            image[a:b, c:d] = image[a:b, c:d] * (1 - part) + (colour[a - Y:b - Y, c - X:d - X] if colour.ndim == 3 else colour) * part

    yy, xx = np.mgrid[0:h * S, 0:w * S] / S
    ray = colours("B9E2F7" if night else "FFF6D2")[0]
    for middle, width, strength in beams("clear" if welcome else weather, w, h):
        # Across the light, from its middle line. It falls at 24 degrees.
        c, s = math.cos(math.radians(24)), math.sin(math.radians(24))
        off = np.abs((yy - middle * h) * c + (xx - 0) * s - 0 * h - 150 * s * 1) / (width / 2)
        over(0, 0, ray, (1 - step(0.35, 1, off)) * (0.10 if night else 0.45) * strength)

    def cloud(name, x, y, opacity):
        _, tone, solid = made[name]
        over(x, y, np.stack([np.interp(tone, np.linspace(0, 1, 5), ramp[:, i]) for i in range(3)], -1), solid * opacity)

    if TOP[weather] and not welcome:
        name, opacity = TOP[weather]
        cloud(name, w + made[name][0][0], made[name][0][1], opacity)
    for name, opacity in LOW[weather]:
        cloud(name, made[name][0][0], h + made[name][0][1], opacity)
    if welcome:
        cloud("rainNear", w - 150 + made["rainNear"][0][0], h + made["rainNear"][0][1] + 40, 1)
    for x in range(0, w, made["strip"][0][2]):
        cloud("strip", x, h + made["strip"][0][1], 0.95)
    return np.clip(image, 0, 1)


if __name__ == "__main__":
    made = all_clouds()
    folder = ROOT + "/Resources/Clouds"
    os.makedirs(folder, exist_ok=True)
    for name, ((x, y, w, h), tone, solid) in made.items():
        both = np.concatenate([np.where(solid > 0.004, tone, 0), solid])
        Image.fromarray((both * 255 + 0.5).astype("u1"), "L").save(f"{folder}/{name}.png", optimize=True)
        print(f'{name}: x {x}, y {y}, {w} x {h}, {os.path.getsize(f"{folder}/{name}.png") // 1024} KB')
    if "--preview" in sys.argv:
        out = sys.argv[sys.argv.index("--preview") + 1]
        for weather, night in SKY:
            Image.fromarray((preview(made, weather, night) * 255).astype("u1")).save(f"{out}/{weather}-{night}.png")
        Image.fromarray((preview(made, "rain", 0, 860, 644, True) * 255).astype("u1")).save(f"{out}/welcome-0.png")
