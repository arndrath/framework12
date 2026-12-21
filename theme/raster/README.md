# Raster 🚧 WIP

KDE Plasma theme for my Framework 12. Idea: **paper and frame** – content sits on off-white paper (`#f4f4f2`), tools live in a black frame. Red (`#d71921`) is the only signal colour, no accent colour.

## Files

| File | What |
| --- | --- |
| `Raster.colors` | KDE colour scheme |
| `wallpaper/` | Dot-grid wallpaper package (16 px spacing, 2.5 px dots, `#c8c8c6` on grey paper `#e0e0de`, grid from the paper's corner, the rulers' 0, so it lines up with them) + generator script (`paper` / `frame` mode) |
| `kitty/raster.conf`, `kitty/tab_bar.py` | Kitty: Glass TTY, frame colours, grey ANSI palette with red as the only signal; tabs as plain words on a fine line, active one white |
| `darkly/` | Application style: Darkly settings (corners 0, tabs as words with a line), see `darkly/README.md` |
| `micro/` | micro editor settings + Raster colour scheme |
| `right-side/` | Kitty panel on the right edge with tabs Terminal / Notizen |
| `plasmoids/org.arndrath.rastersearch/` | Panel widget: quiet search field that opens KRunner |
| `plasma-style/` | Plasma Style overlay (metadata, colours, shadowless `panel-background`) on top of a copy of KDE's Breeze Plasma Style |
| `kwin/` | KWin script + effects: windows make room for the right side and the left bar, which slide in and out; minimised windows slide out to the left (see `kwin/README.md`) |
| `decoration/` | Window decoration (Aurorae): paper title bar, minimise = arrow to the left, maximise / restore = corners out / in (see `decoration/README.md`) |
| `rulers/` | Rulers on the desk in the windows' tone (canvas `#f4f4f2` ground, ticks like the grid dots), top and left, with a pointer mark (see `rulers/README.md`) |
| `left/` | Left bar: tools, running programs, live previews; panel icon, Meta+Backspace, top left corner (see `left/README.md`) |
| `topbar/` | Top bar: program icons on the left, CPU / RAM / battery on the right, tidy tray (see `topbar/README.md`) |
| `frame/` | `RasterFrame.qml`: dot grid on black, gear as vault door with dial, twinkle, snow – shared by lock screen and login |
| `lockscreen/` | Lock screen „vault door“ (see `lockscreen/README.md`) |
| `login/` | Login screen background: the door without the wheel, as a wallpaper plugin for the Plasma Login Manager (see `login/README.md`) |

## Install (colour scheme)

```fish
mkdir -p ~/.local/share/color-schemes
cp Raster.colors ~/.local/share/color-schemes/
```

Then **System Settings → Colors & Themes → Colors → Raster → Apply**, and set **Accent color → From color scheme**.

Remove: pick another scheme, then `rm ~/.local/share/color-schemes/Raster.colors`.

## Install (Plasma Style)

```fish
cp -r /usr/share/plasma/desktoptheme/default ~/.local/share/plasma/desktoptheme/Raster
cp plasma-style/metadata.json plasma-style/colors ~/.local/share/plasma/desktoptheme/Raster/
for v in widgets solid/widgets translucent/widgets opaque/widgets
    gzip -9 -n -c plasma-style/$v/panel-background.svg > ~/.local/share/plasma/desktoptheme/Raster/$v/panel-background.svgz
end
systemctl --user restart plasma-plasmashell
```

Then **System Settings → Colors & Themes → Plasma Style → Raster**. Remove: pick another style, `rm -r ~/.local/share/plasma/desktoptheme/Raster`.

The SVGs come from KDE's Breeze Plasma Style (LGPL); only the metadata, colours and `panel-background` are stored here. `panel-background` is black with square corners and has no `shadow-*` elements, so the top bar casts no shadow on the ruler. It sits in every variant folder, so Plasma never falls back to Breeze's copy.

Back to Breeze's panel: `for v in widgets solid/widgets translucent/widgets opaque/widgets; cp /usr/share/plasma/desktoptheme/default/$v/panel-background.svgz ~/.local/share/plasma/desktoptheme/Raster/$v/; end; systemctl --user restart plasma-plasmashell`

## Install (wallpaper)

```fish
cp -r wallpaper/Raster ~/.local/share/wallpapers/
```

Then right-click the desktop → **Desktop and Wallpaper → Raster**, positioning **Scaled and Cropped**. Images are rendered for 1920×1200 at 125 % scaling (landscape + portrait). Other screens: `python3 wallpaper/tools/make_dots.py WIDTH HEIGHT SCALE out.png [paper|frame]` (`frame`: `#262626` dots on black, for boot / login / lock screen later). Optional last two arguments: the paper's corner in logical px (default `16 52`: left ruler; top bar 36 + top ruler 16). The grid starts there, at the rulers' 0 (a dot every 20 device px at 125 %), so it lies on every second tick of the rulers, also with the left bar open.

## Fonts

- [IBM Plex](https://github.com/IBM/plex) Sans / Mono – SIL Open Font License
- [Glass TTY VT220](https://github.com/svofski/glasstty) by Viacheslav Slavinsky – Unlicense / public domain (window titles, terminal)
