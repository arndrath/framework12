// Raster: KWin script
//
// 1. Free windows make room for the sides: the right side (kitty panel,
//    --instance-group=raster-right) and the left bar (raster-left, theme/raster/left). When a
//    side opens, every normal window that reaches into its strip moves until it ends flush with
//    the free paper (and gets narrower only if it has to). When the side closes, the windows go
//    back to where they were. Windows may overlap each other, never a panel.
// 4. KRunner always opens in the middle of the screen, right under the top bar, instead of the
//    middle of the free area.
// 6. Left bar (Block 4): the shortcut Meta+Backspace toggles it over D-Bus (org.raster.Left).
// 7. Layers (Block 4, A2): the bar lists the windows in stacking order. This script tells it the
//    order, applies a new order or pins it asks for, and holds pinned windows in place. Groups
//    of windows (the bar keeps them) use the same way: minimise, bring back, go to a desktop.
// 8. Drag a window onto the open left bar: it is minimised and goes back to where it was.
// 9. Tablet mode: windows maximised and without title bar, back to their old place afterwards.
// 5. Rulers (Block 2): the rulers are drawn by raster-rulers (theme/raster/rulers), a layer-shell
//    client that cannot see the pointer or learn where KWin put it. This script tells it where
//    its reserves are, where the pointer is and whether a full-screen window is up; it keeps
//    free windows out of the ruler strips (and puts them back when the rulers go) and owns the
//    shortcut Meta+R that switches the rulers on and off.
//
// The sliding itself is done by the companion effect "rasterslide". A script can only set the
// final geometry, which KWin applies at once.

const DEBUG = readConfig("Debug", false);
const ONLY_CLASS = readConfig("OnlyClass", "");   // testing: only windows of this class make room
function log(msg) { if (DEBUG) console.warn("raster: " + msg); }

const EPS = 1;
const DOCK_LAYER = 3;            // kitten panel --layer=top ends up in KWin's dock layer

const sides = { left: null, right: null };   // the side windows while they are open
const saved = new Map();         // window -> geometry before it made room (sides, rulers)
const hooked = new Set();        // windows whose signals are connected

function copy(r) { return { x: r.x, y: r.y, width: r.width, height: r.height }; }
function fmt(r) { return "[" + [r.x, r.y, r.width, r.height].join(",") + "]"; }

// ---- recognising things -------------------------------------------------------------------

// The right side: a kitty layer-shell surface in the dock layer, flush with the right edge of
// its screen, nearly full height and narrower than half the screen. A normal kitty window lives
// in the normal layer, so it never matches.
function isRightSide(w) {
    if (!w || w.deleted || w.resourceClass !== "kitty" || w.layer !== DOCK_LAYER || !w.output) return false;
    const s = w.output.geometry, g = w.frameGeometry;
    return Math.abs(g.x + g.width - (s.x + s.width)) <= EPS
        && g.height >= s.height * 0.6
        && g.width <= s.width * 0.6;
}

// raster-left: the left bar with the left ruler at its right edge, in one surface (dock
// layer). Closed, the surface is the ruler alone, 16 px wide; that one is no side, it only
// holds the ruler's zone like any panel. With the rulers off, closed = no surface.
const NARROW = 20;
const RULER = 16;                // the left ruler's width (raster-left ruler.h THICKNESS)
function isRasterLeft(w) {
    return w && !w.deleted && w.resourceClass === "raster-left" && w.layer === DOCK_LAYER && !!w.output;
}
function isLeftBar(w) { return isRasterLeft(w) && w.frameGeometry.width > NARROW; }
let leftSurface = null;          // the raster-left surface that is shown, wide or narrow

function sideOf(w) { return isLeftBar(w) ? "left" : isRightSide(w) ? "right" : null; }

// The rulers: raster-rulers surfaces (the top ruler; the left one is in raster-left). KWin counts
// layer-shell surfaces as normal windows. The ruler is a reserve (bottom layer, holds the
// zone) and a face on top of it (dock layer).
function isRuler(w) {
    return w && !w.deleted && w.resourceClass === "raster-rulers";
}
function isRulerReserve(w) { return isRuler(w) && w.layer !== DOCK_LAYER; }

