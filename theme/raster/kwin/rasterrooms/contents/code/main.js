// Raster Rooms: KWin script, stage 1 of the fractal window manager (docking and rooms).
//
// Only on one virtual desktop (the second one; [Script-rasterrooms] Desktop=2) and only on the
// built-in screen. The first desktop stays as it is.
//
// Windows dock to each other: drag a window to the edge of a docked window and it docks next
// to it; drag it to the edge of the free paper and it docks next to everything on that side.
// Docking at the opposite side leaves free paper in between. While a window is dragged, KWin's
// outline shows where it will go. Docked windows sit flush, without gaps; dragging the edge
// between two of them changes both (KWin's own tiles do that). A minimised window gives its
// place to its neighbours and gets it back when it comes back. Dragging a docked window away
// undocks it.
//
// The room tree is KWin's own tile tree of that desktop (workspace.rootTile(screen, desktop)):
// a room is a tile split into tiles, at any depth. The script keeps its own model of it
// (`model`, below) and builds KWin's tiles from it after every change; sizes changed by hand
// (dragging an edge) are read back first. On load the model is read from KWin's tiles, so a
// reload keeps what is docked (KWin saves its tiles itself). A tree without windows is cleared:
// the layout from KWin's tile editor that was there goes (install.fish keeps a copy).
//
// Not docked: dialogs and other transient windows, windows that cannot be moved or resized,
// the sides, the rulers, KRunner, and every program in [Script-rasterrooms] Exclude= (resource
// classes, comma separated). Shortcut Meta+Alt+F, "Raster Rooms: float all / dock again": all
// windows back to where they were before they docked, and back into their rooms again.
//
// Model: node = {kind: "split", dir: "h"|"v", kids: [node], sizes: [fractions, sum 1]}
//             | {kind: "win", w: window, hidden: minimised}
//             | {kind: "free"}                       free paper
// "h": side by side, "v": one above the other.

const DEBUG = readConfig("Debug", false);
function log(msg) { if (DEBUG) console.warn("rasterrooms: " + msg); }

const SCREEN = readConfig("Screen", "eDP-1");
const DESKTOP_NO = readConfig("Desktop", 2);           // 1-based, like KDE's settings
const EXCLUDE = String(readConfig("Exclude", "")).split(",").map(s => s.trim()).filter(s => !!s);
const EDGE = 24;              // px from the edge of the free paper: dock next to everything
const BAND = 0.3;             // part of a docked window's width / height near its edge: dock beside it
const MIN_SHARE = 0.15, MAX_SHARE = 0.5;
const DOCK_LAYER = 3;

let model = { kind: "free" };
let enabled = true;
let tileOf = new Map();       // model node -> KWin tile, from the last build
let building = false;
const floatGeo = new Map();   // window -> its geometry before it docked (for "float all")

// ---- where -----------------------------------------------------------------------------------

function output() { return workspace.screens.find(o => o.name === SCREEN) || null; }
function desktop() { return workspace.desktops[DESKTOP_NO - 1] || null; }
function root() {
    const o = output(), d = desktop();
    return o && d ? workspace.rootTile(o, d) : null;
}
function area() { return workspace.clientArea(KWin.MaximizeArea, output(), desktop()); }
function onRoomsDesktop(w) {
    const d = desktop();
    return !!d && !w.onAllDesktops && w.desktops.length === 1 && w.desktops[0] === d
        && !!w.output && w.output.name === SCREEN;
}
function roomsShown() { return enabled && workspace.currentDesktop === desktop(); }

function dockable(w) {
    return w && !w.deleted && w.normalWindow && !w.transient && w.moveable && w.resizeable
        && !w.fullScreen && w.layer !== DOCK_LAYER && !w.skipTaskbar
        && ["raster-left", "raster-rulers", "krunner", "org.kde.krunner", "plasmashell"].indexOf(w.resourceClass) < 0
        && EXCLUDE.indexOf(w.resourceClass) < 0 && onRoomsDesktop(w);
}

// ---- the model ---------------------------------------------------------------------------------

