"""Turn the duck reference frames into a Tux rough by recoloring the duck's own linework.

Body/head/wing interiors -> dark Tux body, an ellipse on the front -> white belly,
the duck's eye dots -> plain white Tux eyes. Lines, beak, feet and shadow stay as drawn.
Input: Krita export of the duck frames (1000x1000) + duck.json from analyze*.py
"""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd

SRC = Path(sys.argv[1])  # folder with f0000.png ...
OUT = Path(sys.argv[2]); OUT.mkdir(exist_ok=True)
duck = json.load(open(Path(__file__).parent / "duck.json"))

INK = np.array([6, 4, 6], float)
BODY = np.array([58, 62, 72], float)      # dark grey instead of pure black so the lines stay readable
BELLY = np.array([252, 252, 248], float)
EYE = np.array([255, 255, 255], float)
SHADOW = np.array([52, 50, 52], float)
SS = 4  # supersampling for drawn shapes


def ellipse_mask(shape, cx, cy, rx, ry, angle=0.0):
    h, w = shape
    im = Image.new("L", (w * SS, h * SS), 0)
    d = ImageDraw.Draw(im)
    d.ellipse([(cx - rx) * SS, (cy - ry) * SS, (cx + rx) * SS, (cy + ry) * SS], fill=255)
    if angle:
        im = im.rotate(-angle, center=(cx * SS, cy * SS), resample=Image.BILINEAR)
    return np.asarray(im.resize((w, h), Image.LANCZOS), float) / 255


for d in duck[:12]:
    t = d["t"]
    a = np.asarray(Image.open(SRC / f"f{t:04d}.png").convert("RGB")).astype(float)
    h, w = a.shape[:2]
    mx, mn = a.max(2), a.min(2)
    lum = a.mean(2)
    neutral = (mx - mn) < 18
    L = np.clip((lum - INK.mean()) / (255 - INK.mean()), 0, 1)  # 0 = ink, 1 = paper

    ink = neutral & (lum < 90)
    shadow = neutral & (np.abs(lum - 51) < 6)
    shadow = nd.binary_opening(shadow, iterations=2)
    lab, n = nd.label(shadow); sz = nd.sum(shadow, lab, range(1, n + 1))
    shadow = lab == (np.argmax(sz) + 1)

    paper = neutral & (lum > 200)
    lab, n = nd.label(paper)
    border = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
    sizes = nd.sum(paper, lab, range(1, n + 1))
    interior = [(sizes[i - 1], i) for i in range(1, n + 1) if i not in border and sizes[i - 1] > 300]
    interior.sort(reverse=True)
    body_id = interior[0][1]
    body = lab == body_id
    other = np.isin(lab, [i for _, i in interior[1:]])  # wing etc.
    bg = np.isin(lab, list(border))

    # eye dots: small compact ink blobs above the beak, inside the head
    lab_i, ni = nd.label(ink)
    eyes = []
    bx, by = d["beak"]["cx"], d["beak"]["cy"]
    for i in range(1, ni + 1):
        ys, xs = np.nonzero(lab_i == i)
        area = len(xs)
        if 80 < area < 2500 and ys.max() < by + 10 and abs(xs.mean() - bx) < 220:
            hh, ww = np.ptp(ys) + 1, np.ptp(xs) + 1
            if max(hh, ww) / max(1, min(hh, ww)) < 1.8:
                eyes.append((xs.mean(), ys.mean(), lab_i == i))

    # region masks (soft): grow interiors into the anti-aliased fringe of the lines
    reg_body = nd.binary_dilation(body | other, iterations=3) & ~bg & ~shadow
    for _, _, m in eyes:
        reg_body |= nd.binary_dilation(m, iterations=2)

    # belly: ellipse on the front of the body, below the beak, shifted toward where the head looks
    x0, y0, x1, y1 = d["bbox"]
    bcx = d["bodyc"][0] + 0.45 * (bx - d["bodyc"][0])
    top = by + 70
    bottom = y1 - 120
    rx = (x1 - x0) * 0.30
    belly_soft = ellipse_mask((h, w), bcx, (top + bottom) / 2 + 40, rx, (bottom - top) / 2 + 40,
                              angle=-(d["tilt"] - 12) * 0.5)
    belly_soft *= nd.binary_dilation(body, iterations=3)  # only on the main body, not on the wing

    fill = BODY[None, None, :] * (1 - belly_soft[..., None]) + BELLY[None, None, :] * belly_soft[..., None]
    out = a.copy()
    alpha = np.full((h, w), 255.0)

    m = reg_body & neutral
    out[m] = INK * (1 - L[m, None]) + fill[m] * L[m, None]

    # belly outline (for tracing): thin ink ring at the ellipse edge, inside the body only
    edge = (belly_soft > 0.15) & (belly_soft < 0.85)
    edge = nd.binary_dilation(edge, iterations=3) & body
    out[edge] = INK

    # eyes: remove the dot, paint a plain white Tux eye (one colour, no pupil)
    clip = nd.binary_dilation(body | other, iterations=1)
    for ex, ey, em in eyes:
        r = np.sqrt(em.sum() / np.pi)
        e = ellipse_mask((h, w), ex, ey + 3, r * 1.9, r * 2.5)
        e *= nd.gaussian_filter((clip | nd.binary_dilation(em, iterations=4)).astype(float), 0.7)
        out = out * (1 - e[..., None]) + EYE * e[..., None]

    # background: transparent, keep line anti-aliasing as alpha
    outside = ~reg_body
    nb = outside & neutral & ~nd.binary_dilation(shadow, iterations=4)
    alpha[nb] = (1 - L[nb]) * 255
    out[nb] = INK
    sh = outside & neutral & nd.binary_dilation(shadow, iterations=4)
    s_lum = np.clip((255 - lum[sh]) / (255 - 51), 0, 1)
    darker = lum[sh] < 40
    out[sh] = np.where(darker[:, None], INK, SHADOW)
    alpha[sh] = np.where(darker, 255, s_lum * 255)

    rgba = np.dstack([np.clip(out, 0, 255), alpha]).astype(np.uint8)
    Image.fromarray(rgba, "RGBA").save(OUT / f"tux_{t:02d}.png")
    print(t, "eyes", len(eyes), "interiors", len(interior))
