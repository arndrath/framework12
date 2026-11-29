"""Generate a rough Tux walk cycle that follows the duck reference poses."""
import json, math, subprocess, sys
from pathlib import Path

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "out")
OUT.mkdir(exist_ok=True)
duck = json.load(open("duck.json"))

INK = "#060406"
BODY = "#23262d"
BELLY = "#fbfbf8"
BEAK = "#f4c20d"
BEAK_LOW = "#c9c614"
FOOT = "#fc6604"
SHADOW = "#343234"
SW = 13  # outline width

mean_tilt = sum(d["tilt"] for d in duck[:12]) / 12


def foot_svg(f, lifted, body_bottom=None):
    x0, y0, x1, y1 = f["xmin"], f["ymin"], f["xmax"], f["ymax"]
    cx, w, h = (x0 + x1) / 2, (x1 - x0), (y1 - y0)
    if lifted:
        # shovel-shaped webbed foot seen from below, like the duck's lifted foot, with a crease slit
        w = max(w * 1.05, 70); h = max(h, 60)
        x0, x1 = cx - w / 2, cx + w / 2
        d = (f"M {x0:.1f} {y0 + h * .12:.1f} "
             f"Q {cx:.1f} {y0 - h * .06:.1f} {x1:.1f} {y0 + h * .06:.1f} "
             f"Q {x1 + w * .04:.1f} {y0 + h * .6:.1f} {cx + w * .1:.1f} {y1:.1f} "
             f"Q {x0 + w * .05:.1f} {y0 + h * .75:.1f} {x0:.1f} {y0 + h * .12:.1f} Z")
        sx, sy, sh = cx + w * .02, y0 + h * .5, h * .28
        slit = (f"M {sx - w * .04:.1f} {sy - sh:.1f} Q {sx + w * .07:.1f} {sy:.1f} {sx:.1f} {sy + sh:.1f} "
                f"Q {sx - w * .05:.1f} {sy:.1f} {sx - w * .04:.1f} {sy - sh:.1f} Z")
        return (f'<path d="{d}" fill="{FOOT}" stroke="{INK}" stroke-width="{SW}" stroke-linejoin="round"/>'
                f'<path d="{slit}" fill="{INK}"/>')
    # planted foot: short leg + flat webbed foot with a dot, like the duck's standing foot
    fw = max(w * 1.3, 120); fh = 38
    yb = y1; ft = yb - fh
    leg_top = (body_bottom - 4) if body_bottom else ft - 50
    lw = 22
    leg = (f'<path d="M {cx - lw / 2:.1f} {leg_top:.1f} L {cx - lw / 2 - 3:.1f} {ft + 6:.1f} L {cx + lw / 2 + 3:.1f} {ft + 6:.1f} '
           f'L {cx + lw / 2:.1f} {leg_top:.1f} Z" fill="{FOOT}" stroke="{INK}" stroke-width="{SW * .8:.1f}" stroke-linejoin="round"/>')
    d = (f"M {cx - fw * .5:.1f} {yb - 4:.1f} L {cx - fw * .12:.1f} {ft:.1f} L {cx + fw * .12:.1f} {ft:.1f} "
         f"L {cx + fw * .5:.1f} {yb - 4:.1f} Q {cx:.1f} {yb + 10:.1f} {cx - fw * .5:.1f} {yb - 4:.1f} Z")
    return (leg + f'<path d="{d}" fill="{FOOT}" stroke="{INK}" stroke-width="{SW}" stroke-linejoin="round"/>'
            f'<circle cx="{cx:.1f}" cy="{ft + fh * .55:.1f}" r="7" fill="{INK}"/>')


def frame_svg(d):
    fl, fr = d["feet"]  # left/right by x
    lifted_left = fl["area"] > fr["area"]
    planted = fr if lifted_left else fl
    phase = (fl["area"] - fr["area"]) / (fl["area"] + fr["area"])  # +1 left lifted

    tilt = (d["tilt"] - mean_tilt) * 0.55
    yaw = max(-1, min(1, (d["beak"]["cx"] - d["bodyc"][0]) / 90))  # +1 looks right
    yaw = yaw * 2 - 1 if False else yaw
    bottom = min(planted["ymin"] + 10, planted["ymax"] - 60)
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
        eyes.append(f'<ellipse cx="{ex:.1f}" cy="{ey:.1f}" rx="{rx:.1f}" ry="{ry:.1f}" fill="#ffffff" stroke="{INK}" stroke-width="{SW * .7:.1f}"/>'
                    f'<circle cx="{px:.1f}" cy="{ey + 6:.1f}" r="{10 * near:.1f}" fill="{INK}"/>')
    by = -H * .7
    beak = (f'<path d="M {fx - 64:.1f} {by:.1f} C {fx - 42:.1f} {by - 36:.1f} {fx + 42:.1f} {by - 36:.1f} {fx + 64:.1f} {by:.1f} '
            f'C {fx + 30:.1f} {by + 30:.1f} {fx - 30:.1f} {by + 30:.1f} {fx - 64:.1f} {by:.1f} Z" '
            f'fill="{BEAK_LOW}"/>'
            f'<path d="M {fx - 64:.1f} {by:.1f} C {fx - 42:.1f} {by - 36:.1f} {fx + 42:.1f} {by - 36:.1f} {fx + 64:.1f} {by:.1f} '
            f'Q {fx:.1f} {by + 8:.1f} {fx - 64:.1f} {by:.1f} Z" fill="{BEAK}"/>'
            f'<path d="M {fx - 64:.1f} {by:.1f} Q {fx:.1f} {by + 8:.1f} {fx + 64:.1f} {by:.1f}" fill="none" stroke="{INK}" stroke-width="{SW * .7:.1f}" stroke-linecap="round"/>'
            f'<path d="M {fx - 64:.1f} {by:.1f} C {fx - 42:.1f} {by - 36:.1f} {fx + 42:.1f} {by - 36:.1f} {fx + 64:.1f} {by:.1f} '
            f'C {fx + 30:.1f} {by + 30:.1f} {fx - 30:.1f} {by + 30:.1f} {fx - 64:.1f} {by:.1f} Z" '
            f'fill="none" stroke="{INK}" stroke-width="{SW * .9:.1f}" stroke-linejoin="round"/>')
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
    feet_back = foot_svg(planted, False, bottom)
    feet_front = foot_svg(lifted, True)
    g = (f'<g transform="translate({hipx:.1f} {bottom:.1f}) rotate({tilt:.2f})">'
         + "".join(flips)
         + f'<path d="{body}" fill="{BODY}" stroke="{INK}" stroke-width="{SW}" stroke-linejoin="round"/>'
         + f'<path d="{belly}" fill="{BELLY}" stroke="{INK}" stroke-width="{SW * .6:.1f}"/>'
         + "".join(eyes) + beak + "</g>")
    g = g + feet_back
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="1000" viewBox="0 0 1000 1000">'
            + shadow + g + feet_front + "</svg>")


for d in duck[:12]:
    svg = OUT / f"tux_{d['t']:02d}.svg"
    svg.write_text(frame_svg(d))
    subprocess.run(["rsvg-convert", "-o", str(OUT / f"tux_{d['t']:02d}.png"), str(svg)], check=True)
print("ok")
