#!/usr/bin/env python3
"""Raster window decoration: writes the Aurorae theme into ./Raster next to this script.

    python3 make_theme.py

Paper title bar (#f4f4f2) like the Breeze one it replaces, a soft shadow, and the buttons
Raster needs: minimise is an arrow to the left (the window goes to the left bar), maximise /
restore are four corners pointing out / in, close is an X. Under the pointer a button gets a grey circle, close a red one with a paper X.
All sizes are logical px; the SVGs are vectors, so 125 % stays sharp.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "Raster")

PAPER = "#f4f4f2"
INK = "#111111"          # active title and glyphs (kdeglobals WM activeForeground 17,17,17)
INK_INACTIVE = "#8a8a8a" # inactive (138,138,138)
HOVER = "#e0e0de"        # desk grey of the wallpaper
PRESSED = "#c8c8c6"      # grid dots
RED = "#d71921"          # the one signal colour
RED_PRESSED = "#a8141a"

# shadow padding around the frame: left, top, right, bottom (more below: light from above)
PAD = dict(left=18, top=12, right=18, bottom=24)
SHADOW = {"decoration": 0.20, "decoration-inactive": 0.11}
FILL = 4                 # paper part of each corner / edge element

BUTTON_W, BUTTON_H = 18, 18   # macOS-like spacing: circles 22 px apart, 8 px between them
STROKE = 1.0
# sized like macOS: a small circle (14 px in the 28 px title bar) with a glyph about half its size
CIRCLE_R = 7
GLYPH_SCALE = {"minimize": 0.8, "maximize": 0.8, "restore": 0.8, "close": 0.62}

RC = f"""[General]
ActiveTextColor=17,17,17
InactiveTextColor=138,138,138
TitleAlignment=Center
TitleVerticalAlignment=Center
UseTextShadow=false
Shadow=true
Animation=0
LeftButtons=M
RightButtons=IAX

