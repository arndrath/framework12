# Tux rough generator

Scripts that produced `TuxWalk_rough.kra` and `TuxWalk_rough.gif`: a procedurally drawn Tux that follows the poses of the duck reference (feet, body tilt, bob, head turn, shadow). It's meant as a **rough pass** to draw the final linework over in Krita.

Requirements: Python 3 with `numpy`, `scipy`, `Pillow`; `rsvg-convert` (librsvg); Krita (for export and testing).

1. Export the duck reference frames from Krita:
   `krita TuxWalk_setup.kra --export-sequence --export-filename /tmp/kt/f.png`
2. Unzip `TuxWalk_setup.kra` to `/tmp/kra`
3. `python3 analyze.py && python3 analyze2.py` → measures the duck per frame into `duck.json` (already included)
4. `python3 tux.py out` → draws `out/tux_00.png` … `tux_11.png` (tweak shapes/colors at the top of the file)
5. `python3 build_kra.py out TuxWalk_rough.kra` → builds the layered Krita file

`kra.py` reads and writes Krita's tiled layer format.
