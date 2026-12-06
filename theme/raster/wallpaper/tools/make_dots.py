#!/usr/bin/env python3
"""Raster wallpaper: dot grid, aligned to the paper's corner.

Values in logical px (design system): spacing 16, dot 2.5. Rendered in device px for a given
scale, supersampled for clean round dots.

The grid starts at the paper's corner, where the rulers have their 0 (right of the left ruler,
under the top ruler: by default 16 px from the left edge, 36 + 16 px from the top, i.e. top
bar plus ruler): dot i sits on device pixel origin + i * step (its centre half a pixel further),
the same counting as the rulers. At 125 % the step is 20 device px, so a dot sits on every
second tick and every hundred mark of the rulers, also when the left bar is open (its width is
a whole number of steps). The grid runs on into the rulers' and bars' strips too.

Modes:
  paper  (default)  dots #c8c8c6 on #e0e0de   desktop (grey paper, variant C)
  frame             dots #262626 on #000000   boot, login, lock screen (later)

usage: make_dots.py WIDTH HEIGHT SCALE OUT.png [paper|frame] [ORIGIN_X ORIGIN_Y]
"""
import sys
from PIL import Image, ImageDraw

SPACING, DOT = 16, 2.5
MODES = {
    "paper": ((0xe0, 0xe0, 0xde), (0xc8, 0xc8, 0xc6)),   # background, dot
    "frame": ((0x00, 0x00, 0x00), (0x26, 0x26, 0x26)),
}
SS = 8  # supersampling

ORIGIN = (16, 36 + 16)  # logical px: the paper's corner (left ruler; top bar + top ruler)

if len(sys.argv) not in (5, 6, 8) or (len(sys.argv) >= 6 and sys.argv[5] not in MODES):
    sys.exit(__doc__.strip().splitlines()[-1])
w, h, scale, out = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
mode = sys.argv[5] if len(sys.argv) >= 6 else "paper"
ox, oy = (float(sys.argv[6]), float(sys.argv[7])) if len(sys.argv) == 8 else ORIGIN
bg, dotc = MODES[mode]

step, r = SPACING * scale, DOT * scale / 2
img = Image.new("RGB", (w * SS, h * SS), bg)
d = ImageDraw.Draw(img)
x0, y0 = round(ox * scale) % step, round(oy * scale) % step   # first dot right/below the screen edge
cols, rows = int((w - x0) // step) + 1, int((h - y0) // step) + 1
for j in range(rows):
    for i in range(cols):
        cx, cy = (x0 + i * step + 0.5) * SS, (y0 + j * step + 0.5) * SS   # from the paper's corner
        d.ellipse([cx - r * SS, cy - r * SS, cx + r * SS, cy + r * SS], fill=dotc)
img.resize((w, h), Image.LANCZOS).save(out, optimize=True)
print(out, mode, cols, "x", rows, "dots, step", step, "px, first dot at", x0, y0)