[Layout]
BorderLeft=4
BorderRight=4
BorderBottom=4
TitleEdgeTop=5
TitleEdgeBottom=5
TitleEdgeLeft=6
TitleEdgeRight=6
TitleEdgeTopMaximized=5
TitleEdgeBottomMaximized=5
TitleEdgeLeftMaximized=6
TitleEdgeRightMaximized=6
TitleBorderLeft=8
TitleBorderRight=8
TitleHeight=18
ButtonWidth={BUTTON_W}
ButtonHeight={BUTTON_H}
ButtonSpacing=4
ButtonMarginTop=0
ExplicitButtonSpacer=10
PaddingLeft={PAD['left']}
PaddingTop={PAD['top']}
PaddingRight={PAD['right']}
PaddingBottom={PAD['bottom']}
"""

METADATA = {
    "KPackageStructure": "KWin/Aurorae",
    "KPlugin": {
        "Id": "Raster",
        "Name": "Raster",
        "Description": "Paper title bar; minimise is an arrow to the left bar",
        "Authors": [{"Name": "arndrath"}],
        "Category": "Plasma 6 Window Decorations",
        "License": "GPL-2.0-or-later",
        "Version": "0.1",
        "EnabledByDefault": True,
    },
}

HEAD = '<?xml version="1.0" encoding="UTF-8"?>\n<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">\n'


def stops(alpha):
    # a gaussian-ish fall-off from the frame edge (offset 0) to nothing (offset 1)
    return "".join(
        f'<stop offset="{o}" stop-color="#000" stop-opacity="{alpha * k:.4f}"/>'
        for o, k in ((0, 1), (0.2, 0.62), (0.4, 0.32), (0.6, 0.13), (0.8, 0.035), (1, 0))
    )


def decoration_svg():
    L, T, R, B, F = PAD["left"], PAD["top"], PAD["right"], PAD["bottom"], FILL
    defs, parts = [], []
    oy = 0
    for prefix, alpha in SHADOW.items():
        st = stops(alpha)
        g = prefix.replace("decoration", "d")
        # linear: (x1,y1) at the frame edge, (x2,y2) at the outside
        defs += [
            f'<linearGradient id="{g}-t" gradientUnits="userSpaceOnUse" x1="0" y1="{T}" x2="0" y2="0">{st}</linearGradient>',
            f'<linearGradient id="{g}-b" gradientUnits="userSpaceOnUse" x1="0" y1="{F}" x2="0" y2="{F + B}">{st}</linearGradient>',
            f'<linearGradient id="{g}-l" gradientUnits="userSpaceOnUse" x1="{L}" y1="0" x2="0" y2="0">{st}</linearGradient>',
            f'<linearGradient id="{g}-r" gradientUnits="userSpaceOnUse" x1="{F}" y1="0" x2="{F + R}" y2="0">{st}</linearGradient>',
        ]

        def radial(name, cx, cy, rx, ry):
            defs.append(
                f'<radialGradient id="{g}-{name}" gradientUnits="userSpaceOnUse" cx="{cx}" cy="{cy}" r="{rx}" '
                f'gradientTransform="translate({cx} {cy}) scale(1 {ry / rx:.5f}) translate({-cx} {-cy})">{st}</radialGradient>'
            )

        radial("tl", L, T, L, T)
        radial("tr", F, T, R, T)
        radial("bl", L, F, L, B)
        radial("br", F, F, R, B)

        # (element, width, height, shadow fill, paper rect)
        elems = [
            ("topleft", L + F, T + F, f"{g}-tl", (L, T, F, F)),
            ("top", 1, T + F, f"{g}-t", (0, T, 1, F)),
            ("topright", F + R, T + F, f"{g}-tr", (0, T, F, F)),
            ("left", L + F, 1, f"{g}-l", (L, 0, F, 1)),
            ("center", F, F, None, (0, 0, F, F)),
            ("right", F + R, 1, f"{g}-r", (0, 0, F, 1)),
            ("bottomleft", L + F, F + B, f"{g}-bl", (L, 0, F, F)),
            ("bottom", 1, F + B, f"{g}-b", (0, 0, 1, F)),
            ("bottomright", F + R, F + B, f"{g}-br", (0, 0, F, F)),
        ]
        ox = 0
        for name, w, h, grad, (px, py, pw, ph) in elems:
            inner = f'<rect x="{px}" y="{py}" width="{pw}" height="{ph}" fill="{PAPER}"/>'
            if grad:
                inner = f'<rect x="0" y="0" width="{w}" height="{h}" fill="url(#{grad})"/>' + inner
            parts.append(f'<g id="{prefix}-{name}" transform="translate({ox} {oy})">{inner}</g>')
            ox += w + 10
        oy += max(T, B) + F + 10

    # maximised: no shadow, just paper
    for prefix in ("decoration-maximized", "decoration-maximized-inactive"):
        ox = 0
        for name in ("topleft", "top", "topright", "left", "center", "right", "bottomleft", "bottom", "bottomright"):
            parts.append(f'<rect id="{prefix}-{name}" x="{ox}" y="{oy}" width="1" height="1" fill="{PAPER}"/>')
            ox += 11
        oy += 11

    width = 2 * (sum(PAD.values()) + 9 * FILL + 100)
    return HEAD.format(w=width, h=oy) + "<defs>" + "".join(defs) + "</defs>\n" + "\n".join(parts) + "\n</svg>\n"


GLYPHS = {
    # 10 x 10 box from (7,4) to (17,14), centre (12,9)
    "minimize": "M17 9H7.9M11.6 5.3L7.9 9l3.7 3.7",                      # arrow to the left
    "maximize": "M7 7.5V4h3.5M13.5 4H17v3.5M17 10.5V14h-3.5M10.5 14H7v-3.5",  # corners out
    "restore": "M7 6.5h3V3.5M14 3.5v3h3M17 11.5h-3v3M10 14.5v-3H7",   # corners in
    "close": "M7.5 4.5l9 9M16.5 4.5l-9 9",
}


def button_svg(kind):
    # state -> (background, glyph colour)
    # close: red circle with a paper X under the pointer
    close = kind == "close"
    hover_bg, pressed_bg = (RED, RED_PRESSED) if close else (HOVER, PRESSED)
    hover_ink = PAPER if close else INK
    states = {
        "active": (None, INK),
        "hover": (hover_bg, hover_ink),
        "pressed": (pressed_bg, hover_ink),
        "inactive": (None, INK_INACTIVE),
        "hover-inactive": (hover_bg, hover_ink),
        "pressed-inactive": (pressed_bg, hover_ink),
        "deactivated": (None, PRESSED),
        "deactivated-inactive": (None, PRESSED),
    }
    parts = []
    for i, (state, (bg, ink)) in enumerate(states.items()):
        oy = i * (BUTTON_H + 4)
        # the invisible full-size rect fixes the element's bounds, so every state has the same size
        back = f'<rect x="0" y="0" width="{BUTTON_W}" height="{BUTTON_H}" fill="#000" fill-opacity="0"/>'
        if bg:
            back += f'<circle cx="{BUTTON_W / 2}" cy="{BUTTON_H / 2}" r="{CIRCLE_R}" fill="{bg}"/>'
        # scaled about the centre (12,9); the stroke keeps its width
        k = GLYPH_SCALE[kind]
        glyph = (f'<path d="{GLYPHS[kind]}" transform="translate({BUTTON_W / 2} 9) scale({k}) translate(-12 -9)" '
                 f'fill="none" stroke="{ink}" stroke-width="{STROKE / k:.3f}" '
                 f'stroke-linecap="butt" stroke-linejoin="miter"/>')
        parts.append(f'<g id="{state}-center" transform="translate(0 {oy})">{back}{glyph}</g>')
    h = len(states) * (BUTTON_H + 4)
    return HEAD.format(w=BUTTON_W, h=h) + "\n".join(parts) + "\n</svg>\n"


def main():
    os.makedirs(OUT, exist_ok=True)
    files = {"Rasterrc": RC, "decoration.svg": decoration_svg(),
             "metadata.json": json.dumps(METADATA, indent=4) + "\n"}
    for kind in GLYPHS:
        files[kind + ".svg"] = button_svg(kind)
    for name, text in files.items():
        with open(os.path.join(OUT, name), "w") as f:
            f.write(text)
    print("wrote", ", ".join(sorted(files)), "to", OUT)


if __name__ == "__main__":
    main()
