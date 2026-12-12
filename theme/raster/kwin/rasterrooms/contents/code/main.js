// Raster Rooms: KWin script, stage 1 of the fractal window manager (docking and rooms).
//
// Only on one virtual desktop (the second one; [Script-rasterrooms] Desktop=2) and only on the
// built-in screen. The first desktop stays as it is.
//
// Windows dock to each other: drag a window to the edge of another window (docked or free) and
// it docks next to it (with a free one, the two make a room); drag it to the edge of the free
// paper and it docks next to everything on that side. While a window is dragged, the veil (raster-left)
// shows where it will go. No gaps: from two docked windows on they fill the whole free paper
// (two that come together get half each); only a single docked window leaves the rest free.
// Docked windows sit flush; resizing one moves the edge to its neighbour. A window that is
// undocked, moved, minimised or closed gives its place to its neighbours (a minimised one gets
// it back). Minimum sizes are kept; a dock that would not fit is not offered.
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

// raster-left: the minimap and the veil (the room a dock or a zoom would take, drawn over the
// screen: the rest half under paper, the active line round it; clicks go through). KWin's own
// outline is always dark, and it hides it on every step of a move.
const LEFT = ["org.raster.Left", "/left", "org.raster.Left"];
let veiled = "";
function veil(r) {
    const o = output();
    const v = r && o ? [Math.round(r.x - o.geometry.x), Math.round(r.y - o.geometry.y), Math.round(r.width), Math.round(r.height)] : [0, 0, 0, 0];
    const key = v.join(",");
    if (key === veiled) return;
    veiled = key;
    callDBus(...LEFT, "setVeil", v[0], v[1], v[2], v[3]);
}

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

