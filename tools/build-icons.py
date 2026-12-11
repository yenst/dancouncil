#!/usr/bin/env python3
"""Generates Dancouncil's bundled 64x64 RGBA flat UI icons (Media/icons/*.tga)."""
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONS = os.path.join(ROOT, "Media", "icons")
os.makedirs(ICONS, exist_ok=True)

S = 256
W = 24
WHITE = (255, 255, 255, 255)


def save_icon(name, draw_fn):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(img))
    img.resize((64, 64), Image.Resampling.LANCZOS).save(
        os.path.join(ICONS, name + ".tga"), compression=None
    )


def round_cap(d, pts):
    r = W // 2
    for i in range(len(pts) - 1):
        d.line([pts[i], pts[i + 1]], fill=WHITE, width=W)
    for x, y in pts:
        d.ellipse([x - r, y - r, x + r, y + r], fill=WHITE)


if __name__ == "__main__":
    save_icon("up", lambda d: round_cap(d, [(56, 162), (128, 90), (200, 162)]))
    save_icon("down", lambda d: round_cap(d, [(56, 94), (128, 166), (200, 94)]))
    save_icon("left", lambda d: round_cap(d, [(162, 56), (90, 128), (162, 200)]))
    save_icon("right", lambda d: round_cap(d, [(94, 56), (166, 128), (94, 200)]))
    save_icon("close", lambda d: (round_cap(d, [(64, 64), (192, 192)]), round_cap(d, [(192, 64), (64, 192)])))
