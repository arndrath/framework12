// Raster Rooms: tests of the room model, without KWin (node tools/rooms-test.js).
// The script runs with a few stand-ins for KWin's objects; KWin's tiles are not built here
// (rootTile is missing), only the model and the drop targets are checked.
"use strict";
const vm = require("vm"), fs = require("fs"), path = require("path");
const src = fs.readFileSync(path.join(__dirname, "../rasterrooms/contents/code/main.js"), "utf8");

const signal = () => ({ connect() {} });
const sent = [];                 // what the script sent raster-left (setRooms)
const D1 = { id: "d1" }, D2 = { id: "d2" };
const AREA = { x: 0, y: 36, width: 1248, height: 924 };
const stack = [];
function W(name, x, y, w, h, minW, minH) {
    const o = { resourceClass: name, caption: name, frameGeometry: { x, y, width: w, height: h },
                minSize: { width: minW || 100, height: minH || 100 }, minimized: false, deleted: false,
                normalWindow: true, transient: false, moveable: true, resizeable: true, fullScreen: false,
                layer: 2, skipTaskbar: false, onAllDesktops: false, desktops: [D2], output: { name: "eDP-1" },
                internalId: { toString: () => name },
                interactiveMoveResizeStarted: signal(), interactiveMoveResizeFinished: signal(),
                minimizedChanged: signal(), desktopsChanged: signal(), maximizedChanged: signal(), frameGeometryChanged: signal(),
                maximizeMode: 0, setMaximize(h, v) { o.maximizeMode = (h ? 2 : 0) | (v ? 1 : 0); } };
    Object.defineProperty(o, "width", { get: () => o.frameGeometry.width });
    Object.defineProperty(o, "height", { get: () => o.frameGeometry.height });
    stack.push(o);
    return o;
}
const ctx = {
    console, Math, JSON, Object, Map, Set, String, isFinite, NaN,
    readConfig: (k, d) => d, registerShortcut() {}, callDBus(...a) { const f = a[a.length - 1]; if (typeof f === "function") f(); else if (a[3] === "setRooms") sent.push(JSON.parse(f)); },
    QTimer: class { constructor() { this.timeout = signal(); } start() {} stop() {} },
    KWin: { MaximizeArea: 2 }, options: {},
    workspace: { screens: [{ name: "eDP-1", geometry: { x: 0, y: 0, width: 1248, height: 960 } }], desktops: [D1, D2], currentDesktop: D2, rootTile: () => null,
                 clientArea: () => AREA, get stackingOrder() { return stack; }, windowList: () => stack,
                 windowAdded: signal(), windowRemoved: signal(), cursorPosChanged: signal(), windowActivated: signal(), currentDesktopChanged: signal(), desktopsChanged: signal(),
                 activeWindow: null, raiseWindow() {}, cursorPos: { x: -1, y: -1 },
                 showOutline() {}, hideOutline() {} },
};
vm.createContext(ctx);
const quiet = console.warn; console.warn = () => {};
vm.runInContext(src + `
globalThis.T = { get model() { return model; }, set model(v) { model = v; }, free, dockEdge, dockBeside, dockBetween, dockPair,
                 removeWindow, targetAt, get preview() { return preview; }, rectOf, clone, describe, find,
                 zoomIn, zoomOut, zoomInTarget, zoomNeighbour, zoomAlone, zoomBack, zoomAhead, zoomTo, zoomNode, unzoom, report, request, arrive, comeBack, keepAges, rememberPlace, use, onDesk, D: { get cur() { return cur; } } };`, ctx);
console.warn = quiet;
const T = ctx.T;

let failed = 0;
function check(name, got, want) {
    const ok = got === want;
    if (!ok) failed++;
    console.log((ok ? "ok   " : "FAIL ") + name + (ok ? "" : "\n     got  " + got + "\n     want " + want));
}
const d = () => T.describe(T.model);
const reset = () => { T.model = T.free(); stack.length = 0; };
const r = (w) => { const x = T.rectOf(T.clone(T.model), w, AREA); return x ? [x.x, x.y, x.width, x.height].map(Math.round).join(",") : "none"; };

