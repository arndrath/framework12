#!/usr/bin/env python3
"""Raster Plymouth theme: renders the images the boot / shutdown script uses.

Same grid and gear as the lock screen (frame/RasterFrame.qml): dots #262626 on black, step
16 * scale device px from the screen edge, dot 2.5 * scale; the gear (6 teeth, R 15 dots, hole
64 %) without spokes, centred on column cols // 2, row rows // 2 - 3. Plymouth draws in device
pixels, so everything here is in device pixels.

The gear looks the same every 60°, so 24 frames (2.5° apart) cover every angle.

usage: make_frames.py WIDTH HEIGHT SCALE OUTDIR
writes: background.png, gear-00.png … gear-23.png, gear-red.png, block.png, cursor.png,
        white.png, geometry.txt (values for the script, informative)
"""
import math, os, sys
from PIL import Image, ImageDraw

if len(sys.argv) != 5:
    sys.exit(__doc__.strip().splitlines()[-4])
W, H, SCALE, OUT = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
os.makedirs(OUT, exist_ok=True)

STEP = 16 * SCALE
R0 = 2.5 * SCALE / 2          # normal dot radius
LR = R0 * 1.3                 # lit dot radius
SS = 6                        # supersampling
BLACK, BASE, LIT, SIG = (0, 0, 0), (0x26,) * 3, (0xf2,) * 3, (0xd7, 0x19, 0x21)
COLS, ROWS = math.ceil(W / STEP), math.ceil(H / STEP)
CX, CY = COLS // 2, ROWS // 2 - 3
N, R = 6, 15
TH, RI = R * .14, R * .64
BODY, C0, SW = R - TH, .5, .02 + .6 * .48
PAD = R + 2                   # gear image: dots CX-PAD … CX+PAD


def mix(a, b, t):
    return tuple(round(a[i] * t + b[i] * (1 - t)) for i in range(3))


def draw_dots(size, cells, default=BASE, origin=(0, 0), extent=None, bg=BLACK):
    """cells: {(i, j): (colour, radius)} in grid coords; origin: grid coords of pixel (0, 0)."""
    w, h = size
    img = Image.new("RGB", (w * SS, h * SS), bg)
    d = ImageDraw.Draw(img)
    (i0, j0), (i1, j1) = extent
    for j in range(j0, j1 + 1):
        for i in range(i0, i1 + 1):
            c, r = cells.get((i, j), (default, R0))
            x = (i * STEP + .5 - origin[0]) * SS
            y = (j * STEP + .5 - origin[1]) * SS
            d.ellipse([x - r * SS, y - r * SS, x + r * SS, y + r * SS], fill=c)
    return img.resize((w, h), Image.LANCZOS)


def gear_cells(rot, colour=LIT):
    cells = {}
    for y in range(-R - 1, R + 2):
        for x in range(-R - 1, R + 2):
            dd = math.hypot(x, y)
            a = math.atan2(y, x) - rot
            t = (math.cos(N * a) + 1) / 2
            f = min(1, max(0, (t - (C0 - SW)) / (2 * SW)))
            sm = f * f * (3 - 2 * f)
            cov = min(BODY + TH * sm - dd, dd - RI) + .5
            if cov <= 0:
                continue
            c = min(1, cov)
            cells[(CX + x, CY + y)] = (colour if c > .6 else mix(colour, BASE, c), R0 + (LR - R0) * c)
    return cells


# background: the whole grid
draw_dots((W, H), {}, extent=((0, 0), (COLS - 1, ROWS - 1))).save(f"{OUT}/background.png", optimize=True)

# gear frames: a square of whole grid cells, so it lands exactly on the background grid
gx0, gy0 = math.floor((CX - PAD) * STEP), math.floor((CY - PAD) * STEP)
gx1, gy1 = math.ceil((CX + PAD + 1) * STEP), math.ceil((CY + PAD + 1) * STEP)
gsize = (gx1 - gx0, gy1 - gy0)
ext = ((CX - PAD, CY - PAD), (CX + PAD, CY + PAD))
for k in range(24):
    rot = math.radians(k * 2.5)
    draw_dots(gsize, gear_cells(rot), origin=(gx0, gy0), extent=ext).save(f"{OUT}/gear-{k:02d}.png", optimize=True)
# stuck: about 8° past the start, red
draw_dots(gsize, gear_cells(math.radians(7.5), SIG), origin=(gx0, gy0), extent=ext).save(f"{OUT}/gear-red.png", optimize=True)

# password: one 2×2 block per letter (3 dots wide incl. gap), cursor at 35 %.
# Image = 2 × 2 grid cells, shifted half a step so no dot is cut: dot (0, 0) sits at
# (STEP / 2 + .5, STEP / 2 + .5); the script places it at (i * STEP - STEP / 2, …).
bs = (math.ceil(2 * STEP), math.ceil(2 * STEP))
HALF = -STEP / 2
blk = {(i, j): (LIT, LR) for i in (0, 1) for j in (0, 1)}
draw_dots(bs, blk, origin=(HALF, HALF), extent=((0, 0), (1, 1))).save(f"{OUT}/block.png", optimize=True)
cur = {(i, j): (mix(LIT, BASE, .35), LR) for i in (0, 1) for j in (0, 1)}
draw_dots(bs, cur, origin=(HALF, HALF), extent=((0, 0), (1, 1))).save(f"{OUT}/cursor.png", optimize=True)
red = {(i, j): (SIG, LR) for i in (0, 1) for j in (0, 1)}
draw_dots(bs, red, origin=(HALF, HALF), extent=((0, 0), (1, 1))).save(f"{OUT}/block-red.png", optimize=True)

# tube effect: a plain white pixel, scaled by the script
Image.new("RGB", (4, 4), (0xf2, 0xf2, 0xf2)).save(f"{OUT}/white.png")

with open(f"{OUT}/geometry.txt", "w") as f:
    f.write(f"screen {W}x{H} scale {SCALE} step {STEP} cols {COLS} rows {ROWS}\n"
            f"gear centre dot {CX},{CY}; gear image at {gx0},{gy0} size {gsize[0]}x{gsize[1]}\n"
            f"password row {CY + R + 5} (dot); block image at dot * step - step / 2\n")
print(open(f"{OUT}/geometry.txt").read(), end="")