function isKRunner(w) {
    return w && !w.deleted && (w.resourceClass === "krunner" || w.resourceClass === "org.kde.krunner");
}

// Windows that make room. Maximised and quick-tiled windows are left to KWin: they already
// follow the area the side reserves.
function makesRoom(w) {
    return w && !w.deleted && (w.normalWindow || w.dialog) && w.moveable
        && !w.minimized && !w.fullScreen && w.maximizeMode === 0 && !w.tile
        && w.layer !== DOCK_LAYER && !isKRunner(w) && !isRuler(w) && w.resourceClass !== "raster-left"
        && (!ONLY_CLASS || w.resourceClass === ONLY_CLASS);
}

// ---- 1. making room -----------------------------------------------------------------------
//
// One rule for the sides and the rulers: a free window stays on the free paper, the maximise
// area of its screen (KWin cuts it by every zone: top bar, dock, rulers, the sides). A window
// that reaches into a strip on the right moves left (narrower only if it is wider than the
// paper); one that reaches into a strip on the left or at the top moves right or down. Its
// geometry from before is kept in `saved`. Whenever the strips change, every window is laid out
// again from its saved geometry, so it goes back as soon as that fits again.
//
// KWin updates the maximise area a few ms after a side or ruler goes away (measured: stale at
// once and after 0 ms, right after 5 ms), so the layout runs shortly after the change, and once
// more a bit later in case KWin was slower. The effect "rasterslide" still lets the windows
// glide with the side.

function sameRect(a, b) {
    return Math.abs(a.x - b.x) < 0.5 && Math.abs(a.y - b.y) < 0.5
        && Math.abs(a.width - b.width) < 0.5 && Math.abs(a.height - b.height) < 0.5;
}

// The free paper of a screen: the maximise area, cut once more by the open sides (in case the
// area is still from before they opened).
function freeArea(output) {
    const a = workspace.clientArea(KWin.MaximizeArea, output, workspace.currentDesktop);
    let l = a.x, r = a.x + a.width;
    const L = sides.left, R = sides.right;
    if (L && L.output === output) l = Math.max(l, L.frameGeometry.x + L.frameGeometry.width);
    if (R && R.output === output) r = Math.min(r, R.frameGeometry.x);
    return { x: l, y: a.y, width: r - l, height: a.height, bottom: a.y + a.height };
}

// Where w with geometry g belongs on the free paper a.
function constrain(w, g, a) {
    const t = copy(g);
    const right = a.x + a.width;
    if (t.x + t.width > right + EPS) {                               // into a strip on the right
        if (t.width > a.width && w.resizeable) t.width = Math.max(a.width, w.minSize.width);
        t.x = Math.max(a.x, right - t.width);
    }
    if (t.x < a.x - EPS) {                                           // into a strip on the left
        t.x = a.x;
        if (w.resizeable) t.width = Math.max(Math.min(t.width, right - t.x), w.minSize.width);
    }
    if (t.y < a.y - EPS) {                                           // into a strip at the top
        t.y = a.y;
        if (w.resizeable) t.height = Math.max(Math.min(t.height, a.bottom - t.y), w.minSize.height);
    }
    return t;
}

// Lay out one window. remember: keep its geometry from before, to go back to it later.
function fit(w, remember) {
    if (!makesRoom(w) || !w.output) return;
    const base = saved.get(w) || copy(w.frameGeometry);
    const t = constrain(w, base, freeArea(w.output));
    if (sameRect(t, base)) {
        if (saved.delete(w)) log("back " + w.caption + " -> " + fmt(base));
    } else if (remember && !saved.has(w)) {
        saved.set(w, base);
    }
    if (sameRect(t, w.frameGeometry)) return;
    log("fit " + w.caption + " " + fmt(w.frameGeometry) + " -> " + fmt(t));
    w.frameGeometry = t;
}

function relayout() {
    for (const [w] of saved) {
        // maximised, full screen or tiled when the strips change: their place is no longer ours
        if (w.deleted || w.maximizeMode !== 0 || w.fullScreen || w.tile) saved.delete(w);
    }
    for (const w of workspace.stackingOrder) fit(w, true);
}

