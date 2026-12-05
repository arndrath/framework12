// Raster: KWin script
//
// 1. Free windows make room for the right side (kitty panel, --instance-group=raster-right).
//    When the side opens, every normal window that reaches into the strip moves left until it
//    ends flush with the side (and gets narrower only if it has to). When the side closes, the
//    windows go back to where they were. Windows may overlap each other, never a panel.
// 4. KRunner always opens in the middle of the screen, right under the top bar, instead of the
//    middle of the free area.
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

let side = null;                 // the right side window while it is open
const saved = new Map();         // window -> geometry before it made room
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

// The rulers: raster-rulers surfaces. KWin counts layer-shell surfaces as normal windows.
// Each ruler is a reserve (bottom layer, holds the zone) and a face on top of it (dock layer).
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
        && w.layer !== DOCK_LAYER && !isKRunner(w) && !isRuler(w)
        && (!ONLY_CLASS || w.resourceClass === ONLY_CLASS);
}

// ---- 1. making room -----------------------------------------------------------------------

// Move w left so that it ends at the side's left edge. remember: put it back when the side closes.
function fit(w, remember) {
    if (!side || !makesRoom(w) || w.output !== side.output) return;
    const edge = side.frameGeometry.x;
    const g = copy(w.frameGeometry);
    if (g.x + g.width <= edge + EPS) return;                       // not in the strip
    const area = workspace.clientArea(KWin.MaximizeArea, side.output, workspace.currentDesktop);
    const left = area.x;
    let width = g.width;
    if (width > edge - left && w.resizeable) width = Math.max(edge - left, w.minSize.width);
    const target = { x: Math.max(left, edge - width), y: g.y, width: width, height: g.height };
    if (remember && !saved.has(w)) saved.set(w, g);
    log("fit " + w.caption + " " + fmt(g) + " -> " + fmt(target));
    w.frameGeometry = target;
}

function makeRoom() {
    for (const w of workspace.stackingOrder) fit(w, true);
}

function giveBack() {
    for (const [w, g] of saved) {
        if (w.deleted || w.maximizeMode !== 0 || w.fullScreen || w.tile) continue;
        log("back " + w.caption + " -> " + fmt(g));
        w.frameGeometry = g;
    }
    saved.clear();
}

function sideOpened(w) {
    side = w;
    log("side open " + fmt(w.frameGeometry));
    keepSideOnTop();
    makeRoom();
}

// The top ruler runs on under the side (raster-rulers draws it to the screen edge), and both
// live in the dock layer, where the last mapped surface is on top. A ruler face that shows up
// again while the side is open (after full screen, Meta+R) would cover the side's top edge.
function keepSideOnTop() {
    if (side) workspace.raiseWindow(side);
}

// A kitty surface in the dock layer may get its final place only after it shows up, and it
// changes size when the screen rotates: check again on every change.
function watchSide(w) {
    const check = () => {
        if (isRightSide(w)) { if (side !== w) sideOpened(w); else makeRoom(); }
        else if (side === w) sideClosed(w);
    };
    w.frameGeometryChanged.connect(check);
    check();
}

