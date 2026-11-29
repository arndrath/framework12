"""Suggest a penguin contour per frame, derived from the duck silhouette.

The duck body (incl. neck/head) is rounded off into an egg/pear shape: heavy morphological closing
fills the neck concavity, blur+threshold smooths it. Wing -> rounded flipper, beak/feet -> smoothed
outlines, plus belly ellipse and eye outlines. Output: blue line drawing on transparent background.
"""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image
from scipy import ndimage as nd

SRC = Path(sys.argv[1]); OUT = Path(sys.argv[2]); OUT.mkdir(exist_ok=True)
duck = json.load(open(Path(__file__).parent / "duck.json"))
LINE = (40, 110, 230)
W_LINE = 5


def disk(r):
    y, x = np.ogrid[-r:r + 1, -r:r + 1]
    return x * x + y * y <= r * r


def smooth(mask, close=0, sigma=8):
    m = mask
    if close:
        m = np.pad(m, close)
        m = nd.binary_closing(m, structure=disk(close))[close:-close, close:-close]
    return nd.gaussian_filter(m.astype(float), sigma) > 0.5


def outline(mask, width=W_LINE):
    # anti-aliased line along the mask boundary
    d_in = nd.distance_transform_edt(mask)
    d_out = nd.distance_transform_edt(~mask)
    dist = np.where(mask, d_in, d_out)
    return np.clip(width / 2 + 0.5 - dist, 0, 1)


for d in duck[:12]:
    t = d["t"]
    a = np.asarray(Image.open(SRC / f"f{t:04d}.png").convert("RGB")).astype(int)
    mx, mn = a.max(2), a.min(2)
    lum = a.mean(2)
    neutral = (mx - mn) < 18
    orange = (a[..., 0] > 200) & (a[..., 1] > 60) & (a[..., 1] < 170) & (a[..., 2] < 80)
    yellow = (a[..., 0] > 150) & (a[..., 1] > 150) & (a[..., 2] < 120) & ~neutral
    shadow = neutral & (np.abs(lum - 51) < 6)
    ink = neutral & (lum < 90)

    paper = neutral & (lum > 200)
    lab, n = nd.label(paper)
    border = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
    sizes = nd.sum(paper, lab, range(1, n + 1))
    interior = sorted([(sizes[i - 1], i) for i in range(1, n + 1) if i not in border and sizes[i - 1] > 300], reverse=True)
    body_in = lab == interior[0][1]
    wing_in = np.isin(lab, [i for _, i in interior[1:]])

    # silhouette of body+head: interior plus the ink outline around it, without feet/beak/shadow
    sil = nd.binary_fill_holes(nd.binary_dilation(body_in, iterations=10) & (ink | body_in | yellow) | body_in)
    sil &= ~orange
    # classic Tux silhouette: convex hull of a big belly ellipse and a smaller head circle,
    # placed on the duck's base point and head
    ys, xs = np.nonzero(sil)
    bottom = ys.max()
    base_x = xs[ys > bottom - 120].mean()
    top = ys.min()
    head_x = xs[ys < top + 60].mean()
    width = np.ptp(xs)
    Rb = width * 0.47
    Rh = Rb * 0.50
    # flip side of the swing: lean the hull with the duck's head, but keep the base under the body
    pts = []
    for ang in np.linspace(0, 2 * np.pi, 180, endpoint=False):
        pts.append((base_x + Rb * np.cos(ang), bottom - Rb * 0.82 + Rb * 0.82 * np.sin(ang)))
        pts.append((head_x + Rh * np.cos(ang), top + Rh + Rh * np.sin(ang)))
    from scipy.spatial import ConvexHull
    from PIL import ImageDraw
    pts = np.array(pts); hull = pts[ConvexHull(pts).vertices]
    im = Image.new("L", (sil.shape[1] * 2, sil.shape[0] * 2), 0)
    ImageDraw.Draw(im).polygon([(x * 2, y * 2) for x, y in hull], fill=255)
    tux = np.asarray(im.resize((sil.shape[1], sil.shape[0]), Image.LANCZOS)) > 127
    lines = outline(tux)

    # flippers: two leaf shapes hanging from the sides, swinging against the lifted foot
    fl, fr = d["feet"]
    phase = (fl["area"] - fr["area"]) / (fl["area"] + fr["area"])
    cy_body = bottom - Rb * 0.82
    yy, xx = np.mgrid[0:tux.shape[0], 0:tux.shape[1]]
    for side in (-1, 1):
        rows = np.nonzero(tux[int(cy_body - Rb * 0.45)])[0]
        ex = rows.max() if side > 0 else rows.min()
        ang = np.radians(side * (18 - side * phase * 14))
        cx_f, cy_f = ex + side * 2, cy_body - Rb * 0.05
        u = (xx - cx_f) * np.cos(ang) + (yy - cy_f) * np.sin(ang)
        v = -(xx - cx_f) * np.sin(ang) + (yy - cy_f) * np.cos(ang)
        flip = (u / (Rb * 0.16)) ** 2 + (v / (Rb * 0.55)) ** 2 <= 1
        lines = np.maximum(lines, outline(flip) * ~nd.binary_erosion(tux, iterations=3))

    # beak and feet: smoothed shapes of the duck's
    for m, c, s in ((yellow, 6, 4), (orange, 6, 4)):
        lab_m, k = nd.label(nd.binary_closing(m, iterations=3))
        for i in range(1, k + 1):
            part = lab_m == i
            if part.sum() > 300:
                lines = np.maximum(lines, outline(smooth(nd.binary_dilation(part, iterations=3), close=c, sigma=s)))

    # belly: ellipse on the front of the body
    h, w = tux.shape
    bx, by = d["beak"]["cx"], d["beak"]["cy"]
    ys2, xs2 = np.nonzero(tux)
    x0, x1, y1 = xs2.min(), xs2.max(), ys2.max()
    cx = d["bodyc"][0] + 0.45 * (bx - d["bodyc"][0])
    top, bottom = by + 70, y1 - 30
    rx, ry = (x1 - x0) * 0.32, (bottom - top) / 2
    belly = (((xx - cx) / rx) ** 2 + ((yy - (top + bottom) / 2) / ry) ** 2) <= 1
    belly &= nd.binary_erosion(tux, iterations=12)
    lines = np.maximum(lines, outline(belly))

    # eyes: outlines where the duck has its eye dots
    lab_i, ni = nd.label(ink)
    for i in range(1, ni + 1):
        ys, xs = np.nonzero(lab_i == i)
        if 80 < len(xs) < 2500 and ys.max() < by + 10 and abs(xs.mean() - bx) < 220:
            if max(np.ptp(ys) + 1, np.ptp(xs) + 1) / max(1, min(np.ptp(ys) + 1, np.ptp(xs) + 1)) < 1.8:
                r = np.sqrt(len(xs) / np.pi)
                e = (((xx - xs.mean()) / (r * 1.9)) ** 2 + ((yy - ys.mean() - 3) / (r * 2.5)) ** 2) <= 1
                lines = np.maximum(lines, outline(e & tux, width=4))

    rgba = np.zeros((h, w, 4), np.uint8)
    rgba[..., :3] = LINE
    rgba[..., 3] = (lines * 255).astype(np.uint8)
    Image.fromarray(rgba, "RGBA").save(OUT / f"contour_{t:02d}.png")
    print(t, end=" ", flush=True)
print()
