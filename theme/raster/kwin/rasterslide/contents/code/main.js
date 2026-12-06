// Raster Slide: KWin effect, companion of the "raster" script
//
// 2. The right side (kitty panel) slides in from the right edge and out again, the left bar
//    (raster-left) from the left edge. Windows that move because of them (the script moves free
//    windows out of the way and back, KWin fits maximised ones) glide along at the same time
//    instead of jumping. With the left bar, the left ruler glides along too.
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

const DURATION = 220;            // ms at normal animation speed
const WINDOW = 400;              // ms around a side toggle in which window moves are animated
const EPS = 1;

let toggledAt = -1e9;
let toggleDuration = 0;
let toggledSide = null;          // "left" or "right": the side of the last toggle
const recent = [];               // changes that came just before the side event: {w, old, t}

function duration() {
    const d = animationTime(DURATION);
    return d <= 1 ? 0 : d;
}

function isRightSide(w) {
    if (!w || w.hasDecoration || w.windowClass.split(" ")[0] !== "kitty" || !w.screen) return false;
    const s = w.screen.geometry;
    return Math.abs(w.x + w.width - (s.x + s.width)) <= EPS
        && w.height >= s.height * 0.6
        && w.width <= s.width * 0.6;
}

function isLeftBar(w) {
    return !!w && !w.hasDecoration && w.windowClass.split(" ")[0] === "raster-left" && !!w.screen;
}

function sideOf(w) { return isLeftBar(w) ? "left" : isRightSide(w) ? "right" : null; }

function isRuler(w) { return w.windowClass.split(" ")[0] === "raster-rulers"; }

// Paint w as if it were still at old and let it travel to where it is now.
function glide(w, old, duration) {
    const anims = [];
    if (Math.abs(old.width - w.width) >= EPS || Math.abs(old.height - w.height) >= EPS) {
        // Effect.Size scales around the centre, the translation moves that centre.
        anims.push({ type: Effect.Size, from: { value1: old.width, value2: old.height }, to: { value1: w.width, value2: w.height } });
        anims.push({ type: Effect.Translation, to: { value1: 0, value2: 0 }, from: {
            value1: old.x - w.x - (w.width / 2 - old.width / 2),
            value2: old.y - w.y - (w.height / 2 - old.height / 2) } });
    } else {
        anims.push({ type: Effect.Translation, from: { value1: old.x - w.x, value2: old.y - w.y }, to: { value1: 0, value2: 0 } });
    }
    log("glide " + w.caption + " from " + [old.x, old.y, old.width, old.height] + " in " + duration + "ms");
    animate({ window: w, duration: duration, curve: QEasingCurve.OutCubic, animations: anims });
}

// Time left of the side's own animation, so that everything arrives together.
function remaining() {
    return Math.max(Math.min(80, toggleDuration), toggleDuration - (Date.now() - toggledAt));
}

// The side belongs to this effect while it slides: grab() tells KWin's own open/close effects
// (Scale, Fade) to leave it alone; they would scale it from 80 % on top of the slide. It must
// be grab(): setData(role, effect) stores a QObject that KWin does not read as a grab.
function sideToggled(w, opening, which) {
    const d = duration();
    toggledAt = Date.now();
    toggleDuration = d;
    toggledSide = which;
    log(which + (opening ? " open " : " close ") + d + "ms");
    if (d <= 0) return;

    // Right side: in from the right edge. Left bar: in from the left screen edge, so it starts
    // fully off the screen (while the dock is still there, it passes over it).
    const away = which === "right" ? w.width : -(w.x - w.screen.geometry.x + w.width);
    if (opening) {
        effect.grab(w, Effect.WindowAddedGrabRole);
        animate({
            window: w, duration: d, curve: QEasingCurve.OutCubic,
            animations: [{ type: Effect.Translation, from: { value1: away, value2: 0 }, to: { value1: 0, value2: 0 } }]
        });
    } else {
        effect.grab(w, Effect.WindowClosedGrabRole);
        animate({
            window: w, duration: d, curve: QEasingCurve.InOutCubic,
            animations: [{ type: Effect.Translation, from: { value1: 0, value2: 0 }, to: { value1: away, value2: 0 } }]
        });
    }

    // Moves that happened a moment before KWin told us about the side.
    for (const m of recent.splice(0)) {
        if (Date.now() - m.t < 150 && !m.w.deleted && (which === "left" || !isRuler(m.w))) glide(m.w, m.old, remaining());
    }
}

function changed(w, oldGeometry) {
    if (w.deleted || w.move || w.resize || !(w.normalWindow || w.dialog) || sideOf(w)) return;
    // Rulers (layer-shell, count as normal) glide only with the left bar: the left ruler moves
    // with it. The right side slides over the top ruler, which stays where it is.
    if (isRuler(w) && toggledSide !== "left" && Date.now() - toggledAt < WINDOW) return;
    const old = { x: oldGeometry.x, y: oldGeometry.y, width: oldGeometry.width, height: oldGeometry.height };
    if (Math.abs(old.x - w.x) < EPS && Math.abs(old.y - w.y) < EPS
        && Math.abs(old.width - w.width) < EPS && Math.abs(old.height - w.height) < EPS) return;
    if (duration() <= 0) return;
    if (Date.now() - toggledAt < WINDOW) glide(w, old, remaining());
    else {
        recent.push({ w: w, old: old, t: Date.now() });
        while (recent.length > 16) recent.shift();
    }
}

function watch(w) {
    w.windowFrameGeometryChanged.connect(changed);
}

effects.windowAdded.connect(w => {
    watch(w);
    const which = sideOf(w);
    if (which) sideToggled(w, true, which);
});
effects.windowClosed.connect(w => {
    const which = sideOf(w);
    if (which) sideToggled(w, false, which);
});

for (const w of effects.stackingOrder) watch(w);