// After a strip changed: once KWin has its new maximise area, and once more to be sure.
const soon = new QTimer(), later = new QTimer();
soon.singleShot = later.singleShot = true;
soon.interval = 20;
later.interval = 150;
soon.timeout.connect(relayout);
later.timeout.connect(relayout);
function stripsChanged() {
    soon.start();
    later.start();
}

function sideOpened(which, w) {
    sides[which] = w;
    if (which === "right") callDBus(...LEFT, "setRightSide", true);   // for tablet mode
    log(which + " side open " + fmt(w.frameGeometry));
    keepSideOnTop();
    reportRulers();
    relayout();                  // the area is up to date when a side opens; move with the slide
    stripsChanged();
}

// The top ruler runs on under the sides (raster-rulers draws it to the screen edge), and they
// all live in the dock layer, where the last mapped surface is on top. A ruler face that shows
// up again while a side is open (after full screen, Meta+R) would cover the side's top edge.
function keepSideOnTop() {
    for (const w of [leftSurface, sides.right]) if (w && !w.deleted) workspace.raiseWindow(w);
}

// A side may get its final place only after it shows up, and it changes size when the screen
// rotates: check again on every change.
function watchSide(w) {
    const check = () => {
        const which = sideOf(w);
        if (which) { if (sides[which] !== w) sideOpened(which, w); else { reportRulers(); stripsChanged(); } }
        else sideClosed(w);
    };
    w.frameGeometryChanged.connect(check);
    check();
}

function sideClosed(w) {
    for (const which of ["left", "right"]) {
        if (sides[which] !== w) continue;
        sides[which] = null;
        if (which === "right") callDBus(...LEFT, "setRightSide", false);
        log(which + " side closed");
        reportRulers();
        stripsChanged();
    }
}

// ---- 4. KRunner ---------------------------------------------------------------------------

function centreKRunner(w) {
    if (!isKRunner(w) || !w.output) return;
    const s = w.output.geometry, g = w.frameGeometry;
    const area = workspace.clientArea(KWin.MaximizeArea, w.output, workspace.currentDesktop);
    const scale = w.output.devicePixelRatio || 1;
    // centred on the screen, snapped to a physical pixel; top = bottom of the top bar
    const x = Math.round((s.x + (s.width - g.width) / 2) * scale) / scale;
    const y = area.y;
    if (Math.abs(g.x - x) < 0.5 && Math.abs(g.y - y) < 0.5) return;
    log("krunner " + fmt(g) + " -> " + [x, y]);
    w.frameGeometry = { x: x, y: y, width: g.width, height: g.height };
}

// ---- 5. rulers ----------------------------------------------------------------------------

const RULERS = ["org.raster.Rulers", "/rulers", "org.raster.Rulers"];
const LEFT = ["org.raster.Left", "/left", "org.raster.Left"];
const RULER_SCREEN = "eDP-1";
const rulers = new Set();         // ruler reserves while they are shown

// callDBus sends whole JS numbers as int32 and others as double. Positions therefore go as
// integers in 1/256 px, so raster-rulers always gets the same signature.
function fixed(v) { return Math.round(v * 256) | 0; }
function tellRulers(method, ...args) { callDBus(...RULERS, method, ...args.map(fixed)); }

// Tell raster-rulers where its reserve is, and where raster-left ends (its corner ends there).
// The reserve starts right of raster-left; the top ruler is still drawn from raster-left's left
// edge, under it (like it runs on under the right side), so it does not open a gap while the
// bar slides. raster-left learns where KWin put it: its ruler counts from the screen top.
function reportRulers() {
    const L = leftSurface;
    for (const r of rulers) {
        const g = copy(r.frameGeometry);
        if (g.width > g.height && L && L.output === r.output && L.frameGeometry.x < g.x) {
            g.width += g.x - L.frameGeometry.x;
            g.x = L.frameGeometry.x;
        }
        tellRulers("geometry", g.x, g.y, g.width, g.height);
    }
    if (L) {
        const g = L.frameGeometry;
        tellRulers("geometry", g.x + g.width - RULER, g.y, RULER, g.height);   // the left ruler: the corner ends at its right edge
        callDBus(...LEFT, "surfaceGeometry", fixed(g.x), fixed(g.y), fixed(g.width), fixed(g.height));
    }
}

