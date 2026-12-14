// Raster Rooms Glide: KWin effect, companion of the "rasterrooms" script
//
// The script docks, undocks and zooms windows by setting KWin's tiles; KWin moves them at once.
// This effect lets them glide there instead: 0.34 s on the curve of the Raster design system
// (OutCubic, as in rasterslide). Only changes the script asks for glide: before it changes the
// tiles it invokes the internal shortcut "RasterRoomsGlide", which arms this effect for a moment.
// Changes from a moment before (the script does not always wait) glide too.
//
// Durations go through animationTime(): with "Animation speed: Instant" nothing is animated.
// A window that is moved or resized by hand is left alone. A window that is still gliding
// starts its next glide from where it is painted.

const DURATION = 340;
const CURVE = QEasingCurve.OutCubic;
const ARMED = 400;             // ms after the shortcut in which changes glide
const BEFORE = 200;            // ms before it
const EPS = 1;

function ease(t) { t = Math.min(1, Math.max(0, t)); return 1 - Math.pow(1 - t, 3); }
function lerp(a, b, k) { return a + (b - a) * k; }
function lerpRect(a, b, k) {
    return { x: lerp(a.x, b.x, k), y: lerp(a.y, b.y, k), width: lerp(a.width, b.width, k), height: lerp(a.height, b.height, k) };
}
function rect(w) { return { x: w.x, y: w.y, width: w.width, height: w.height }; }
function same(a, b) {
    return Math.abs(a.x - b.x) < EPS && Math.abs(a.y - b.y) < EPS && Math.abs(a.width - b.width) < EPS && Math.abs(a.height - b.height) < EPS;
}
function duration() { const d = animationTime(DURATION); return d <= 1 ? 0 : d; }

let armedUntil = 0;
const recent = [];             // {w, old, t}
const glides = new Map();      // window -> {ids, from, to, start, dur}

function painted(w) {
    const g = glides.get(w);
    if (!g) return null;
    const t = (Date.now() - g.start) / g.dur;
    if (t >= 1) { glides.delete(w); return null; }
    return lerpRect(g.from, g.to, ease(t));
}

function glide(w, from) {
    const d = duration();
    const cur = painted(w);
    if (cur) from = cur;
    const g = glides.get(w);
    if (g) { cancel(g.ids); glides.delete(w); }
    const to = rect(w);
    if (d <= 0 || w.deleted || same(from, to)) return;
    const anims = [];
    if (Math.abs(from.width - to.width) >= EPS || Math.abs(from.height - to.height) >= EPS) {
        // Effect.Size scales around the centre, the translation moves that centre
        const shift = r => ({ value1: r.x - to.x - (to.width / 2 - r.width / 2), value2: r.y - to.y - (to.height / 2 - r.height / 2) });
        anims.push({ type: Effect.Size, from: { value1: from.width, value2: from.height }, to: { value1: to.width, value2: to.height } });
        anims.push({ type: Effect.Translation, from: shift(from), to: { value1: 0, value2: 0 } });
    } else {
        anims.push({ type: Effect.Translation, from: { value1: from.x - to.x, value2: from.y - to.y }, to: { value1: 0, value2: 0 } });
    }
    const ids = animate({ window: w, duration: d, curve: CURVE, animations: anims });
    glides.set(w, { ids: ids, from: from, to: to, start: Date.now(), dur: d });
}

function changed(w, oldGeometry) {
    if (w.deleted || w.move || w.resize || !w.normalWindow) return;
    const old = { x: oldGeometry.x, y: oldGeometry.y, width: oldGeometry.width, height: oldGeometry.height };
    if (same(old, rect(w))) return;
    if (Date.now() < armedUntil) { glide(w, old); return; }
    recent.push({ w: w, old: old, t: Date.now() });
    while (recent.length > 32) recent.shift();
}

registerShortcut("RasterRoomsGlide", "Raster Rooms (internal): glide", "", () => {
    armedUntil = Date.now() + ARMED;
    const now = Date.now();
    // the first old geometry of each window is where it came from
    const first = new Map();
    for (const m of recent) if (now - m.t < BEFORE && !first.has(m.w)) first.set(m.w, m.old);
    recent.length = 0;
    for (const [w, old] of first) glide(w, old);
});

function watch(w) { w.windowFrameGeometryChanged.connect(changed); }
effects.windowAdded.connect(watch);
effects.windowClosed.connect(w => glides.delete(w));
for (const w of effects.stackingOrder) watch(w);
