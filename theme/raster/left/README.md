# Raster · left bar

The left bar of the Raster desktop (Block 4, PR A and A2): your programs and all windows, in the black frame on the left edge, below the top bar. Open, it reserves its width and free windows make room; closed, it is gone completely (no strip, no zone), like the sidebar in Claude.

- 288 px wide (start value, `[Bar] Width=` in `~/.config/rasterleftrc`, rounded to a multiple of 16 so the rulers' 0 stays on the dot grid), black, a fine `#262626` line at its right edge
- **at the top**, without a label (like the top entries in Claude's sidebar): your programs, to start with Files, Internet, Mail, Passwords (Dolphin, Firefox, Thunderbird, Proton Pass), each with its program icon from the icon theme (YAMIS, read from the program's desktop file, drawn in the entry's text colour). The four defaults are named by their job (translated), any other program by its own name.
  - its open windows as indented rows under it (title shortened in the middle), 20 px high and one step (16 px) further in than the program's name, topmuted (hover/active topink); 8 px between program groups, none inside one; click: that window to the front
  - click on the program: its window in front comes to the front, or the program starts if it has none
  - **+** on hover, only for programs where more than one window makes sense: Files and Internet, and any other program whose desktop file has a *new-window* action; not for Mail and Passwords (one window only). Right click on a program: *Show / Hide + for new windows* (kept in `[Tools] Plus=` / `NoPlus=`). Where it is shown, the icon theme's *list-add* (YAMIS), 16 px like the program icons and coloured like them, topmuted, topink on the + itself: a new window. The desktop file's *new-window* action if it has one (Firefox), otherwise the program is started again (Dolphin opens a new window)
  - **your own list:** right click on a window under *Windows* → *Add to sidebar*; drop a program from the application menu, KRunner or a `.desktop` file from Dolphin onto the top part (a line shows where it goes); drag an entry within the top part to reorder; drag it out of the bar (to the right) or right click → *Remove from sidebar* to remove it. Saved in `~/.config/rasterleftrc` (`[Tools] Apps=`), kept across logins
- **only this desktop**: under *Windows* and under the programs the bar shows only the windows of the current virtual desktop (and those on all desktops); switching desktops switches the list
- **veil** (`Veil.qml`, `setVeil` from `rasterrooms`): the room a dock or a zoom would take; the rest of the screen dimmed (black at 28 %), round the room a line that reads on any window (#111111 inside its edge, #f4f4f2 outside, 2 device px each), no shadow. Its own layer-shell surface over the whole screen (overlay, type utility), clicks and drags go through
- **Minimap** (with the KWin script `rasterrooms`, on every desktop with a window on it, docked or floating): under *Windows* first a minimap, to scale: the free paper and, when it is open, the right side (the terminal) as a dark field of its own, only for the measure (the bar's width less 16 px on each side), each docked window a black field with a fine line round it, its program's icon (YAMIS, monochrome, 16 px, when the field is big enough) and its title (IBM Plex Mono 10 px, topmuted, the active window like the others), free paper dark grey. Screenshots, with test windows: `screenshots/windows-bar.png` (at rest, hover, one minimised), `screenshots/rooms-desktops.png` (1 to 5 windows, Meta held)
  - where you are: the room that is zoomed into has a bright finder frame, the rest of the minimap is dimmed; it follows keys and pinch too (the script reports every change)
  - hover a field: the window's live preview right of the bar, and at its top right a minimise symbol and an × (topquiet, topink under the pointer), whose places are kept free so nothing moves. Minimised, the window gives its place to its neighbours (as in the rooms) and goes under the dotted line in the list; back, it takes its place again; hover a program at the top: the titles of its fields light up
  - click on a field: one level in, to the smallest room round that window with at least two windows (as Meta+Shift+↓ over it), once the time for a double click is over; double click: the window alone (as Meta+Z), on the field already shown alone: one level out; middle click or the close symbol: close it; click on free paper: everything
  - drag a field onto the middle of another (more than a quarter from every edge): the two change places; onto its edge: it docks there, on that side, as if the window itself were dragged there; if it does not fit (minimum sizes), *Does not fit here* shows under the minimap and nothing happens
  - drag a divider (the line between two fields; the pointer turns into a split arrow): both sides change while it moves, the script builds the tiles again every 40 ms; minimum sizes stop it
  - drag a field out of the minimap ("Release to float"): it floats again, where it was before it docked
  - several fields: right click (touch: long press; holding a field with the mouse before dragging it does nothing) selects a field or unselects it (a bright line inside). "Show selection (n)" under the minimap shows only the selected windows, in the arrangement they have among each other; nothing in the rooms changes (zoom out: everything as before), the other fields dim. Dragging a selected field moves them all as one room to the edge of another field (also above or below); dragged out, they all float. They stay one room. A plain click on another field or on free paper unselects them
  - free-floating windows lie over the fields where they really are (KWin's stacking order): in front of the docked windows they overlap, a fine outline with icon, title and × on a small black label at the top left (as a design tool names a frame), no fill; they can be clicked (to the front; a maximised one is restored) and dragged like a field (onto the middle of a field: takes its place, that window floats; onto its edge: docks there). At rest only the part of an outline that is seen is drawn. With the pointer on a window's row in the list or on its field, its whole outline shows over everything else in the minimap, dashed where other windows lie on it (dashed = covered, dotted = minimised). Dialogs are not shown. A docked window that is maximised does not get big over the others: it is shown alone (the finder frame on its field); maximised again, the zoom before comes back
  - while a field or window is dragged, the minimap shows the layout as it will be after the drop, also what floats then; the moved windows have the bright line. The script works it out on a copy (`preview`) with the same code that does it, so **what the preview shows is the result**. A drop while zoomed in shows everything again
- **window colours** (design system, *Fensterfarben*, `win-*`, each 8.5:1 on black: yellow #c6a100, orange #ee8d3b, pink #f67fa4, violet #be90f6, indigo #929dff, blue #6ea5ff, green #00bb88): each window gets the next free one when it opens, its colour is free again when it closes; every virtual desktop has its own seven (a window on all desktops: one set of its own); more than seven windows on a desktop: the newest go without (topink) until one is free. At rest there is no colour: all titles are topmuted, the active window's too (no active line). Under the pointer the title takes the window's colour, in the list and in the minimap at once, and so does the outline of its field or layer in the minimap (0.24 s, none with *Animation speed: Instant*). Only as the colour of the title and of that outline: no fill, no stripe, nothing round the row or the window itself
  - the lists do not repeat the minimap: the programs at the top show no window rows (they stay for starting and bringing to the front, with icon and +), and under the minimap, after a fine line, all windows of the desktop are listed as layers, docked ones too. With the rooms off (Meta+Alt+F) there is no minimap and the programs show their windows
  - the script sends the layout after each change (`setRooms`); the bar asks over its shortcut `RasterRoomsRequest` (`takeRoomsRequest`), as for the window order. The window groups of the first version are gone: rooms take their place
- icons: a window's icon is its program's at the top if it is there, otherwise the one its desktop file names, if the icon theme (YAMIS) draws it; else YAMIS *application-x-executable* (a colour icon from elsewhere would show as a filled square, drawn as a mask). Icons drawn smaller than the others in YAMIS are swapped for a sibling of the usual size: *preferences-system* (System Settings, 104 of 160 px) for *systemsettings* (136, like the others)
- **Windows** (label in IBM Plex Mono capitals, topmuted): every window as a layer, like the layers in Figma or Krita, in **stacking order**, front at the top. Minimised windows are at the bottom, under one dotted line (topline #262626) over the width of the list, and look like the others; minimising and bringing back, the rows glide: KWin keeps them where they were in the stack, but nothing of them is in front. The rows glide on the y axis when the order changes (the active window rises to the top); they jump with *Animation speed: Instant*
  - solid line on the left = active. When another window becomes active, the line glides to it while that row rises: it catches the row on its way
  - **drag** a row to restack the windows. Dragged to the very top, the window becomes active; anywhere else the focus stays
  - **drag a window onto the bar** (by its title bar, on the desktop) to minimise it: while it is over the bar a solid line shows where it will go (after the visible windows), its row is dimmed and *Release to minimize* shows at the bottom. Released there it is minimised and later comes back where it was before the drag (maximised or tiled again too). Escape cancels. KWin's tile outline does not show over the bar (see `../kwin/README.md`, point 8)
  - **pin**, drawn here from whole device pixels (a push pin): not pinned, an outline that shows only while the row is hovered, topquiet, and topink on the pin itself; pinned, filled, topink and always there. A click shows the new state at once and keeps it until the pointer leaves the pin (KWin's answer comes a moment later); no hover outline that would show the old state. No colour beyond the greys. The layer keeps its place in the list and in the stack. Other windows that become active rise only up to just under it, not past it. Pinned in front = *keep above*. Pinned rows cannot be dragged; pins end with their window or the session. They survive a restart of the bar or a reload of the KWin script (kept in `$XDG_RUNTIME_DIR/raster-left/pins.json`)
  - each row is only the window's title, no program name, no second line; a program's name at the end of the title is cut off ("Downloads — Dolphin" → "Downloads"; separators — – -), and if nothing is left the program's name is shown
  - **×** at the right of a row on hover (also for the rows under the programs and in the minimap), its place is kept free; middle click does the same. The window closes as from its title bar; if the program asks first ("Save?"), that comes to the front, a minimised window too. The pin goes with the window
  - click: activate (or minimise if it is already active), middle click: close, right click: *Add to sidebar*
- **live previews** float right of the bar when the pointer rests on an entry (0.4 s): a column, one under the other, flush with the bar's edge, starting at the row's height: on its height it covers the left ruler. Shown in place (no slide). Only the pictures: no margin, no line, no shadow, no corners; each picture fills its cell (cut at the edges if the stream's size differs a little from the window's). Hover as everywhere: only the text turns bright, the row stays black; the ruler always stays as it is (canvas); the bar's edge line runs through. A program shows all its windows, a window row only its own. Streams run only while the column is shown
- **only what is there shows**: no windows, no *Windows* label; no widget with something to show (no player, no transfer), no *Widgets* label. Right click on the free part of the bar: show or hide widgets
- **Widgets** under *Windows*, label *Widgets*: simple functions, so a window need not be looked for. Dark like the other entries, no boxes, no white blocks; only a cover is light. Right click on the label or a widget: show or hide each one; drag a widget up or down to change the order; both kept in `~/.config/rasterleftrc` (`[Widgets] Order`, `Hidden`)
  - **Media**: the player KDE would pick (MPRIS via `org.kde.plasma.private.mpris`, the model of Plasma's media controller; any player, also Firefox). Small cover (32 px), title (Glass TTY), close under it artist and source (Plex Mono capitals, quiet; source = the player's program name from its desktop file); previous / play-pause / next (YAMIS icons, topmuted, topink on hover); the position as a fine line (1 device px, played part topink while playing). Click on the title: the player to the front. Hover: position / length instead of artist and source. No player: the widget is not there
  - **Transfers**: KDE's running jobs: copies and moves in Dolphin, KIO downloads, KDE Connect files. Per transfer the file's name (Glass TTY; several files: *14 files*), under it percent · done / total · speed (Plex Mono capitals, quiet; *Paused* in front when it is paused), the progress as a fine line (1 device px, done part topink while it runs). Click: the destination folder. Finished transfers go away; a failed one shows *Failed* · program in red (`#d71921`) for as long as Plasma keeps it. Nothing running: the widget is not there. **Firefox downloads** too: the `.part` files in the download folder (`xdg-user-dir DOWNLOAD`). Name, size so far and speed; no percent, because the total is not on disk, so the line has no done part. A `.part` that has not grown for 2 minutes is not shown (left over after a crash, or paused for long). KIO's own `.part` files of a listed job are not shown twice
- slides in and out with the windows (effect `rasterslide`); no animation with *Animation speed: Instant*. Toggled again while it is still sliding, it turns round where it is and glides on to the new end, with the windows and the left ruler (see `../kwin/README.md`, point 2)
- **left ruler** (point 12): drawn by `raster-left` itself, in the same surface as the bar, so it is fixed to it. Closed, the surface is only 16 px wide: the ruler at the screen edge with the corner top left; open, it is bar + ruler at the bar's right edge, and the zone is their width. Same scale, colours and device pixels as the top ruler (`ruler.h`); the pointer mark comes from the KWin script, like for `raster-rulers`. Meta+R switches it with the top ruler; then closed = no surface. In tablet mode it goes with the bar
- **top left screen corner** (points 14, 18): the panel icon follows the pointer as it nears the corner (within 120 px to open; to close only within 40 px, so the pointer on the first entries does not start it): the sidebar's edge in the icon wanders from the frame's left side (not to be seen) to its place, the strip filled behind it; in the last 2 px before the corner the icon is full and the bar opens. Open, the other way round, and there it closes. After a toggle the approach starts again from where the pointer turns back (the farthest it has been since, at most the reach): going away the icon stays as it is, coming back it fills evenly from there to the corner, without a jump. Toggling again needs the pointer to have been at least 8 px away. Reduced motion (*Animation speed: Instant*): only the two end states. The panel has a margin (7 px left, 4 px top; the icon's item starts at 7,4 logical = 8.75,5 device px), where the icon gets no pointer; so the KWin script reports the pointer near the corner to raster-left (`corner(x, y)`), which toggles the bar and publishes `approach` (0..1, with PropertiesChanged) for the icon. No KWin screen edge, no glow. Not while a window is dragged or resized or a full-screen window is up, not in tablet mode.
- only on eDP-1, hidden in tablet mode
- **tablet mode** (KWin's `TabletModeManager`, the one source; `raster-left` is the one place that switches): the bar and the left ruler go (the top ruler goes by itself, `raster-rulers` listens too), the right side is closed if it was open and opened again when folded back (through its own desktop file `net.local.kitten`), and a **tablet bar** covers the Plasma panel:
  - as high as the Plasma panel (asked from plasmashell, `evaluateScript`), exactly over it, black, a fine `#262626` line at its bottom edge. Left the tabs as words (Glass TTY 16 px, topmuted, topink when selected, with a solid line of 2 device px (the design system's 1.5 px, rounded) under the word): **Desktop**, **Notes** (Xournal++, Flatpak), **Draw** (Krita, Flatpak), **Present** (for now `~/Nextcloud/Präsentationen` in the file manager). Right the battery (outline from device pixels, filled to the level, percent, `+` while charging; red only below 10 % and not charging; UPower's display device) and the clock (Glass TTY, like the panel's)
  - tabs switch: the line jumps under the tapped tab at once; its window comes to the front, maximised, and the previous mode's app is minimised (not closed). If the app is not running yet, a fine topmuted line wanders under the word while it starts (still with reduced motion), and the switch happens when its window is there. *Desktop* minimises the mode apps and shows the desktop (KWin's `showDesktop(true)`)
  - folded: the tab of the active window is selected, or *Desktop*. Xournal++ is started quietly in the background (minimised as its window comes) if it is not running; Krita is not
  - one surface in the overlay layer at the very top, over the panel, no zone of its own (the panel keeps holding its zone). The panel itself is not touched: folded back, the surface goes and it is exactly as before
  - windows (KWin script, point 9 in `../kwin/README.md`): folded, every application window is maximised and has no title bar, new ones too; folded back, each gets its old place, size and title bar back
  - the left ruler slides out to the left edge and in again, the top ruler up under the bar and down again; the tablet bar appears and goes with a hard cut
  - on-screen keyboard: Plasma Keyboard as KWin's input method (`kwinrc` `[Wayland] InputMethod=/usr/share/applications/org.kde.plasma.keyboard.desktop`, Fedora's default too), mode *With Touch and Tablet* (KWin's default): it opens for a text field after a touch or in tablet mode, not for typing on the keyboard
  - KWin's tablet state cannot be set from outside (read-only property, no `TabletMode` key in `kwinrc` any more in 6.8.4). For tests: `busctl --user call org.raster.Left /left org.raster.Left tabletTest b true` (`raster-left` passes it on to `raster-rulers`) and `… tabletTap s notes` (a tap on a tab)
- texts in English, German as a translation (`po/de/`), following *System Settings → Region & Language* (KI18n, gettext)

Toggle, all four the same D-Bus call (`toggle` on `org.raster.Left`):

| Way | What |
| --- | --- |
| panel icon | left in the top bar, in place of the application launcher, with the account's name (Glass TTY 10 pt like the clock, topink) next to it. With the top bar's program icons (`../topbar/`) the name is off (`showName`). The usual sidebar icon without an arrow: a frame with a line near its left side; closed = the frame alone (the line lies on its left side), open = line at its place and the strip left of it filled; in between while the pointer nears the screen corner. 1 device px strokes like the clock's font; topmuted at rest, topink on hover |
| top left corner | the pointer pushed into the screen corner (KWin screen edge) |
| **Meta+Backspace** | KWin script shortcut *Raster: Toggle Left Sidebar* (KWin's *Window Restore* gives up this key, see below) |

```fish
busctl --user call org.raster.Left /left org.raster.Left toggle      # same by hand
busctl --user call org.raster.Left /left org.raster.Left setOpen b true
busctl --user get-property org.raster.Left /left org.raster.Left open
```

| File | What |
| --- | --- |
| `main.cpp`, `ruler.h`, `qml/Main.qml`, `qml/Bar.qml`, `qml/Preview.qml`, `qml/Widgets.qml`, `CMakeLists.txt`, `raster-left.qrc` | `raster-left`, Qt 6 Quick + LayerShellQt, KF6 I18n, Config, CoreAddons |
| `raster-left.desktop` | app id, autostart (template) and `X-KDE-Wayland-Interfaces` |
| `org.raster.Left.service` | D-Bus activation: the first toggle starts the program (template) |
| `plasmoid/org.arndrath.rasterleft/` | panel icon and name |
| `po/de/*.po` | German translations of the bar (`raster-left`) and the panel icon (`plasma_applet_org.arndrath.rasterleft`); `install.fish` builds them with `msgfmt` |
| `install.fish` | build, install, wire up; `--rebuild`, `--stop`, `--restart`, `--remove` |

## How it works

`raster-left` is a small Qt program with one layer-shell surface (top layer, which is KWin's dock layer, like the kitty side): anchored left, top and bottom, exclusive zone = width. KWin places it below the top bar and right of the dock. Closing hides the window, which destroys the surface; opening shows it again. KWin sees a window come and go, the same as with the right side:

- the KWin script `raster` (`../kwin/`) moves free windows out of its strip and back, and owns the shortcut
- the effect `rasterslide` slides it in and out and lets the windows glide along. Opening and closing each make the surface anew (ruler alone ↔ bar + ruler); the effect tells them apart by width. The wide one slides so that its ruler starts or ends exactly at the narrow one's place; the narrow one vanishes at once when the bar opens and stays hidden while the bar slides out. Rulers on or off while the bar is open: the surface changes width in place, no slide. All surfaces carry a window type through their layer-shell namespace (bar and tablet bar `dock`, previews `utility`), so KWin's own open/close animations never touch them; the tablet bar appears and goes by a hard cut
- the script tells `raster-rulers` where `raster-left` ends (its corner ends there) and reports the top ruler from `raster-left`'s left edge, so it runs on under the bar; it tells `raster-left` where KWin put it (`surfaceGeometry`, the ruler counts from the screen top), the pointer (`cursor`), full screen (`fullScreen`, the ruler is then plain canvas) and Meta+R (`setRulers`)

Window list and previews come from the same QML modules as Plasma's task manager: `org.kde.taskmanager` (`TasksModel` over `org_kde_plasma_window_management`, `ScreencastingRequest` over `zkde_screencast_unstable_v1`) and `org.kde.pipewire` (`PipeWireSourceItem`, DMA-BUF). KWin 6.8.4 does not restrict these interfaces for ordinary programs (test in Block 4, step 0); the desktop file still asks for exactly these two with `X-KDE-Wayland-Interfaces`, in case KWin checks them again later. Nothing else (no `fake_input`, no `keystate`).

**Layers and the stack.** The task model has no stacking order, so the KWin script sends it: on every change it calls `setStack` with the window ids (KWin's `internalId`, the same uuid the task model knows) front first. The bar asks for it once when it starts. Changes go the other way through a detour, because a KWin script cannot receive D-Bus calls: the bar keeps the request (order, window to activate, pins), invokes the script's internal shortcut *Raster (internal): apply window order* (no key) over kglobalaccel, and the script fetches the request with `stackRequest` and applies it: it raises the windows from the bottom up, holds pinned windows with `workspace.constrain`, and sets *keep above* for a pin in front. Without `workspace.constrain` (a later KWin may drop it) a pin is only a place in the list, the one in front still gets *keep above*, and the script writes one line to the journal. See `../kwin/README.md`, point 7.

**Previews** float in a second layer-shell surface (overlay layer, no zone, clicks go through), placed at the bar's edge, over the left ruler: the script reports where KWin put the surface (`surfaceGeometry`); a surface that respects zones could not be placed flush with it.

**Drops** of programs use ordinary Wayland drag and drop into the bar's surface (a `DropArea`): file URLs of `.desktop` files and the `applications:` URLs of Plasma's launchers.

**Transfers.** KDE's jobs are known only inside plasmashell: it owns `org.kde.JobViewServer`, where programs report their jobs, and it offers no way to read them back (only `requestView` for the programs; a second process cannot take the name). The panel icon is a plasmoid and lives in plasmashell, so it reads them with Plasma's own model (`org.kde.notificationmanager`, `Notifications { showJobs: true }`, the one behind Plasma's progress popups) and hands them to `raster-left` (`setTransfers`, JSON: name, state, percent, bytes, speed, destination) on every change, at most twice a second, and again whenever `org.raster.Left` (re)appears on the bus. When the sender leaves the bus (plasmashell restarts), `raster-left` empties the list. No panel icon: no transfers, the widget is not there, no error. No eavesdropping on the bus. Firefox does not report its downloads to KDE (on Wayland nothing outside Firefox sees their progress). So `raster-left` watches the download folder (`QFileSystemWatcher`) for `*.part` files, which Firefox writes while it downloads; while there are any, it measures them once a second (size, speed from the growth, smoothed). Other programs that write `.part` there show up the same way.

The panel icon reads the property `open` with `org.kde.plasma.workspace.dbus` and follows `PropertiesChanged`: no polling. A click runs `busctl`, like *Raster Search*.

Why not a plasmoid in a left panel: a Plasma panel cannot vanish completely without jumping (auto-hide leaves an edge to reveal it and does not reserve space while shown), and the left ruler would have to stack next to it. A layer-shell surface can do both.

## Build requirements

Fedora packages (sudo, once):

```fish
sudo dnf install cmake gcc-c++ qt6-qtbase-devel qt6-qtdeclarative-devel layer-shell-qt-devel kf6-ki18n-devel kf6-kconfig-devel kf6-kcoreaddons-devel gettext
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
| `~/.config/inputactions/config.yaml` | no gesture any more: an old block `# raster-left begin … end` (3 fingers right) is taken out, new login; backup `config.yaml.bak-raster-left` | same |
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
| `fish install.fish --remove` | remove everything above except the KWin script; log out and in if an old gesture block was taken out |

## Settings

`~/.config/rasterleftrc` (optional; the bar writes `[Tools]` itself; `fish install.fish --restart` after changing it by hand):

```ini
[Bar]
Width=280

[Tools]
Apps=org.kde.dolphin, org.mozilla.firefox, net.thunderbird.Thunderbird, proton-pass
```

`Apps` is the list of desktop file ids (the file name in `/usr/share/applications` without `.desktop`), top first. A program that is no longer installed is hidden but stays in the list.

## Debugging

`fish install.fish --stop`, then `RASTER_LEFT_DEBUG=1 QT_FORCE_STDERR_LOGGING=1 ~/.local/share/raster/bin/raster-left --open` (`--open`: start open). `RASTER_LEFT_PREVIEW_TEST=n` shows the previews of the first n windows without hovering (look, load).

Order and pins can also be set over D-Bus (window ids are KWin's `internalId`, as `setStack` gets them from the script):

```fish
busctl --user call org.raster.Left /left org.raster.Left requestOrder ass 3 '{id-front}' '{id}' '{id-back}' ''   # last: id to activate, or ''
busctl --user call org.raster.Left /left org.raster.Left setPinned sb '{id}' true
``` Then `fish install.fish --restart`.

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


Widgets, Media, same laptop:

- `Mpris2Model` outside plasmashell (`qml-qt6` test) and in the bar, Firefox playing YouTube Music: cover, title, *Kraftklub · Firefox*, position line (screenshot)

Not tested by hand: the media buttons (would stop the music playing at the time), hover, the right-click menu, dragging a widget.

A2 (layers, own programs, previews), same laptop, Firefox, Dolphin, Proton Pass and a minimised Thunderbird:

- top part: each program with its window as an indented row; *Windows* in KWin's order with the minimised Thunderbird last and dotted (KWin keeps it at the top of its stack)
- over D-Bus (`requestOrder`, `setPinned`), read back from KWin: order Dolphin > Proton Pass > Firefox applied, focus kept; Proton Pass pinned in the middle, then Firefox activated: Firefox stays under Proton Pass, pin icon shown; Firefox pinned in front: *keep above*, gone again on unpin; Proton Pass "dragged to the top": front and active; old order restored
- previews (`RASTER_LEFT_PREVIEW_TEST=3`): column flush at the bar's edge (x 280), one under the other, line around it, over the left ruler (before point 12; now right of the bar's own ruler)
- points 25–28: corner over D-Bus (60,60 → 0.30, 100,0 → 0.17, 1,1 toggles, 1.5,0 waits, after leaving toggles; no log lines); before/after screenshot of the program groups; test build with every program row hovered: "+" next to "NEW" (Plex Mono, topquiet); previews of two windows without margin or bars, flush at x 350 device px
- points 21–24: titles "Downloads", "Quick Settings", "Proton Pass"; "+" 19 device px, 1 px strokes; pin set over D-Bus: filled, sharp
- points 15–17: screenshot with a pinned layer (filled pin), and one from a build with every row counted as hovered (not committed): "+" 16 px with 2 device px strokes, pins as topquiet outlines; rows show the title only

Not tested by hand (no way to drive the pointer from here): dragging rows and programs, the right-click menu, "+" (would open windows while you work), dropping from the application menu or KRunner (Wayland drag and drop into the bar should work; whether KRunner offers its results as a drag I could not check), hovering for the previews, CPU load with previews.

Not tested (PR A): reaching the corner and hovering the icon (no pointer input from the session), pressing Meta+Backspace and clicking the icon by hand, the gesture (needs a new login), hovering for the preview, screen rotation, tablet mode, *Animation speed: Instant*, a second screen.