let lastFullScreen = null;            // last full-screen state sent (see reportFullScreen)

function rulerShown(r) {
    rulers.add(r);
    r.frameGeometryChanged.connect(() => { reportRulers(); stripsChanged(); });  // sides, rotation
    reportRulers();
    stripsChanged();
    lastFullScreen = null;
    reportFullScreen();
}

// Full screen: the faces of the rulers hide while a full-screen window is up on their screen.
function fullScreenUp() {
    return workspace.windowList().some(w => !w.deleted && w.fullScreen && !w.minimized
        && w.output && w.output.name === RULER_SCREEN && (w.onAllDesktops || w.desktops.includes(workspace.currentDesktop)));
}
function reportFullScreen() {
    const on = fullScreenUp();
    if (on === lastFullScreen) return;
    lastFullScreen = on;
    log("full screen " + on);
    tellRulers("fullScreen", on ? 1 : 0);
    if (leftSurface) callDBus(...LEFT, "fullScreen", on ? 1 : 0);
}
workspace.currentDesktopChanged.connect(reportFullScreen);

function rulerHidden(r) {
    if (rulers.delete(r)) stripsChanged();
}

// Every pointer move goes on (about 0.02 ms each). raster-rulers drops moves that stay on the
// same pixel and paints at most once per frame.
let lastCursor = null;
workspace.cursorPosChanged.connect(() => {
    const p = workspace.cursorPos;
    if (lastCursor && lastCursor.x === p.x && lastCursor.y === p.y) return;
    lastCursor = { x: p.x, y: p.y };
    tellRulers("cursor", p.x, p.y);
    if (leftSurface) callDBus(...LEFT, "cursor", fixed(p.x), fixed(p.y));
    cornerReport(p);
    dragMoved(p);
});

// The top left corner of eDP-1: within CORNER_REACH px of it the pointer goes to raster-left
// (corner(x, y), offsets from the corner in 1/256 px), which fills the panel icon and toggles
// the bar in the corner. Leaving the reach sends corner(-1, -1) once. Nothing while a window is
// dragged or resized or a full-screen window is up (also -1). No KWin screen edge: no glow.
const CORNER_REACH = 120;
let cornerSent = false;
function cornerReport(p) {
    const out = workspace.screens.find(o => o.name === RULER_SCREEN);
    if (!out) return;
    const dx = p.x - out.geometry.x, dy = p.y - out.geometry.y;
    let inside = dx >= 0 && dy >= 0 && Math.hypot(dx, dy) <= CORNER_REACH;
    if (inside && (fullScreenUp() || workspace.windowList().some(w => !w.deleted && (w.move || w.resize))))
        inside = false;
    if (!inside && !cornerSent) return;
    cornerSent = inside;
    callDBus(...LEFT, "corner", inside ? fixed(dx) : -1, inside ? fixed(dy) : -1);
}

// Meta+R: raster-rulers keeps the switch (rasterrulersrc); raster-left follows its answer.
registerShortcut("RasterRulersToggle", "Raster: Toggle Rulers", "Meta+R", () => {
    tellRulers("toggle");
    callDBus(...RULERS, "enabled", on => callDBus(...LEFT, "setRulers", !!on));
});

// ---- 6. left bar --------------------------------------------------------------------------

// raster-left starts on demand (D-Bus activation) if it is not running yet.
registerShortcut("RasterLeftToggle", "Raster: Toggle Left Sidebar", "Meta+Backspace",
                 () => callDBus(...LEFT, "toggle"));

// The top left screen corner: see cornerReport() in section 5 (no KWin screen edge, no glow).

