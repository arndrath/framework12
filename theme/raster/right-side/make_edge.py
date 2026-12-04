#!/usr/bin/env python3
"""Raster: edge line for the right side (kitty panel).

kitty draws a background image with layout "clamped" only once at its own size, the edge
pixels are not stretched. So the old 2x1 raster-line.png showed up as a single dot.
This image is as large as the panel can get (portrait: 1200 px wide, 1920 px high, physical
pixels) with the line baked in: 1 px #262626 on the left, the rest black. No line on the
top: the line under the tabs (tab_bar.py) is the upper edge. The left line starts on that
line's row, so the tab bar stays open towards the rulers and the corner closes.
Use it with layout "tiled": it never repeats inside the panel.
"""
import sys
from PIL import Image

W, H = 1200, 1920
LINE = (0x26, 0x26, 0x26)
# row of the tab underline from the panel top, in device px: the panel starts under the top
# bar (y 45 at 125 %), the line sits on the last row of the rulers (y 62)
TOP = 17
im = Image.new("RGB", (W, H), (0, 0, 0))
for y in range(TOP, H):
    im.putpixel((0, y), LINE)
im.save(sys.argv[1] if len(sys.argv) > 1 else "raster-edge.png", optimize=True)
