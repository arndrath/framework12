# Raster · KWin

A KWin script and a KWin effect for the Raster desktop (Plasma 6.x, KWin 6.8, Wayland). They work together with the right side, a kitty panel started with `--instance-group=raster-right`.

| Folder | What |
| --- | --- |
| `raster/` | KWin script **Raster**: free windows make room for the right side, KRunner stays centred |
| `rasterslide/` | KWin effect **Raster Slide**: the side slides in and out, windows glide along |
| `kitty/` | fix for the edge line of the right side (`raster-edge.png` + generator) |
| `tools/` | `kwin-run.sh` (load a single script for tests), `cursor-probe.js` (Block 2 measurement) |
| `install.fish` | install / update / remove both packages for the current user |

```fish
fish install.fish            # install or update, switch both on
fish install.fish --remove   # switch off and uninstall
```

Installs to `~/.local/share/kwin/{scripts,effects}` and sets `rasterEnabled` / `rasterslideEnabled` in `kwinrc`. No sudo. Both also show up in *System Settings → Window Management* (script: *KWin Scripts*, effect: *Desktop Effects*).

## What it does

**1. Windows make room** (script). When the side opens, every normal window that reaches into the strip moves left until it ends flush with the side. It gets narrower only if it is wider than the free area. When the side closes, each window goes back to its old place and size. The script leaves these windows alone:

- maximised and quick-tiled windows: KWin already fits them into the area the side reserves
- windows that were dragged or resized by hand while the side was open: where you put them is their new place. If you drop one in the strip, it moves out again, because panels are never covered.
- windows that are maximised or full screen at the moment the side closes

Windows coming back from maximised or minimised are fitted too.

The side is recognised as a kitty surface in the dock layer that is flush with the right edge of its screen, at least 60 % of the screen high and at most 60 % wide. `--app-id` does not help here: it only sets the layer-shell namespace, and KWin still reports `kitty`. Hiding the side with `--toggle-visibility` destroys its window and showing it creates a new one, so the script reacts to `windowAdded` / `windowRemoved`.

**2. Smooth movement** (effect). This needs an effect: a script can only set the final geometry, which KWin applies at once. The effect slides the side in from the right edge and out again (220 ms). At the same time it animates every window that the script or KWin moves because of the side. Windows that change width, such as maximised windows, are morphed from the old size to the new one, the same way KWin's own maximise effect does it. Their right edge travels with the side, so no wallpaper gap opens. All durations go through `animationTime()`. With *Animation speed: Instant* (reduced motion) KWin returns 1 ms, and then nothing is animated.

**3. Edge line next to maximised windows.** The window was not covering the side: the side sits in the dock layer, above all normal windows. There were two separate problems:

- **The line was never drawn.** kitty 0.48 draws a background image with layout `clamped` once, at its own size. It does not stretch the edge pixels. The 2×1 `raster-line.png` therefore showed up as one grey dot in the top-left corner, next to every window, not only maximised ones. Fix: `kitty/raster-edge.png` is as large as the panel can get (1200×1920 physical px, portrait included), with a 1 px `#262626` line on the left and at the top, drawn with layout `tiled`.

  ```fish
  kitten @ set-background-image --layout tiled ~/.config/kitty/raster-edge.png
  ```

- **The side was 14 px wider than its zone.** `--columns=640px` gives a 654 px wide surface: kitty adds the padding to it. `--exclusive-zone=640` reserved only 640 px, so maximised windows reached 14 px under the side, and with them their scrollbars. Fix: `--columns=627px` gives exactly 640 px. Drop `--override-exclusive-zone --exclusive-zone=…`, because kitty then reserves its real width by itself.

  ```fish
  kitten panel --edge=right --columns=627px --layer=top --focus-policy=on-demand --single-instance --instance-group=raster-right --toggle-visibility fish ~/.config/kitty/raster-right.fish
  ```

  These two changes belong in `theme/raster/right-side/` (branch `raster-right`) once both branches are merged.

**4. KRunner centred** (script). KRunner positions itself in the middle of the free area, so with the side open it sat left of the screen's centre. The script moves it to the screen's centre, snapped to a physical pixel, right under the top bar (top of the maximise area). It does this every time KRunner opens or changes size, and it stays above the side.

**5. Cursor position for the rulers (Block 2, preparation only).** `workspace.cursorPosChanged` exists in KWin 6.8 and fires on every pointer move. `tools/cursor-probe.js` measures it:

- passing one position on via `callDBus` costs KWin about **0.02 ms** (1000 calls: 19 ms). At a touchpad's 100–125 Hz that is about 0.25 % of one core, so it is not an issue for KWin.
- the real event rate still has to be measured while moving the pointer: run the probe and move the mouse for 10 s.
- the open question is the receiving end. A plasmoid cannot own a D-Bus name from plain QML. Options for Block 2: a small C++ plugin for the ruler plasmoid that receives the position; a KWin effect that draws the cursor ticks over the ruler strips itself, so no IPC is needed and it runs in sync with the compositor; or a QML KWin script. Whichever is chosen, it should throttle to at most one update per frame.

## Testing

`tools/kwin-run.sh file.js name` loads a single script file. `console.warn()` goes to `journalctl --user`. The script has two config keys for testing (`kwinrc`, group `Script-raster`): `Debug=true` logs every step, and `OnlyClass=<window class>` limits the windows that make room to one class, so tests can use throw-away windows.

Tested on arndwork (KWin 6.8.3, 1536×960 logical at 125 %), with kitty test windows, test panels in their own instance group and the real side toggled:

- side open → windows in the strip move flush to it (882 px), a too-wide one gets narrower, others stay; side closed → all back to the exact old geometry
- slow-motion run (3 s): side and windows travel together; with the morph no gap opens next to a maximised window
- *Animation speed: Instant* → no animation at all (0 ms)
- KRunner with the side open: centre at 767.9 / 768 (half-pixel snap), y = 36, stays there while results grow; it sits above the side
- edge line with `tiled` image: 1 px `#262626` at the left and top edge, via config and via `kitten @`
- `--columns=627px` without zone override: surface 640 px, reserved 640 px

Not tested: dragging windows by hand (cannot be simulated), screen rotation, multiple screens.