// ---- 7. layers: stacking order for the left bar ---------------------------------------------
//
// The bar shows every normal window as a layer, front first. The script sends the order
// (KWin's internalId of each window, top first) whenever it changes. A KWin script cannot
// receive D-Bus calls, so the bar asks the other way round: it invokes the internal shortcut
// below (no key), and the script fetches the request with stackRequest() and applies it:
//   order     window ids, top first: raised from the bottom up, so they end up in that order
//   activate  a window dragged to the very top becomes active; elsewhere the focus stays
//   pins      pinned windows. A pinned window keeps its place in the stack: every other window
//             of its layer that is below it now must stay below it, every one above stays
//             above (workspace.constrain). Activating a window lifts it only up to just under a
//             pin. A pin on the window in front is "keep above".
//   desktop   go to this virtual desktop first (id)
//   unminimize, minimize   window ids: brought back before the order is applied, minimised
//             after it (a group shown, or the state from before back). Pinned windows are
//             never minimised this way.
// With the order the script also tells the bar which dialogs belong to which main window
// (setParents, "dialog:main" pairs): a dialog goes into its main window's group.
// Without workspace.constrain (a later KWin may drop it) a pin is only a place in the bar's
// list, and the window in front still goes to "keep above"; one line goes to the journal.
//
// Reloading the script: KWin keeps a window's "keep above" and the constraints when a script
// goes, but the new script starts with nothing. So the script tells raster-left what it holds
// (setPinHold: the pinned windows it holds with constraints, the windows it set to keep above);
// raster-left keeps that for the session ($XDG_RUNTIME_DIR). On load the script fetches it
// (pinState) with the pins the bar wants now, drops the old constraints, takes "keep above"
// back from windows that are no longer pinned and holds the pins again.

const canConstrain = typeof workspace.constrain === "function" && typeof workspace.unconstrain === "function";
if (!canConstrain) console.warn("raster: workspace.constrain is missing in this KWin; pinned layers keep only their place in the list");

let pins = new Set();             // pinned windows
const aboveByPin = new Set();     // windows the script set to "keep above" for a pin
let constraints = [];             // [below, above] pairs the script has set

function isLayer(w) {
    return w && !w.deleted && (w.normalWindow || w.dialog) && !w.skipTaskbar && !isRuler(w) && w.resourceClass !== "raster-left";
}
function idOf(w) { return w.internalId.toString(); }
function layersTopFirst() { return workspace.stackingOrder.filter(isLayer).reverse(); }

let lastStack = "", lastParents = "";
// The main window of a dialog (through dialogs of dialogs), or null.
function mainOf(w) {
    let m = w;
    for (let i = 0; i < 8 && m.transient && m.transientFor; ++i) m = m.transientFor;
    return m !== w && isLayer(m) ? m : null;
}
const stackTimer = new QTimer();
stackTimer.singleShot = true;
stackTimer.interval = 0;
stackTimer.timeout.connect(() => {
    const layers = layersTopFirst();
    const p = layers.map(w => [w, mainOf(w)]).filter(([, m]) => !!m).map(([w, m]) => idOf(w) + ":" + idOf(m)).join(" ");
    if (p !== lastParents) { lastParents = p; callDBus(...LEFT, "setParents", p); }
    const s = layers.map(idOf).join(" ");
    if (s === lastStack) return;
    lastStack = s;
    callDBus(...LEFT, "setStack", s);
});
function stackChanged() { stackTimer.start(); }

function byId() {
    const m = new Map();
    for (const w of workspace.windowList()) if (isLayer(w)) m.set(idOf(w), w);
    return m;
}

function unconstrainAll() {
    if (canConstrain) for (const [below, above] of constraints) if (!below.deleted && !above.deleted) workspace.unconstrain(below, above);
    constraints = [];
}

// Hold every pinned window where it is now, relative to the other windows of its layer.
function holdPins() {
    unconstrainAll();
    for (const w of [...pins]) if (w.deleted) pins.delete(w);
    if (!canConstrain || !pins.size) return;
    const order = workspace.stackingOrder.filter(isLayer);       // bottom first
    for (const p of pins) {
        const at = order.indexOf(p);
        order.forEach((w, n) => {
            if (w === p || w.layer !== p.layer || pins.has(w)) return;
            const pair = n < at ? [w, p] : [p, w];
            workspace.constrain(pair[0], pair[1]);
            constraints.push(pair);
        });
    }
}

function setPins(ids) {
    const all = byId();
    const next = new Set(ids.map(id => all.get(id)).filter(w => !!w));
    const top = layersTopFirst()[0];
    for (const w of next) {
        if (pins.has(w)) continue;
        if (w === top && !w.keepAbove) { w.keepAbove = true; aboveByPin.add(w); }   // pinned in front
    }
    for (const w of [...aboveByPin]) {
        if (next.has(w)) continue;
        aboveByPin.delete(w);
        if (!w.deleted) w.keepAbove = false;
    }
    pins = next;
    holdPins();
    reportPins();
}