// 1. one docked window leaves the rest free; a second one: no gap, half and half
reset();
let A = W("A", 100, 100, 400, 500), B = W("B", 600, 100, 400, 500), C = W("C", 300, 300, 400, 500);
T.dockEdge(A, "left", 0.32);
check("one window: rest stays free", d(), "h[A 0.32, · 0.68]");
T.dockEdge(B, "right", 0.32);
check("left + right: half each, no gap", d(), "h[A 0.50, B 0.50]");
check("B fills the right half", r(B), "624,36,624,924");

// 2. a third beside A, then it goes: the neighbours grow
T.dockBeside(C, A, "right");
check("beside A: half of A", d(), "h[A 0.25, C 0.25, B 0.50]");
T.removeWindow(C);
check("C undocked: both neighbours grow", d(), "h[A 0.38, B 0.63]");
T.removeWindow(A);
check("A undocked: B takes all", d(), "B");

// 3. moving: undock and dock at the other side, no gap on the right
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500);
T.dockEdge(A, "left", 0.32); T.dockEdge(B, "right", 0.32);
T.removeWindow(A); T.dockEdge(A, "right", 0.32);
check("A moved to the right edge: the two share it", d(), "h[B 0.50, A 0.50]");
check("A ends at the right edge, no gap", r(A), "624,36,624,924");

// 4. minimised: the neighbours take its place, back: the same place
A.minimized = true; T.find(A).node.hidden = true;
check("A minimised: B fills", r(B), "0,36,1248,924");
A.minimized = false; T.find(A).node.hidden = false;
check("A back at its place", r(A), "624,36,624,924");

// 4b. minimised windows do not count: two shown ones still get half each
reset();
const M1 = W("M1", 0, 0, 400, 500);
T.dockEdge(M1, "left", 0.3);
M1.minimized = true; T.find(M1).node.hidden = true;
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500);
T.dockEdge(A, "left", 0.3);
check("next to a minimised one: A alone leaves the rest free", T.describe(T.model).indexOf("·") >= 0, true);
T.dockEdge(B, "right", 0.3);
check("A and B: half each of what is shown", r(B), "624,36,624,924");

// 5. rooms in rooms
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500); C = W("C", 0, 0, 400, 500);
T.dockEdge(A, "left", 0.3); T.dockEdge(B, "right", 0.3); T.dockBeside(C, B, "bottom");
check("C under B", d(), "h[A 0.50, v[B 0.50, C 0.50] 0.50]");
T.removeWindow(B);
check("B goes: C takes the right half", d(), "h[A 0.50, C 0.50]");

// 6. a free-floating window is a target too: the two make a room
reset();
const F = W("F", 100, 200, 500, 600), G = W("G", 700, 200, 400, 500);
let t = T.targetAt({ x: 590, y: 400 }, G);
check("pointer at F's right edge: pair", t && t.kind + " " + t.side, "pair right");
check("outline where G will be", t && [t.rect.x, t.rect.y, t.rect.width, t.rect.height].map(Math.round).join(","), "624,36,624,924");
T.dockPair(G, F, "right");
check("F + G fill the paper", d(), "h[F 0.50, G 0.50]");
const H = W("H", 400, 300, 300, 300);
T.removeWindow(G);
const K = W("K", 450, 350, 300, 300);
t = T.targetAt({ x: 455, y: 500 }, K);
check("floating H in front of docked F: pair with H", t && t.kind + " " + (t.target && t.target.caption), "pair H");