function win(w) { return { kind: "win", w: w, hidden: !!w.minimized }; }
function free() { return { kind: "free" }; }
function split(dir, kids, sizes) { return { kind: "split", dir: dir, kids: kids, sizes: sizes }; }
function axisOf(side) { return side === "left" || side === "right" ? "h" : "v"; }
function firstOf(side) { return side === "left" || side === "top"; }

function visible(n) {
    if (n.kind === "win") return !n.hidden;
    if (n.kind === "free") return true;
    return n.kids.some(visible);
}
function windowsIn(n, out) {
    out = out || [];
    if (n.kind === "win") out.push(n.w);
    else if (n.kind === "split") for (const k of n.kids) windowsIn(k, out);
    return out;
}
// {node, parent, index} of a window's leaf
function find(w, n, parent, index) {
    n = n || model;
    if (n.kind === "win") return n.w === w ? { node: n, parent: parent || null, index: index } : null;
    if (n.kind === "split") for (let i = 0; i < n.kids.length; ++i) {
        const r = find(w, n.kids[i], n, i);
        if (r) return r;
    }
    return null;
}
function replace(oldNode, newNode) {
    if (model === oldNode) { model = newNode; return; }
    (function walk(n) {
        if (n.kind !== "split") return;
        const i = n.kids.indexOf(oldNode);
        if (i >= 0) n.kids[i] = newNode; else n.kids.forEach(walk);
    })(model);
}
function scale(sizes) {
    const sum = sizes.reduce((a, b) => a + b, 0) || 1;
    return sizes.map(s => s / sum);
}

// Tidy up: one-kid rooms go, a room inside a room of the same direction merges into it,
// neighbouring free paper becomes one piece, a room of only free paper becomes free paper.
function tidy(n) {
    if (n.kind !== "split") return n;
    let kids = [], sizes = [];
    n.kids.forEach((k, i) => {
        k = tidy(k);
        if (k.kind === "split" && k.dir === n.dir) {
            k.kids.forEach((kk, j) => { kids.push(kk); sizes.push(n.sizes[i] * k.sizes[j]); });
        } else if (k.kind === "free" && kids.length && kids[kids.length - 1].kind === "free") {
            sizes[sizes.length - 1] += n.sizes[i];
        } else { kids.push(k); sizes.push(n.sizes[i]); }
    });
    if (!kids.length) return free();
    if (kids.length === 1) return kids[0];
    if (kids.every(k => k.kind === "free")) return free();
    n.kids = kids;
    n.sizes = scale(sizes);
    return n;
}

function removeWindow(w) {
    const f = find(w);
    if (!f) return false;
    if (!f.parent) model = free();
    else {
        const p = f.parent, i = f.index, size = p.sizes[i];
        // free paper right next to it takes the place; otherwise the neighbours share it
        const n = [i - 1, i + 1].find(j => j >= 0 && j < p.kids.length && p.kids[j].kind === "free");
        if (n !== undefined) p.sizes[n] += size;
        p.kids.splice(i, 1);
        p.sizes.splice(i, 1);
        p.sizes = scale(p.sizes);
    }
    model = tidy(model);
    return true;
}

// Next to everything on one side of the free paper.
function dockEdge(w, side, share) {
    const axis = axisOf(side), first = firstOf(side), leaf = win(w);
    if (model.kind === "split" && model.dir === axis) {
        const end = first ? 0 : model.kids.length - 1;
        if (model.kids[end].kind === "free" && model.sizes[end] - share >= 0.1) model.sizes[end] -= share;   // from the free paper
        else model.sizes = model.sizes.map(s => s * (1 - share));
        if (first) { model.kids.unshift(leaf); model.sizes.unshift(share); }
        else { model.kids.push(leaf); model.sizes.push(share); }
    } else {
        model = split(axis, first ? [leaf, model] : [model, leaf], first ? [share, 1 - share] : [1 - share, share]);
    }
    model = tidy(model);
}

