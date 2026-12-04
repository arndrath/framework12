// Raster: KWin script
//
// 1. Free windows make room for the right side (kitty panel, --instance-group=raster-right).
//    When the side opens, every normal window that reaches into the strip moves left until it
//    ends flush with the side (and gets narrower only if it has to). When the side closes, the
//    windows go back to where they were. Windows may overlap each other, never a panel.
// 4. KRunner always opens in the middle of the screen, right under the top bar, instead of the
//    middle of the free area.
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

function isKRunner(w) {
    return w && !w.deleted && (w.resourceClass === "krunner" || w.resourceClass === "org.kde.krunner");
}

// Windows that make room. Maximised and quick-tiled windows are left to KWin: they already
// follow the area the side reserves.
function makesRoom(w) {
    return w && !w.deleted && (w.normalWindow || w.dialog) && w.moveable
        && !w.minimized && !w.fullScreen && w.maximizeMode === 0 && !w.tile
        && w.layer !== DOCK_LAYER && !isKRunner(w)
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
    makeRoom();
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

    // Dragged or resized by hand: that is the new place to keep. If it ends up in the strip
    // while the side is open, it moves out again (panels are never covered).
    w.interactiveMoveResizeFinished.connect(() => { saved.delete(w); fit(w, false); });
    // A window that comes back from maximised or minimised can land in the strip.
    w.maximizedChanged.connect(() => fit(w, false));
    w.minimizedChanged.connect(() => fit(w, true));
    fit(w, false);
}

workspace.windowAdded.connect(hook);
workspace.windowRemoved.connect(w => {
    hooked.delete(w);
    saved.delete(w);
    sideClosed(w);
});

for (const w of workspace.windowList()) hook(w);
log("loaded");
