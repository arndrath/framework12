/*
    Raster frame: dot grid on black, the gear as a vault door with a dial, twinkle, snow.
    Shared by the lock screen (../lockscreen) and the login wallpaper (../login).

    Everything is counted in device pixels and grid dots, like make_dots.py "frame" and the
    rulers: dot i sits on device pixel i * step from the screen edge (centre i * step + 0.5),
    step = 16 * devicePixelRatio (20 at 125 %), dot diameter 2.5 * devicePixelRatio.

    Drawing: the grid is painted once (again only on resize). The gear is a small Canvas that
    repaints only while something moves (FrameAnimation stops when the dial has settled).
    Twinkle and snow are 22 small items moved by a 12.5 Hz timer, off when motion is reduced.

    SPDX-FileCopyrightText: 2026 Arnd Rath
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick
import QtQuick.Window

Item {
    id: frame

    // ---- inputs ----------------------------------------------------------------------------
    /*! Letters typed: turns the dial, alternating left/right. */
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
    /*! Error shake: horizontal offset in dots (also for the password blocks). */
    property int shakeOffset: 0
    /*! Red phase of an error (0.45 s). */
    property bool errorActive: false
    /*! Opening: the gear turns half a revolution. */
    readonly property bool opening: doneStart >= 0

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
    property real phi: -Math.PI / 2      // dial angle, follows dialTarget
    property real errStart: -1
    property real fpStart: -1
    property real doneStart: -1
    property bool animating: false

    function now() { return Date.now() / 1000; }
    function ez(x) { return x < .5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2; }

    function dialTarget() {
        let t = -Math.PI / 2;
        for (let k = 0; k < dialCount; k++) {
            t += (k % 2 ? -1 : 1) * (.55 + .22 * (k % 3));
        }
        if (fpStart >= 0) {
            t += ez(Math.min(1, (now() - fpStart) / .6)) * tau;
        }
        return t;
    }

    /*! Wrong password or finger: red, shake 0.45 s. */
    function fail() {
        errStart = now();
        errorActive = true;
        kick();
    }
    /*! Recognised finger: one turn of the dial (0.6 s), then open. */
    function fingerprintOpen() {
        if (reducedMotion) { open(); return; }
        fpStart = now();
        kick();
    }
    /*! Correct: the gear turns half a revolution (1.1 s), then opened(). */
    function open() {
        if (reducedMotion) { doneStart = now() - 10; gear.requestPaint(); opened(); return; }
        doneStart = now();
        kick();
    }
    /*! Back to rest (e.g. after a failed unlock that already opened? never; for tests). */
    function reset() {
        errStart = -1; fpStart = -1; doneStart = -1; errorActive = false; shakeOffset = 0;
        phi = dialTarget(); gear.requestPaint();
    }

    function kick() { animating = true; }

    onDialCountChanged: { if (reducedMotion) { phi = dialTarget(); gear.requestPaint(); } else kick(); }
    onReducedMotionChanged: { phi = dialTarget(); gear.requestPaint(); }

    property real lastTick: 0
    function tick() {
        const e = now();
        const dt = lastTick > 0 ? Math.min(.1, e - lastTick) : 1 / 60;
        lastTick = e;
        let busy = false;

        // error
        if (errStart >= 0) {
            const u = e - errStart;
            if (u < .45) {
                shakeOffset = reducedMotion ? 0 : Math.round(Math.sin(u * 44) * 1.4);
                busy = true;
            } else {
                shakeOffset = 0;
                errorActive = false;
                errStart = -1;
            }
        }

        // fingerprint turn, then open
        if (fpStart >= 0) {
            if (e - fpStart < .6) {
                busy = true;
            } else if (doneStart < 0) {
                doneStart = e;
            }
        }

        // dial follows its target (0.18 per frame at 60 Hz)
        const tgt = dialTarget();
        if (reducedMotion) {
            phi = tgt;
        } else {
            phi += (tgt - phi) * (1 - Math.pow(1 - .18, dt * 60));
            if (Math.abs(tgt - phi) > .002) busy = true; else phi = tgt;
        }

        // open
        if (doneStart >= 0) {
            if (e - doneStart < 1.1) {
                busy = true;
            } else if (animating) {
                gear.requestPaint();
                animating = false;
                lastTick = 0;
                opened();
                return;
            }
        }

        gear.requestPaint();
        if (!busy) {
            animating = false;
            lastTick = 0;
        }
    }

    FrameAnimation {
        running: frame.animating && frame.visible
        onTriggered: frame.tick()
    }

    // ---- background ------------------------------------------------------------------------
    Rectangle {
        anchors.fill: parent
        color: frame.black
    }

    Canvas {
        id: grid
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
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

    // ---- twinkle and snow ------------------------------------------------------------------
    readonly property bool ambientRunning: ambient && !reducedMotion && visible
    readonly property real t0: now()

    // Moving dot: a topink disc painted once; brightness by opacity (topink at opacity t over a
    // topline dot is exactly mix(lit, base, t)), size by scale. Moving it costs no repaint.
    component Dot: Canvas {
        readonly property real rMax: frame.r0 * 1.5      // device pixels, the largest moving dot
        readonly property int half: 4                    // canvas half size in device pixels
        visible: false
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

    // ---- gear, dial ------------------------------------------------------------------------
    // Gear: N=6 teeth, R=15, tooth height 14 %, tooth width 50 %, rounding 60 %, hole 64 %.
    readonly property int pad: radius + 4
    readonly property real ri: radius * .64

    Canvas {
        id: gear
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
            const er = F.errorActive, sh = F.shakeOffset;
            const rot = F.doneStart >= 0 ? F.ez(Math.min(1, (e - F.doneStart) / 1.1)) * TAU / N * 3 : 0;
            const cells = new Map();   // later set() wins, like the configurator
            const set = (x, y, color, r) => { cells.set(x * 4096 + y, [x, y, color, r]); };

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

            const p = F.phi + rot, rt = Math.max(4, ri - 1.7), tc = er ? F.cSig : F.cLit;
            for (let k = 0; k < 24; k++) {          // 24 marks, every 6th bright and big
                const a = p + k / 24 * TAU, maj = k % 6 === 0;
                set(Math.round(Math.cos(a) * rt) + sh, Math.round(Math.sin(a) * rt),
                    maj ? F.rgb(tc) : F.mix(tc, F.cBase, .62), maj ? r0 * 1.8 : LR);
            }
            for (let y = -2; y <= 2; y++) {          // knob
                for (let x = -2; x <= 2; x++) {
                    const d = Math.hypot(x, y);
                    if (d <= 2.3) set(x + sh, y, d < 1.2 ? F.mix(tc, F.cBase, .55) : F.rgb(tc), LR * .95);
                }
            }
            for (let t = 3; t <= rt - 1.5; t += .5) { // pointer
                set(Math.round(Math.cos(p) * t) + sh, Math.round(Math.sin(p) * t), F.rgb(tc), LR);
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

    Component.onCompleted: { phi = dialTarget(); gear.requestPaint(); }
}