// Next to a docked window: half of its place, or from free paper right there if there is some.
function dockBeside(w, target, side) {
    const f = find(target);
    if (!f) return;
    const axis = axisOf(side), first = firstOf(side), leaf = win(w);
    const p = f.parent;
    if (p && p.dir === axis) {
        const n = first ? f.index - 1 : f.index + 1;
        const half = p.sizes[f.index] / 2;
        if (n >= 0 && n < p.kids.length && p.kids[n].kind === "free" && p.sizes[n] - half >= 0.05) p.sizes[n] -= half;
        else p.sizes[f.index] = half;
        const at = first ? f.index : f.index + 1;
        p.kids.splice(at, 0, leaf);
        p.sizes.splice(at, 0, half);
        p.sizes = scale(p.sizes);
    } else {
        replace(f.node, split(axis, first ? [leaf, f.node] : [f.node, leaf], [0.5, 0.5]));
    }
    model = tidy(model);
}

// ---- KWin's tiles --------------------------------------------------------------------------

function rect(r) { return { x: r.x, y: r.y, width: r.width, height: r.height }; }

// Sizes changed by hand (an edge dragged) into the model, before it changes.
function readBack(n) {
    if (n.kind !== "split") return;
    const t = tileOf.get(n);
    const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
    if (t && vis.length > 1) {
        try {
            const pr = t.relativeGeometry, h = n.dir === "h";
            const total = vis.reduce((a, i) => a + n.sizes[i], 0);
            const got = vis.map(i => { const kt = tileOf.get(n.kids[i]); const r = kt ? kt.relativeGeometry : null;
                                       return r ? (h ? r.width / pr.width : r.height / pr.height) : NaN; });
            if (got.every(g => g > 0 && isFinite(g))) vis.forEach((i, j) => n.sizes[i] = got[j] * total);
        } catch (e) { log("read back: " + e); }
    }
    n.kids.forEach(readBack);
}

function place(n, t) {
    tileOf.set(n, t);
    if (n.kind === "win") { if (!n.hidden) { if (!floatGeo.has(n.w)) floatGeo.set(n.w, rect(n.w.frameGeometry)); t.manage(n.w); } return; }
    if (n.kind === "free") return;
    const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
    if (!vis.length) return;
    if (vis.length === 1) { place(n.kids[vis[0]], t); return; }
    const code = n.dir === "h" ? 1 : 2;
    let tiles = t.split(code);
    while (tiles && tiles.length < vis.length) {
        const more = tiles[tiles.length - 1].split(code);
        tiles = tiles.slice(0, -1).concat(more);
    }
    if (!tiles || tiles.length !== vis.length) { console.warn("rasterrooms: could not split a tile"); return; }
    const pr = t.relativeGeometry;
    const sizes = scale(vis.map(i => n.sizes[i]));
    let at = n.dir === "h" ? pr.x : pr.y;
    for (let j = 0; j < tiles.length - 1; ++j) {
        const len = sizes[j] * (n.dir === "h" ? pr.width : pr.height);
        tiles[j].relativeGeometry = n.dir === "h" ? { x: at, y: pr.y, width: len, height: pr.height }
                                                  : { x: pr.x, y: at, width: pr.width, height: len };
        at += len;
    }
    vis.forEach((i, j) => place(n.kids[i], tiles[j]));
}

// Build KWin's tiles from the model. Off: no tiles, every window back where it was.
function build() {
    const r = root();
    if (!r) return;
    building = true;
    // windows out of their tiles first: a removed tile hands its windows to its parent
    (function out(t) { for (const w of [...t.windows]) t.unmanage(w); for (const k of t.tiles) out(k); })(r);
    for (const k of [...r.tiles]) k.remove();
    r.padding = 0;
    tileOf = new Map();
    if (enabled) place(model, r);
    else {
        for (const [w, g] of floatGeo) if (!w.deleted) w.frameGeometry = g;
        floatGeo.clear();
    }
    building = false;
    log("built " + describe(model));
}
function describe(n) {
    if (n.kind === "win") return (n.hidden ? "(" : "") + n.w.resourceClass + (n.hidden ? ")" : "");
    if (n.kind === "free") return "·";
    return n.dir + "[" + n.kids.map((k, i) => describe(k) + " " + n.sizes[i].toFixed(2)).join(", ") + "]";
}

