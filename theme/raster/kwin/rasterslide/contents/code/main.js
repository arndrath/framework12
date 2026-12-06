// Raster Slide: KWin effect, companion of the "raster" script
//
// 2. The right side (kitty panel) slides in from the right edge and out again, the left bar
//    (raster-left) from the left edge. Windows that move because of them (the script moves free
//    windows out of the way and back, KWin fits maximised ones) glide along at the same time
//    instead of jumping. The left ruler is part of the bar's surface (raster-left draws it at
//    the bar's right edge), so it travels with the bar by itself.
//
// raster-left has two shapes, each a window of its own: the ruler alone (14 px wide, at the
// screen edge) while the bar is closed, and bar + ruler while it is open. Opening closes the
// narrow one and adds the wide one, closing the other way round. The wide one slides so that
// its ruler starts or ends exactly where the narrow one is; the narrow one vanishes at once
// when it goes and stays hidden while the bar slides out over its place.
//
// Durations go through animationTime(), so they follow the global animation speed. With
// "Animation speed: Instant" (reduced motion) KWin hands out 1 ms: then nothing is animated.
//
// An effect only changes how windows are painted; the real geometry is set at once by KWin and
// the script. A window that changes its width (a maximised window, or one that has to get
// narrower) is morphed like KWin's own maximise effect: its new picture is stretched from the
// old size to the new one, so its right edge travels with the side instead of leaving a gap.

const DEBUG = false;
function log(msg) { if (DEBUG) console.warn("rasterslide: " + msg); }

const DURATION = 220;            // ms at normal animation speed, for a full slide
const WINDOW = 400;              // ms around a side toggle in which window moves are animated
const EPS = 1;

// One curve for everything: the side, the windows and the ruler. OutCubic, 1 - (1 - t)^3, is
// self-similar: the rest of it, started anew from any point with the time that is left, is the
// same curve again. So a move that joins a slide late, or one that is cut off and started again
// from where it is, still runs on the same track and arrives at the same moment.
const CURVE = QEasingCurve.OutCubic;
function ease(t) { t = Math.min(1, Math.max(0, t)); return 1 - Math.pow(1 - t, 3); }

let toggledAt = -1e9;
let toggleDuration = 0;
let toggledSide = null;          // "left" or "right": the side of the last toggle
const recent = [];               // changes that came just before the side event: {w, old, t}

// What is moving right now, so that an interrupted move can go on from where it is painted.
const glides = new Map();        // window -> {ids, from, to, start, dur}   (absolute rects)
const slides = { left: null, right: null };   // per side: {w, ids, from, to, start, dur} (x offsets)
const rulerStart = new Map();    // ruler window -> where it was painted when the left bar toggled

function duration() {
    const d = animationTime(DURATION);
    return d <= 1 ? 0 : d;
}

function rect(w) { return { x: w.x, y: w.y, width: w.width, height: w.height }; }
function lerp(a, b, k) { return a + (b - a) * k; }
function lerpRect(a, b, k) {
    return { x: lerp(a.x, b.x, k), y: lerp(a.y, b.y, k), width: lerp(a.width, b.width, k), height: lerp(a.height, b.height, k) };
}
function progress(a) { return a.dur > 0 ? (Date.now() - a.start) / a.dur : 1; }

function isRightSide(w) {
    if (!w || w.hasDecoration || w.windowClass.split(" ")[0] !== "kitty" || !w.screen) return false;
    const s = w.screen.geometry;
    return Math.abs(w.x + w.width - (s.x + s.width)) <= EPS
        && w.height >= s.height * 0.6
        && w.width <= s.width * 0.6;
}

const NARROW = 20;                 // raster-left this narrow (or less) is the ruler alone

