# Raster · rulers

Two rulers on the desk (Block 2, design principle 10; until 6 Dec 2026 they were black, part of the frame): top, right under the top bar, and left, at the left edge (or at the left bar's edge while it is open). Since Block 4 (point 12) this program draws **only the top ruler**; the left ruler and the corner top left are drawn by the left bar `raster-left` (`../left/`) in its own surface, so the ruler is fixed to the bar. Both look the same. 16 px thick (20 device px at 125 %, one dot step), opaque canvas `#f4f4f2` like the windows (until 7 Dec 2026 desk `#e0e0de`), so a window flush with it shows no edge and the ruler stands off the desk; part of the work surface: the space is reserved, windows end flush with it and nothing covers it.

- the scale counts **device pixels** from the **paper's corner** (0 = right of the left ruler, under the top ruler; 1920 × 1200 on the Framework 12 at 125 %), like arndrath.com and the wallpaper grid: a dot every 20 device px sits on every second tick and on every hundred mark. The 0 moves with the left bar; the bar's width is a whole number of grid steps (16 logical px), so the ticks stay on the dots
- ticks on the paper edge, deskdot `#c8c8c6` (the tone of the wallpaper dots): a line at 0, every 10 device px 3 px long, every 50 6 px, every 100 9 px (lengths, thickness and font in logical px)
- numbers every 100 device px, IBM Plex Mono 7 pt, muted `#666666`, next to the long tick, no unit (left ruler: reading upwards)
- pointer mark: one device pixel wide line across the ruler, muted `#666666` (not black), on the device pixel under the pointer
- the 16×16 corner is empty and belongs to `raster-left`; the top ruler's scale starts right of it
- left bar open: the top ruler runs on under the bar from the bar's left edge (no gap while it slides); its scale starts right of the left ruler at the bar's edge
- **Meta+R** switches both rulers: this program keeps the switch (`~/.config/rasterrulersrc`), the KWin script passes the new state to `raster-left`
- right side open: the top ruler stays in the background and runs on to the screen edge; the side slides in over it and covers it (the KWin script keeps the side above the ruler). Ending it at the side would let the paper show through while the side is still sliding in.
- hidden in tablet mode and while a full-screen window is up; follows rotation; only on eDP-1
- both surfaces have the window type `dock` (layer-shell namespace): the effect `rasterslide` slides the ruler up under the bar when it goes and down from under it when it comes; KWin's own open/close animations leave it alone. For tests: `busctl --user call org.raster.Rulers /rulers org.raster.Rulers tabletTest b true`
- every line is snapped to one physical pixel

| File | What |
| --- | --- |
| `main.cpp`, `CMakeLists.txt` | `raster-rulers`, Qt 6 + LayerShellQt (builds with `qt6-qtbase-devel`, `layer-shell-qt-devel`) |
| `raster-rulers.desktop` | autostart entry (template) |
| `install.fish` | build, install, autostart, start; `--rebuild`, `--stop`, `--restart`, `--remove` |

## How it works

The top ruler is two layer-shell surfaces:

- **reserve**: bottom layer, exclusive zone 16 px, canvas. KWin arranges the top layer first (top bar, the kitty side, `raster-left` with the left ruler and the corner), then the bottom layer, so the reserve sits below the top bar, right of `raster-left`, and ends at the side.
- **face**: top layer, no zone, over its reserve (the top face runs on to the screen edge, under the side). It draws scale and mark above windows and their shadows (window shadows would darken anything in the bottom layer).

A layer-shell client does not learn where KWin put it or where the pointer is. The KWin script `raster` (`../kwin/`) tells it over D-Bus, keeps free windows out of the strips and owns the shortcut; see `../kwin/README.md`, point 5. Without the script the rulers still reserve their space, but the faces stay hidden and there is no mark.

Why not plasmoids: Plasma cannot stack two panels on one edge (a ruler panel would cover the top bar), and a QML-only plasmoid cannot receive the pointer position over D-Bus (a C++ plasmoid needs `libplasma-devel`).

## Build requirements

Fedora packages (sudo, once):

```fish
sudo dnf install cmake gcc-c++ qt6-qtbase-devel layer-shell-qt-devel
```

`qt6-qtbase-devel` brings Qt Gui and Qt DBus, `layer-shell-qt-devel` the LayerShellQt headers and CMake config. Nothing from Plasma or KWin is needed to build. The binary is built locally and never committed (`build/` is in `.gitignore`).

## Install

```fish
fish ../kwin/install.fish     # KWin script (pointer, shortcut, full screen, windows)
fish install.fish             # build + install + autostart + start
```

What it writes:

| Path | What | Back |
| --- | --- | --- |
| `~/.local/share/raster/bin/raster-rulers` | the program | `fish install.fish --remove` |
| `~/.config/autostart/raster-rulers.desktop` | start at login | same |
| `~/.config/rasterrulersrc` | `[Rulers] Enabled=` (on/off survives a new login) | same |
| `~/.local/share/kwin/scripts/raster/` | KWin script (updated) | `fish ../kwin/install.fish --remove` (removes the side features too) |
| `~/.config/kglobalshortcutsrc`, group `[kwin]` | `RasterRulersToggle=Meta+R` | System Settings → Shortcuts → KWin → *Raster: Toggle Rulers* |

## Commands

| Command | What |
| --- | --- |
| **Meta+R** | rulers on / off (stays after a new login) |
| `fish install.fish --stop` | stop the program (for tests; it comes back at the next login) |
| `fish install.fish --restart` | stop and start the installed program again, no build |
| `fish install.fish --rebuild` | clean build, install, restart (after a Qt / Plasma update) |
| `fish install.fish --remove` | remove completely: stop, delete program, autostart entry and setting |

D-Bus, same as Meta+R: `gdbus call --session -d org.raster.Rulers -o /rulers -m org.raster.Rulers.toggle` (also `setEnabled true|false`, `enabled`, `visible`).

**Removing completely** also means the KWin script part: `--remove` takes the program away; the script's ruler code then only calls a D-Bus name nobody owns (cheap, harmless). To get rid of it too, install the script from a commit before the rulers (`fish ../kwin/install.fish`) or remove the script with `fish ../kwin/install.fish --remove` (that also ends the side features), and delete *Raster: Toggle Rulers* in the shortcut settings.

## After a Qt update: it does not start any more

`raster-rulers` links against Qt and LayerShellQt. Fedora usually updates them together, but after a larger Qt update (e.g. 6.11 → 6.12) the old binary can fail to start or show no rulers.

1. Look for the reason: `~/.local/share/raster/bin/raster-rulers` in a terminal (errors such as `version Qt_6.11 not found`, `undefined symbol`, `Failed to load shell integration layer-shell`), or `journalctl --user -b | grep raster-rulers`.
2. Make sure the -devel packages match the new Qt: `sudo dnf upgrade cmake gcc-c++ qt6-qtbase-devel layer-shell-qt-devel` (they must be the same version as `qt6-qtbase` and `layer-shell-qt`, check with `rpm -q qt6-qtbase qt6-qtbase-devel layer-shell-qt layer-shell-qt-devel`).
3. Rebuild from a clean folder and restart: `fish install.fish --rebuild`.

For debugging: `fish install.fish --stop`, then `RASTER_RULERS_DEBUG=1 ~/.local/share/raster/bin/raster-rulers` (logs placement and state; stop with Ctrl+C), then `fish install.fish --restart`.

## Tested

On arndwork (KWin 6.8.3, 1536×960 logical at 125 %, dock 36 px left, top bar 36 px):

- position (Block 2, with a left ruler of its own then): top ruler 36,36 · 1500×14, left ruler 36,50 · 14×910; maximise area 50,50 · 1486×910
- screenshot: ticks `#c8c8c6`, mark `#666666`, each exactly 1 device pixel, corner all canvas `#f4f4f2`; ticks at the computed pixels
- side open → top reserve 860 px (old 640 px side), ends at the side; top face stays 1500 px, under the side; side stays on top even after the faces are shown again (rebuild with the side open)
- rotation to portrait and back → 924 / 1486 px and back
- on/off (D-Bus, same path as Meta+R) → zones go and come; a test window in the strip moved out (40,40 → 50,50) and back (→ 40,40); setting written
- full screen (test window) → faces hidden, back afterwards

Not tested: Meta+R pressed by hand, real pointer moves, dragging windows by hand, tablet mode (cannot be forced while running), a second screen.
