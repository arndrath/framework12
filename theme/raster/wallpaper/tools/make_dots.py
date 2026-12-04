#!/usr/bin/env python3
"""Raster wallpaper: dot grid on black.

Values in logical px (design system): spacing 16, dot 2.5, colour #262626 on #000.
Rendered in physical px for a given scale, supersampled for clean round dots.

usage: make_dots.py WIDTH HEIGHT SCALE OUT.png
"""
import sys
from PIL import Image, ImageDraw

SPACING, DOT = 16, 2.5
BG, DOTC = (0, 0, 0), (0x26, 0x26, 0x26)
SS = 8  # supersampling

w, h, scale, out = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
step, r = SPACING * scale, DOT * scale / 2
img = Image.new("RGB", (w * SS, h * SS), BG)
d = ImageDraw.Draw(img)
cols, rows = int(w // step), int(h // step)
ox, oy = (w - (cols - 1) * step) / 2, (h - (rows - 1) * step) / 2  # centred grid
for j in range(rows):
    for i in range(cols):
        cx, cy = (ox + i * step) * SS, (oy + j * step) * SS
        d.ellipse([cx - r * SS, cy - r * SS, cx + r * SS, cy + r * SS], fill=DOTC)
img.resize((w, h), Image.LANCZOS).save(out, optimize=True)
print(out, cols, "x", rows, "dots, step", step, "px")