// raster-left's surfaces, each assigned on purpose. Their layer-shell namespace gives them their
// window type (KWin shows scripts and effects only the type, not the namespace):
//   dock      the left bar or the left ruler alone: slides (wide: bar + ruler, narrow: ruler)
//   dock      the tablet bar: anchored at the top over the full width of the screen, where the
//             left surface never is (layer-shell sizes are fixed before the first frame):
//             grabbed at once, no animation, a hard cut (it lies exactly on the panel)
//   utility   the preview column: grabbed at once, appears in place
// None of them is a normal window, so Scale and Fade never take them, whatever order the effects
// run in. Before, the bar was a normal window and Scale zoomed it in whenever it heard of the
// window before this effect could grab it (Scale does not grab, it only looks whether another
// effect did). The tablet bar must be a dock: KWin's "show desktop" hides utilities.
function isRasterLeftAny(w) {
    return !!w && !w.hasDecoration && w.windowClass.split(" ")[0] === "raster-left";
}
function isTabletBar(w) {
    if (!isRasterLeftAny(w) || !w.dock || !w.screen) return false;
    const s = w.screen.geometry;
    return Math.abs(w.y - s.y) < 1 && Math.abs(w.width - s.width) < 1;
}
function isRasterLeft(w) { return isRasterLeftAny(w) && w.dock && !!w.screen && !isTabletBar(w); }
function isRasterLeftCut(w) { return isRasterLeftAny(w) && (!w.dock || isTabletBar(w)); }
function isLeftBar(w) { return isRasterLeft(w) && w.width > NARROW; }
function isLeftRuler(w) { return isRasterLeft(w) && w.width <= NARROW; }

// How wide the ruler at the bar's right edge is (0: rulers off). Learnt from the narrow window
// that went just before the bar opened, and from the bar changing width while open (Meta+R).
let barRuler = 0;
let narrowGone = { width: 0, t: -1e9 };
let wideGone = -1e9;

function sideOf(w) { return isLeftBar(w) ? "left" : isRightSide(w) ? "right" : null; }

function isRuler(w) { return w.windowClass.split(" ")[0] === "raster-rulers"; }

// The top ruler (raster-rulers: face and reserve, both of window type dock) comes and goes
// vertically: it slides up under the bar above it when it goes (tablet mode, Meta+R, full
// screen) and down from under it when it comes. The windows below glide along with the 14 px
// the ruler's zone gives or takes. If KWin moves a ruler while it slides (its place right of the
// left ruler is only known once raster-left is back), it keeps sliding from where it is painted,
// at its new x.
const tops = new Map();          // ruler window -> {ids, from, start, dur}  (y offsets, to 0 or from 0)
function topOffset(a) { return lerp(a.from, a.to, ease(progress(a))); }
function topSlide(w, opening) {
    const d = duration();
    const prev = tops.get(w);
    if (prev) { cancel(prev.ids); tops.delete(w); }
    const away = -(w.height + EPS);
    const from = prev && progress(prev) < 1 ? topOffset(prev) : opening ? away : 0;
    const to = opening ? 0 : away;
    const dur = Math.round(d * Math.abs(to - from) / Math.abs(away));
    toggledAt = Date.now();
    toggleDuration = dur;
    toggledSide = "top";
    effect.grab(w, opening ? Effect.WindowAddedGrabRole : Effect.WindowClosedGrabRole);
    if (dur <= 0) return;
    const ids = animate({ window: w, duration: dur, curve: CURVE,
        animations: [{ type: Effect.Translation, from: { value1: 0, value2: from }, to: { value1: 0, value2: to } }] });
    tops.set(w, { ids: ids, from: from, to: to, start: Date.now(), dur: dur });
    for (const m of recent.splice(0)) {
        if (Date.now() - m.t >= 150 || m.w.deleted || isRuler(m.w)) continue;
        glide(m.w, m.old, remaining());
    }
}
// A ruler moved by KWin while it slides in: go on from the painted height, without a sideways glide.
function topMoved(w) {
    const a = tops.get(w);
    if (!a || w.deleted || progress(a) >= 1) return false;
    if (a.to === 0) topSlide(w, true);
    return true;
}