// 6b. the edge between two docked windows: one target from both sides
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500); C = W("C", 0, 0, 300, 300);
T.dockEdge(A, "left", 0.3); T.dockEdge(B, "right", 0.3);
A.frameGeometry = { x: 0, y: 36, width: 624, height: 924 }; B.frameGeometry = { x: 624, y: 36, width: 624, height: 924 };
const ta = T.targetAt({ x: 600, y: 500 }, C), tb = T.targetAt({ x: 650, y: 500 }, C);
const rs = t => t && t.kind + " " + [t.rect.x, t.rect.y, t.rect.width, t.rect.height].map(Math.round).join(",");
check("A's right edge: in between", rs(ta), "between 416,36,416,924");
check("B's left edge: the same target", rs(tb), rs(ta));
T.dockBetween(C, A, "right");
check("three about the same", d(), "h[A 0.33, C 0.33, B 0.33]");

// 7. minimum sizes: two wide programs do not fit side by side
reset();
const S1 = W("Settings", 0, 0, 930, 650, 930, 650), S2 = W("Bambu", 0, 0, 851, 549, 851, 549);
T.dockEdge(S1, "left", 0.5);
check("one wide window docks", d(), "h[Settings 0.50, · 0.50]");
t = T.targetAt({ x: 1240, y: 500 }, S2);
check("a second wide one at the right edge: no target", t, null);
const Small = W("Small", 0, 0, 300, 300, 200, 100);
t = T.targetAt({ x: 1240, y: 500 }, Small);
check("a small one fits: target", t && t.kind, "edge");
T.dockEdge(Small, "right", 0.24);
check("Settings keeps its minimum width", r(S1), "0,36,930,924");

// 8. zoom: levels in and out, a window alone, the history, rooms tidied away under it
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500); C = W("C", 0, 0, 400, 500);
T.dockEdge(A, "left", 0.3); T.dockEdge(B, "right", 0.3); T.dockBeside(C, B, "bottom");
const z = () => { const n = T.zoomNode(); return n ? T.describe(n) : "all"; };
ctx.workspace.activeWindow = C;
T.zoomIn();
check("one level in: the room with the active window", z(), "v[B 0.50, C 0.50]");
T.zoomIn();
check("in again: no smaller room with two windows, stays", z(), "v[B 0.50, C 0.50]");
T.zoomOut();
check("out to everything", z(), "all");
T.zoomAlone();
check("Meta+Z: C alone", z(), "C");
T.zoomAlone();
check("Meta+Z again: back", z(), "all");
T.zoomBack();
check("back again: the room before", z(), "v[B 0.50, C 0.50]");
T.zoomAhead();
check("forward: everything", z(), "all");
// the window under the pointer is in the room that opens, even if another one is active
T.zoomTo(null);
A.frameGeometry = { x: 0, y: 36, width: 624, height: 924 };
B.frameGeometry = { x: 624, y: 36, width: 624, height: 462 };
C.frameGeometry = { x: 624, y: 498, width: 624, height: 462 };
ctx.workspace.activeWindow = A;
ctx.workspace.cursorPos = { x: 900, y: 700 };
T.zoomIn();
check("pointer over C, A active: the room with C", z(), "v[B 0.50, C 0.50]");
T.zoomIn();
check("in again: stays (a window alone only with Meta+Z)", z(), "v[B 0.50, C 0.50]");
T.zoomTo(null);
const Fl = W("Floating", 800, 600, 200, 200);
T.zoomIn();
check("pointer over a floating window: nothing", z(), "all");
stack.pop();
ctx.workspace.cursorPos = { x: -1, y: -1 };
check("pointer over nothing, A active: A's smallest room is everything: nothing", T.zoomInTarget(), null);

T.zoomTo([B]);
T.zoomNeighbour(1);
check("next room: C under B", z(), "C");
T.zoomNeighbour(1);
check("no room after C: stays", z(), "C");
T.zoomNeighbour(-1);
check("room before: B", z(), "B");
T.zoomTo([B, C]);
T.zoomNeighbour(-1);
check("room before B+C: A", z(), "A");
T.zoomTo([B, C]);
T.removeWindow(B);
check("B closed in the zoomed room: C is what is left", z(), "C");

