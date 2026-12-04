# Raster · rulers

Two rulers in the black frame (Block 2, design principle 10): top, right under the top bar, and left, next to the dock, below the top ruler. 14 px thick, opaque `#000`, part of the frame: the space is reserved, windows end flush with it and nothing covers it.

- zero = screen edge, logical px (125 % on the Framework 12)
- ticks on the paper edge, `#262626`: every 10 px 3 px, every 50 px 6 px, every 100 px 9 px
- numbers every 100 px, IBM Plex Mono 7 pt, `#5a5a5a`, next to the long tick, no unit (left ruler: reading upwards)
- pointer mark: 1 px line across the ruler, `#f2f2f2`, follows the pointer
- the 14×14 corner is empty
- right side open: the top ruler ends at the side
- hidden in tablet mode and while a full-screen window is up; follows rotation; only on eDP-1
- every line is snapped to one physical pixel

| File | What |
| --- | --- |
| `main.cpp`, `CMakeLists.txt` | `raster-rulers`, Qt 6 + LayerShellQt (builds with `qt6-qtbase-devel`, `layer-shell-qt-devel`) |
| `raster-rulers.desktop` | autostart entry (template) |
| `install.fish` | build, install, autostart, start; `--remove` |

## How it works

Each ruler is two layer-shell surfaces:

- **reserve**: bottom layer, exclusive zone 14 px, black. KWin arranges the top layer first (top bar, the kitty side), then the bottom layer, so the top ruler ends at the side and both sit below the top bar. Within a layer it goes by mapping order: the top reserve is mapped first and owns the corner.
- **face**: top layer, no zone, exactly over its reserve. It draws scale and mark above windows and their shadows (window shadows would darken anything in the bottom layer).

A layer-shell client does not learn where KWin put it or where the pointer is. The KWin script `raster` (`../kwin/`) tells it over D-Bus, keeps free windows out of the strips and owns the shortcut; see `../kwin/README.md`, point 5. Without the script the rulers still reserve their space, but the faces stay hidden and there is no mark.

Why not plasmoids: Plasma cannot stack two panels on one edge (a ruler panel would cover the top bar), and a QML-only plasmoid cannot receive the pointer position over D-Bus (a C++ plasmoid needs `libplasma-devel`).

## Install

```fish
fish ../kwin/install.fish     # KWin script (pointer, shortcut, full screen, windows)
fish install.fish             # build + install + start
```

What it writes:

| Path | What | Back |
| --- | --- | --- |
| `~/.local/share/raster/bin/raster-rulers` | the program | `fish install.fish --remove` |
| `~/.config/autostart/raster-rulers.desktop` | start at login | same |
| `~/.config/rasterrulersrc` | `[Rulers] Enabled=` (on/off survives a new login) | same |
| `~/.local/share/kwin/scripts/raster/` | KWin script (updated) | `fish ../kwin/install.fish --remove` (removes the side features too) |
| `~/.config/kglobalshortcutsrc`, group `[kwin]` | `RasterRulersToggle=Meta+R` | System Settings → Shortcuts → KWin → *Raster: Lineale ein/aus* |

## Use

- **Meta+R**: rulers on / off (stays after a new login)
- D-Bus: `gdbus call --session -d org.raster.Rulers -o /rulers -m org.raster.Rulers.toggle` (also `setEnabled true|false`, `enabled`, `visible`)
- remove completely: `fish install.fish --remove`, then `fish ../kwin/install.fish` (reinstalls the script; if you remove the script too, Meta+R stays listed in the shortcut settings until you delete it there)
- debug: `RASTER_RULERS_DEBUG=1 ~/.local/share/raster/bin/raster-rulers` after `pkill -x raster-rulers`; output in `journalctl --user`

## Tested

On arndwork (KWin 6.8.3, 1536×960 logical at 125 %, dock 36 px left, top bar 36 px):

- position: top ruler 36,36 · 1500×14, left ruler 36,50 · 14×910; maximise area 50,50 · 1486×910
- screenshot: ticks `#262626`, mark `#f2f2f2`, each exactly 1 device pixel, corner all black; ticks at the computed pixels
- side open → top ruler 860 px, ends at the side; closed → 1500 px again
- rotation to portrait and back → 924 / 1486 px and back
- on/off (D-Bus, same path as Meta+R) → zones go and come; a test window in the strip moved out (40,40 → 50,50) and back (→ 40,40); setting written
- full screen (test window) → faces hidden, back afterwards

Not tested: Meta+R pressed by hand, real pointer moves, dragging windows by hand, tablet mode (cannot be forced while running), a second screen.
