// Raster Minimize: KWin effect, replaces Squash / Magic Lamp
//
// The minimise button is an arrow to the left: minimised windows live in the left bar. So a
// minimised window slides out over the left screen edge, shrinking a little and fading, and an
// unminimised one comes back the same way. The bar is in the dock layer, above every window, so
// while it is open the window slides in under it.
//
// Durations go through animationTime(); with "Animation speed: Instant" nothing is animated.

"use strict";

const DURATION = 260;     // ms at normal animation speed
const SCALE = 0.6;        // size at the screen edge

function duration() { return animationTime(DURATION); }

function managed(w) {
    return w.normalWindow || w.dialog || w.utility;
}

// Size scales about the window's centre: this translation puts the shrunk window's right edge
// on the left edge of its screen.
function offset(w) {
    const g = w.geometry;
    const left = w.screen ? w.screen.geometry.x : 0;
    return { value1: left - g.x - g.width * (1 + SCALE) / 2, value2: 0 };
}

function animations(w, out) {
    const g = w.geometry;
    const full = { value1: g.width, value2: g.height };
    const small = { value1: g.width * SCALE, value2: g.height * SCALE };
    const home = { value1: 0, value2: 0 };
    const away = offset(w);
    return [
        { type: Effect.Size, from: out ? full : small, to: out ? small : full },
        { type: Effect.Translation, from: out ? home : away, to: out ? away : home },
        { type: Effect.Opacity, from: out ? 1 : 0, to: out ? 0 : 1 },
    ];
}

function slide(w, out) {
    if (effects.hasActiveFullScreenEffect || !managed(w)) return;
    const mine = out ? "minimizeAnimation" : "unminimizeAnimation";
    const other = out ? "unminimizeAnimation" : "minimizeAnimation";
    // turned round half-way: run the other one back from where it is
    if (w[other]) {
        if (redirect(w[other], Effect.Backward)) return;
        cancel(w[other]);
        delete w[other];
    }
    if (w[mine]) {
        if (redirect(w[mine], Effect.Forward)) return;
        cancel(w[mine]);
    }
    const d = duration();
    if (d <= 1) return;
    w[mine] = animate({
        window: w,
        curve: out ? QEasingCurve.InCubic : QEasingCurve.OutCubic,
        duration: d,
        keepAlive: false,
        animations: animations(w, out),
    });
}

function added(w) {
    w.minimizedChanged.connect(() => slide(w, w.minimized));
}

effects.windowAdded.connect(added);
for (const w of effects.stackingOrder) added(w);