// What this script holds, for the next one (see above). Only sent when it changed.
let lastPinHold = null;
function reportPins() {
    const ids = set => [...set].filter(w => !w.deleted).map(idOf).join(" ");
    const held = canConstrain ? ids(pins) : "", above = ids(aboveByPin);
    if (lastPinHold === held + "|" + above) return;
    lastPinHold = held + "|" + above;
    callDBus(...LEFT, "setPinHold", held, above);
}

// On load: take over from the script before (pinState from raster-left, JSON
// {pins, held, above}: the pins the bar wants, what the old script held).
function resumePins(json) {
    let st = {};
    try { st = JSON.parse(json || "{}"); } catch (e) { console.warn("raster: bad pin state: " + e); }
    const all = byId();
    if (canConstrain) {
        // the old constraints: every pair holdPins() can have set for a pinned window
        for (const id of st.held || []) {
            const p = all.get(id);
            if (p) for (const w of all.values()) if (w !== p) { workspace.unconstrain(p, w); workspace.unconstrain(w, p); }
        }
    }
    for (const id of st.above || []) {
        const w = all.get(id);
        if (w && w.keepAbove) aboveByPin.add(w);   // still ours; turned off by hand: the user's now
    }
    log("resume pins " + (st.pins || []).length + ", held " + (st.held || []).length + ", above " + aboveByPin.size);
    lastPinHold = null;
    setPins(st.pins || []);                        // keep above goes from windows no longer pinned
}

function applyRequest(json) {
    if (!json) return;
    let req;
    try { req = JSON.parse(json); } catch (e) { console.warn("raster: bad window order request: " + e); return; }
    const all = byId();
    if (req.desktop) {
        const d = workspace.desktops.find(d => d.id === req.desktop);
        if (d && d !== workspace.currentDesktop) workspace.currentDesktop = d;
    }
    for (const id of req.unminimize || []) {
        const w = all.get(id);
        if (w && w.minimized) w.minimized = false;
    }
    if (Array.isArray(req.order)) {
        // The order from the bar is the user's: pinned windows included, they are held again
        // at their new place right after.
        unconstrainAll();
        const wins = req.order.map(id => all.get(id)).filter(w => !!w);
        for (let i = wins.length - 1; i >= 0; --i) workspace.raiseWindow(wins[i]);   // bottom up
        log("order " + wins.map(w => w.resourceClass).join(" > "));
    }
    if (Array.isArray(req.pins)) setPins(req.pins); else holdPins();
    for (const id of req.minimize || []) {
        const w = all.get(id);
        if (w && !w.minimized && w.minimizable && !pins.has(w)) w.minimized = true;
    }
    if (req.minimize || req.unminimize) log("group: minimise " + (req.minimize || []).length + ", back " + (req.unminimize || []).length);
    const a = req.activate ? all.get(req.activate) : null;
    if (a) workspace.activeWindow = a;
    stackChanged();
}

// Also the bar's way to ask for the current state when it starts: then the request is empty,
// and the order, what KWin can do and where raster-left is go out again.
registerShortcut("RasterApplyWindowOrder", "Raster (internal): apply window order", "", () => {
    lastStack = "";
    lastParents = "";
    callDBus(...LEFT, "setStackInfo", canConstrain ? 1 : 0);
    reportRulers();                              // also where raster-left is (surfaceGeometry)
    callDBus(...LEFT, "setRightSide", !!sides.right);
    callDBus(...LEFT, "stackRequest", applyRequest);
    stackChanged();
});

callDBus(...LEFT, "setStackInfo", canConstrain ? 1 : 0);

// ---- 8. drag a window onto the left bar: minimise ---------------------------------------------
//
// While a window is dragged (moved, not resized), the pointer belongs to KWin: the bar sees no
// hover. So the script watches the pointer and tells raster-left the window under it whenever
// the pointer is over the open bar (windowDrag(id), "" when it leaves); the bar draws the
// target line where the window will go in its list. Released over the bar, the window goes back
// to where the drag started (maximised or tiled again if it was) and is minimised. Escape
// cancels the drag as usual: the window goes back, nothing is minimised.
//
// KWin measures its quick tile zones from the maximise area, which starts right of the bar: the
// whole bar counts as the left edge, and KWin would show its tile outline (left half) and tile
// the window on release. While the pointer is over the bar the script switches quick tiling and
// maximising by dragging off (options, in memory only, not kwinrc) and back when it leaves.

