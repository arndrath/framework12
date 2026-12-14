// Raster Rooms: KWin script, stage 1 of the fractal window manager (docking and rooms).
//
// On every virtual desktop, only on the built-in screen. Each desktop has its own room tree, zoom
// and history; the functions below work on the one in use (`use`, `onDesk`).
//
// A new normal window docks by itself at the left (`arrive`): a raster of at most four quarters.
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
// the layout from KWin's tile editor that was there goes (rooms.fish keeps a copy).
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
const EXCLUDE = String(readConfig("Exclude", "")).split(",").map(s => s.trim()).filter(s => !!s);
const EDGE = 24;              // px from the edge of the free paper: dock next to everything
const BAND = 0.3;             // part of a docked window's width / height near its edge: dock beside it
const MIN_SHARE = 0.15, MAX_SHARE = 0.5;
const DOCK_LAYER = 3;
const SIDES = ["left", "right", "top", "bottom"];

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

// The desktop in use, and what it has. Handlers run on the shown desktop (`here`) or on the one a
// window is on (`onDesk`); what is not in use waits in `states`.
let cur = null;
let model = { kind: "free" };
let tileOf = new Map();       // model node -> KWin tile, from the last build
let zoom = null;              // windows the zoom shows, or null: everything
let back = [], ahead = [];    // the history: zooms (arrays of windows, or null)
let preview = null;           // a drop in the minimap worked out: {key, ok, fields} (previewOf)
const states = new Map();     // desktop -> {model, tileOf, zoom, back, ahead, preview}
function use(d) {
    if (d === cur) return;
    if (cur) states.set(cur, { model: model, tileOf: tileOf, zoom: zoom, back: back, ahead: ahead, preview: preview });
    cur = d;
    const s = states.get(d) || { model: { kind: "free" }, tileOf: new Map(), zoom: null, back: [], ahead: [], preview: null };
    model = s.model; tileOf = s.tileOf; zoom = s.zoom; back = s.back; ahead = s.ahead; preview = s.preview;
}
function onDesk(d, fn) {
    const was = cur;
    use(d);
    try { return fn(); } finally { if (was && workspace.desktops.indexOf(was) >= 0) use(was); }
}
// a handler that works on the desktop that is shown
function here(fn) { return (...a) => onDesk(workspace.currentDesktop, () => fn(...a)); }
function deskOf(w) { return !w.onAllDesktops && w.desktops.length === 1 ? w.desktops[0] : null; }
// the desktop whose rooms hold the window, or null
function deskHolding(w) { return workspace.desktops.find(d => onDesk(d, () => !!find(w))) || null; }

let enabled = true;
let paused = false;           // tablet mode: the script "raster" maximises every window
let building = false;
let drag = null;               // a window being dragged: {w, from, undo, target} (see below)
let dropped = null;           // the drag that just ended: {w, undo, before, t}
let sizing = null;            // a docked window being resized: {w, old: its tile's geometry}
let unmaximizing = false;     // the script takes a window out of maximised itself
const floatGeo = new Map();   // window -> its geometry before it docked (for "float all")

// ---- where -----------------------------------------------------------------------------------

