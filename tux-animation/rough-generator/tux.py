"""Generate a rough Tux walk cycle that follows the duck reference poses."""
import json, math, subprocess, sys
from pathlib import Path

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "out")
OUT.mkdir(exist_ok=True)
duck = json.load(open("duck.json"))

INK = "#060406"
BODY = "#23262d"
BELLY = "#fbfbf8"
BEAK = "#f5b400"
BEAK_DARK = "#d98a00"
FOOT = "#fc6604"
SHADOW = "#343234"
SW = 13  # outline width

mean_tilt = sum(d["tilt"] for d in duck[:12]) / 12


def foot_path(x0, y0, x1, y1):
    """Webbed Tux foot inside a bbox: rounded heel at top, three toes at bottom."""
    w, h = x1 - x0, y1 - y0
    cx = (x0 + x1) / 2
    toes = []
    n = 3
    for i in range(n):
        tx0 = x0 + w * i / n
        tx1 = x0 + w * (i + 1) / n
        toes.append(f"Q {(tx0 + tx1) / 2:.1f} {y1 + h * 0.10:.1f} {tx1:.1f} {y1 - h * 0.12 if i < n - 1 else y1 - h * 0.25:.1f}")
    return (f"M {x0:.1f} {y1 - h * 0.25:.1f} "
            f"C {x0 - w * 0.05:.1f} {y0 + h * 0.35:.1f} {cx - w * 0.25:.1f} {y0:.1f} {cx:.1f} {y0:.1f} "
            f"C {cx + w * 0.25:.1f} {y0:.1f} {x1 + w * 0.05:.1f} {y0 + h * 0.35:.1f} {x1:.1f} {y1 - h * 0.25:.1f} "
            f"L {x0 + w * 2 / 3:.1f} {y1 - h * 0.12:.1f} ".replace(f"L {x0 + w * 2 / 3:.1f} {y1 - h * 0.12:.1f} ", "")
            + f"M {x0:.1f} {y1 - h * 0.25:.1f} " + " ".join(toes) + " Z")


def foot_svg(f, lifted):
    x0, y0, x1, y1 = f["xmin"], f["ymin"], f["xmax"], f["ymax"]
    # Tux feet are wider and flatter than duck feet; widen a bit around the centroid
    cx, w, h = (x0 + x1) / 2, (x1 - x0), (y1 - y0)
    w = max(w * 1.15, 95)
    h = max(h, 55) if lifted else min(max(h * 0.75, 50), 70)
    yb = y1
    x0, x1, y0 = cx - w / 2, cx + w / 2, yb - h
    toes = " ".join(
        f"Q {x0 + w * (i + .5) / 3:.1f} {yb + 10:.1f} {x0 + w * (i + 1) / 3:.1f} {yb - (h * .18 if i < 2 else h * .3):.1f}"
        for i in range(3))
    d = (f"M {x0:.1f} {yb - h * .3:.1f} "
         f"C {x0:.1f} {y0 + h * .2:.1f} {cx - w * .25:.1f} {y0:.1f} {cx:.1f} {y0:.1f} "
         f"C {cx + w * .25:.1f} {y0:.1f} {x1:.1f} {y0 + h * .2:.1f} {x1:.1f} {yb - h * .3:.1f} "
         f"L {x0 + w:.1f} {yb - h * .3:.1f} "
         f"M {x0:.1f} {yb - h * .3:.1f} {toes} Z")
    # simpler closed outline: heel arc then toes back along bottom
    d = (f"M {x1:.1f} {yb - h * .3:.1f} "
         f"C {x1:.1f} {y0 + h * .2:.1f} {cx + w * .25:.1f} {y0:.1f} {cx:.1f} {y0:.1f} "
         f"C {cx - w * .25:.1f} {y0:.1f} {x0:.1f} {y0 + h * .2:.1f} {x0:.1f} {yb - h * .3:.1f} "
         + " ".join(
             f"Q {x0 + w * (i + .5) / 3:.1f} {yb + h * .08:.1f} {x0 + w * (i + 1) / 3:.1f} {(yb - h * .12) if i < 2 else (yb - h * .3):.1f}"
             for i in range(3)) + " Z")
    return f'<path d="{d}" fill="{FOOT}" stroke="{INK}" stroke-width="{SW}" stroke-linejoin="round"/>'


