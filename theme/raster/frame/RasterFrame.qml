/*
    Raster frame: dot grid on black, the whole screen as a vault door (rivets along the edge,
    a pull handle and two bolts on the left), the gear in the middle as the wheel with four
    spokes, twinkle, snow. Shared by the lock screen (../lockscreen) and the login wallpaper (../login).

    Opening: the wheel turns half a revolution, the bolts slide in, then the door slides to the
    right (doorOffset; items outside this component that belong to the door follow it).

    Everything is counted in device pixels and grid dots, like make_dots.py "frame" and the
    rulers: dot i sits on device pixel i * step from the screen edge (centre i * step + 0.5),
    step = 16 * devicePixelRatio (20 at 125 %), dot diameter 2.5 * devicePixelRatio.

    Drawing: grid and door fittings are painted once (again only on resize, and the fittings
    while the bolts move). The gear is a small Canvas that repaints only while something moves
    (FrameAnimation stops when the wheel has settled).
    Twinkle and snow are 22 small items moved by a 12.5 Hz timer, off when motion is reduced.

    SPDX-FileCopyrightText: 2026 Arnd Rath
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick
import QtQuick.Window

Item {
    id: frame

    // ---- inputs ----------------------------------------------------------------------------
    /*! Letters typed (no longer moves the wheel; kept for compatibility). */
    property int dialCount: 0
    /*! No twinkle, no snow, no animation: states change at once. */
    property bool reducedMotion: false
    /*! Twinkle and snow (also off when motion is reduced). */
    property bool ambient: true
    /*! Snow only December to February; override for tests. */
    property bool snow: { const m = new Date().getMonth(); return m === 11 || m <= 1; }

    // ---- outputs ---------------------------------------------------------------------------
    /*! Device pixel ratio of the screen (1.25 at 125 %). */
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    /*! Grid step in device pixels. */
    readonly property real step: 16 * dpr
    readonly property real r0: 2.5 * dpr / 2
    readonly property real litRadius: r0 * 1.3
    readonly property int deviceWidth: Math.round(width * dpr)
    readonly property int deviceHeight: Math.round(height * dpr)
    readonly property int cols: Math.max(1, Math.ceil(deviceWidth / step))
    readonly property int rows: Math.max(1, Math.ceil(deviceHeight / step))
    /*! Gear centre, in dots. */
    readonly property int cx: Math.floor(cols / 2)
    readonly property int cy: centerRow >= 0 ? centerRow : Math.floor(rows / 2) - 3
    /*! Override for the gear row, e.g. above the on-screen keyboard; -1 = default. */
    property int centerRow: -1
    readonly property int radius: 15
    /*! Unused (no more shaking), always 0; kept for compatibility. */
    property int shakeOffset: 0
    /*! Whole error sequence (1.35 s): input is read-only meanwhile. */
    property bool errorActive: false
    /*! Opening: the gear turns half a revolution, bolts in, door slides right. */
    readonly property bool opening: doneStart >= 0
    /*! Door fittings: rivets, handle, bolts (off for the login wallpaper if needed). */
    property bool fittings: true
    /*! 0 = bolts out (locked), 1 = bolts in. */
    property real boltsIn: 0
    /*! 0 = door closed, 1 = door slid off to the right. */
    property real slide: 0
    /*! Horizontal door position in logical pixels, snapped to device pixels. */
    readonly property real doorOffset: Math.round(slide * deviceWidth) / dpr

    // Opening timeline (seconds after open()), see wheelAngle().
    readonly property real tBolts: .5      // bolts start sliding in …
    readonly property real dBolts: .25     // … for this long
    readonly property real tSlide: .6      // door starts sliding while the wheel turns …
    readonly property real dSlide: .85     // … for this long

    signal opened()

    // ---- colours (Raster design system) ----------------------------------------------------
    readonly property color black: "#000000"
    readonly property color topline: "#262626"
    readonly property color topink: "#f2f2f2"
    readonly property color topmuted: "#8a8a8a"
    readonly property color topquiet: "#5a5a5a"
    readonly property color sig: "#d71921"

    readonly property var cBase: [0x26, 0x26, 0x26]
    readonly property var cLit: [0xf2, 0xf2, 0xf2]
    readonly property var cSig: [0xd7, 0x19, 0x21]

    /*! Colour a at share t over b. */
    function mix(a, b, t) {
        return Qt.rgba(Math.round(a[0] * t + b[0] * (1 - t)) / 255,
                       Math.round(a[1] * t + b[1] * (1 - t)) / 255,
                       Math.round(a[2] * t + b[2] * (1 - t)) / 255, 1);
    }
    function rgb(a) { return Qt.rgba(a[0] / 255, a[1] / 255, a[2] / 255, 1); }

    // Logical coordinates of a dot centre / of a grid line.
    function dotX(i) { return (i * step + 0.5) / dpr; }
    function dotY(j) { return (j * step + 0.5) / dpr; }
    function gridX(i) { return i * step / dpr; }
    function gridY(j) { return j * step / dpr; }

    // ---- state -----------------------------------------------------------------------------
    readonly property real tau: Math.PI * 2
    property real phi: 0                 // wheel angle, see wheelAngle()
    property real errStart: -1
    property real fpStart: -1
    property real doneStart: -1
    property bool animating: false

    function now() { return Date.now() / 1000; }
    function ez(x) { return x < .5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2; }

    // Wheel motion (radians, positive = clockwise). Typing does not move the wheel.
    // Both outcomes start the same: wind up a little to the left, then turn right.
    //  wrong:   the turn stops just past the start („jams“), red, then back to rest.
    //  correct: the turn goes on (half a revolution), bolts slide in, door slides right.
    readonly property real windUp: -.22    // anticipation to the left
    readonly property real jamAt: .14      // where a wrong turn gets stuck
    readonly property real tWind: .25
    readonly property real tJam: .45
    readonly property real tTurn: 1.45     // correct: wheel done, door gone
    /*! Red: the wheel is stuck (wrong password or finger). */
    property bool jammed: false

    function easeOut(x) { return 1 - Math.pow(1 - x, 3); }
    function easeIn(x) { return x * x * x; }

    function wheelAngle(e) {
        if (reducedMotion) return 0;
        if (doneStart >= 0) {
            const u = e - doneStart;
            if (u < tWind) return windUp * easeOut(u / tWind);
            return windUp + (Math.PI - windUp) * ez(Math.min(1, (u - tWind) / (tTurn - tWind)));
        }
        if (errStart >= 0) {
            const u = e - errStart;
            if (u < tWind) return windUp * easeOut(u / tWind);
            if (u < tJam) return windUp + (jamAt - windUp) * easeIn((u - tWind) / (tJam - tWind));
            if (u < tJam + .08) return jamAt - .03 * Math.sin(Math.PI * (u - tJam) / .08); // small knock back
            if (u < 1.0) return jamAt;
            if (u < 1.35) return jamAt * (1 - ez((u - 1.0) / .35));
            return 0;
        }
        return 0;
    }

    /*! Wrong password or finger: wind up, turn, jam red, back to rest (1.35 s). */
    function fail() {
        errStart = now();
        errorActive = true;
        jammed = reducedMotion;
        kick();
    }
    /*! Recognised finger: same as the password. */
    function fingerprintOpen() { open(); }
    /*! Correct: wind up, turn on, bolts in, door slides right, then opened(). */
    function open() {
        if (reducedMotion) { doneStart = now() - 10; boltsIn = 1; gear.requestPaint(); opened(); return; }
        doneStart = now();
        kick();
    }
    /*! Back to rest (for tests). */
    function reset() {
        errStart = -1; fpStart = -1; doneStart = -1; errorActive = false; jammed = false;
        boltsIn = 0; slide = 0; phi = 0; gear.requestPaint();
    }

    function kick() { animating = true; }


    function tick() {
        const e = now();
        let busy = false;

        // error: wind up, jam (red from the jam), back to rest
        if (errStart >= 0) {
            const u = e - errStart;
            if (!reducedMotion) jammed = u >= tJam && u < 1.15;
            if (u < 1.35) {
                busy = true;
            } else {
                errorActive = false;
                jammed = false;
                errStart = -1;
            }
        }

        // open: the turn goes on, bolts slide in while it passes the jam point, door slides along
        if (doneStart >= 0) {
            const u = e - doneStart;
            const b = Math.min(1, Math.max(0, (u - tBolts) / dBolts));
            if (b !== boltsIn) boltsIn = b;
            slide = ez(Math.min(1, Math.max(0, (u - tSlide) / dSlide)));
            if (u < tTurn) busy = true;
        }

        phi = wheelAngle(e);
        gear.requestPaint();

        if (doneStart >= 0 && !busy) {
            animating = false;
            opened();
            return;
        }
        if (!busy) animating = false;
    }

    FrameAnimation {
        running: frame.animating && frame.visible
        onTriggered: frame.tick()
    }

    // ---- behind the door ---------------------------------------------------------------------
    // The desktop itself cannot be shown while locked (KWin shows only the lock screen), so the
    // door reveals the desktop's paper grid (make_dots.py "paper": dots #c8c8c6 on #e0e0de, same
    // grid). Painted once, shown only while the door slides; after unlocking the real wallpaper
    // sits exactly there.
    property bool paperBehind: true
    readonly property color paper: "#e0e0de"
    readonly property color paperDot: "#c8c8c6"

    Rectangle {
        anchors.fill: parent
        color: frame.black
    }
    Canvas {
        id: paperGrid
        anchors.fill: parent
        visible: frame.paperBehind && frame.slide > 0
        renderStrategy: Canvas.Cooperative
        onVisibleChanged: if (visible && !painted) requestPaint()
        property bool painted: false
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = frame.paper;
            ctx.fillRect(0, 0, width, height);
            ctx.fillStyle = frame.paperDot;
            const r = frame.r0 / frame.dpr;
            for (let j = 0; j < frame.rows; j++) {
                ctx.beginPath();
                for (let i = 0; i < frame.cols; i++) {
                    const x = frame.dotX(i), y = frame.dotY(j);
                    ctx.moveTo(x + r, y);
                    ctx.arc(x, y, r, 0, frame.tau, false);
                    ctx.closePath();
                }
                ctx.fill();
            }
            painted = true;
        }
        onWidthChanged: painted = false
        onHeightChanged: painted = false
    }

    // Everything below belongs to the door and moves with doorOffset.
    Canvas {
        id: grid
        anchors.fill: parent
        transform: Translate { x: frame.doorOffset }
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = frame.black;              // the door is opaque
            ctx.fillRect(0, 0, width, height);
            ctx.fillStyle = frame.topline;
            const r = frame.r0 / frame.dpr;
            for (let j = 0; j < frame.rows; j++) {
                ctx.beginPath();
                for (let i = 0; i < frame.cols; i++) {
                    const x = frame.dotX(i), y = frame.dotY(j);
                    ctx.moveTo(x + r, y);
                    ctx.arc(x, y, r, 0, frame.tau, false);
                    ctx.closePath();
                }
                ctx.fill();
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections {
            target: frame
            function onDprChanged() { grid.requestPaint(); }
        }
    }

    // ---- door fittings: rivets along the edge, handle and bolts on the left ----------------
    // Rivets every 4 dots, one dot in from the edge. Handle: a 2-dot bar, 13 dots tall, with
    // mounting plates, 6 dots in from the left. Bolts: 5 × 2 dots at the left edge, 12 rows
    // above and below the gear centre; they slide into the door (to the right) when it opens.
    readonly property int handleCol: 6

    Canvas {
        id: fittingsCanvas
        anchors.fill: parent
        transform: Translate { x: frame.doorOffset }
        visible: frame.fittings
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const F = frame, dpr = F.dpr, step = F.step, LR = F.litRadius, r0 = F.r0;
            const dot = (i, j, color, r) => {
                if (i < 0 || j < 0 || i >= F.cols || j >= F.rows) return;
                ctx.fillStyle = color;
                ctx.beginPath();
                ctx.arc((i * step + .5) / dpr, (j * step + .5) / dpr, r / dpr, 0, F.tau);
                ctx.fill();
            };
            const busy = new Set();
            const mark = (i, j) => busy.add(i * 4096 + j);

            // handle
            const h = F.handleCol, hy0 = F.cy - 6, hy1 = F.cy + 6;
            const bar = F.rgb(F.cLit), plate = F.mix(F.cLit, F.cBase, .5);
            for (const py of [hy0 - 2, hy0 - 1, hy1 + 1, hy1 + 2]) {
                for (let i = h - 1; i <= h + 2; i++) { dot(i, py, plate, LR); mark(i, py); }
            }
            for (let j = hy0; j <= hy1; j++) {
                const end = j === hy0 || j === hy1;
                for (let i = h; i <= h + 1; i++) {
                    dot(i, j, end ? F.mix(F.cLit, F.cBase, .8) : bar, LR); mark(i, j);
                }
            }

            // bolts: 5 dots long, the in-part hides inside the door (dim), the out-part is lit
            const k = Math.round(F.boltsIn * 5);
            for (const by of [F.cy - 12, F.cy + 12]) {
                for (let j = by; j <= by + 1; j++) {
                    for (let i = 0; i < 5; i++) {
                        mark(i, j);
                        if (i >= k) dot(i, j, F.mix(F.cLit, F.cBase, .85), LR);
                    }
                }
            }

            // rivets
            const rivet = F.mix(F.cLit, F.cBase, .4);
            const last = { x: F.cols - 2, y: F.rows - 2 };
            for (let i = 1; i <= last.x; i += 4) {
                for (const j of [1, last.y]) if (!busy.has(i * 4096 + j)) dot(i, j, rivet, LR);
            }
            for (let j = 5; j < last.y; j += 4) {
                for (const i of [1, last.x]) if (!busy.has(i * 4096 + j)) dot(i, j, rivet, LR);
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections {
            target: frame
            function onDprChanged() { fittingsCanvas.requestPaint(); }
            function onBoltsInChanged() { fittingsCanvas.requestPaint(); }
            function onCyChanged() { fittingsCanvas.requestPaint(); }
        }
    }

    // ---- twinkle and snow ------------------------------------------------------------------
    readonly property bool ambientRunning: ambient && !reducedMotion && visible && !opening
    readonly property real t0: now()

    // Moving dot: a topink disc painted once; brightness by opacity (topink at opacity t over a
    // topline dot is exactly mix(lit, base, t)), size by scale. Moving it costs no repaint.
    component Dot: Canvas {
        readonly property real rMax: frame.r0 * 1.5      // device pixels, the largest moving dot
        readonly property int half: 4                    // canvas half size in device pixels
        visible: false
        transform: Translate { x: frame.doorOffset }
        width: 2 * half / frame.dpr
        height: 2 * half / frame.dpr
        transformOrigin: Item.TopLeft
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = frame.topink;
            ctx.beginPath();
            ctx.arc((half + .5) / frame.dpr, (half + .5) / frame.dpr, rMax / frame.dpr, 0, frame.tau);
            ctx.fill();
        }
        Connections {
            target: frame
            function onDprChanged() { requestPaint(); }
        }
    }

    Repeater {
        id: twinkle
        model: frame.ambientRunning ? 8 : 0
        delegate: Dot {}
    }
    Repeater {
        id: flakes
        model: frame.ambientRunning && frame.snow ? 28 : 0   // two dots per flake
        delegate: Dot {}
    }

    // Dot (i, j) at share t of topink, radius rDev device pixels.
    function placeDot(item, i, j, t, rDev) {
        const k = Math.round(rDev / item.rMax * 40) / 40;      // scale about the dot centre
        const c = item.half + .5;
        item.scale = k;
        item.x = (i * step + .5 - c * k) / dpr;
        item.y = (j * step + .5 - c * k) / dpr;
        item.opacity = Math.round(t * 100) / 100;
        item.visible = true;
    }

    function ambientTick() {
        const e = now() - t0, n = cols * rows;
        // twinkle (8 dots, period 4.5 s, up to 32 % towards topink, size up to 135 %)
        for (let j = 0; j < twinkle.count; j++) {
            const it = twinkle.itemAt(j);
            if (!it) continue;
            const q = e / 4.5 + j / 8, k = Math.floor(q), u = q - k;
            const h = (((k * 7919 + j * 104729 + j * j * 31) % n) + n) % n;
            const a = Math.pow(Math.sin(Math.PI * u), 2);
            if (a > .03) placeDot(it, h % cols, Math.floor(h / cols), a * .32, r0 * (1 + .35 * a));
            else it.visible = false;
        }
        // snow (14 flakes, 1.2–2.9 dots/s, 22–62 %)
        for (let j = 0; j < flakes.count / 2; j++) {
            const a1 = flakes.itemAt(2 * j), a2 = flakes.itemAt(2 * j + 1);
            if (!a1 || !a2) continue;
            const h = (j * 104729 + 7919) % 9973, sp = 1.2 + (h % 100) / 60, col = (h * 31) % cols;
            const y = ((e * sp + (h % rows)) % (rows + 6)) - 3, x = Math.round(col + Math.sin(e * .7 + j) * 1.2);
            const yy = Math.floor(y), f = y - yy, a = .22 + (h % 40) / 100, X = ((x % cols) + cols) % cols;
            if (yy >= 0 && yy < rows) placeDot(a1, X, yy, a * (1 - f * .5), r0 * 1.5);
            else a1.visible = false;
            if (yy + 1 >= 0 && yy + 1 < rows && f > .5) placeDot(a2, X, yy + 1, a * (f - .5), r0 * 1.2);
            else a2.visible = false;
        }
    }

    Timer {
        interval: 80
        repeat: true
        running: frame.ambientRunning
        onTriggered: frame.ambientTick()
    }

    // ---- gear as the wheel ---------------------------------------------------------------
    // Gear: N=6 teeth, R=15, tooth height 14 %, tooth width 50 %, rounding 60 %, hole 64 %.
    // In the hole: four spokes and the hub; everything turns with the wheel.
    readonly property int pad: radius + 4
    readonly property real ri: radius * .64

    Canvas {
        id: gear
        transform: Translate { x: frame.doorOffset }
        x: frame.gridX(frame.cx - frame.pad)
        y: frame.gridY(frame.cy - frame.pad)
        width: frame.gridX(2 * frame.pad + 1)
        height: frame.gridY(2 * frame.pad + 1)
        renderStrategy: Canvas.Cooperative

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const F = frame, N = 6, R = F.radius, TAU = F.tau;
            const th = R * .14, body = R - th, ri = F.ri, c0 = 1 - .5, sw = .02 + .6 * .48;
            const e = F.now(), LR = F.litRadius, r0 = F.r0;
            const er = F.jammed, sh = 0;
            const rot = F.phi;
            const cells = new Map();   // later set() wins, like the configurator
            const set = (x, y, color, r) => { cells.set(x * 4096 + y, [x, y, color, r]); };

            // gear ring with teeth
            for (let y = -R - 1; y <= R + 1; y++) {
                for (let x = -R - 1; x <= R + 1; x++) {
                    const d = Math.hypot(x, y), a = Math.atan2(y, x) - rot, t = (Math.cos(N * a) + 1) / 2;
                    const f = Math.min(1, Math.max(0, (t - (c0 - sw)) / (2 * sw))), sm = f * f * (3 - 2 * f);
                    const cov = Math.min(body + th * sm - d, d - ri) + .5;
                    if (cov <= 0) continue;
                    const c = Math.min(1, cov);
                    set(x + sh, y, c > .6 ? F.rgb(F.cLit) : F.mix(F.cLit, F.cBase, c), r0 + (LR - r0) * c);
                }
            }

            // spokes: four, one pointing up at rest (three looked like a car badge); coverage by distance
            const tc = er ? F.cSig : F.cLit;
            const sp = [...Array(4).keys()].map(k => rot - Math.PI / 2 + k * TAU / 4);
            const lim = Math.ceil(ri) + 1;
            for (let y = -lim; y <= lim; y++) {
                for (let x = -lim; x <= lim; x++) {
                    const d = Math.hypot(x, y);
                    if (d < 2 || d > ri + .6) continue;
                    let cov = 0;
                    for (const s of sp) {
                        const along = x * Math.cos(s) + y * Math.sin(s);
                        if (along <= 0) continue;
                        const perp = Math.abs(-x * Math.sin(s) + y * Math.cos(s));
                        cov = Math.max(cov, Math.min(1, 1.8 - perp));   // about 3 dots wide in every angle
                    }
                    if (cov <= 0) continue;
                    set(x + sh, y, cov > .6 ? F.rgb(tc) : F.mix(tc, F.cBase, cov), r0 + (LR - r0) * cov);
                }
            }
            // hub
            for (let y = -3; y <= 3; y++) {
                for (let x = -3; x <= 3; x++) {
                    const d = Math.hypot(x, y);
                    if (d <= 2.3) set(x + sh, y, d < 1.2 ? F.mix(tc, F.cBase, .55) : F.rgb(tc), LR * 1.05);
                }
            }

            const ox = F.pad, oy = F.pad, dpr = F.dpr, step = F.step;
            for (const [x, y, color, r] of cells.values()) {
                ctx.fillStyle = color;
                ctx.beginPath();
                ctx.arc(((x + ox) * step + .5) / dpr, ((y + oy) * step + .5) / dpr, r / dpr, 0, TAU);
                ctx.fill();
            }
        }

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
    Component.onCompleted: gear.requestPaint()
}
