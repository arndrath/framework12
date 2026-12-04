// Raster: cursor probe (Block 2 preparation, not part of the script)
//
// Measures how often KWin reports the pointer position and what it costs to pass every position
// on over D-Bus, the way the two ruler plasmoids would get it.
//   tools/kwin-run.sh tools/cursor-probe.js cursor-probe-1   then move the mouse / touchpad for 10 s
//   journalctl --user -f | grep cursor-probe
// It sends to the bus name org.raster.Rulers, which nobody owns yet: the calls fail cheaply
// and are counted all the same.

const SECONDS = 10;
const FORWARD = true;          // false: only count, no D-Bus

let events = 0, maxPerSec = 0, inSec = 0, busyMs = 0, last = null;

workspace.cursorPosChanged.connect(() => {
    const t0 = Date.now();
    const p = workspace.cursorPos;
    events++; inSec++;
    if (FORWARD && (!last || last.x !== p.x || last.y !== p.y))
        callDBus("org.raster.Rulers", "/rulers", "org.raster.Rulers", "cursor", Math.round(p.x), Math.round(p.y));
    last = p;
    busyMs += Date.now() - t0;
});

const tick = new QTimer();
let left = SECONDS;
tick.interval = 1000;
tick.timeout.connect(() => {
    maxPerSec = Math.max(maxPerSec, inSec);
    console.warn("cursor-probe: " + inSec + " events/s");
    inSec = 0;
    if (--left === 0) {
        tick.stop();
        console.warn("cursor-probe: total " + events + " events in " + SECONDS + " s, peak " + maxPerSec
            + "/s, handler time " + busyMs + " ms (" + (events ? (busyMs / events).toFixed(3) : 0) + " ms/event)");
    }
});
tick.start();

// Synthetic load: 1000 forwards back to back.
const n = 1000, t0 = Date.now();
for (let i = 0; i < n; i++) callDBus("org.raster.Rulers", "/rulers", "org.raster.Rulers", "cursor", i, i);
console.warn("cursor-probe: " + n + " D-Bus forwards took " + (Date.now() - t0) + " ms");
