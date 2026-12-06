# Raster · left bar

The left bar of the Raster desktop (Block 4, PR A): tools and running programs, in the black frame on the left edge, below the top bar. Open, it reserves its width and free windows make room; closed, it is gone completely (no strip, no zone), like the sidebar in Claude.

- 280 px wide (start value, `[Bar] Width=` in `~/.config/rasterleftrc`), black, a fine `#262626` line at its right edge
- at the top, without a label (like the top entries in Claude's sidebar): Files, Internet, Mail, Passwords, each with its program icon from the icon theme (YAMIS, read from the program's desktop file, drawn in the entry's text colour). A click switches to the program if it runs, otherwise starts it. Hint on hover: *switch* / *start*
- **Windows** (label in IBM Plex Mono capitals, topmuted): every window (KDE's task model), title in Glass TTY, shortened in the middle so the end stays. Solid line on the left = active, dotted = minimised. The active line is one line for the whole list: when another window becomes active it glides there (same duration as Kirigami's long animations, OutCubic; it jumps with *Animation speed: Instant*, and appears in place when no window was active). Click: activate (or minimise if it is already active), middle click: close. Hint on hover: the program's name
- **Live preview** of a window when the pointer rests on its entry (0.4 s), inside the bar, nothing floats. Previews exist only while the bar is open: closing it ends every PipeWire stream
- slides in and out with the windows (effect `rasterslide`); no animation with *Animation speed: Instant*. Toggled again while it is still sliding, it turns round where it is and glides on to the new end, with the windows and the left ruler (see `../kwin/README.md`, point 2)
- **left ruler** (point 12): drawn by `raster-left` itself, in the same surface as the bar, so it is fixed to it. Closed, the surface is only 14 px wide: the ruler at the screen edge with the corner top left; open, it is bar + ruler at the bar's right edge, and the zone is their width. Same scale, colours and device pixels as the top ruler (`ruler.h`); the pointer mark comes from the KWin script, like for `raster-rulers`. Meta+R switches it with the top ruler; then closed = no surface. In tablet mode it goes with the bar
- **top left screen corner** (points 14, 18): the panel icon follows the pointer as it nears the corner (within 120 px to open; to close only within 40 px, so the pointer on the first entries does not start it): the sidebar's edge in the icon wanders from the frame's left side (not to be seen) to its place, the strip filled behind it; in the last 2 px before the corner the icon is full and the bar opens. Open, the other way round, and there it closes. After a toggle the approach starts again from where the pointer turns back (the farthest it has been since, at most the reach): going away the icon stays as it is, coming back it fills evenly from there to the corner, without a jump. Toggling again needs the pointer to have been at least 8 px away. Reduced motion (*Animation speed: Instant*): only the two end states. The panel has a margin (7 px left, 4 px top; the icon's item starts at 7,4 logical = 8.75,5 device px), where the icon gets no pointer; so the KWin script reports the pointer near the corner to raster-left (`corner(x, y)`), which toggles the bar and publishes `approach` (0..1, with PropertiesChanged) for the icon. No KWin screen edge, no glow. Not while a window is dragged or resized or a full-screen window is up, not in tablet mode.
- only on eDP-1, hidden in tablet mode
- texts in English, German as a translation (`po/de/`), following *System Settings → Region & Language* (KI18n, gettext)

Toggle, all four the same D-Bus call (`toggle` on `org.raster.Left`):

| Way | What |
| --- | --- |
| panel icon | left in the top bar, in place of the application launcher, with the account's name (Glass TTY 10 pt like the clock, topink) next to it. The usual sidebar icon without an arrow: a frame with a line near its left side; closed = the frame alone (the line lies on its left side), open = line at its place and the strip left of it filled; in between while the pointer nears the screen corner. 1 device px strokes like the clock's font; topmuted at rest, topink on hover |
| top left corner | the pointer pushed into the screen corner (KWin screen edge) |
| **Meta+Backspace** | KWin script shortcut *Raster: Toggle Left Sidebar* (KWin's *Window Restore* gives up this key, see below) |
| **3 fingers right** | InputActions gesture (needs a new login after installing) |

```fish
busctl --user call org.raster.Left /left org.raster.Left toggle      # same by hand
busctl --user call org.raster.Left /left org.raster.Left setOpen b true
busctl --user get-property org.raster.Left /left org.raster.Left open
```

| File | What |
| --- | --- |
| `main.cpp`, `ruler.h`, `qml/Main.qml`, `qml/Bar.qml`, `CMakeLists.txt`, `raster-left.qrc` | `raster-left`, Qt 6 Quick + LayerShellQt |
| `raster-left.desktop` | app id, autostart (template) and `X-KDE-Wayland-Interfaces` |
| `org.raster.Left.service` | D-Bus activation: the first toggle starts the program (template) |
| `plasmoid/org.arndrath.rasterleft/` | panel icon and name |
| `po/de/*.po` | German translations of the bar (`raster-left`) and the panel icon (`plasma_applet_org.arndrath.rasterleft`); `install.fish` builds them with `msgfmt` |
| `install.fish` | build, install, wire up; `--rebuild`, `--stop`, `--restart`, `--remove` |

## How it works

`raster-left` is a small Qt program with one layer-shell surface (top layer, which is KWin's dock layer, like the kitty side): anchored left, top and bottom, exclusive zone = width. KWin places it below the top bar and right of the dock. Closing hides the window, which destroys the surface; opening shows it again. KWin sees a window come and go, the same as with the right side:

- the KWin script `raster` (`../kwin/`) moves free windows out of its strip and back, and owns the shortcut
- the effect `rasterslide` slides it in and out and lets the windows glide along. Opening and closing each make the surface anew (ruler alone ↔ bar + ruler); the effect tells them apart by width. The wide one slides so that its ruler starts or ends exactly at the narrow one's place; the narrow one vanishes at once when the bar opens and stays hidden while the bar slides out. Rulers on or off while the bar is open: the surface changes width in place, no slide
- the script tells `raster-rulers` where `raster-left` ends (its corner ends there) and reports the top ruler from `raster-left`'s left edge, so it runs on under the bar; it tells `raster-left` where KWin put it (`surfaceGeometry`, the ruler counts from the screen top), the pointer (`cursor`), full screen (`fullScreen`, the ruler is then plain black) and Meta+R (`setRulers`)

Window list and previews come from the same QML modules as Plasma's task manager: `org.kde.taskmanager` (`TasksModel` over `org_kde_plasma_window_management`, `ScreencastingRequest` over `zkde_screencast_unstable_v1`) and `org.kde.pipewire` (`PipeWireSourceItem`, DMA-BUF). KWin 6.8.4 does not restrict these interfaces for ordinary programs (test in Block 4, step 0); the desktop file still asks for exactly these two with `X-KDE-Wayland-Interfaces`, in case KWin checks them again later. Nothing else (no `fake_input`, no `keystate`).

The panel icon reads the property `open` with `org.kde.plasma.workspace.dbus` and follows `PropertiesChanged`: no polling. A click runs `busctl`, like *Raster Search*.

Why not a plasmoid in a left panel: a Plasma panel cannot vanish completely without jumping (auto-hide leaves an edge to reveal it and does not reserve space while shown), and the left ruler would have to stack next to it. A layer-shell surface can do both.

## Build requirements

Fedora packages (sudo, once):

```fish
sudo dnf install cmake gcc-c++ qt6-qtbase-devel qt6-qtdeclarative-devel layer-shell-qt-devel kf6-ki18n-devel gettext
```

At run time it uses the QML modules of Plasma (`org.kde.taskmanager`, `org.kde.pipewire`, Kirigami), which a Plasma desktop already has. Nothing from GNOME. The binary is built locally and never committed (`build/` is in `.gitignore`).

## Install

```fish
fish install.fish
```

This also runs `../kwin/install.fish` (script and effect). Install the rulers before, if you want them (`fish ../rulers/install.fish`); the bar works without them.

What it writes:

| Path / place | What | Back |
| --- | --- | --- |
| `~/.local/share/raster/bin/raster-left` | the program | `fish install.fish --remove` |
| `~/.local/share/applications/raster-left.desktop` | app id, Wayland interfaces | same |
| `~/.config/autostart/raster-left.desktop` | start at login (closed) | same |
| `~/.local/share/dbus-1/services/org.raster.Left.service` | start on the first toggle | same |
| `~/.local/share/plasma/plasmoids/org.arndrath.rasterleft/` | panel icon | same |
| top panel (`~/.config/plasma-org.kde.plasma.desktop-appletsrc`) | icon in front, application launcher removed | same (adds the launcher back in front); backup `…appletsrc.bak-raster-left` |
| kglobalaccel (`~/.config/kglobalshortcutsrc`) | Meta+Backspace: *Raster: Toggle Left Sidebar*; KWin *Window Restore*: no key | same (Meta+Backspace back to *Window Restore*); backup `kglobalshortcutsrc.bak-raster-left` |
| `~/.config/inputactions/config.yaml` | block `# raster-left begin … end`: 3 fingers right | same (deletes the block), new login; backup `config.yaml.bak-raster-left` |
| `~/.config/rasterleftrc` | optional settings, see below | same |
| `~/.local/share/locale/de/LC_MESSAGES/{raster-left,plasma_applet_org.arndrath.rasterleft}.mo` | translations | same |
| `~/.local/share/kwin/…` | KWin script and effect (updated) | see `../kwin/README.md` |

Backups are made once, before the first change, and never overwritten.

## Commands

| Command | What |
| --- | --- |
| `fish install.fish --stop` | stop the program (it comes back on the next toggle or login) |
| `fish install.fish --restart` | stop and start the installed program again, no build |
| `fish install.fish --rebuild` | clean build, install, restart (after a Qt / Plasma update) |
| `fish install.fish --remove` | remove everything above except the KWin script; log out and in for the gesture |

## Settings

`~/.config/rasterleftrc` (optional, read at start; `fish install.fish --restart` after a change):

```ini
[Bar]
Width=280

[Tools]
List=Files=org.kde.dolphin, Internet=org.mozilla.firefox, Mail=net.thunderbird.Thunderbird, Passwords=proton-pass
```

A tool is `Label=desktop file id` (the file name in `/usr/share/applications` without `.desktop`). Without `[Tools]` the labels are translated; labels written here are shown as they are.

## Debugging

`fish install.fish --stop`, then `RASTER_LEFT_DEBUG=1 QT_FORCE_STDERR_LOGGING=1 ~/.local/share/raster/bin/raster-left --open` (`--open`: start open). `RASTER_LEFT_PREVIEW_TEST=1` shows the live preview of every window at once (for load tests). Then `fish install.fish --restart`.

After a larger Qt update the binary may not start (`version Qt_6.x not found`): update the -devel packages to the same version as Qt and run `fish install.fish --rebuild`, as for the rulers.

## Tested

On arndwork (KWin 6.8.4, 1536×960 logical at 125 %, dock 36 px left, top bar 36 px, rulers on):

- open: bar 36,36 · 280×924, left ruler 316,50 · 14×910, top ruler reserve from 316, top face still from 36 (runs on under the bar), corner empty, scale from 330; maximised Firefox narrower, then back
- free test windows: 100 → 330 (bar + ruler), a 1400 px wide one narrower (1206), others stay; together with the right side open, all fit between both; bar closed with the side still open, then side closed: every window back at its exact old place
- right side alone, before and after the change to the script: same geometry open and closed (560 / 910 px etc.)
- D-Bus toggle, Meta+Backspace action (via kglobalaccel), panel icon closed (outline) and open (strip filled) (screenshots), name the same size and font as the clock
- left ruler in the bar's surface (point 12): closed 14 px at the edge with the empty corner, open at the bar's right edge, the same tick pattern in both (screenshots, 4× zoom); slow motion (factor 8): opening, the ruler hangs on the bar from the screen edge on; closing, bar and ruler slide out together, the narrow ruler stays hidden until the end; 5 quick toggles go on from where they are (effect log); Meta+R (action via kglobalaccel) takes both rulers away and brings them back
- English by default (en_GB), German with `LANGUAGE=de` (screenshot: Dateien, Passwörter, FENSTER)
- 5 toggles 30–90 ms apart, three runs, with the effect's log: every turn starts where the bar is painted (e.g. close from −94 px in 146 ms instead of 220 ms from 0); the left ruler stays on the bar's track within 1–4 px for one frame (the effect's clock counts whole ms), also when KWin moves it before the effect hears of the toggle
- tools with YAMIS icons, no label above them, label *Fenster*; active line on Firefox, then on Dolphin after switching
- KRunner with the bar open: centre at 767.9 / 768
- slow-motion run (animation factor 8): bar slides in from the left edge and out, windows glide along
- live previews: 3 at once (two terminals redrawing 20×/s): raster-left 5 %, KWin 16 % of one core (closed: 0 % / 10 %); after closing no PipeWire screencast node is left

- point 18: first attempt (hover in the panel) did not work by hand: the panel's margin; now over KWin. `corner` over D-Bus: 20,10 → approach 0.45, 5,2.5 → 0.88, icon at those stages (screenshots); 0,0 opens, again 0,0 waits, after -1,-1 then 0,0 closes (log, removed after the test by hand: point 25)
- point 19: left ruler numbers drawn 1:1 into whole device pixels (18 px wide at 125 %, no scaling): 4× zoom next to the top ruler, same glyphs

Not tested: reaching the corner and hovering the icon (no pointer input from the session), pressing Meta+Backspace and clicking the icon by hand, the gesture (needs a new login), hovering for the preview, screen rotation, tablet mode, *Animation speed: Instant*, a second screen.