// Where w is painted now, if it is still gliding; null otherwise.
function painted(w) {
    const g = glides.get(w);
    if (!g) return null;
    const t = progress(g);
    if (t >= 1) { glides.delete(w); return null; }
    return lerpRect(g.from, g.to, ease(t));
}

function gliding(w) { return painted(w) !== null; }

function stopGlide(w) {
    const g = glides.get(w);
    if (g) { cancel(g.ids); glides.delete(w); }
}

// Paint w as if it were at from and let it travel to target (where it is now, by default). If
// it is still gliding, it starts from where it is painted instead: an interrupted move goes on,
// it does not jump.
function glide(w, from, duration, target, held) {
    const cur = painted(w);
    if (cur) from = cur;
    stopGlide(w);
    const real = rect(w);
    const to = target || real;
    const same = (a, b) => Math.abs(a.x - b.x) < EPS && Math.abs(a.y - b.y) < EPS
        && Math.abs(a.width - b.width) < EPS && Math.abs(a.height - b.height) < EPS;
    if (duration <= 0 || same(from, to)) return;
    const anims = [];
    if (Math.abs(from.width - real.width) >= EPS || Math.abs(from.height - real.height) >= EPS
        || Math.abs(to.width - real.width) >= EPS || Math.abs(to.height - real.height) >= EPS) {
        // Effect.Size scales around the centre, the translation moves that centre.
        const shift = r => ({ value1: r.x - real.x - (real.width / 2 - r.width / 2), value2: r.y - real.y - (real.height / 2 - r.height / 2) });
        anims.push({ type: Effect.Size, from: { value1: from.width, value2: from.height }, to: { value1: to.width, value2: to.height } });
        anims.push({ type: Effect.Translation, from: shift(from), to: shift(to) });
    } else {
        anims.push({ type: Effect.Translation, from: { value1: from.x - real.x, value2: from.y - real.y },
                     to: { value1: to.x - real.x, value2: to.y - real.y } });
    }
    log("glide " + w.caption + " from " + [from.x, from.y, from.width, from.height] + (target ? " held" : "") + " in " + duration + "ms");
    const ids = animate({ window: w, duration: duration, curve: CURVE, animations: anims });
    glides.set(w, { ids: ids, from: from, to: to, start: Date.now(), dur: duration, held: !!held });
}

// Time left of the side's own animation, so that everything arrives together.
function remaining() {
    return Math.max(Math.min(80, toggleDuration), toggleDuration - (Date.now() - toggledAt));
}

// A ruler next to the left bar travels exactly with it: from where it was painted when the bar
// toggled, along the bar's curve, even if KWin moves it a few ms later (raster-rulers places it
// after a D-Bus round trip). It joins the slide at the point the bar has reached by then.
function rulerGlide(w, old) {
    const start = rulerStart.get(w) || old;
    const t = (Date.now() - toggledAt) / toggleDuration;
    stopGlide(w);
    glide(w, lerpRect(start, rect(w), ease(t)), remaining());
}