// 8b. one level in: the smallest room with at least two windows round the window
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500);
T.dockEdge(A, "left", 0.3); T.dockEdge(B, "right", 0.3);
ctx.workspace.cursorPos = { x: -1, y: -1 }; ctx.workspace.activeWindow = A;
T.zoomTo(null); T.zoomIn();
check("two windows (A | B): in does nothing", z(), "all");
C = W("C", 0, 0, 400, 500);
T.dockBeside(C, B, "right");
ctx.workspace.activeWindow = C;
T.zoomTo(null); T.zoomIn();
check("three in a row (A | B | C): nothing smaller", z(), "all");
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500); C = W("C", 0, 0, 400, 500);
T.dockEdge(A, "left", 0.3); T.dockEdge(B, "right", 0.3); T.dockBeside(C, B, "bottom");
ctx.workspace.activeWindow = C;
T.zoomTo(null); T.zoomIn();
check("A | (B / C), at C: the room B / C", z(), "v[B 0.50, C 0.50]");
ctx.workspace.activeWindow = A;
T.zoomTo(null); T.zoomIn();
check("A | (B / C), at A: nothing", z(), "all");
const D = W("D", 0, 0, 400, 500), E = W("E", 0, 0, 400, 500);
T.dockBeside(D, C, "right"); T.dockBeside(E, D, "bottom");
ctx.workspace.activeWindow = E;
T.zoomTo(null); T.zoomIn();
check("deeper: from everything straight to the smallest room round E", z(), "v[D 0.50, E 0.50]");
T.zoomTo(null);
T.request(JSON.stringify({ op: "in", win: "E" }));
check("minimap click toward E: the same", z(), "v[D 0.50, E 0.50]");

// 8c. swap and dividers
T.zoomTo(null);
T.request(JSON.stringify({ op: "swap", win: "A", target: "E" }));
check("swap A and E", T.describe(T.model).replace(/ \d\.\d\d/g, ""), "h[E, v[B, h[C, v[D, A]]]]");
T.report(true);
let dv = sent[sent.length - 1].dividers[0];
check("first divider: E | rest at the middle", dv.dir + " " + dv.x, "h 0.5");
T.request(JSON.stringify({ op: "divide", path: dv.path, index: dv.index, at: 0.3 }));
T.report(true);
check("divider dragged to 0.3 (on a whole device pixel)", sent[sent.length - 1].dividers[0].x, 0.2997);
T.request(JSON.stringify({ op: "divide", path: dv.path, index: dv.index, at: 0.01 }));
T.report(true);
check("divider stops at KWin's smallest tile (15 %)", sent[sent.length - 1].dividers[0].x, +(188 / 1248).toFixed(4));

// 9. the minimap: the layout in parts of the free paper, the zoom marked
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500); C = W("C", 0, 0, 400, 500);
T.dockEdge(A, "left", 0.3); T.dockEdge(B, "right", 0.3); T.dockBeside(C, B, "bottom");
T.zoomTo([B, C]);
T.report(true);
let rep = sent[sent.length - 1];
check("minimap: three fields", rep.fields.map(f => f.id + ":" + [f.x, f.y, f.width, f.height].join(",")).join(" "),
      "A:0,0,0.5,1 B:0.5,0,0.5,0.5 C:0.5,0.5,0.5,0.5");