let drag = null;                  // {w, from, maximize, tile, over} while a window is moved
let edgeOptions = null;           // KWin's drag-to-edge options while switched off over the bar

function edgesOff(off) {
    if (off && !edgeOptions) {
        edgeOptions = { tiling: options.electricBorderTiling, maximize: options.electricBorderMaximize };
        options.electricBorderTiling = false;
        options.electricBorderMaximize = false;
    } else if (!off && edgeOptions) {
        options.electricBorderTiling = edgeOptions.tiling;
        options.electricBorderMaximize = edgeOptions.maximize;
        edgeOptions = null;
    }
}

function overBar(p) {
    const L = sides.left;
    if (!L || L.deleted) return false;
    const g = L.frameGeometry;
    return p.x >= g.x && p.x < g.x + g.width && p.y >= g.y && p.y < g.y + g.height;
}

function dragStarted(w) {
    if (!w.move || !isLayer(w) || !w.minimizable) return;
    drag = { w: w, from: copy(w.frameGeometry), maximize: w.maximizeMode, tile: w.tile, over: false };
}

function dragMoved(p) {
    if (!drag) return;
    const over = !drag.w.deleted && drag.w.move && overBar(p);
    if (over === drag.over) return;
    drag.over = over;
    edgesOff(over);
    callDBus(...LEFT, "windowDrag", over ? idOf(drag.w) : "");
}

// true: the window was dropped on the bar and is minimised now.
function dragFinished(w) {
    if (!drag || drag.w !== w) return false;
    const d = drag;
    drag = null;
    edgesOff(false);
    if (d.over) callDBus(...LEFT, "windowDrag", "");
    if (!overBar(workspace.cursorPos)) return false;
    // Escape: KWin has put it back already, at its old geometry: not a drop
    const cancelled = sameRect(w.frameGeometry, d.from);
    putBack(w, d);                                 // a maximised window maximised again
    if (cancelled) return false;
    log("dropped on the bar: " + w.caption);
    w.minimized = true;
    return true;
}

// The window as it was when the drag started: tiled, maximised or at its old place.
function putBack(w, d) {
    if (w.tile !== d.tile) w.tile = d.tile;        // also null: out of a quick tile KWin made
    if (d.maximize) w.setMaximize(!!(d.maximize & 1), !!(d.maximize & 2));
    else if (!d.tile && !sameRect(w.frameGeometry, d.from)) w.frameGeometry = d.from;
}

// ---- 9. tablet mode ---------------------------------------------------------------------------
//
// raster-left is the one place that switches; it tells this script through two internal
// shortcuts (a script gets no D-Bus calls), before it takes the bar and the sides away or brings
// them back, and is asked once on load (isTablet). While folded:
//   - every application window is maximised, the ones there when folding and every new one;
//   - a maximised window has no title bar (one taken out of maximised gets it back);
// folding back, each gets back what it had before: its place and size, maximised, tiled, its
// title bar. A window that came while folded goes back to where KWin first put it. Dialogs and
// other transient windows stay as they are.

let tablet = false;
const beforeTablet = new Map();  // window -> {geo, saved, maximize, tile, noBorder}

function tabletWindow(w) {
    return w && !w.deleted && w.normalWindow && !w.transient && w.maximizable && w.managed
        && w.layer !== DOCK_LAYER && !isKRunner(w) && !isRuler(w) && w.resourceClass !== "raster-left";
}

function tabletAdopt(w) {
    if (!tabletWindow(w) || beforeTablet.has(w)) return;
    beforeTablet.set(w, { geo: copy(w.frameGeometry), saved: saved.get(w) || null,
                          maximize: w.maximizeMode, tile: w.tile, noBorder: w.noBorder });
    saved.delete(w);
    if (!w.fullScreen && w.maximizeMode !== 3) w.setMaximize(true, true);
    w.noBorder = w.maximizeMode === 3;
    log("tablet adopt " + w.caption);
}