// On load: the model from KWin's tiles. Without any window in them, they are cleared.
function readTiles(t) {
    if (t.tiles.length) {
        const h = t.layoutDirection !== 2, pr = t.relativeGeometry;
        const kids = t.tiles.map(readTiles);
        const sizes = t.tiles.map(k => h ? k.relativeGeometry.width / pr.width : k.relativeGeometry.height / pr.height);
        return split(h ? "h" : "v", kids, scale(sizes));
    }
    const ws = t.windows.filter(dockable);
    return ws.length ? win(ws[0]) : free();
}

// ---- dragging: where it would dock -----------------------------------------------------------

let drag = null;          // {w, from, undo, target}
const outlineTimer = new QTimer();
outlineTimer.singleShot = true;
outlineTimer.interval = 0;
outlineTimer.timeout.connect(() => { if (drag && drag.target) workspace.showOutline(drag.target.rect); });
let edgeOptions = null;

function edgesOff(off) {
    if (off && !edgeOptions) {
        edgeOptions = { tiling: options.electricBorderTiling, maximize: options.electricBorderMaximize };
        options.electricBorderTiling = false;
        options.electricBorderMaximize = false;
    } else if (!off && edgeOptions) {
        const o = edgeOptions;
        edgeOptions = null;
        // after the other scripts' handlers for the same drag (raster restores its own copy)
        const t = new QTimer(); t.singleShot = true; t.interval = 0;
        t.timeout.connect(() => { options.electricBorderTiling = o.tiling; options.electricBorderMaximize = o.maximize; });
        t.start();
    }
}

// {kind: "edge"|"beside", side, rect, target?} or null
function targetAt(p, w) {
    const a = area();
    const inside = p.x >= a.x && p.x < a.x + a.width && p.y >= a.y && p.y < a.y + a.height;
    if (!inside) return null;
    const share = s => Math.max(MIN_SHARE, Math.min(MAX_SHARE, s));
    if (p.x < a.x + EDGE) { const s = share(w.width / a.width); return { kind: "edge", side: "left", share: s, rect: { x: a.x, y: a.y, width: a.width * s, height: a.height } }; }
    if (p.x >= a.x + a.width - EDGE) { const s = share(w.width / a.width); return { kind: "edge", side: "right", share: s, rect: { x: a.x + a.width * (1 - s), y: a.y, width: a.width * s, height: a.height } }; }
    if (p.y < a.y + EDGE) { const s = share(w.height / a.height); return { kind: "edge", side: "top", share: s, rect: { x: a.x, y: a.y, width: a.width, height: a.height * s } }; }
    if (p.y >= a.y + a.height - EDGE) { const s = share(w.height / a.height); return { kind: "edge", side: "bottom", share: s, rect: { x: a.x, y: a.y + a.height * (1 - s), width: a.width, height: a.height * s } }; }
    for (const o of windowsIn(model)) {
        if (o === w || o.minimized || o.deleted) continue;
        const g = o.frameGeometry;
        if (p.x < g.x || p.x >= g.x + g.width || p.y < g.y || p.y >= g.y + g.height) continue;
        const fx = (p.x - g.x) / g.width, fy = (p.y - g.y) / g.height;
        const d = { left: fx, right: 1 - fx, top: fy, bottom: 1 - fy };
        const side = Object.keys(d).reduce((a, b) => d[a] <= d[b] ? a : b);
        if (d[side] > BAND) return null;                 // the middle: nothing (tabs come later)
        const r = { x: g.x, y: g.y, width: g.width, height: g.height };
        // where dockBeside() will put it: from free paper right there, or half of the window
        const f = find(o), axis = axisOf(side), first = firstOf(side);
        if (f && f.parent && f.parent.dir === axis) {
            const n = first ? f.index - 1 : f.index + 1, p = f.parent, half = p.sizes[f.index] / 2;
            if (n >= 0 && n < p.kids.length && p.kids[n].kind === "free" && p.sizes[n] - half >= 0.05) {
                const len = (axis === "h" ? g.width : g.height) / 2;
                if (side === "left") return { kind: "beside", side: side, target: o, rect: { x: g.x - len, y: g.y, width: len, height: g.height } };
                if (side === "right") return { kind: "beside", side: side, target: o, rect: { x: g.x + g.width, y: g.y, width: len, height: g.height } };
                if (side === "top") return { kind: "beside", side: side, target: o, rect: { x: g.x, y: g.y - len, width: g.width, height: len } };
                return { kind: "beside", side: side, target: o, rect: { x: g.x, y: g.y + g.height, width: g.width, height: len } };
            }
        }
        if (side === "left") r.width /= 2;
        else if (side === "right") { r.x += g.width / 2; r.width /= 2; }
        else if (side === "top") r.height /= 2;
        else { r.y += g.height / 2; r.height /= 2; }
        return { kind: "beside", side: side, target: o, rect: r };
    }
    return null;
}

