"""Draws the Wex app icon variants at 1024 px (supersampled 4x).

Usage: python3 scripts/icon/draw.py app/Wex/Resources/Assets.xcassets/AppIcon.appiconset
Needs Pillow. Writes AppIcon-light.png, AppIcon-dark.png, AppIcon-tinted.png.
"""
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 1024
K = 4
N = S * K
out = sys.argv[1]

def gradient(top, bottom):
    img = Image.new("RGB", (1, N))
    for y in range(N):
        t = y / (N - 1)
        img.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return img.resize((N, N))

def mark(draw, chevron, cursor, glow=None):
    # Prompt chevron: two strokes meeting at a point, round caps.
    w = int(0.085 * N)
    x0, xm = 0.26 * N, 0.47 * N
    yt, ym, yb = 0.33 * N, 0.50 * N, 0.67 * N
    pts = [(x0, yt), (xm, ym), (x0, yb)]
    draw.line(pts, fill=chevron, width=w, joint="curve")
    r = w / 2
    for x, y in (pts[0], pts[2], pts[1]):
        draw.ellipse((x - r, y - r, x + r, y + r), fill=chevron)
    # Cursor block, rounded.
    cx0, cx1 = 0.55 * N, 0.75 * N
    cy0, cy1 = 0.585 * N, 0.67 * N
    draw.rounded_rectangle((cx0, cy0, cx1, cy1), radius=int(0.02 * N), fill=cursor)

def light():
    img = gradient((18, 26, 52), (8, 11, 24)).convert("RGBA")
    glow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    mark(ImageDraw.Draw(glow), (94, 242, 181, 150), (255, 255, 255, 110))
    glow = glow.filter(ImageFilter.GaussianBlur(0.03 * N))
    img = Image.alpha_composite(img, glow)
    mark(ImageDraw.Draw(img), (94, 242, 181, 255), (240, 244, 255, 255))
    return img.convert("RGB")

def dark():
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    mark(ImageDraw.Draw(img), (94, 242, 181, 255), (240, 244, 255, 255))
    return img

def tinted():
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    mark(ImageDraw.Draw(img), (255, 255, 255, 255), (200, 200, 200, 255))
    return img

for name, make in (("light", light), ("dark", dark), ("tinted", tinted)):
    make().resize((S, S), Image.LANCZOS).save(f"{out}/AppIcon-{name}.png")