function tabletRelease(w, b) {
    if (w.deleted) return;
    w.noBorder = b.noBorder;
    if (b.tile) { w.tile = b.tile; return; }
    if (b.maximize) { w.setMaximize(!!(b.maximize & 1), !!(b.maximize & 2)); return; }
    if (w.maximizeMode !== 0) w.setMaximize(false, false);
    if (!sameRect(w.frameGeometry, b.geo)) w.frameGeometry = b.geo;
    if (b.saved) saved.set(w, b.saved);          // it had made room for a side: back there later
    log("tablet back " + w.caption + " -> " + fmt(b.geo));
}

function setTablet(on) {
    if (on === tablet) return;
    tablet = on;
    log("tablet " + on);
    if (on) for (const w of workspace.stackingOrder) tabletAdopt(w);
    else {
        for (const [w, b] of beforeTablet) tabletRelease(w, b);
        beforeTablet.clear();
    }
}

registerShortcut("RasterTabletOn", "Raster (internal): tablet mode on", "", () => setTablet(true));
registerShortcut("RasterTabletOff", "Raster (internal): tablet mode off", "", () => setTablet(false));

// ---- wiring -------------------------------------------------------------------------------

function hook(w) {
    if (hooked.has(w)) return;
    hooked.add(w);

    if (isLayer(w)) {
        w.stackingOrderChanged.connect(stackChanged);
        w.minimizedChanged.connect(stackChanged);
        if (pins.size) holdPins();               // a new window: above the pins it is above now
        stackChanged();
    }

    if (isKRunner(w)) {
        // KRunner grows and shrinks with its results and positions itself each time it opens.
        w.frameGeometryChanged.connect(() => centreKRunner(w));
        centreKRunner(w);
        return;
    }
    if (isRasterLeft(w)) {
        leftSurface = w;
        w.frameGeometryChanged.connect(() => { if (leftSurface === w) reportRulers(); });
        lastFullScreen = null;
        reportFullScreen();
        if (isLeftBar(w)) watchSide(w); else { reportRulers(); keepSideOnTop(); }
        return;
    }
    if (w.resourceClass === "kitty" && w.layer === DOCK_LAYER) { watchSide(w); return; }
    if (isRuler(w)) { if (isRulerReserve(w)) rulerShown(w); else keepSideOnTop(); return; }

    w.fullScreenChanged.connect(reportFullScreen);
    w.minimizedChanged.connect(reportFullScreen);
    w.outputChanged.connect(reportFullScreen);
    if (w.fullScreen) reportFullScreen();

    // Dragged or resized by hand: that is the new place to keep. If it ends up in a strip
    // (side or rulers), it moves out again (panels are never covered).
    w.interactiveMoveResizeStarted.connect(() => dragStarted(w));
    w.interactiveMoveResizeFinished.connect(() => { if (dragFinished(w)) return; saved.delete(w); fit(w, false); });
    // A window that comes back from maximised or minimised can land in a strip.
    w.maximizedChanged.connect(() => {
        if (tablet && beforeTablet.has(w)) w.noBorder = w.maximizeMode === 3;
        fit(w, false);
    });
    w.minimizedChanged.connect(() => fit(w, true));
    fit(w, false);
    if (tablet) tabletAdopt(w);
}

workspace.windowAdded.connect(hook);
workspace.windowRemoved.connect(w => {
    hooked.delete(w);
    if (leftSurface === w) leftSurface = null;
    if (drag && drag.w === w) { if (drag.over) callDBus(...LEFT, "windowDrag", ""); drag = null; edgesOff(false); }
    if (pins.delete(w) | aboveByPin.delete(w)) { holdPins(); reportPins(); }
    constraints = constraints.filter(([b, a]) => b !== w && a !== w);
    stackChanged();
    saved.delete(w);
    beforeTablet.delete(w);
    sideClosed(w);
    rulerHidden(w);
    if (w.fullScreen) reportFullScreen();
});

for (const w of workspace.windowList()) hook(w);
callDBus(...LEFT, "pinState", resumePins);
callDBus(...LEFT, "isTablet", on => setTablet(!!on));
log("loaded");