// Resizing a docked window: KWin takes it out of its tile. Afterwards the edge it moved goes
// into the model (the neighbour on that side gives or takes the difference) and it docks again.
let sizing = null;        // {w, old: its tile's geometry}
function path(w, n, out) {
    n = n || model; out = out || [];
    if (n.kind === "win") return n.w === w ? out : null;
    if (n.kind === "split") for (let i = 0; i < n.kids.length; ++i) {
        const r = path(w, n.kids[i], out.concat([{ node: n, index: i }]));
        if (r) return r;
    }
    return null;
}
function resized(w, old, now) {
    const p = path(w);
    if (!p) return;
    for (const axis of ["h", "v"]) {
        const s0 = axis === "h" ? old.x : old.y, l0 = axis === "h" ? old.width : old.height;
        const s1 = axis === "h" ? now.x : now.y, l1 = axis === "h" ? now.width : now.height;
        const dStart = s1 - s0, dEnd = (s1 + l1) - (s0 + l0);
        // the innermost room of this direction that has a neighbour on the moved side
        for (let k = p.length - 1; k >= 0; --k) {
            const A = p[k].node, i = p[k].index;
            if (A.dir !== axis) continue;
            const t = tileOf.get(A), g = t ? t.absoluteGeometry : area();
            const L = axis === "h" ? g.width : g.height;
            const move = (a, b, d) => {          // d of L from kid b to kid a
                const f = Math.max(-A.sizes[a] + 0.05, Math.min(A.sizes[b] - 0.05, d / L));
                A.sizes[a] += f; A.sizes[b] -= f;
            };
            let done = false;
            if (Math.abs(dEnd) >= 1 && i + 1 < A.kids.length) { move(i, i + 1, dEnd); done = true; }
            if (Math.abs(dStart) >= 1 && i > 0) { move(i, i - 1, -dStart); done = true; }
            if (done) break;
        }
    }
}

