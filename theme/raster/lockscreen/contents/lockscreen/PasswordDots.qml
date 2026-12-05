/*
    Raster lock screen: the password as lit grid dots. One 2×2 block per letter, one dot gap,
    centred, growing from the middle. Empty: a blinking 2×2 block at 35 % as the cursor.
    The newest block lights up a little larger for a moment.

    A full-width strip of three dot rows; it repaints only when something changes.

    SPDX-FileCopyrightText: 2026 Arnd Rath
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick

Canvas {
    id: dots

    required property Item frame
    property int row: 0           // top dot row of the blocks
    property int count: 0
    property real lastKey: 0      // time of the last added letter (frame.now())
    property bool awake: false
    property bool dimmed: false   // waiting for PAM
    property bool hidden: false

    property bool cursorOn: true
    readonly property real fresh: _fresh
    property real _fresh: 0

    x: 0
    y: frame.gridY(row - 1)
    width: frame.width
    height: frame.gridY(4)
    renderStrategy: Canvas.Cooperative

    onCountChanged: { updateFresh(); requestPaint(); }
    onLastKeyChanged: { updateFresh(); requestPaint(); }
    onAwakeChanged: { cursorOn = true; requestPaint(); }
    onDimmedChanged: requestPaint()
    onHiddenChanged: requestPaint()
    Connections {
        target: dots.frame
        function onJammedChanged() { dots.requestPaint(); }   // red while the wheel is stuck
    }
    onCursorOnChanged: requestPaint()
    onWidthChanged: requestPaint()
    Connections {
        target: dots.frame
        function onShakeOffsetChanged() { dots.requestPaint(); }
        function onErrorActiveChanged() { dots.requestPaint(); }
        function onColsChanged() { dots.requestPaint(); }
    }

    function updateFresh() {
        _fresh = frame.reducedMotion ? 0 : Math.max(0, 1 - (frame.now() - lastKey) * 4);
    }

    FrameAnimation {
        running: dots._fresh > 0 && dots.visible
        onTriggered: { dots.updateFresh(); dots.requestPaint(); }
    }

    Timer { // cursor blink, 1.6 Hz
        interval: 625
        repeat: true
        running: dots.awake && dots.count === 0 && !dots.frame.reducedMotion
        onTriggered: dots.cursorOn = !dots.cursorOn
        onRunningChanged: dots.cursorOn = true
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        if (hidden) return;
        const F = frame, dpr = F.dpr, step = F.step, LR = F.litRadius, sh = F.shakeOffset;
        const dot = (i, j, color, r) => {
            ctx.fillStyle = color;
            ctx.beginPath();
            ctx.arc((i * step + .5) / dpr, ((j + 1) * step + .5) / dpr, r / dpr, 0, F.tau);
            ctx.fill();
        };
        const len = count, bw = len ? len * 3 - 1 : 2, bx = Math.floor((F.cols - bw) / 2) + sh;
        if (!len) {
            if (awake && cursorOn) {
                const c = F.mix(F.cLit, F.cBase, .35);
                for (let a = 0; a < 2; a++) for (let b = 0; b < 2; b++) dot(bx + a, b, c, LR);
            }
            return;
        }
        const color = F.jammed ? F.rgb(F.cSig) : dimmed ? F.mix(F.cLit, F.cBase, .55) : F.rgb(F.cLit);
        for (let k = 0; k < len; k++) {
            const fr = k === len - 1 ? _fresh : 0;
            for (let a = 0; a < 2; a++) for (let b = 0; b < 2; b++) dot(bx + k * 3 + a, b, color, LR * (1 + fr * .35));
        }
    }
}