check("minimap: the zoom", JSON.stringify(rep.zoom), JSON.stringify({ x: 0.5, y: 0, width: 0.5, height: 1 }));
check("minimap: no right side", rep.sides.length, 0);
ctx.workspace.screens[0].geometry.width = 1536;          // the right side takes 288 px
T.report(true);
rep = sent[sent.length - 1];
check("minimap with the right side: the free paper narrower", rep.fields[0].width, 0.4063);
check("minimap with the right side: the side as a field", [rep.sides[0].x, rep.sides[0].width].join(","), "0.8125,0.1875");
ctx.workspace.screens[0].geometry.width = 1248;
T.request(JSON.stringify({ op: "all" }));
check("request all", z(), "all");
T.request(JSON.stringify({ op: "in", win: "C" }));
check("request in toward C", z(), "v[B 0.50, C 0.50]");
T.request(JSON.stringify({ op: "alone", win: "C" }));
check("request alone: C", z(), "C");
T.request(JSON.stringify({ op: "alone", win: "C" }));
check("double click on the zoomed field: one level out", z(), "v[B 0.50, C 0.50]");
// 8c2. a preview of a drop changes nothing
let keep0 = JSON.stringify(T.describe(T.model));
T.request(JSON.stringify({ op: "preview", of: { op: "swap", win: "B", target: "C" } }));
check("preview: the model as it was", JSON.stringify(T.describe(T.model)) === keep0, true);
check("preview: B where C was", JSON.stringify(sent[sent.length - 1].preview.fields.find(f => f.id === "B")) ===
      JSON.stringify(Object.assign({ id: "B" }, (({ x, y, width, height }) => ({ x, y, width, height }))(sent[sent.length - 1].fields.find(f => f.id === "C")))), true);
T.request(JSON.stringify({ op: "preview", of: null }));
const Q = W("Q", 400, 300, 400, 300);
const plain = () => T.describe(T.model).replace(/ \d\.\d\d/g, "");
const beforeQ = plain();
T.request(JSON.stringify({ op: "swap", win: "Q", target: "C" }));
check("a floating window dropped on the middle of C: takes its place, C floats", plain() + " " + !!T.find(C), beforeQ.replace("C", "Q") + " false");
T.request(JSON.stringify({ op: "swap", win: "C", target: "Q" }));
check("and back", plain(), beforeQ);
stack.splice(stack.indexOf(Q), 1);

check("preview gone", sent[sent.length - 1].preview, null);
// 8d. several windows: together, moved together
T.request(JSON.stringify({ op: "all" }));
let keep = JSON.stringify(T.describe(T.model));
T.request(JSON.stringify({ op: "show", wins: ["A", "C"] }));
check("show selection A, C: only them, as they lie", z().replace(/ \d\.\d\d/g, "") + " " + (JSON.stringify(T.describe(T.model)) === keep), "h[A, C] true");
check("show selection: the minimap knows it", sent[sent.length - 1].only.join(","), "A,C");
T.request(JSON.stringify({ op: "show", wins: ["A", "B", "C"] }));
check("show selection of all: everything", z(), "all");
T.request(JSON.stringify({ op: "all" }));
T.request(JSON.stringify({ op: "group", wins: ["A", "C"], target: "B", side: "bottom" }));
check("group A, C under B: a room together", T.describe(T.model).replace(/ \d\.\d\d/g, ""), "v[B, h[A, C]]");
const M = W("M", 0, 36, 1248, 924); M.maximizeMode = 3;
T.report(true);
check("a floating maximised window: over the fields", JSON.stringify(sent[sent.length - 1].floating), JSON.stringify([{ id: "M", maximized: true, front: true, x: 0, y: 0, width: 1, height: 1, covers: [] }]));
check("the maximised window lies on every field: their outlines know it", sent[sent.length - 1].fields.every(f => f.covers.length === 1 && f.covers[0].width === 1), true);
T.request(JSON.stringify({ op: "restore", win: "M" }));
check("restore: not maximised any more", M.maximizeMode + " " + sent[sent.length - 1].floating[0].maximized, "0 false");
stack.splice(stack.indexOf(M), 1);
T.request(JSON.stringify({ op: "dock", win: "A", target: "B", side: "left" }));
T.request(JSON.stringify({ op: "undock", win: "A" }));
T.request(JSON.stringify({ op: "dock", win: "A", target: "C", side: "right" }));
check("request dock A right of C", d(), "v[B 0.50, h[C 0.50, A 0.50] 0.50]");
T.request(JSON.stringify({ op: "undock", win: "C" }));
check("request undock C", d(), "v[B 0.50, A 0.50]");