function output() { return workspace.screens.find(o => o.name === SCREEN) || null; }
function desktop() { return cur; }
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
function roomsShown() { return enabled && !paused && workspace.currentDesktop === desktop(); }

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
//
// KWin's tiles have a minimum of their own: 15 % of the free paper. A tile that would get smaller
// is left as it was, so every window (and piece of free paper) counts at least that much.
const TILE_MIN = 0.15;
function leastTile(axis) {
    const a = area(), g = grid();
    return (Math.floor((axis === "h" ? a.width : a.height) * TILE_MIN / g) + 1) * g;
}
function minLen(n, axis) {
    if (n.kind === "win" && n.hidden) return 0;
    if (n.kind === "free") return leastTile(axis);
    if (n.kind === "win") {
        const g = grid();
        return Math.max(leastTile(axis), Math.ceil((axis === "h" ? n.w.minSize.width : n.w.minSize.height) / g - 0.01) * g);
    }
    const vis = n.kids.filter(visible);
    return n.dir === axis ? vis.reduce((a, k) => a + minLen(k, axis), 0) : Math.max(0, ...vis.map(k => minLen(k, axis)));
}
function fits(n, w, h) {
    return minLen(n, "h") <= w + 1 && minLen(n, "v") <= h + 1;
}
// The parts of a room's visible kids (sum 1), raised to their minimums, taken from those with
// room to spare. n.sizes stay as they are: what was wished for.
function keptSizes(n, vis, len) {
    const sizes = scale(vis.map(i => n.sizes[i]));
    const mins = vis.map(i => minLen(n.kids[i], n.dir) / Math.max(1, len));
    if (mins.reduce((a, b) => a + b, 0) > 1 + 1e-9) return sizes;   // does not fit: as it is
    for (let round = 0; round < 4; ++round) {
        let need = 0, spare = 0;
        sizes.forEach((s, j) => { if (s < mins[j]) need += mins[j] - s; else spare += s - mins[j]; });
        if (need <= 1e-6 || spare <= 0) break;
        sizes.forEach((s, j) => { sizes[j] = s < mins[j] ? mins[j] : s - (s - mins[j]) / spare * Math.min(need, spare); });
    }
    return sizes;
}
// Where everything goes: node -> rect (px from the free paper's corner) for every shown node of
// n. The one place that says so: the tiles, the veil, the minimap and its preview all use it, so
// what a preview shows is what comes out.
//
// Each edge between two tiles lies on whole device pixels (and whole logical px): otherwise KWin
// rounds each window on its own and a hairline of paper shows between two of them (at 125 % a
// logical px is 1.25 device px: 659 px are 823.75).
function layoutOf(n) {
    const a = area(), g = grid(), out = new Map();
    (function lay(n, r) {
        out.set(n, r);
        if (n.kind !== "split") return;
        const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
        if (vis.length === 1) { lay(n.kids[vis[0]], r); return; }
        const h = n.dir === "h", len = h ? r.width : r.height, start = h ? r.x : r.y, origin = h ? a.x : a.y;
        const sizes = keptSizes(n, vis, len);
        let acc = 0, at = start;
        vis.forEach((i, j) => {
            acc += sizes[j] * len;
            const end = j === vis.length - 1 ? start + len : Math.round((origin + start + acc) / g) * g - origin;
            lay(n.kids[i], h ? { x: at, y: r.y, width: end - at, height: r.height } : { x: r.x, y: at, width: r.width, height: end - at });
            at = end;
        });
    })(n, { x: 0, y: 0, width: a.width, height: a.height });
    return out;
}
// The sizes as they are laid out into the model, before an edge is moved by hand.
function settle() {
    for (const [n, r] of layoutOf(model)) {
        if (n.kind !== "split") continue;
        const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
        const total = vis.reduce((a, i) => a + n.sizes[i], 0);
        const sizes = keptSizes(n, vis, n.dir === "h" ? r.width : r.height);
        vis.forEach((i, j) => n.sizes[i] = sizes[j] * total);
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
            const asBuilt = n.built && n.built.length === got.length && got.every((g, j) => Math.abs(g - n.built[j]) < 0.002);
            if (!asBuilt && got.every(g => g > 0 && isFinite(g))) vis.forEach((i, j) => n.sizes[i] = got[j] * total);
        } catch (e) { log("read back: " + e); }
    }
    n.kids.forEach(readBack);
}

function place(n, t, L) {
    tileOf.set(n, t);
    if (n.kind === "win") {
        if (n.hidden) return;
        if (!floatGeo.has(n.w)) floatGeo.set(n.w, rect(n.w.frameGeometry));
        t.manage(n.w);
        return;
    }
    if (n.kind === "free") return;
    const vis = n.kids.map((k, i) => i).filter(i => visible(n.kids[i]));
    if (!vis.length) return;
    if (vis.length === 1) { place(n.kids[vis[0]], t, L); return; }
    // Split off one tile after the other and give it its size at once: what is left is then
    // always big enough for the rest. (KWin does not split a tile into halves under its minimum,
    // and leaves a tile as it is when it or its neighbour would get smaller than that.)
    const code = n.dir === "h" ? 1 : 2, pr = t.relativeGeometry;
    const a = area(), h = n.dir === "h", full = h ? a.width : a.height, least = TILE_MIN + 1e-4;
    const end = h ? pr.x + pr.width : pr.y + pr.height;
    const tiles = [];
    let rest = t, at = h ? pr.x : pr.y;
    for (let j = 0; j < vis.length - 1; ++j) {
        const two = rest.split(code);
        if (!two || two.length !== 2) { console.warn("rasterrooms: could not split a tile"); return; }
        const r = L.get(n.kids[vis[j]]), want = (h ? r.x + r.width : r.y + r.height) / full;
        const e = Math.max(at + least, Math.min(end - least * (vis.length - 1 - j), want));
        two[0].relativeGeometry = h ? { x: at, y: pr.y, width: e - at, height: pr.height }
                                    : { x: pr.x, y: at, width: pr.width, height: e - at };
        tiles.push(two[0]);
        rest = two[1];
        at = e;
    }
    tiles.push(rest);
    n.built = tiles.map(k => h ? k.relativeGeometry.width / pr.width : k.relativeGeometry.height / pr.height);
    vis.forEach((i, j) => place(n.kids[i], tiles[j], L));
}