// The side belongs to this effect while it slides: grab() tells KWin's own open/close effects
// (Scale, Fade) to leave it alone; they would scale it from 80 % on top of the slide. It must
// be grab(): setData(role, effect) stores a QObject that KWin does not read as a grab.
//
// Opening and closing quickly one after the other: closing leaves a closed window that is still
// sliding out, opening brings a new one. The new slide starts where the old one is painted, the
// old one is dropped, and the time is cut to the distance that is left, so the speed stays the same.
function sideToggled(w, opening, which) {
    const d = duration();
    const prev = slides[which];
    slides[which] = null;
    let at = null;                                   // where the side is painted now (x offset)
    if (prev) {
        const t = progress(prev);
        if (t < 1) at = lerp(prev.from, prev.to, ease(t));
        cancel(prev.ids);
    }

    // Right side: in from the right edge. Left bar with the ruler: its ruler starts where the
    // narrow ruler was. Without rulers: in from the left screen edge, fully off the screen
    // (while the dock is still there, it passes over it).
    if (which === "left" && opening) barRuler = Date.now() - narrowGone.t < 200 ? narrowGone.width : 0;
    const away = which === "right" ? w.width
        : barRuler > 0 ? -(w.width - barRuler) : -(w.x - w.screen.geometry.x + w.width);
    const from = at !== null ? at : opening ? away : 0;
    const to = opening ? 0 : away;
    const dur = away ? Math.round(d * Math.min(1, Math.abs(to - from) / Math.abs(away))) : d;

    // Rulers: where they are painted at this moment, before KWin and raster-rulers move them.
    rulerStart.clear();
    if (which === "left") {
        for (const r of effects.stackingOrder) if (isRuler(r)) rulerStart.set(r, painted(r) || rect(r));
        for (const m of recent) if (isRuler(m.w) && !gliding(m.w)) rulerStart.set(m.w, m.old);
    }

    toggledAt = Date.now();
    toggleDuration = dur;
    toggledSide = which;
    log(which + (opening ? " open " : " close ") + "from " + from + " in " + dur + "ms");
    if (dur <= 0) {
        for (const [gw] of glides) stopGlide(gw);
        recent.length = 0;
        return;
    }

    effect.grab(w, opening ? Effect.WindowAddedGrabRole : Effect.WindowClosedGrabRole);
    const ids = animate({
        window: w, duration: dur, curve: CURVE,
        animations: [{ type: Effect.Translation, from: { value1: from, value2: 0 }, to: { value1: to, value2: 0 } }]
    });
    slides[which] = { w: w, ids: ids, from: from, to: to, start: toggledAt, dur: dur };

    // Moves that happened a moment before KWin told us about the side.
    for (const m of recent.splice(0)) {
        if (Date.now() - m.t >= 150 || m.w.deleted) continue;
        if (isRuler(m.w)) { if (which === "left") rulerGlide(m.w, m.old); }
        else glide(m.w, m.old, remaining());
    }
}

// A move back while w is still gliding with the current slide: KWin has already made room for
// the next toggle (the left ruler's zone, a maximised window), but the effect has not heard of it
// yet. w goes on along its track, with the side, until that toggle comes; the toggle then starts
// it from where it is painted. (Should no toggle come, w lands where it really is at the end.)
function reversal(w) {
    const g = glides.get(w);
    if (!g || !gliding(w) || g.start < toggledAt) return false;
    if (g.held) return true;
    const to = rect(w);
    const dist = r => Math.abs(to.x - r.x) + Math.abs(to.y - r.y) + Math.abs(to.width - r.width) + Math.abs(to.height - r.height);
    return dist(g.from) < dist(g.to);
}

function changed(w, oldGeometry) {
    // The bar changes width in place when the rulers go on or off while it is open.
    if (isLeftBar(w) && !w.deleted && Math.abs(w.width - oldGeometry.width) <= NARROW)
        barRuler = Math.max(0, barRuler + w.width - oldGeometry.width);
    if (w.deleted || w.move || w.resize || !(w.normalWindow || w.dialog || isRuler(w)) || sideOf(w) || isRasterLeft(w)) return;
    const old = { x: oldGeometry.x, y: oldGeometry.y, width: oldGeometry.width, height: oldGeometry.height };
    if (Math.abs(old.x - w.x) < EPS && Math.abs(old.y - w.y) < EPS
        && Math.abs(old.width - w.width) < EPS && Math.abs(old.height - w.height) < EPS) return;
    if (duration() <= 0) return;
    if (reversal(w)) {
        const g = glides.get(w);
        glide(w, old, Math.max(1, g.start + g.dur - Date.now()), g.to, true);
        remember(w, old);
        return;
    }
    const inSlide = Date.now() - toggledAt < WINDOW;
    // Rulers (layer-shell, window type dock) glide only with the left bar: the left ruler moves
    // with it. The right side slides over the top ruler, which stays where it is.
    if (isRuler(w)) {
        if (topMoved(w)) return;
        if (inSlide && toggledSide === "left") rulerGlide(w, old);
        else if (inSlide) return;
        else if (gliding(w)) glide(w, old, remaining());        // the next toggle is on its way
        else remember(w, old);
        return;
    }
    if (inSlide) glide(w, old, remaining());
    else {
        // Still gliding from the last toggle: go on from where it is painted at once, so it does
        // not jump while the next toggle is on its way; that toggle then sets the time.
        if (gliding(w)) glide(w, old, remaining());
        remember(w, old);
    }
}