// 10. new windows come to the left, at most four quarters
const shape = () => d().replace(/ \d\.\d\d/g, "");
const comes = (n, minW, minH) => { const w = W(n, 400, 300, 500, 400, minW, minH); T.arrive(w); return w; };
const gone = w => { w.minimized = true; T.rememberPlace(w); T.find(w).node.hidden = true; };
reset();
A = comes("A");
check("1: left half, the rest free", d(), "h[A 0.50, · 0.50]");
B = comes("B");
check("2: new left, older right", d(), "h[B 0.50, A 0.50]");
C = comes("C");
check("3: new left, the one before right top, the oldest right bottom", d(), "h[C 0.50, v[B 0.50, A 0.50] 0.50]");
const beforeB = r(B), beforeA = r(A);
let N4 = comes("D");
check("4: new left top, the one before under it", d(), "h[v[D 0.50, C 0.50] 0.50, v[B 0.50, A 0.50] 0.50]");
check("4: the right side stays", r(B) + " " + r(A), beforeB + " " + beforeA);
let N5 = comes("E");
check("5: the oldest (A) is minimised, the new one left top", shape() + " " + A.minimized, "h[v[E, D], v[B, C]] true");
check("5: B stays where it was", r(B), beforeB);
// back: no room (four are there): as a new one, the oldest (B) goes
A.minimized = false; T.comeBack(A);
check("A back, no room: new at the left, the oldest goes", shape() + " " + B.minimized, "h[v[A, E], v[D, C]] true");
// a window closes: room; the one that was minimised by itself gets its old place
T.removeWindow(D4()); function D4() { return N4; }
check("D closed: C takes its place", shape(), "h[v[A, E], C]");
B.minimized = false; T.comeBack(B);
check("B back: its old place (right top) is there again", shape(), "h[v[A, E], v[B, C]]");
// minimum sizes
reset();
A = comes("A", 100); B = comes("B", 700);
check("wide one (700): the halves get uneven", r(B) + " " + r(A), "0,36,700,924 700,36,548,924");
C = comes("C", 600);
check("another wide one (600): the oldest goes until it fits; next to B (700) it does not: free", shape() + " " + !!T.find(C) + " " + A.minimized, "h[B, A] false false");
reset();
A = comes("A", 700); B = comes("B", 100); C = comes("C", 600);
check("the wide one is the oldest: it is minimised", shape() + " " + A.minimized, "h[C, B] true");
reset();
A = comes("A", 1200);
check("alone and too wide for free paper beside it: all", d(), "A");
// KWin's smallest tile: a tall one between two others
reset();
A = W("A", 0, 0, 400, 500); B = W("B", 0, 0, 400, 500); C = W("C", 0, 0, 400, 600, 100, 600);
T.dockEdge(A, "top", 0.3); T.dockEdge(B, "bottom", 0.3); T.dockBeside(C, A, "bottom");
check("no tile under 15 %", [A, C, B].map(w => +r(w).split(",")[3]).every(h => h >= 924 * 0.15), true);

// 11. each desktop has its own rooms
reset();
A = comes("A");
ctx.workspace.currentDesktop = D1;
T.onDesk(D1, () => {
    const X = W("X", 0, 0, 400, 500); X.desktops = [D1]; T.arrive(X);
    check("desktop 1: only its own window", d(), "h[X 0.50, · 0.50]");
});
ctx.workspace.currentDesktop = D2;
check("desktop 2: as it was", d(), "h[A 0.50, · 0.50]");

console.log(failed ? failed + " failed" : "all passed");
process.exit(failed ? 1 : 0);