// The smallest step in logical px that is a whole number of device pixels (125 %: 4 px = 5).
function grid() {
    const o = output(), dpr = o && o.devicePixelRatio ? o.devicePixelRatio : 1;
    for (let k = 1; k <= 10; ++k) if (Math.abs(k * dpr - Math.round(k * dpr)) < 1e-6) return k;
    return 1;
}

// Build KWin's tiles from the model. Off: no tiles, every window back where it was. Tablet mode:
// nothing, the rooms are built again when it ends.
function build() {
    const r = root();
    keepAges();
    if (!r) return;
    if (paused) { report(); return; }
    building = true;
    clearTiles(r);
    if (enabled) {
        const z = zoomNode();
        place(z || model, r, layoutOf(z || model));
        if (z && cur === workspace.currentDesktop) raise(z);
    } else {
        for (const w of windowsIn(model)) {
            if (!w.deleted && floatGeo.has(w)) w.frameGeometry = floatGeo.get(w);
            floatGeo.delete(w);
        }
    }
    building = false;
    log("built " + describe(model));
    report();
}
function clearTiles(r) {
    // windows out of their tiles first: a removed tile hands its windows to its parent
    (function out(t) { for (const w of [...t.windows]) t.unmanage(w); for (const k of t.tiles) out(k); })(r);
    for (const k of [...r.tiles]) k.remove();
    r.padding = 0;
    tileOf = new Map();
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
    const d = cur;
    const run = () => { if (!done) { done = true; if (workspace.desktops.indexOf(d) >= 0) onDesk(d, fn); } };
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

workspace.windowActivated.connect(here(w => {
    if (building || !w || !roomsShown()) return;
    const n = zoomNode();
    if (!n || contains(n, w) || !find(w)) return;
    if (zoom.only) { zoomTo(null); return; }
    let p = n;                                           // out until it is in it
    while (p && p !== model && !contains(p, w)) p = parentOf(p);
    zoomTo(p && p !== model ? windowsIn(p) : null);
}));

registerShortcut("RasterRoomsOut", "Raster Rooms: Zoom One Level Out", "Meta+Shift+Up", here(() => { if (roomsShown()) zoomOut(); }));
registerShortcut("RasterRoomsIn", "Raster Rooms: Zoom One Level In", "Meta+Shift+Down", here(() => { if (roomsShown()) zoomIn(); }));
registerShortcut("RasterRoomsAlone", "Raster Rooms: Window Alone", "Meta+Z", here(() => { if (roomsShown()) zoomAlone(); }));
registerShortcut("RasterRoomsAll", "Raster Rooms: Show All", "Meta+Shift+Z", here(() => { if (roomsShown()) zoomTo(null); }));
registerShortcut("RasterRoomsBack", "Raster Rooms: Back", "Meta+Ctrl+,", here(() => { if (roomsShown()) zoomBack(); }));
registerShortcut("RasterRoomsAhead", "Raster Rooms: Forward", "Meta+Ctrl+.", here(() => { if (roomsShown()) zoomAhead(); }));
registerShortcut("RasterRoomsPrevious", "Raster Rooms: Previous Room", "Meta+Alt+,", here(() => { if (roomsShown()) zoomNeighbour(-1); }));
registerShortcut("RasterRoomsNext", "Raster Rooms: Next Room", "Meta+Alt+.", here(() => { if (roomsShown()) zoomNeighbour(1); }));

// Three fingers (InputActions). Up: one level out; where there is none (everything is shown, or
// the rooms are off), KWin's Overview. Down: the Overview closes if it is open, otherwise one
// level in. The Overview's own shortcut only switches it over, so it is asked first.
function overviewOpen(fn) {
    callDBus("org.kde.KWin", "/Effects", "org.freedesktop.DBus.Properties", "Get", "org.kde.kwin.Effects", "activeEffects",
             here(active => fn((active || []).indexOf("overview") >= 0)));
}
function toggleOverview() {
    callDBus("org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component", "invokeShortcut", "Overview");
}
registerShortcut("RasterRoomsSwipeUp", "Raster Rooms (internal): 3 fingers up", "", () => overviewOpen(open => {
    if (open) return;
    if (roomsShown() && zoomNode()) zoomOut(); else toggleOverview();
}));
registerShortcut("RasterRoomsSwipeDown", "Raster Rooms (internal): 3 fingers down", "", () => overviewOpen(open => {
    if (open) toggleOverview(); else if (roomsShown()) zoomIn();
}));

// While Meta is held, the veil (the same as for docking) shows the room that one level in
// would open. InputActions tells the script: a keyboard trigger on Meta alone (and Meta+Shift)
// invokes the internal shortcuts RasterRoomsMetaDown at its begin and RasterRoomsMetaUp at its
// end. InputActions ends that trigger at any further key (Meta+Shift+Down ends it too); a pinch
// does not, it runs on the touchpad. The veil follows the pointer and each step.
let metaHeld = false;
const metaSafety = new QTimer();         // should the end never come
metaSafety.singleShot = true;
metaSafety.interval = 30000;
metaSafety.timeout.connect(here(() => { metaHeld = false; metaOutline(); }));
function metaOutline() {
    if (drag) return;
    const k = metaHeld && roomsShown() ? zoomInTarget() : null;
    const t = k ? tileOf.get(k) : null;
    veil(t ? rect(t.absoluteGeometry) : null);
}
registerShortcut("RasterRoomsMetaDown", "Raster Rooms (internal): Meta pressed", "", here(() => {
    metaHeld = true;
    metaSafety.start();
    metaOutline();
}));
registerShortcut("RasterRoomsMetaUp", "Raster Rooms (internal): Meta released", "", here(() => {
    metaHeld = false;
    metaSafety.stop();
    metaOutline();
}));
workspace.cursorPosChanged.connect(here(() => { if (metaHeld) metaOutline(); }));

// ---- new windows ------------------------------------------------------------------------------
//
// A new normal window always comes to the left, in a raster of at most four quarters (2 x 2):
//   1  left half, the rest stays free
//   2  new left half, the older one right half
//   3  new left half, the one before right top, the oldest right bottom
//   4  new left top, the one before moves down in its column, the right side stays
//   5+ as 4; before, the oldest docked window is minimised
// What already lies right stays (a column of two keeps its order and its sizes). Minimum sizes
// count: columns get uneven if that is enough; otherwise the oldest windows are minimised until
// it fits; does it not fit next to a single one either, the new window stays free.
// Old and new: when a window docked (a window that comes back from minimised counts as new).

const MAX_SHOWN = 4;
const age = new Map();        // docked window -> number, higher = docked later
let ages = 0;
function keepAges() { for (const w of windowsIn(model)) if (!age.has(w)) age.set(w, ++ages); }
function newestFirst(ws) { return ws.slice().sort((a, b) => (age.get(b) || 0) - (age.get(a) || 0)); }

// The room tree with w new in it; ws: the windows shown there before, newest first, at most three.
function raster(w, ws) {
    const column = (a, b) => split("v", [win(a), win(b)], [0.5, 0.5]);
    const two = n => n.kind === "split" && n.dir === "v" && n.kids.length === 2 && n.kids.every(k => k.kind === "win");
    if (!ws.length) return split("h", [win(w), free()], [0.5, 0.5]);
    if (ws.length === 1) return split("h", [win(w), win(ws[0])], [0.5, 0.5]);
    const now = tidy(only(ws));
    if (ws.length === 2) return split("h", [win(w), two(now) ? now : column(ws[0], ws[1])], [0.5, 0.5]);
    if (now.kind === "split" && now.dir === "h" && now.kids.length === 2) {
        const [l, r] = now.kids;
        if (l.kind === "win" && two(r)) return split("h", [column(w, l.w), r], now.sizes);
        if (r.kind === "win" && two(l)) {
            // The older one goes across: to the place that was the oldest's (the right window
            // stays where it is), or in its own row if that has the whole column.
            const top = l.kids[0].w, bottom = l.kids[1].w, older = newestFirst([top, bottom])[1];
            const a = area(), g = rectOf(model, r.w), whole = !g || g.height > 0.75 * a.height;
            const above = whole ? older === top : g.y > a.y + 1;
            return split("h", [column(w, older === top ? bottom : top), above ? column(older, r.w) : column(r.w, older)], now.sizes);
        }
    }
    return split("h", [column(w, ws[0]), column(ws[1], ws[2])], [0.5, 0.5]);
}

const places = new Map();     // minimised window -> {desk, rect (parts of the free paper)}: where it was
function rememberPlace(w) {
    const r = layoutOf(model), a = area();
    for (const [n, q] of r) if (n.kind === "win" && n.w === w)
        places.set(w, { desk: cur, x: q.x / a.width, y: q.y / a.height, width: q.width / a.width, height: q.height / a.height });
}

// A window docks at the left. True: it is docked.
function arrive(w) {
    const a = area(), gone = [];
    unzoom();
    readBack(model);
    let ws = newestFirst(shownIn(model).filter(o => o !== w));
    while (ws.length >= MAX_SHOWN) gone.push(ws.pop());
    let m = raster(w, ws);
    while (!fits(m, a.width, a.height) && ws.length > 1) { gone.push(ws.pop()); m = raster(w, ws); }
    if (!fits(m, a.width, a.height)) {
        // alone, and too wide for free paper next to it: it takes all
        if (ws.length || !fits(win(w), a.width, a.height)) { log("does not fit: " + w.caption); build(); return false; }
        m = win(w);
    }
    if (!floatGeo.has(w)) floatGeo.set(w, rect(w.frameGeometry));
    places.delete(w);
    age.delete(w);
    for (const o of gone) { rememberPlace(o); age.delete(o); }
    model = m;
    log("new " + w.caption + ": " + describe(model));
    glide(() => {
        for (const o of gone) if (!o.deleted) o.minimized = true;      // no longer in the rooms: nothing else follows
        build();
    });
    return true;
}
// Back where it was before it was minimised, if there is room: the dock next to a shown window
// that gives it the same place again. Otherwise it comes as a new one.
function comeBack(w) {
    const p = places.get(w), a = area();
    places.delete(w);
    unzoom();
    const shown = shownIn(model);
    if (p && p.desk === cur && shown.length && shown.length < MAX_SHOWN) {
        readBack(model);
        const saved = model;
        let best = null;
        for (const t of shown) for (const side of SIDES) {
            model = clone(saved);
            dockBeside(w, t, side);
            if (!fits(model, a.width, a.height)) continue;
            const r = rectOf(model, w);
            const off = Math.max(Math.abs((r.x - a.x) / a.width - p.x), Math.abs((r.y - a.y) / a.height - p.y),
                                 Math.abs(r.width / a.width - p.width), Math.abs(r.height / a.height - p.height));
            if (off < 0.08 && (!best || off < best.off)) best = { off: off, model: model };
        }
        model = saved;
        if (best) { age.delete(w); model = best.model; glide(build); return; }
    }
    arrive(w);
}

// New windows wait a moment (KWin and the other scripts are done with them then), longer while
// something is dragged or while the laptop is folded (tablet mode).
const waiting = [];
const arriveTimer = new QTimer();
arriveTimer.singleShot = true;
arriveTimer.interval = 20;
arriveTimer.timeout.connect(() => {
    if (paused) return;                                  // setPaused starts it again
    if (drag || sizing) { arriveTimer.start(); return; }
    const w = waiting.shift();
    if (waiting.length) arriveTimer.start();
    if (!w || w.deleted || !enabled || w.minimized) return;
    const d = deskOf(w);
    if (d) onDesk(d, () => {
        if (find(w) || !dockable(w)) return;
        if (w.maximizeMode !== 0) { unmaximizing = true; w.setMaximize(false, false); unmaximizing = false; }
        arrive(w);
    });
});
function comes(w) {
    if (!w.normalWindow || w.transient || waiting.indexOf(w) >= 0) return;
    waiting.push(w);
    arriveTimer.start();
}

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

// Where a window is in a model, on the screen.
function rectOf(n, w) {
    const a = area();
    for (const [k, r] of layoutOf(n)) if (k.kind === "win" && k.w === w) return { x: a.x + r.x, y: a.y + r.y, width: r.width, height: r.height };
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
    const r = ok ? rectOf(model, w) : null;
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
    settle();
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
    if (w.minimized && drag.undo) { minimisedInDrag(w); return; }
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
    if (!d.target) {                                      // free on the paper (KWin gave it its own size back)
        if (d.undo) dropped = { w: w, undo: d.undo, before: d.before, t: Date.now() };
        return;
    }
    floatGeo.set(w, d.before || d.from);
    if (d.target.kind === "pair" && !floatGeo.has(d.target.target)) floatGeo.set(d.target.target, rect(d.target.target.frameGeometry));
    apply(w, d.target);
    glide(build);
}

// Dragged onto the left bar, the script "raster" minimises it: like the minimise button, it
// keeps its place.
function minimisedInDrag(w) {
    const d = drag && drag.w === w ? drag : dropped;
    drag = null; dropped = null;
    veil(null);
    edgesOff(false);
    model = deserialise(JSON.parse(d.undo));
    if (d.before) floatGeo.set(w, d.before);
    rememberPlace(w);
    const f = find(w);
    if (f) f.node.hidden = true;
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
// or free), {op: "undock", win} free again, where it was before it docked,
// {op: "closing", win} the bar asked it to close.

function idOf(w) { return w.internalId.toString(); }
function byId(id) { return workspace.windowList().find(w => idOf(w) === id && !w.deleted) || null; }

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
    const out = [];
    for (const [k, r] of layoutOf(n))
        if (k.kind === "win" && !k.hidden) out.push(Object.assign({ id: idOf(k.w) }, partOf(r)));
    return out;
}
function report(force) {
    const d = desktop(), a = area(), ref = mapArea();
    if (!d || !ref || d !== workspace.currentDesktop) return;      // the bar shows this desktop
    const on = enabled && !paused;
    const m = layoutOf(model);
    const part = partOf;
    const sides = [];
    if (ref.x + ref.width - (a.x + a.width) >= 1)
        sides.push(Object.assign({ kind: "right" }, part({ x: a.width, y: 0, width: ref.x + ref.width - (a.x + a.width), height: a.height })));
    const fields = [];
    // free-floating windows on this desktop, back to front: over the fields, as layers
    const floating = workspace.stackingOrder.filter(w => w.normalWindow && !w.transient && !w.minimized && !w.deleted && !find(w)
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
    // dividers: between two shown kids of a room, {path, index (of the kid before it), dir,
    // at (where it is, as a part of the paper along dir), x, y, width, height (the line)}
    const dividers = [];
    (function walk(n, path) {
        if (n === z) zoomRect = part(m.get(n));
        if (n.kind === "win" && !n.hidden && m.has(n)) fields.push(Object.assign({ id: idOf(n.w) }, part(m.get(n)), { covers: coversOf(n.w) }));
        if (n.kind !== "split") return;
        const vis = n.kids.map((k, i) => i).filter(i => m.has(n.kids[i]));
        for (let j = 0; j + 1 < vis.length; ++j) {
            const r = m.get(n.kids[vis[j]]), h = n.dir === "h";
            const line = h ? { x: r.x + r.width, y: r.y, width: 0, height: r.height } : { x: r.x, y: r.y + r.height, width: r.width, height: 0 };
            dividers.push(Object.assign({ path: path, index: vis[j], dir: n.dir }, part(line)));
        }
        n.kids.forEach((k, i) => { if (m.has(k)) walk(k, path.concat([i])); });
    })(model, []);
    const json = JSON.stringify({ desktop: String(d.id), enabled: on, area: { width: ref.width, height: ref.height },
                                  zoom: zoomRect, fields: on ? fields : [], dividers: on ? dividers : [], sides: sides,
                                  floating: on ? floating : [], preview: on ? preview : null,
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
    settle();
    const r = layoutOf(model).get(n), h = n.dir === "h";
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
    const m = layoutOf(model);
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
    readBack(model);
    const saved = model;
    model = clone(model);
    const was = windowsIn(model);
    const ok = plan(q);
    // what floats afterwards: where it will be
    const a = area(), loose = !ok ? [] : was.filter(w => !find(w)).map(w => {
        const g = floatGeo.get(w) || w.frameGeometry;
        return Object.assign({ id: idOf(w) }, partOf({ x: g.x - a.x, y: g.y - a.y, width: g.width, height: g.height }));
    });
    preview = { key: q.key || JSON.stringify(q), ok: ok, fields: ok ? fieldsOf(model) : [], loose: loose };
    model = saved;
}

// A window was asked to close from the bar. If the program asks something first ("Save?"), that
// comes to the front: its dialog, or the window itself if it is still there after a moment.
const closed = new Map();     // window -> when it was asked
function toFront(w) {              // with its dialog, if it has one; a minimised one comes back
    if (w.deleted) return;
    const d = dialogOf(w);
    if (w.minimized) w.minimized = false;
    for (const o of d ? [w, d] : [w]) { workspace.raiseWindow(o); workspace.activeWindow = o; }
}
function dialogOf(w) { return workspace.stackingOrder.slice().reverse().find(o => !o.deleted && o.transient && o.transientFor === w) || null; }
function closing(w) {
    if (!w) return;
    closed.set(w, Date.now());
    const t = new QTimer();
    t.singleShot = true;
    t.interval = 1200;
    t.timeout.connect(() => { if (closed.has(w) && !w.deleted) toFront(w); });
    t.start();
}
workspace.windowAdded.connect(d => {
    const w = d.transient ? d.transientFor : null;
    if (!w || Date.now() - (closed.get(w) || 0) > 10000) return;
    toFront(w);
});
workspace.windowRemoved.connect(w => closed.delete(w));

function request(json) {
    let q = null;
    try { q = json ? JSON.parse(json) : null; } catch (e) { log("request: " + e); }
    if (q && q.op === "closing") { closing(byId(q.win)); return; }
    if (!q || !enabled || paused) { report(true); return; }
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
            unzoom();                                     // the minimap showed everything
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
    callDBus(...LEFT, "takeRoomsRequest", here(request));
});

// The free paper changes (a side or the left bar opens, a panel): KWin moves its tiles, but the
// windows in them keep their old size. Build again, a moment later, when nothing is dragged.
const refit = new QTimer();
refit.singleShot = true;
refit.interval = 80;
refit.timeout.connect(here(() => {
    if (drag || sizing || building) { refit.start(); return; }
    readBack(model);
    build();
}));
const watchedRoots = new Set();
function watchRoot() {
    const r = root();
    if (!r || watchedRoots.has(r)) return;
    watchedRoots.add(r);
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
areaTimer.timeout.connect(here(() => {
    areaCheck();
    if (--areaTries <= 0) areaTimer.stop();
}));
function areaCheck() {
    const a = area();
    const key = [a.x, a.y, a.width, a.height].join(",");
    if (key === lastArea) return;
    lastArea = key;
    report(true);
    refit.start();
}
function areaSoon() {
    here(areaCheck)();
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
// when their desktop comes.
workspace.currentDesktopChanged.connect(() => {
    use(workspace.currentDesktop);
    veil(null);
    refit.start();
    report(true);
});
// A new desktop: rooms there too. One that is gone: forgotten (KWin moves its windows away).
workspace.desktopsChanged.connect(() => {
    for (const d of [...states.keys()]) if (workspace.desktops.indexOf(d) < 0) states.delete(d);
    use(workspace.currentDesktop);
    loadAll();
});

// ---- windows -------------------------------------------------------------------------------

const hooked = new Set();
function hook(w) {
    if (hooked.has(w) || !w.normalWindow) return;
    hooked.add(w);
    w.interactiveMoveResizeStarted.connect(here(() => dragStarted(w)));
    w.interactiveMoveResizeFinished.connect(here(() => dragFinished(w)));
    w.minimizedChanged.connect(() => {
        const inDrag = drag && drag.w === w && drag.undo;
        if (w.minimized && (inDrag || (dropped && dropped.w === w && Date.now() - dropped.t < 500))) { here(minimisedInDrag)(w); return; }
        const d = deskHolding(w) || (places.has(w) ? deskOf(w) : null);
        if (!d) { reportSoon(); return; }
        onDesk(d, () => {
            const f = find(w);
            if (!enabled) return;
            if (!f) { if (!w.minimized && !paused && dockable(w)) comeBack(w); return; }
            if (f.node.hidden === w.minimized) return;
            readBack(model);
            if (w.minimized) { rememberPlace(w); f.node.hidden = true; }     // its place goes to the neighbours
            else {
                places.delete(w);
                age.delete(w);
                f.node.hidden = false;                    // and back
                if (!fits(model, area().width, area().height)) { removeWindow(w); arrive(w); return; }
                unzoom();
            }
            fill();                                       // back next to a single one: no gap
            glide(build);
        });
    });
    w.maximizedChanged.connect(here(() => maximized(w)));
    if (w.stackingOrderChanged) w.stackingOrderChanged.connect(reportSoon);   // in front / behind
    w.frameGeometryChanged.connect(here(() => { if (!find(w) && onRoomsDesktop(w)) reportSoon(); }));
    // sent to another desktop: its neighbours take its place, there it comes as a new one
    w.desktopsChanged.connect(() => {
        const d = deskHolding(w);
        if (!d || d === deskOf(w)) return;
        onDesk(d, () => { readBack(model); removeWindow(w); age.delete(w); glide(build); });
        if (deskOf(w)) comes(w);
    });
}
// A docked window maximised (title bar double click, Meta+Up): the window alone, the rooms stay;
// maximised again, the zoom from before. Free-floating windows: the minimap shows them over the
// fields (report: "floating", maximised ones marked); a click on a maximised one restores it.
function maximized(w) {
    if (unmaximizing) return;
    if (!find(w) || !roomsShown() || w.maximizeMode === 0) { report(true); return; }
    const t = new QTimer();                              // not inside KWin's own maximising
    t.singleShot = true;
    t.interval = 0;
    t.timeout.connect(here(() => {
        if (w.deleted || !find(w)) return;
        unmaximizing = true;
        w.setMaximize(false, false);
        unmaximizing = false;
        if (sameZoom(zoom, [w])) { if (back.length) zoomBack(); else zoomOut(); }
        else zoomTo([w]);
        glide(build);
    }));
    t.start();
}

// Free-floating windows move, come forward, go: the minimap hears of it (a moment later, once).
const reportTimer = new QTimer();
reportTimer.singleShot = true;
reportTimer.interval = 60;
reportTimer.timeout.connect(here(() => report()));
function reportSoon() { reportTimer.start(); }

workspace.windowAdded.connect(w => { hook(w); comes(w); reportSoon(); });
workspace.windowActivated.connect(() => reportSoon());   // in front / behind changes
workspace.windowRemoved.connect(w => {
    reportSoon();
    hooked.delete(w);
    if (drag && drag.w === w) { drag = null; veil(null); edgesOff(false); }
    if (dropped && dropped.w === w) dropped = null;
    if (waiting.indexOf(w) >= 0) waiting.splice(waiting.indexOf(w), 1);
    floatGeo.delete(w);
    places.delete(w);
    age.delete(w);
    for (const d of workspace.desktops) onDesk(d, () => {
        if (find(w)) { readBack(model); removeWindow(w); glide(build); }
    });
});
workspace.cursorPosChanged.connect(here(() => dragMoved(workspace.cursorPos)));

registerShortcut("RasterRoomsFloat", "Raster Rooms: Float All / Dock Again", "Meta+Alt+F", () => {
    if (paused) return;
    enabled = !enabled;
    log(enabled ? "dock again" : "float all");
    for (const d of workspace.desktops) onDesk(d, () => {
        if (!enabled) readBack(model);                   // the sizes as they are now
        unzoom();
        // the others when they are shown: windows out of sight do not take a new size
        if (d === workspace.currentDesktop) build();
    });
});

// Tablet mode (laptop folded): the script "raster" maximises every window and has the say. The
// rooms let go of them first (raster-left calls this before RasterTabletOn): the windows get
// their own size back, which "raster" remembers; the rooms stay in mind. Unfolded (after
// RasterTabletOff), they are built again, and windows that opened meanwhile come as new ones.
function setPaused(on) {
    if (on === paused) return;
    log("tablet " + on);
    if (drag) { drag = null; edgesOff(false); }
    veil(null);
    if (on) {
        for (const d of workspace.desktops) onDesk(d, () => {
            const r = root();
            readBack(model);
            if (!r) return;
            building = true;
            clearTiles(r);
            building = false;
        });
        paused = true;
        here(report)(true);
        return;
    }
    paused = false;
    for (const d of workspace.desktops) onDesk(d, () => {
        for (const w of windowsIn(model)) {               // minimised or brought back meanwhile
            const f = find(w);
            if (f) f.node.hidden = w.minimized;
            if (!w.minimized && w.maximizeMode !== 0) { unmaximizing = true; w.setMaximize(false, false); unmaximizing = false; }
        }
        fill();
        build();
    });
    if (waiting.length) arriveTimer.start();
}
registerShortcut("RasterRoomsTabletOn", "Raster Rooms (internal): tablet mode on", "", () => setPaused(true));
registerShortcut("RasterRoomsTabletOff", "Raster Rooms (internal): tablet mode off", "", () => setPaused(false));

// ---- start ---------------------------------------------------------------------------------

for (const w of workspace.windowList()) hook(w);
// A desktop's rooms from KWin's tiles, once each.
const loaded = new Set();
function loadAll() {
    for (const d of workspace.desktops) if (!loaded.has(d)) onDesk(d, () => {
        const r = root();
        if (!r) { console.warn("rasterrooms: no screen " + SCREEN); return; }
        loaded.add(d);
        watchRoot();
        model = tidy(readTiles(r));
        fill();                                          // nothing docked: no layout from before
        const order = workspace.stackingOrder;           // the one in front counts as the newest
        for (const w of windowsIn(model).sort((p, q) => order.indexOf(p) - order.indexOf(q))) {
            floatGeo.set(w, rect(w.frameGeometry));
            age.set(w, ++ages);
        }
        build();
        log("loaded " + d.name + ": " + describe(model));
    });
}
use(workspace.currentDesktop);
loadAll();
callDBus(...LEFT, "isTablet", on => { if (on) setPaused(true); });