// Tidy up: one-kid rooms go, a room inside a room of the same direction merges into it (unless
// it was made as one on purpose, "keep": windows put together in the minimap),
// neighbouring free paper becomes one piece, a room of only free paper becomes free paper.
function tidy(n) {
    if (n.kind !== "split") return n;
    let kids = [], sizes = [];
    n.kids.forEach((k, i) => {
        k = tidy(k);
        if (k.kind === "split" && k.dir === n.dir && !k.keep) {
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

// A kid of a room goes; its place goes to its neighbours: half to each, or all to the one there.
function giveAway(p, i) {
    const size = p.sizes[i], l = i - 1, r = i + 1;
    if (l >= 0 && r < p.kids.length) { p.sizes[l] += size / 2; p.sizes[r] += size / 2; }
    else if (l >= 0) p.sizes[l] += size;
    else if (r < p.kids.length) p.sizes[r] += size;
    p.kids.splice(i, 1);
    p.sizes.splice(i, 1);
    p.sizes = scale(p.sizes);
}

// No gaps in rooms: from two docked windows on, they fill the whole free paper. Only a single
// docked window leaves the rest free. Two windows that just came together (joined) share it half
// and half.
function shownIn(n) { return windowsIn(n).filter(w => { const f = find(w); return f && !f.node.hidden; }); }
function fill(joined) {
    model = tidy(model);
    const n = shownIn(model).length;
    if (n === 0 && windowsIn(model).length) return;      // all minimised: as it is
    if (n === 0) { model = free(); return; }
    if (n === 1) return;
    (function out(node) {
        if (node.kind !== "split") return;
        for (let i = node.kids.length - 1; i >= 0; --i) if (node.kids[i].kind === "free") giveAway(node, i);
        node.kids.forEach(out);
    })(model);
    model = tidy(model);
    if (joined && n === 2 && model.kind === "split") {             // the two shown ones: equal
        const vis = model.kids.map((k, i) => i).filter(i => visible(model.kids[i]));
        if (vis.length === 2) {
            const half = (model.sizes[vis[0]] + model.sizes[vis[1]]) / 2;
            vis.forEach(i => model.sizes[i] = half);
        }
    }
}

// A window leaves its room: the neighbours grow into its place.
function removeWindow(w) {
    const f = find(w);
    if (!f) return false;
    if (!f.parent) model = free();
    else giveAway(f.parent, f.index);
    fill();
    return true;
}

// Next to everything on one side of the free paper. A node: a window's leaf or a new room.
function dockEdgeNode(leaf, side, share) {
    const axis = axisOf(side), first = firstOf(side), was = shownIn(model).length;
    if (model.kind === "split" && model.dir === axis && !model.keep) {
        model.sizes = model.sizes.map(s => s * (1 - share));
        if (first) { model.kids.unshift(leaf); model.sizes.unshift(share); }
        else { model.kids.push(leaf); model.sizes.push(share); }
    } else {
        model = split(axis, first ? [leaf, model] : [model, leaf], first ? [share, 1 - share] : [1 - share, share]);
    }
    fill(was <= 1);
}
function dockEdge(w, side, share) { dockEdgeNode(win(w), side, share); }

// Next to a docked window: half of its place (fill() then closes any gap).
function dockBeside(w, target, side) { dockBesideNode(win(w), target, side); }
function dockBesideNode(leaf, target, side) {
    const f = find(target);
    if (!f) return;
    const axis = axisOf(side), first = firstOf(side), was = shownIn(model).length;
    const p = f.parent;
    if (p && p.dir === axis) {
        const half = p.sizes[f.index] / 2;
        p.sizes[f.index] = half;
        const at = first ? f.index : f.index + 1;
        p.kids.splice(at, 0, leaf);
        p.sizes.splice(at, 0, half);
    } else {
        replace(f.node, split(axis, first ? [leaf, f.node] : [f.node, leaf], [0.5, 0.5]));
    }
    fill(was <= 1);
}

// At the edge two docked neighbours share: one target, in between. Each gives a third of its
// place, so the three are about the same.
function neighbourAt(target, side) {
    const f = find(target);
    if (!f || !f.parent || f.parent.dir !== axisOf(side)) return null;
    const n = firstOf(side) ? f.index - 1 : f.index + 1;
    return n >= 0 && n < f.parent.kids.length && visible(f.parent.kids[n]) && f.parent.kids[n].kind !== "free"
        ? { parent: f.parent, lo: Math.min(f.index, n), hi: Math.max(f.index, n) } : null;
}
function dockBetween(w, target, side) {
    const nb = neighbourAt(target, side);
    if (!nb) { dockBeside(w, target, side); return; }
    const p = nb.parent, share = (p.sizes[nb.lo] + p.sizes[nb.hi]) / 3, was = shownIn(model).length;
    p.sizes[nb.lo] *= 2 / 3;
    p.sizes[nb.hi] *= 2 / 3;
    p.kids.splice(nb.hi, 0, win(w));
    p.sizes.splice(nb.hi, 0, share);
    fill(was <= 1);
}

// Next to a free-floating window: the two make a room. Nothing docked yet: the room fills the
// free paper. Otherwise it docks next to everything, on the side where the floating window is.
function dockPair(w, target, side) {
    const axis = axisOf(side), first = firstOf(side);
    const room = split(axis, first ? [win(w), win(target)] : [win(target), win(w)], [0.5, 0.5]);
    if (!windowsIn(model).length) { model = room; fill(true); return; }
    const a = area(), g = target.frameGeometry;
    const left = g.x + g.width / 2 < a.x + a.width / 2;
    dockEdgeNode(room, left ? "left" : "right", 0.5);
}

// ---- minimum sizes ----------------------------------------------------------------------------
//
// A window cannot get smaller than its minimum size. Along a room's direction the minimums add
// up, across it the biggest counts. A dock that would not fit is not offered (no veil, the
// window stays free). When the free paper shrinks later (a side opens), what does not fit any
// more keeps its minimum size and KWin lets it reach over its neighbour.
function minLen(n, axis) {
    if (n.kind === "free" || (n.kind === "win" && n.hidden)) return 0;
    if (n.kind === "win") return axis === "h" ? n.w.minSize.width : n.w.minSize.height;
    const vis = n.kids.filter(visible);
    return n.dir === axis ? vis.reduce((a, k) => a + minLen(k, axis), 0) : Math.max(0, ...vis.map(k => minLen(k, axis)));
}
function fits(n, w, h) {
    return minLen(n, "h") <= w + 1 && minLen(n, "v") <= h + 1;
}
// Sizes of a room's visible kids raised to their minimums, taken from those with room to spare.
function keepMins(n, len) {
    const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
    const total = vis.reduce((a, i) => a + n.sizes[i], 0);
    const mins = vis.map(i => minLen(n.kids[i], n.dir) / Math.max(1, len) * total);
    if (mins.reduce((a, b) => a + b, 0) > total) return;          // does not fit: as it is
    for (let round = 0; round < 4; ++round) {
        let need = 0, spare = 0;
        vis.forEach((i, j) => { if (n.sizes[i] < mins[j]) need += mins[j] - n.sizes[i]; else spare += n.sizes[i] - mins[j]; });
        if (need <= 1e-6 || spare <= 0) return;
        vis.forEach((i, j) => {
            if (n.sizes[i] < mins[j]) n.sizes[i] = mins[j];
            else n.sizes[i] -= (n.sizes[i] - mins[j]) / spare * Math.min(need, spare);
        });
    }
}

function clone(n) {
    if (n.kind === "win") return { kind: "win", w: n.w, hidden: n.hidden };
    if (n.kind === "free") return free();
    const c = split(n.dir, n.kids.map(clone), n.sizes.slice());
    if (n.keep) c.keep = true;
    return c;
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
    const pr = t.relativeGeometry, ag = t.absoluteGeometry;
    keepMins(n, n.dir === "h" ? ag.width : ag.height);
    const sizes = scale(vis.map(i => n.sizes[i]));
    // Each edge between two tiles on whole device pixels (and whole logical px): otherwise KWin
    // rounds each window on its own and a hairline of paper shows between two of them (at 125 %
    // a logical px is 1.25 device px: 659 px are 823.75).
    const h = n.dir === "h", a0 = h ? ag.x : ag.y, alen = h ? ag.width : ag.height;
    const r0 = h ? pr.x : pr.y, rlen = h ? pr.width : pr.height, g = grid();
    let acc = 0, prev = r0;
    for (let j = 0; j < tiles.length - 1; ++j) {
        acc += sizes[j] * alen;
        const edge = Math.round((a0 + acc) / g) * g;
        const rel = r0 + (edge - a0) / alen * rlen;
        tiles[j].relativeGeometry = h ? { x: prev, y: pr.y, width: rel - prev, height: pr.height }
                                      : { x: pr.x, y: prev, width: pr.width, height: rel - prev };
        prev = rel;
    }
    vis.forEach((i, j) => place(n.kids[i], tiles[j]));
}

// The smallest step in logical px that is a whole number of device pixels (125 %: 4 px = 5).
function grid() {
    const o = output(), dpr = o && o.devicePixelRatio ? o.devicePixelRatio : 1;
    for (let k = 1; k <= 10; ++k) if (Math.abs(k * dpr - Math.round(k * dpr)) < 1e-6) return k;
    return 1;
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
    if (enabled) {
        const z = zoomNode();
        place(z || model, r);
        if (z) raise(z);
    } else {
        for (const [w, g] of floatGeo) if (!w.deleted) w.frameGeometry = g;
        floatGeo.clear();
    }
    building = false;
    log("built " + describe(model));
    report();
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

// ---- zoom ------------------------------------------------------------------------------------
//
// A room or a window can fill the free paper: it is laid out alone in KWin's tiles, its windows
// come to the front; the other docked windows stay out of the tiles, behind it. The zoom is kept
// as the windows it shows; it is the smallest room that holds them all, so it survives rooms
// being tidied up. A window of a room outside the zoom that becomes active (a click in the bar,
// Alt+Tab) zooms out until it is in it. Dragging a window shows everything again.
//
// Keys: Meta+Shift+Up one level out, Meta+Shift+Down one level in (to the room with the window
// under the pointer), Meta+Z the active window alone (again: back), Meta+Shift+Z everything,
// Meta+Ctrl+, back, Meta+Ctrl+. forward, Meta+Alt+, / Meta+Alt+. the room before / after. Meta + pinch with two fingers (InputActions) gives the level steps.

let zoom = null;               // windows the zoom shows, or null: everything
let preview = null;            // a drop in the minimap worked out: {key, ok, fields} (previewOf)
let drag = null;               // a window being dragged: {w, from, undo, target} (see below)
const back = [], ahead = [];   // the history: zooms (arrays of windows, or null)

function contains(n, w) { return windowsIn(n).indexOf(w) >= 0; }
function parentOf(node, n, p) {
    n = n || model;
    if (n === node) return p || null;
    if (n.kind !== "split") return undefined;
    for (const k of n.kids) { const r = parentOf(node, k, n); if (r !== undefined) return r; }
    return undefined;
}
// The smallest room (or window) that holds the zoom's windows; null: everything.
function zoomNode() {
    if (!zoom) return null;
    const ws = zoom.filter(w => !w.deleted && find(w) && !find(w).node.hidden);
    if (!ws.length) return null;
    if (zoom.only) return only(ws);
    let n = model;
    for (;;) {
        if (n.kind !== "split") break;
        const k = n.kids.filter(k => ws.every(w => contains(k, w)));
        if (k.length !== 1) break;
        n = k[0];
    }
    return n === model ? null : n;
}
// A selection shown (minimap: "Show selection"): only these windows, in the arrangement they
// have among each other (the room tree without the others). Nothing in the rooms changes; the
// tree is made anew each time (a copy: its sizes are not read back).
function only(ws) {
    function prune(n) {
        if (n.kind === "win") return ws.indexOf(n.w) >= 0 ? win(n.w) : null;
        if (n.kind !== "split") return null;
        const kids = [], sizes = [];
        n.kids.forEach((k, i) => { const c = prune(k); if (c) { kids.push(c); sizes.push(n.sizes[i]); } });
        if (!kids.length) return null;
        if (kids.length === 1) return kids[0];
        return split(n.dir, kids, scale(sizes));
    }
    return prune(model);
}
function onlyZoom(ws) { const z = ws.slice(); z.only = true; return z; }
function raise(n) {
    const ws = windowsIn(n).filter(w => !w.minimized && !w.deleted);
    for (const w of ws) workspace.raiseWindow(w);
    const a = workspace.activeWindow;
    if (ws.length && ws.indexOf(a) < 0) workspace.activeWindow = ws[ws.length - 1];
}

// Geometry changes the script makes glide (effect rasterroomsglide, 0.34 s). The effect is armed
// over kglobalaccel; the reply comes after the shortcut ran, so fn runs once the effect listens.
// Without the effect (no reply in 150 ms), fn runs anyway.
function glide(fn) {
    let done = false;
    const run = () => { if (!done) { done = true; fn(); } };
    callDBus("org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component", "invokeShortcut", "RasterRoomsGlide", run);
    const t = new QTimer();
    t.singleShot = true;
    t.interval = 150;
    t.timeout.connect(run);
    t.start();
}

function sameZoom(a, b) {
    if (!a || !b) return a === b;
    return !!a.only === !!b.only && a.length === b.length && a.every(w => b.indexOf(w) >= 0);
}
function zoomTo(ws, record) {
    if (ws && !ws.length) ws = null;
    if (ws && !zoomNodeOf(ws)) ws = null;              // that is everything
    if (ws && ws.only && ws.filter(w => find(w) && !find(w).node.hidden).length >= shownIn(model).length) ws = null;
    if (sameZoom(ws, zoom)) return;
    if (record !== false) { back.push(zoom); ahead.length = 0; while (back.length > 50) back.shift(); }
    readBack(model);
    zoom = ws;
    log("zoom " + (zoomNode() ? describe(zoomNode()) : "all"));
    glide(() => { build(); metaOutline(); });
}
function zoomNodeOf(ws) { const saved = zoom; zoom = ws; const n = zoomNode(); zoom = saved; return n; }

function current() {
    const a = workspace.activeWindow;
    return a && find(a) && !find(a).node.hidden ? a : null;
}
function zoomOut() {
    const n = zoomNode();
    if (!n) return;
    const p = parentOf(n);
    zoomTo(p && p !== model ? windowsIn(p) : null);
}
// The window zoomed into: the one under the pointer, if it is shown in the zoom; otherwise the
// active window, if it is. A floating window under the pointer, or none in the zoom: nothing.
function zoomWindow() {
    const n = zoomNode() || model, p = workspace.cursorPos;
    const top = workspace.stackingOrder.slice().reverse().find(o => !o.minimized && !o.deleted && o.normalWindow
        && (o.onAllDesktops || o.desktops.indexOf(workspace.currentDesktop) >= 0)
        && p.x >= o.frameGeometry.x && p.x < o.frameGeometry.x + o.frameGeometry.width
        && p.y >= o.frameGeometry.y && p.y < o.frameGeometry.y + o.frameGeometry.height);
    if (top) return contains(n, top) && !find(top).node.hidden ? top : null;
    const a = current();
    return a && contains(n, a) ? a : null;
}
// The room one level in that holds that window: it always lies in the room that opens.
// One level in: the smallest room round that window that holds at least two shown windows,
// inside the zoom. A window alone only as the last step (double click, Meta+Z).
function zoomInTarget(toward) {
    const n = zoomNode() || model;
    if (n.kind !== "split") return null;
    const w = toward || zoomWindow();
    if (!w || !contains(n, w)) return null;
    let best = null;
    (function down(k) {                                  // from n down to w's leaf
        if (k.kind !== "split") return;
        if (k !== n && shownIn(k).length >= 2) best = k;
        const c = k.kids.find(c => contains(c, w));
        if (c) down(c);
    })(n);
    return best;
}
function zoomIn(toward) {
    const k = zoomInTarget(toward);
    if (k) zoomTo(windowsIn(k));
}
function zoomAlone() {
    const a = current();
    if (!a) return;
    if (sameZoom(zoom, [a])) { zoomBack(); return; }
    zoomTo([a]);
}
// The room (or window) next to the zoom on the same level: step -1 the one before, +1 the one after.
function zoomNeighbour(step) {
    const n = zoomNode();
    if (!n) return;
    const p = parentOf(n);
    if (!p) return;
    const kids = p.kids.filter(k => k === n || (visible(k) && windowsIn(k).length));
    const k = kids[kids.indexOf(n) + step];
    if (k) zoomTo(windowsIn(k));
}
function zoomBack() {
    if (!back.length) return;
    ahead.push(zoom);
    zoomTo(back.pop(), false);
}
function zoomAhead() {
    if (!ahead.length) return;
    back.push(zoom);
    zoomTo(ahead.pop(), false);
}
// Everything again, without gliding (a drag starts, the rooms are switched off).
function unzoom() {
    if (!zoom) return false;
    back.push(zoom);
    ahead.length = 0;
    zoom = null;
    return true;
}

workspace.windowActivated.connect(w => {
    if (building || !w || !roomsShown()) return;
    const n = zoomNode();
    if (!n || contains(n, w) || !find(w)) return;
    if (zoom.only) { zoomTo(null); return; }
    let p = n;                                           // out until it is in it
    while (p && p !== model && !contains(p, w)) p = parentOf(p);
    zoomTo(p && p !== model ? windowsIn(p) : null);
});

registerShortcut("RasterRoomsOut", "Raster Rooms: Zoom One Level Out", "Meta+Shift+Up", () => { if (roomsShown()) zoomOut(); });
registerShortcut("RasterRoomsIn", "Raster Rooms: Zoom One Level In", "Meta+Shift+Down", () => { if (roomsShown()) zoomIn(); });
registerShortcut("RasterRoomsAlone", "Raster Rooms: Window Alone", "Meta+Z", () => { if (roomsShown()) zoomAlone(); });
registerShortcut("RasterRoomsAll", "Raster Rooms: Show All", "Meta+Shift+Z", () => { if (roomsShown()) zoomTo(null); });
registerShortcut("RasterRoomsBack", "Raster Rooms: Back", "Meta+Ctrl+,", () => { if (roomsShown()) zoomBack(); });
registerShortcut("RasterRoomsAhead", "Raster Rooms: Forward", "Meta+Ctrl+.", () => { if (roomsShown()) zoomAhead(); });
registerShortcut("RasterRoomsPrevious", "Raster Rooms: Previous Room", "Meta+Alt+,", () => { if (roomsShown()) zoomNeighbour(-1); });
registerShortcut("RasterRoomsNext", "Raster Rooms: Next Room", "Meta+Alt+.", () => { if (roomsShown()) zoomNeighbour(1); });

// While Meta is held, the veil (the same as for docking) shows the room that one level in
// would open. InputActions tells the script: a keyboard trigger on Meta alone (and Meta+Shift)
// invokes the internal shortcuts RasterRoomsMetaDown at its begin and RasterRoomsMetaUp at its
// end. InputActions ends that trigger at any further key (Meta+Shift+Down ends it too); a pinch
// does not, it runs on the touchpad. The veil follows the pointer and each step.
let metaHeld = false;
const metaSafety = new QTimer();         // should the end never come
metaSafety.singleShot = true;
metaSafety.interval = 30000;
metaSafety.timeout.connect(() => { metaHeld = false; metaOutline(); });
function metaOutline() {
    if (drag) return;
    const k = metaHeld && roomsShown() ? zoomInTarget() : null;
    const t = k ? tileOf.get(k) : null;
    veil(t ? rect(t.absoluteGeometry) : null);
}
registerShortcut("RasterRoomsMetaDown", "Raster Rooms (internal): Meta pressed", "", () => {
    metaHeld = true;
    metaSafety.start();
    metaOutline();
});
registerShortcut("RasterRoomsMetaUp", "Raster Rooms (internal): Meta released", "", () => {
    metaHeld = false;
    metaSafety.stop();
    metaOutline();
});
workspace.cursorPosChanged.connect(() => { if (metaHeld) metaOutline(); });

// ---- dragging: where it would dock -----------------------------------------------------------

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

// Where a window is in a model, laid out on the free paper (minimums kept, as build() does).
function rectOf(n, w, r) {
    if (n.kind === "win") return n.w === w ? r : null;
    if (n.kind !== "split") return null;
    const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
    if (vis.length === 1) return rectOf(n.kids[vis[0]], w, r);
    keepMins(n, n.dir === "h" ? r.width : r.height);
    const sizes = scale(vis.map(i => n.sizes[i]));
    let at = n.dir === "h" ? r.x : r.y;
    for (let j = 0; j < vis.length; ++j) {
        const len = sizes[j] * (n.dir === "h" ? r.width : r.height);
        const kr = n.dir === "h" ? { x: at, y: r.y, width: len, height: r.height } : { x: r.x, y: at, width: r.width, height: len };
        const got = rectOf(n.kids[vis[j]], w, kr);
        if (got) return got;
        at += len;
    }
    return null;
}

// What dropping here would do: {kind: "edge"|"beside"|"between"|"pair", side, share, target,
// rect} or null. "beside": next to a docked window, "between": at the edge it shares with a
// docked neighbour (the same target from both sides), "pair": next to a free-floating one.
// The veil shows where the window would really be; a dock that does not fit gives nothing.
function targetAt(p, w) {
    const a = area();
    const inside = p.x >= a.x && p.x < a.x + a.width && p.y >= a.y && p.y < a.y + a.height;
    if (!inside) return null;
    let t = null;
    const share = s => Math.max(MIN_SHARE, Math.min(MAX_SHARE, s));
    if (p.x < a.x + EDGE) t = { kind: "edge", side: "left", share: share(w.width / a.width) };
    else if (p.x >= a.x + a.width - EDGE) t = { kind: "edge", side: "right", share: share(w.width / a.width) };
    else if (p.y < a.y + EDGE) t = { kind: "edge", side: "top", share: share(w.height / a.height) };
    else if (p.y >= a.y + a.height - EDGE) t = { kind: "edge", side: "bottom", share: share(w.height / a.height) };
    else {
        // the window in front under the pointer: docked, or free on this desktop
        const docked = windowsIn(model);
        const under = workspace.stackingOrder.slice().reverse().find(o => o !== w && !o.minimized && !o.deleted
            && (docked.indexOf(o) >= 0 || dockable(o))
            && p.x >= o.frameGeometry.x && p.x < o.frameGeometry.x + o.frameGeometry.width
            && p.y >= o.frameGeometry.y && p.y < o.frameGeometry.y + o.frameGeometry.height);
        if (!under) return null;
        const g = under.frameGeometry;
        const fx = (p.x - g.x) / g.width, fy = (p.y - g.y) / g.height;
        const d = { left: fx, right: 1 - fx, top: fy, bottom: 1 - fy };
        const side = Object.keys(d).reduce((x, y) => d[x] <= d[y] ? x : y);
        if (d[side] > BAND) return null;                 // the middle: nothing (tabs come later)
        t = { kind: docked.indexOf(under) >= 0 ? (neighbourAt(under, side) ? "between" : "beside") : "pair", side: side, target: under };
    }
    // try it on a copy
    const saved = model;
    model = clone(model);
    apply(w, t);
    const ok = fits(model, a.width, a.height);
    const r = ok ? rectOf(clone(model), w, rect(a)) : null;
    model = saved;
    if (!r) return null;
    t.rect = r;
    return t;
}
function apply(w, t) {
    if (t.kind === "edge") dockEdge(w, t.side, t.share);
    else if (t.kind === "beside") dockBeside(w, t.target, t.side);
    else if (t.kind === "between") dockBetween(w, t.target, t.side);
    else dockPair(w, t.target, t.side);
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
    const wasZoomed = unzoom();                          // dragging shows everything
    if (wasZoomed && !find(w)) { readBack(model); build(); }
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
    drag.target = t;
    veil(t ? t.rect : null);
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
    veil(null);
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
    if (d.target.kind === "pair" && !floatGeo.has(d.target.target)) floatGeo.set(d.target.target, rect(d.target.target.frameGeometry));
    apply(w, d.target);
    glide(build);
}

// Model <-> plain data (for undo): windows by internalId.
function serialise(n) {
    if (n.kind === "win") return { kind: "win", id: n.w.internalId.toString(), hidden: n.hidden };
    if (n.kind === "free") return { kind: "free" };
    return { kind: "split", dir: n.dir, sizes: n.sizes.slice(), kids: n.kids.map(serialise), keep: !!n.keep };
}
function deserialise(o) {
    if (o.kind === "win") {
        const w = workspace.windowList().find(x => x.internalId.toString() === o.id);
        return w && !w.deleted ? { kind: "win", w: w, hidden: o.hidden } : free();
    }
    if (o.kind === "free") return free();
    const n = split(o.dir, o.kids.map(deserialise), o.sizes);
    if (o.keep) n.keep = true;
    return tidy(n);
}

// ---- the minimap in the left bar (raster-left) -----------------------------------------------
//
// After each change the script sends raster-left the layout of the whole room tree, as it is
// without zoom (minimums kept), in parts of the free paper: {desktop, enabled, area, zoom,
// fields: [{id, x, y, width, height}]}. The bar asks for something by invoking the shortcut
// "RasterRoomsRequest"; the script then fetches it (takeRoomsRequest): {op: "in", win} one level
// in toward that window, {op: "alone", win} that window alone, {op: "all"}, {op: "swap", win,
// target} the two change places, {op: "divide", path, index, at} a divider dragged (live), {op: "dock", win, target, side} next to that window (docked
// or free), {op: "undock", win} free again, where it was before it docked.

function idOf(w) { return w.internalId.toString(); }
function byId(id) { return workspace.windowList().find(w => idOf(w) === id && !w.deleted) || null; }

// node -> its rect, for every shown node of n laid out in r
function rects(n, r, out) {
    out = out || new Map();
    out.set(n, r);
    if (n.kind !== "split") return out;
    const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
    if (vis.length === 1) { rects(n.kids[vis[0]], r, out); return out; }
    keepMins(n, n.dir === "h" ? r.width : r.height);
    const sizes = scale(vis.map(i => n.sizes[i]));
    let at = n.dir === "h" ? r.x : r.y;
    vis.forEach((i, j) => {
        const len = sizes[j] * (n.dir === "h" ? r.width : r.height);
        rects(n.kids[i], n.dir === "h" ? { x: at, y: r.y, width: len, height: r.height } : { x: r.x, y: at, width: r.width, height: len }, out);
        at += len;
    });
    return out;
}
let lastReport = "";
// What the minimap shows to scale: from the free paper's left edge (the left bar is open while
// it is seen) to the screen's right edge, so the right side (the terminal) shows as what it
// takes; as high as the free paper.
function mapArea() {
    const o = output(), a = area();
    if (!o) return null;
    return { x: a.x, y: a.y, width: o.geometry.x + o.geometry.width - a.x, height: a.height };
}
// A free-floating window is in front when no docked window it overlaps lies above it in
// KWin's stacking order (the minimap draws it filled then; behind: only a dotted outline).
function inFront(w) {
    const order = workspace.stackingOrder, at = order.indexOf(w), g = w.frameGeometry;
    return !windowsIn(model).some(o => {
        if (o.minimized || order.indexOf(o) < at) return false;
        const h = o.frameGeometry;
        return h.x < g.x + g.width && g.x < h.x + h.width && h.y < g.y + g.height && g.y < h.y + h.height;
    });
}

// A rect on the free paper (px from its corner) as parts of the minimap's paper: the free paper
// and, right of it, the right side if it is open.
function partOf(r) {
    const a = area(), ref = mapArea();
    return { x: +((r.x + a.x - ref.x) / ref.width).toFixed(4), y: +((r.y + a.y - ref.y) / ref.height).toFixed(4),
             width: +(r.width / ref.width).toFixed(4), height: +(r.height / ref.height).toFixed(4) };
}
// The shown windows of a model laid out on the free paper, as minimap fields.
function fieldsOf(n) {
    const a = area(), out = [];
    for (const [k, r] of rects(clone(n), { x: 0, y: 0, width: a.width, height: a.height }))
        if (k.kind === "win" && !k.hidden) out.push(Object.assign({ id: idOf(k.w) }, partOf(r)));
    return out;
}
function report(force) {
    const d = desktop(), a = area(), ref = mapArea();
    if (!d || !ref) return;
    const m = rects(clone(model), { x: 0, y: 0, width: a.width, height: a.height });
    const part = partOf;
    const sides = [];
    if (ref.x + ref.width - (a.x + a.width) >= 1)
        sides.push(Object.assign({ kind: "right" }, part({ x: a.width, y: 0, width: ref.x + ref.width - (a.x + a.width), height: a.height })));
    const fields = [];
    // free-floating windows on the rooms desktop, back to front: over the fields, as layers
    const floating = workspace.stackingOrder.filter(w => w.normalWindow && !w.minimized && !w.deleted && !find(w)
                                                        && !w.skipTaskbar && onRoomsDesktop(w))
        .map(w => Object.assign({ id: idOf(w), maximized: w.maximizeMode === 3, front: inFront(w) },
                                part({ x: w.frameGeometry.x - a.x, y: w.frameGeometry.y - a.y,
                                       width: w.frameGeometry.width, height: w.frameGeometry.height })));
    // what lies on each window (fields and floating ones): the windows above it in KWin's
    // stacking order that overlap it, so the minimap can dash its outline there
    const rectOfWin = new Map();
    for (const [k, r] of m) if (k.kind === "win" && !k.hidden) rectOfWin.set(k.w, r);
    for (const o of floating) {
        const w = byId(o.id);
        if (w) rectOfWin.set(w, { x: w.frameGeometry.x - a.x, y: w.frameGeometry.y - a.y, width: w.frameGeometry.width, height: w.frameGeometry.height });
    }
    const order = workspace.stackingOrder.filter(w => rectOfWin.has(w));
    const coversOf = w => {
        const r = rectOfWin.get(w);
        return order.slice(order.indexOf(w) + 1).map(o => rectOfWin.get(o)).filter(c =>
            c.x < r.x + r.width && r.x < c.x + c.width && c.y < r.y + r.height && r.y < c.y + c.height).map(part);
    };
    for (const o of floating) { const w = byId(o.id); o.covers = w ? coversOf(w) : []; }
    const z = zoomNode();
    let zoomRect = null;
    // clone() makes new nodes: walk both trees side by side
    // dividers: between two shown kids of a room, {path, index (of the kid before it), dir,
    // at (where it is, as a part of the paper along dir), x, y, width, height (the line)}
    const dividers = [];
    (function walk(orig, copy, path) {
        if (orig === z) zoomRect = part(m.get(copy));
        if (orig.kind === "win" && !orig.hidden && m.has(copy)) fields.push(Object.assign({ id: idOf(orig.w) }, part(m.get(copy)), { covers: coversOf(orig.w) }));
        if (orig.kind !== "split") return;
        const vis = orig.kids.map((k, i) => i).filter(i => m.has(copy.kids[i]));
        for (let j = 0; j + 1 < vis.length; ++j) {
            const r = m.get(copy.kids[vis[j]]), h = orig.dir === "h";
            const line = h ? { x: r.x + r.width, y: r.y, width: 0, height: r.height } : { x: r.x, y: r.y + r.height, width: r.width, height: 0 };
            dividers.push(Object.assign({ path: path, index: vis[j], dir: orig.dir }, part(line)));
        }
        orig.kids.forEach((k, i) => { if (m.has(copy.kids[i])) walk(k, copy.kids[i], path.concat([i])); });
    })(model, m.keys().next().value, []);
    const json = JSON.stringify({ desktop: String(d.id), enabled: enabled, area: { width: ref.width, height: ref.height },
                                  zoom: zoomRect, fields: enabled ? fields : [], dividers: enabled ? dividers : [], sides: sides,
                                  floating: enabled ? floating : [], preview: enabled ? preview : null,
                                  only: zoom && zoom.only ? zoom.filter(w => !w.deleted).map(idOf) : [] });
    if (json === lastReport && !force) return;
    lastReport = json;
    callDBus(...LEFT, "setRooms", json);
}

// A divider dragged in the minimap: the kid before it and the one after share their place anew,
// the line at "at" (a part of the paper along the room's direction), minimums kept. Live: the
// tiles are built again at once, without gliding.
function divide(path, index, at) {
    let n = model;
    for (const i of path) { if (n.kind !== "split" || !n.kids[i]) return false; n = n.kids[i]; }
    if (n.kind !== "split" || !isFinite(at)) return false;
    const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
    const j = vis.indexOf(index);
    if (j < 0 || j + 1 >= vis.length) return false;
    const i1 = vis[j], i2 = vis[j + 1];
    readBack(model);
    // where n is: laid out as report() does
    const a = area(), m = rects(model, { x: 0, y: 0, width: a.width, height: a.height });
    const r = m.get(n), h = n.dir === "h";
    if (!r) return false;
    const len = h ? r.width : r.height, start = h ? r.x : r.y;
    const vsum = vis.reduce((s, i) => s + n.sizes[i], 0);
    const px = s => s / vsum * len;
    let before = 0;
    for (const i of vis) { if (i === i1) break; before += px(n.sizes[i]); }
    const both = px(n.sizes[i1]) + px(n.sizes[i2]);
    const min1 = minLen(n.kids[i1], n.dir), min2 = minLen(n.kids[i2], n.dir);
    if (min1 + min2 > both) return false;
    const ref = mapArea();
    const want = at * (h ? ref.width : ref.height) - start - before;
    const l1 = Math.max(min1, Math.min(both - min2, want));
    const total = n.sizes[i1] + n.sizes[i2];
    n.sizes[i1] = l1 / both * total;
    n.sizes[i2] = total - n.sizes[i1];
    return true;
}

// ---- several windows together (marked in the minimap) -----------------------------------------
//
// The marked windows become one room: side by side in the direction they mostly lay (their
// centres spread more across than down: across), in reading order, equal parts. A room that holds
// exactly them already stays as it is.
function shownDocked(ws) { return ws.filter(w => w && !w.deleted && find(w) && !find(w).node.hidden); }
function roomOf(ws) {
    const n = zoomNodeOf(ws);
    if (!n) return shownIn(model).length === ws.length ? model : null;
    return shownIn(n).length === ws.length ? n : null;
}
function groupRoom(ws) {
    const a = area(), m = rects(model, { x: 0, y: 0, width: a.width, height: a.height });
    const c = ws.map(w => { const r = m.get(find(w).node); return { w: w, x: r.x + r.width / 2, y: r.y + r.height / 2 }; });
    const spread = k => Math.max(...c.map(o => o[k])) - Math.min(...c.map(o => o[k]));
    const dir = spread("x") >= spread("y") ? "h" : "v";
    c.sort((p, q) => dir === "h" ? p.x - q.x || p.y - q.y : p.y - q.y || p.x - q.x);
    const room = split(dir, c.map(o => win(o.w)), c.map(() => 1 / c.length));
    room.keep = true;
    return room;
}
// Change the model with fn; if what comes out does not fit, everything as it was. True: done.
function tryModel(fn) {
    const before = JSON.stringify(serialise(model));
    fn();
    const a = area();
    if (fits(model, a.width, a.height)) return true;
    model = deserialise(JSON.parse(before));
    return false;
}

// What a drop in the minimap does, on the model only (no build): swap, dock, group, undock.
// False: it cannot be done (does not fit, no such target); the model is as before then.
const SIDES = ["left", "right", "top", "bottom"];
function plan(q) {
    const w = q.win ? byId(q.win) : null, t = q.target ? byId(q.target) : null, a = area();
    const before = JSON.stringify(serialise(model));
    const undo = () => { model = deserialise(JSON.parse(before)); return false; };
    const ok = () => fits(model, a.width, a.height) || undo();
    if (q.op === "swap") {
        // two docked windows change places; a free-floating one takes the docked one's place,
        // which floats then
        if (!w || !t || t === w || !find(t)) return false;
        const fa = find(w), fb = find(t);
        if (fa) {
            [fa.node.w, fb.node.w] = [fb.node.w, fa.node.w];
            [fa.node.hidden, fb.node.hidden] = [fb.node.hidden, fa.node.hidden];
        } else {
            if (!dockable(w)) return false;
            fb.node.w = w;
            fb.node.hidden = false;
        }
        return ok();
    }
    if (q.op === "dock") {
        if (!w || !t || t === w || SIDES.indexOf(q.side) < 0 || !dockable(w)) return false;
        if (find(w)) removeWindow(w);
        const docked = !!find(t);
        if (!docked && !dockable(t)) return undo();
        apply(w, { kind: docked ? (neighbourAt(t, q.side) ? "between" : "beside") : "pair", side: q.side, target: t });
        return ok();
    }
    if (q.op === "group") {
        const ws = shownDocked((q.wins || []).map(byId));
        if (!t || !find(t) || !ws.length || ws.indexOf(t) >= 0 || SIDES.indexOf(q.side) < 0) return false;
        const old = ws.length > 1 ? roomOf(ws) : null;
        const room = old ? clone(old) : ws.length > 1 ? groupRoom(ws) : win(ws[0]);
        for (const o of old ? windowsIn(old) : ws) removeWindow(o);
        dockBesideNode(room, t, q.side);
        return ok();
    }
    if (q.op === "undock") {
        const ws = (q.wins || [q.win]).map(byId).filter(o => o && find(o));
        if (!ws.length) return false;
        for (const o of ws) removeWindow(o);
        return true;
    }
    return false;
}

// The minimap asks what a drop would do while it is dragged: the layout as it would be,
// reported with the rest ("preview", declared at the top).
function previewOf(q) {
    if (!q) { preview = null; return; }
    const saved = model;
    model = clone(model);
    const ok = plan(q);
    preview = { key: q.key || JSON.stringify(q), ok: ok, fields: ok ? fieldsOf(model) : [] };
    model = saved;
}

function request(json) {
    let q = null;
    try { q = json ? JSON.parse(json) : null; } catch (e) { log("request: " + e); }
    if (!q || !enabled) { report(true); return; }
    log("request " + json);
    if (q.op === "preview") { previewOf(q.of || null); report(true); return; }
    preview = null;
    const w = q.win ? byId(q.win) : null;
    if (q.op === "all") zoomTo(null);
    else if (q.op === "in" && w && find(w)) zoomIn(w);
    else if (q.op === "alone" && w && find(w)) { if (sameZoom(zoom, [w])) zoomOut(); else zoomTo([w]); }
    else if (q.op === "swap" || q.op === "dock" || q.op === "group" || q.op === "undock") {
        readBack(model);
        const t = q.target ? byId(q.target) : null;
        const ws = q.op === "group" ? (q.wins || []).map(byId) : q.op === "undock" ? (q.wins || [q.win]).map(byId) : [w];
        const was = new Map(ws.concat([t]).filter(o => o).map(o => [o, !!find(o)]));
        const gs = new Map(ws.filter(o => o).map(o => [o, floatGeo.get(o)]));
        if (plan(q)) {
            if (q.op === "group") zoom = null;
            // what floats now goes back to where it was before it docked; what docked now
            // keeps where it was, for later
            const back = [];
            for (const [o, before] of was) {
                if (before && !find(o)) { back.push([o, gs.get(o) || floatGeo.get(o)]); floatGeo.delete(o); }
                if (!before && find(o) && !floatGeo.has(o)) floatGeo.set(o, rect(o.frameGeometry));
            }
            glide(() => { build(); for (const [o, g] of back) if (g) o.frameGeometry = g; });
        }
    }
    else if (q.op === "show") {
        const ws = shownDocked((q.wins || []).map(byId));
        if (ws.length === 1) zoomTo(ws);
        else if (ws.length) zoomTo(onlyZoom(ws));
    }
    else if (q.op === "restore" && w) w.setMaximize(false, false);
    else if (q.op === "divide") { if (divide(q.path || [], q.index, q.at)) build(); else report(true); }
    report(true);
}
registerShortcut("RasterRoomsRequest", "Raster Rooms (internal): request from the bar", "", () => {
    callDBus(...LEFT, "takeRoomsRequest", request);
});

// The free paper changes (a side or the left bar opens, a panel): KWin moves its tiles, but the
// windows in them keep their old size. Build again, a moment later, when nothing is dragged.
const refit = new QTimer();
refit.singleShot = true;
refit.interval = 80;
refit.timeout.connect(() => {
    if (drag || sizing || building) { refit.start(); return; }
    readBack(model);
    build();
});
let watchedRoot = null;
function watchRoot() {
    const r = root();
    if (!r || r === watchedRoot) return;
    watchedRoot = r;
    r.absoluteGeometryChanged.connect(() => refit.start());
}

// The free paper changes when a side or a bar comes, goes or changes its width. KWin has no
// signal for that a script can use, and its tiles are not reliably told at once: so after any
// such event the area is looked at a few times (layer-shell surfaces take their zone a moment
// after they appear). A change: the minimap hears of it at once, the tiles are built again.
let lastArea = "";
let areaTries = 0;
const areaTimer = new QTimer();
areaTimer.interval = 60;
areaTimer.timeout.connect(() => {
    areaCheck();
    if (--areaTries <= 0) areaTimer.stop();
});
function areaCheck() {
    const a = area();
    const key = [a.x, a.y, a.width, a.height].join(",");
    if (key === lastArea) return;
    lastArea = key;
    report(true);
    refit.start();
}
function areaSoon() {
    areaCheck();
    areaTries = 10;                                      // 0.6 s
    areaTimer.start();
}
function watchEdge(w) {
    // the bars and the right side (kitty is a normal window there): their size changes the area
    if (w.normalWindow && w.resourceClass !== "kitty") return;
    w.frameGeometryChanged.connect(areaSoon);
    if (w.hiddenChanged) w.hiddenChanged.connect(areaSoon);   // kitty's panel hides, not closes
}
workspace.windowAdded.connect(w => { watchEdge(w); areaSoon(); });
workspace.windowRemoved.connect(areaSoon);
for (const w of workspace.windowList()) watchEdge(w);

// KWin does not move the windows of a desktop that is not shown into their tiles: build again
// when the rooms desktop comes.
workspace.currentDesktopChanged.connect(() => {
    if (roomsShown()) refit.start();
    report(true);
});

// ---- windows -------------------------------------------------------------------------------

const hooked = new Set();
function hook(w) {
    if (hooked.has(w) || !w.normalWindow) return;
    hooked.add(w);
    w.interactiveMoveResizeStarted.connect(() => dragStarted(w));
    w.interactiveMoveResizeFinished.connect(() => dragFinished(w));
    w.minimizedChanged.connect(() => {
        const f = find(w);
        if (!f || f.node.hidden === w.minimized) { reportSoon(); return; }
        readBack(model);
        f.node.hidden = w.minimized;                      // its place goes to the neighbours and back
        fill();                                           // back next to a single one: no gap
        glide(build);
    });
    w.maximizedChanged.connect(() => maximized(w));
    w.frameGeometryChanged.connect(() => { if (!find(w) && onRoomsDesktop(w)) reportSoon(); });
    w.desktopsChanged.connect(() => {
        if (find(w) && !onRoomsDesktop(w)) { readBack(model); removeWindow(w); floatGeo.delete(w); build(); }
    });
}
// A docked window maximised (title bar double click, Meta+Up): the window alone, the rooms stay;
// maximised again, the zoom from before. Free-floating windows: the minimap shows them over the
// fields (report: "floating", maximised ones marked); a click on a maximised one restores it.
let unmaximizing = false;
function maximized(w) {
    if (unmaximizing) return;
    if (!find(w) || !roomsShown() || w.maximizeMode === 0) { report(true); return; }
    const t = new QTimer();                              // not inside KWin's own maximising
    t.singleShot = true;
    t.interval = 0;
    t.timeout.connect(() => {
        unmaximizing = true;
        w.setMaximize(false, false);
        unmaximizing = false;
        if (sameZoom(zoom, [w])) { if (back.length) zoomBack(); else zoomOut(); }
        else zoomTo([w]);
        glide(build);
    });
    t.start();
}

// Free-floating windows move, come forward, go: the minimap hears of it (a moment later, once).
const reportTimer = new QTimer();
reportTimer.singleShot = true;
reportTimer.interval = 60;
reportTimer.timeout.connect(() => report());
function reportSoon() { reportTimer.start(); }
if (workspace.stackingOrderChanged) workspace.stackingOrderChanged.connect(reportSoon);

workspace.windowAdded.connect(w => { hook(w); reportSoon(); });
workspace.windowActivated.connect(() => reportSoon());   // in front / behind changes
workspace.windowRemoved.connect(w => {
    reportSoon();
    hooked.delete(w);
    if (drag && drag.w === w) { drag = null; veil(null); edgesOff(false); }
    floatGeo.delete(w);
    if (find(w)) { readBack(model); removeWindow(w); build(); }
});
workspace.cursorPosChanged.connect(() => dragMoved(workspace.cursorPos));

registerShortcut("RasterRoomsFloat", "Raster Rooms: Float All / Dock Again", "Meta+Alt+F", () => {
    readBack(model);
    unzoom();
    enabled = !enabled;
    log(enabled ? "dock again" : "float all");
    build();
});

// ---- start ---------------------------------------------------------------------------------

for (const w of workspace.windowList()) hook(w);
(function load() {
    const r = root();
    if (!r) { console.warn("rasterrooms: no screen " + SCREEN + " or desktop " + DESKTOP_NO); return; }
    watchRoot();
    model = tidy(readTiles(r));
    fill();                                              // nothing docked: no layout from before
    for (const w of windowsIn(model)) floatGeo.set(w, rect(w.frameGeometry));
    build();
    log("loaded: " + describe(model));
})();