def frame_svg(d):
    fl, fr = d["feet"]  # left/right by x
    lifted_left = fl["area"] > fr["area"]
    planted = fr if lifted_left else fl
    phase = (fl["area"] - fr["area"]) / (fl["area"] + fr["area"])  # +1 left lifted

    tilt = (d["tilt"] - mean_tilt) * 0.55
    yaw = max(-1, min(1, (d["beak"]["cx"] - d["bodyc"][0]) / 90))  # +1 looks right
    yaw = yaw * 2 - 1 if False else yaw
    bottom = planted["ymin"] + 25
    top = d["top"] + 15
    H = bottom - top
    hipx = (d["bodyc"][0] + (fl["cx"] + fr["cx"]) / 2) / 2
    W = 400  # body width at the bottom

    # body in local coords: origin at bottom centre, y up is negative
    bw, hw = W / 2, W * 0.33
    body = (f"M {-bw:.1f} {-H * .08:.1f} "
            f"C {-bw * 1.05:.1f} {-H * .45:.1f} {-hw * 1.15:.1f} {-H * .55:.1f} {-hw:.1f} {-H * .78:.1f} "
            f"C {-hw * .9:.1f} {-H * 1.02:.1f} {hw * .9:.1f} {-H * 1.02:.1f} {hw:.1f} {-H * .78:.1f} "
            f"C {hw * 1.15:.1f} {-H * .55:.1f} {bw * 1.05:.1f} {-H * .45:.1f} {bw:.1f} {-H * .08:.1f} "
            f"C {bw * .8:.1f} {H * .04:.1f} {-bw * .8:.1f} {H * .04:.1f} {-bw:.1f} {-H * .08:.1f} Z")
    # belly shifts with head yaw
    bx = yaw * 28
    belly = (f"M {bx - bw * .72:.1f} {-H * .1:.1f} "
             f"C {bx - bw * .85:.1f} {-H * .45:.1f} {bx - hw * .55:.1f} {-H * .62:.1f} {bx:.1f} {-H * .64:.1f} "
             f"C {bx + hw * .55:.1f} {-H * .62:.1f} {bx + bw * .85:.1f} {-H * .45:.1f} {bx + bw * .72:.1f} {-H * .1:.1f} "
             f"C {bx + bw * .5:.1f} {-H * .0:.1f} {bx - bw * .5:.1f} {-H * .0:.1f} {bx - bw * .72:.1f} {-H * .1:.1f} Z")
    # face
    fx = yaw * 55
    ey = -H * .82
    eyes = []
    for side in (-1, 1):
        # near eye bigger, far eye squashed
        near = 1 + 0.18 * side * yaw
        ex = fx + side * 42 * (1 - 0.25 * abs(yaw)) * near
        rx, ry = 30 * near, 40
        px = ex + yaw * 9 + side * 3
        eyes.append(f'<ellipse cx="{ex:.1f}" cy="{ey:.1f}" rx="{rx:.1f}" ry="{ry:.1f}" fill="{BELLY}" stroke="{INK}" stroke-width="{SW * .7:.1f}"/>'
                    f'<ellipse cx="{px:.1f}" cy="{ey + 8:.1f}" rx="{11 * near:.1f}" ry="{16:.1f}" fill="{INK}"/>'
                    f'<circle cx="{px + 4:.1f}" cy="{ey + 1:.1f}" r="4" fill="#fff"/>')
    by = -H * .7
    beak = (f'<path d="M {fx - 62:.1f} {by:.1f} C {fx - 40:.1f} {by - 34:.1f} {fx + 40:.1f} {by - 34:.1f} {fx + 62:.1f} {by:.1f} '
            f'C {fx + 30:.1f} {by + 26:.1f} {fx - 30:.1f} {by + 26:.1f} {fx - 62:.1f} {by:.1f} Z" '
            f'fill="{BEAK}" stroke="{INK}" stroke-width="{SW * .8:.1f}" stroke-linejoin="round"/>'
            f'<path d="M {fx - 58:.1f} {by + 1:.1f} Q {fx:.1f} {by + 12:.1f} {fx + 58:.1f} {by + 1:.1f}" fill="none" stroke="{BEAK_DARK}" stroke-width="7" stroke-linecap="round"/>')
    # flippers swing opposite to the lifted foot
    flips = []
    for side in (-1, 1):
        swing = -side * phase * 14 + side * 8
        flips.append(
            f'<g transform="translate({side * bw * .88:.1f} {-H * .55:.1f}) rotate({swing:.1f})">'
            f'<path d="M 0 0 C {side * 40} 20 {side * 70} {H * .22:.1f} {side * 55} {H * .36:.1f} '
            f'C {side * 40} {H * .4:.1f} {side * 10} {H * .25:.1f} {-side * 12} {H * .12:.1f} Z" '
            f'fill="{BODY}" stroke="{INK}" stroke-width="{SW}" stroke-linejoin="round"/></g>')

    sx0, sy0, sx1, sy1 = d["shadow"]
    shadow = (f'<ellipse cx="{(sx0 + sx1) / 2:.1f}" cy="{bottom + 30:.1f}" rx="{(sx1 - sx0) / 2 + 25:.1f}" '
              f'ry="{max(40, (sy1 - bottom) * .55):.1f}" fill="{SHADOW}"/>')

    lifted = fl if lifted_left else fr
    feet_back = foot_svg(planted, False)
    feet_front = foot_svg(lifted, True)
    g = (f'<g transform="translate({hipx:.1f} {bottom:.1f}) rotate({tilt:.2f})">'
         + "".join(flips)
         + f'<path d="{body}" fill="{BODY}" stroke="{INK}" stroke-width="{SW}" stroke-linejoin="round"/>'
         + f'<path d="{belly}" fill="{BELLY}" stroke="{INK}" stroke-width="{SW * .6:.1f}"/>'
         + "".join(eyes) + beak + "</g>")
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="1000" viewBox="0 0 1000 1000">'
            + shadow + feet_back + g + feet_front + "</svg>")


for d in duck[:12]:
    svg = OUT / f"tux_{d['t']:02d}.svg"
    svg.write_text(frame_svg(d))
    subprocess.run(["rsvg-convert", "-o", str(OUT / f"tux_{d['t']:02d}.png"), str(svg)], check=True)
print("ok")
