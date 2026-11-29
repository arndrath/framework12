# Tux rough generator

Scripts that produced `TuxWalk_rough.kra` and `TuxWalk_rough.gif`: the duck reference frames recolored into Tux – the duck's own linework, beak, feet and shadow stay as drawn; body and wing become dark, a belly ellipse is added on the front and the eye dots become plain white Tux eyes. It's meant as a **rough pass** to draw the final linework over in Krita.

Requirements: Python 3 with `numpy`, `scipy`, `Pillow`; `rsvg-convert` (librsvg); Krita (for export and testing).

1. Export the duck reference frames from Krita:
   `krita TuxWalk_setup.kra --export-sequence --export-filename /tmp/kt/f.png`
2. Unzip `TuxWalk_setup.kra` to `/tmp/kra`
3. `python3 analyze.py && python3 analyze2.py` → measures the duck per frame into `duck.json` (already included)
4. `python3 recolor.py /tmp/kt out` → writes `out/tux_00.png` … `tux_11.png` (colors at the top of the file)
5. `python3 contour.py /tmp/kt contour` → blue penguin contour suggestion per frame (classic Tux silhouette placed on the duck's base and head, flippers, belly, eyes, beak and feet)
6. `python3 build_kra.py out contour TuxWalk_rough.kra` → builds the layered Krita file

`kra.py` reads and writes Krita's tiled layer format.