function dragStarted(w) {
    if (w.resize && roomsShown() && find(w)) {
        readBack(model);
        const t = tileOf.get(find(w).node);
        sizing = t ? { w: w, old: rect(t.absoluteGeometry) } : null;
        return;
    }
    if (!w.move || !roomsShown() || !dockable(w)) return;
    // the tile's geometry is not the window's own: keep what it had before it docked
    const before = floatGeo.get(w);
    drag = { w: w, from: rect(w.frameGeometry), undo: null, target: null, before: before || null };
    if (find(w)) {
        readBack(model);
        drag.undo = JSON.stringify(serialise(model));
        removeWindow(w);
        floatGeo.delete(w);
        build();                                         // the neighbours take its place at once
    }
    edgesOff(true);
}
function dragMoved(p) {
    if (!drag) return;
    if (drag.w.deleted || !drag.w.move) return;
    const t = targetAt(p, drag.w);
    // KWin hides its outline on every step of a move outside its own tile zones: show it again
    // each time, after KWin has handled the step
    const had = !!drag.target;
    drag.target = t;
    if (t) outlineTimer.start(); else if (had) workspace.hideOutline();
}
function dragFinished(w) {
    if (sizing && sizing.w === w) {
        const z = sizing;
        sizing = null;
        if (find(w)) { resized(w, z.old, rect(w.frameGeometry)); build(); }
        return;
    }
    if (!drag || drag.w !== w) return;
    const d = drag;
    drag = null;
    workspace.hideOutline();
    edgesOff(false);
    // Escape: back where it started; KWin may also have put it back into a tile by itself
    const cancelled = !d.target && (!!w.tile || (Math.abs(w.frameGeometry.x - d.from.x) < 1 && Math.abs(w.frameGeometry.y - d.from.y) < 1));
    if (cancelled && d.undo) {                            // Escape: back into its room
        model = deserialise(JSON.parse(d.undo));
        if (d.before) floatGeo.set(w, d.before);
        build();
        return;
    }
    if (!d.target) return;                                // free on the paper (KWin gave it its own size back)
    floatGeo.set(w, d.before || d.from);
    if (d.target.kind === "edge") dockEdge(w, d.target.side, d.target.share);
    else dockBeside(w, d.target.target, d.target.side);
    build();
}

// Model <-> plain data (for undo): windows by internalId.
function serialise(n) {
    if (n.kind === "win") return { kind: "win", id: n.w.internalId.toString(), hidden: n.hidden };
    if (n.kind === "free") return { kind: "free" };
    return { kind: "split", dir: n.dir, sizes: n.sizes.slice(), kids: n.kids.map(serialise) };
}
function deserialise(o) {
    if (o.kind === "win") {
        const w = workspace.windowList().find(x => x.internalId.toString() === o.id);
        return w && !w.deleted ? { kind: "win", w: w, hidden: o.hidden } : free();
    }
    if (o.kind === "free") return free();
    return tidy(split(o.dir, o.kids.map(deserialise), o.sizes));
}

// ---- windows -------------------------------------------------------------------------------

const hooked = new Set();
function hook(w) {
    if (hooked.has(w) || !w.normalWindow) return;
    hooked.add(w);
    w.interactiveMoveResizeStarted.connect(() => dragStarted(w));
    w.interactiveMoveResizeFinished.connect(() => dragFinished(w));
    w.minimizedChanged.connect(() => {
        const f = find(w);
        if (!f || f.node.hidden === w.minimized) return;
        readBack(model);
        f.node.hidden = w.minimized;                      // its place goes to the neighbours and back
        build();
    });
    w.desktopsChanged.connect(() => {
        if (find(w) && !onRoomsDesktop(w)) { readBack(model); removeWindow(w); floatGeo.delete(w); build(); }
    });
}
workspace.windowAdded.connect(hook);
workspace.windowRemoved.connect(w => {
    hooked.delete(w);
    if (drag && drag.w === w) { drag = null; workspace.hideOutline(); edgesOff(false); }
    floatGeo.delete(w);
    if (find(w)) { readBack(model); removeWindow(w); build(); }
});
workspace.cursorPosChanged.connect(() => dragMoved(workspace.cursorPos));

registerShortcut("RasterRoomsFloat", "Raster Rooms: Float All / Dock Again", "Meta+Alt+F", () => {
    readBack(model);
    enabled = !enabled;
    log(enabled ? "dock again" : "float all");
    build();
});

// ---- start ---------------------------------------------------------------------------------

for (const w of workspace.windowList()) hook(w);
(function load() {
    const r = root();
    if (!r) { console.warn("rasterrooms: no screen " + SCREEN + " or desktop " + DESKTOP_NO); return; }
    model = tidy(readTiles(r));
    if (!windowsIn(model).length) model = free();        // nothing docked: no layout from before
    for (const w of windowsIn(model)) floatGeo.set(w, rect(w.frameGeometry));
    build();
    log("loaded: " + describe(model));
})();