function remember(w, old) {
    recent.push({ w: w, old: old, t: Date.now() });
    while (recent.length > 16) recent.shift();
}

function watch(w) {
    w.windowFrameGeometryChanged.connect(changed);
}

// The narrow ruler: hidden while the bar slides out over its place (the bar's own ruler
// arrives there at the end), gone at once when the bar opens (the bar's ruler starts there).
// Coming or going on its own (tablet mode, Meta+R) it slides in from the left screen edge and
// out to it, like the top ruler under the bar, and the windows glide along with its zone.
// raster-left closes the narrow surface before it shows the wide one, so a closing ruler cannot
// tell yet whether the bar opens: it starts sliding out, and the bar, coming within the same
// moment, cuts it off (cancel: the closed window is gone at once).
let narrowOut = null;            // {w, ids, t}: the narrow ruler sliding out
function edgeSlide(w, opening) {
    const d = duration();
    toggledAt = Date.now();
    toggleDuration = d;
    toggledSide = "edge";
    effect.grab(w, opening ? Effect.WindowAddedGrabRole : Effect.WindowClosedGrabRole);
    if (d <= 0) return null;
    const away = -(w.x - w.screen.geometry.x + w.width);
    const ids = animate({ window: w, duration: d, curve: CURVE,
        animations: [{ type: Effect.Translation, from: { value1: opening ? away : 0, value2: 0 }, to: { value1: opening ? 0 : away, value2: 0 } }] });
    for (const m of recent.splice(0)) {
        if (Date.now() - m.t >= 150 || m.w.deleted || isRuler(m.w)) continue;
        glide(m.w, m.old, remaining());
    }
    return ids;
}
function narrowAdded(w) {
    const s = slides.left;
    const left = s && s.to !== 0 ? s.start + s.dur - Date.now() : 0;
    if (Date.now() - wideGone > 200 || left <= 0) { edgeSlide(w, true); return; }
    effect.grab(w, Effect.WindowAddedGrabRole);
    animate({ window: w, duration: left, animations: [{ type: Effect.Opacity, from: 0, to: 0 }] });
}
function narrowClosed(w) {
    narrowGone = { width: w.width, t: Date.now() };
    const ids = edgeSlide(w, false);
    if (ids) narrowOut = { w: w, ids: ids, t: Date.now() };
}
// The bar opens: the narrow ruler that just went is not sliding out, it is gone.
function cutNarrow() {
    if (narrowOut && Date.now() - narrowOut.t < 200) cancel(narrowOut.ids);
    narrowOut = null;
}

effects.windowAdded.connect(w => {
    watch(w);
    if (isRasterLeftCut(w)) { effect.grab(w, Effect.WindowAddedGrabRole); return; }
    if (isRuler(w)) { topSlide(w, true); return; }
    if (isLeftRuler(w)) { narrowAdded(w); return; }
    if (isLeftBar(w)) cutNarrow();
    const which = sideOf(w);
    if (which) sideToggled(w, true, which);
});
effects.windowClosed.connect(w => {
    glides.delete(w);
    rulerStart.delete(w);
    if (isRasterLeftCut(w)) { effect.grab(w, Effect.WindowClosedGrabRole); return; }
    if (isRuler(w)) { topSlide(w, false); tops.delete(w); return; }
    if (isLeftRuler(w)) { narrowClosed(w); return; }
    if (isLeftBar(w)) wideGone = Date.now();
    const which = sideOf(w);
    if (which) sideToggled(w, false, which);
});

for (const w of effects.stackingOrder) watch(w);
