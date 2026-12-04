#!/usr/bin/env python3
"""Raster wallpaper: dot grid, aligned to the screen edge.

Values in logical px (design system): spacing 16, dot 2.5. Rendered in device px for a given
scale, supersampled for clean round dots.

The grid starts at the screen edge, not centred: dot i sits on device pixel i * step (its centre
at i * step + 0.5), the same counting as the rulers, which count device pixels from the screen
edge. At 125 % the step is 20 device px, so a dot sits on every second tick and every hundred
mark of the rulers.

Modes:
  paper  (default)  dots #c8c8c6 on #e0e0de   desktop (grey paper, variant C)
  frame             dots #262626 on #000000   boot, login, lock screen (later)

usage: make_dots.py WIDTH HEIGHT SCALE OUT.png [paper|frame]
"""
import sys
from PIL import Image, ImageDraw

SPACING, DOT = 16, 2.5
MODES = {
    "paper": ((0xe0, 0xe0, 0xde), (0xc8, 0xc8, 0xc6)),   # background, dot
    "frame": ((0x00, 0x00, 0x00), (0x26, 0x26, 0x26)),
}
SS = 8  # supersampling

if len(sys.argv) not in (5, 6) or (len(sys.argv) == 6 and sys.argv[5] not in MODES):
    sys.exit(__doc__.strip().splitlines()[-1])
w, h, scale, out = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
mode = sys.argv[5] if len(sys.argv) == 6 else "paper"
bg, dotc = MODES[mode]

step, r = SPACING * scale, DOT * scale / 2
img = Image.new("RGB", (w * SS, h * SS), bg)
d = ImageDraw.Draw(img)
cols, rows = int(w // step) + 1, int(h // step) + 1
for j in range(rows):
    for i in range(cols):
        cx, cy = (i * step + 0.5) * SS, (j * step + 0.5) * SS   # from the screen edge
        d.ellipse([cx - r * SS, cy - r * SS, cx + r * SS, cy + r * SS], fill=dotc)
img.resize((w, h), Image.LANCZOS).save(out, optimize=True)
print(out, mode, cols, "x", rows, "dots, step", step, "px")