function sideClosed(w) {
    if (side !== w) return;
    side = null;
    log("side closed");
    giveBack();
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
const RULER_SCREEN = "eDP-1";
const rulers = new Set();         // ruler reserves while they are shown
const rulerSaved = new Map();     // window -> geometry before it made room for a ruler

// callDBus sends whole JS numbers as int32 and others as double. Positions therefore go as
// integers in 1/256 px, so raster-rulers always gets the same signature.
function fixed(v) { return Math.round(v * 256) | 0; }
function tellRulers(method, ...args) { callDBus(...RULERS, method, ...args.map(fixed)); }

// Move w out of the ruler strips: below the top ruler, right of the left one. It gets smaller
// only if it does not fit into the free area otherwise.
function clearRulers(w, remember) {
    if (!rulers.size || !makesRoom(w)) return;
    const g = copy(w.frameGeometry);
    const t = copy(g);
    for (const r of rulers) {
        if (r.output !== w.output) continue;
        const rg = r.frameGeometry;
        const overlaps = t.x < rg.x + rg.width - EPS && t.x + t.width > rg.x + EPS
                      && t.y < rg.y + rg.height - EPS && t.y + t.height > rg.y + EPS;
        if (!overlaps) continue;
        if (rg.width > rg.height) t.y = rg.y + rg.height; else t.x = rg.x + rg.width;
    }
    if (t.x === g.x && t.y === g.y) return;
    const area = workspace.clientArea(KWin.MaximizeArea, w.output, workspace.currentDesktop);
    if (w.resizeable) {
        t.width = Math.max(Math.min(t.width, area.x + area.width - t.x), w.minSize.width);
        t.height = Math.max(Math.min(t.height, area.y + area.height - t.y), w.minSize.height);
    }
    if (remember && !rulerSaved.has(w)) rulerSaved.set(w, g);
    log("rulers " + w.caption + " " + fmt(g) + " -> " + fmt(t));
    w.frameGeometry = t;
}

function rulerShown(r) {
    const report = () => {
        const g = r.frameGeometry;
        tellRulers("geometry", g.x, g.y, g.width, g.height);
        for (const w of workspace.stackingOrder) clearRulers(w, true);
    };
    rulers.add(r);
    r.frameGeometryChanged.connect(report);    // side opens/closes, screen rotates
    report();
    lastFullScreen = null;
    reportFullScreen();
}

// Full screen: the faces of the rulers hide while a full-screen window is up on their screen.
let lastFullScreen = null;
function reportFullScreen() {
    const on = workspace.windowList().some(w => !w.deleted && w.fullScreen && !w.minimized
        && w.output && w.output.name === RULER_SCREEN && (w.onAllDesktops || w.desktops.includes(workspace.currentDesktop)));
    if (on === lastFullScreen) return;
    lastFullScreen = on;
    log("full screen " + on);
    tellRulers("fullScreen", on ? 1 : 0);
}
workspace.currentDesktopChanged.connect(reportFullScreen);

function rulerHidden(r) {
    if (!rulers.delete(r) || rulers.size) return;
    for (const [w, g] of rulerSaved) {
        if (w.deleted || w.maximizeMode !== 0 || w.fullScreen || w.tile) continue;
        log("rulers back " + w.caption + " -> " + fmt(g));
        w.frameGeometry = g;
    }
    rulerSaved.clear();
}

// Every pointer move goes on (about 0.02 ms each). raster-rulers drops moves that stay on the
// same pixel and paints at most once per frame.
let lastCursor = null;
workspace.cursorPosChanged.connect(() => {
    const p = workspace.cursorPos;
    if (lastCursor && lastCursor.x === p.x && lastCursor.y === p.y) return;
    lastCursor = { x: p.x, y: p.y };
    tellRulers("cursor", p.x, p.y);
});

registerShortcut("RasterRulersToggle", "Raster: Lineale ein/aus", "Meta+R", () => tellRulers("toggle"));

// ---- wiring -------------------------------------------------------------------------------

function hook(w) {
    if (hooked.has(w)) return;
    hooked.add(w);

    if (isKRunner(w)) {
        // KRunner grows and shrinks with its results and positions itself each time it opens.
        w.frameGeometryChanged.connect(() => centreKRunner(w));
        centreKRunner(w);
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
    w.interactiveMoveResizeFinished.connect(() => {
        saved.delete(w); rulerSaved.delete(w);
        fit(w, false); clearRulers(w, false);
    });
    // A window that comes back from maximised or minimised can land in a strip.
    w.maximizedChanged.connect(() => { fit(w, false); clearRulers(w, false); });
    w.minimizedChanged.connect(() => { fit(w, true); clearRulers(w, true); });
    fit(w, false);
    clearRulers(w, false);
}

workspace.windowAdded.connect(hook);
workspace.windowRemoved.connect(w => {
    hooked.delete(w);
    saved.delete(w);
    rulerSaved.delete(w);
    sideClosed(w);
    rulerHidden(w);
    if (w.fullScreen) reportFullScreen();
});

for (const w of workspace.windowList()) hook(w);
log("loaded");
