# Raster · KWin

A KWin script and a KWin effect for the Raster desktop (Plasma 6.x, KWin 6.8, Wayland). They work together with the right side, a kitty panel started with `--instance-group=raster-right`, and the left bar `raster-left` ([`../left/`](../left/)).

| Folder | What |
| --- | --- |
| `raster/` | KWin script **Raster**: free windows make room for the sides and the rulers, KRunner stays centred, pointer and shortcut for the rulers, shortcut for the left bar, layers and pins, a window dragged onto the bar is minimised |
| `rasterslide/` | KWin effect **Raster Slide**: the sides slide in and out, windows glide along |
| `rasterminimize/` | KWin effect **Raster Minimize**: minimised windows slide out over the left screen edge, to the left bar, and come back from there (replaces Squash) |
| `tools/` | `kwin-run.sh` (load a single script for tests), `cursor-probe.js` (pointer event rate, Block 2) |
| `install.fish` | install / update / remove the three packages for the current user; switches Squash and Magic Lamp off |

```fish
fish install.fish            # install or update, switch all on
fish install.fish --remove   # switch off and uninstall
```

Installs to `~/.local/share/kwin/{scripts,effects}` and sets `rasterEnabled` / `rasterslideEnabled` / `rasterminimizeEnabled` in `kwinrc` (and `squashEnabled` / `magiclampEnabled` to false: one minimise animation). No sudo. All three also show up in *System Settings → Window Management* (script: *KWin Scripts*, effects: *Desktop Effects*).

## What it does

**1. Windows make room** (script). One rule for both sides and the rulers: a free window stays on the free paper, the maximise area of its screen. When the right side opens, every normal window that reaches into its strip moves left until it ends flush with the side; when the left bar opens, every window that reaches into its strip (or the left ruler next to it) moves right. It gets narrower only if it is wider than the free area. When a side closes, each window goes back to its old place and size, or as close to it as the other side allows. The script keeps each window's geometry from before it made room and lays out all windows again from it whenever a strip changes. KWin updates the maximise area a few ms after a side goes away (measured: stale at once and after 0 ms, right after 5 ms), so that layout runs 20 ms after the change and once more after 150 ms; the effect still lets the windows glide with the side. The script leaves these windows alone:

- maximised and quick-tiled windows: KWin already fits them into the area the side reserves
- windows that were dragged or resized by hand while the side was open: where you put them is their new place. If you drop one in the strip, it moves out again, because panels are never covered.
- windows that are maximised or full screen at the moment the side closes

Windows coming back from maximised or minimised are fitted too.

The side is recognised as a kitty surface in the dock layer that is flush with the right edge of its screen, at least 60 % of the screen high and at most 60 % wide. `--app-id` does not help here: it only sets the layer-shell namespace, and KWin still reports `kitty`. Hiding the side with `--toggle-visibility` destroys its window and showing it creates a new one, so the script reacts to `windowAdded` / `windowRemoved`.

**2. Smooth movement** (effect). This needs an effect: a script can only set the final geometry, which KWin applies at once. The effect slides the right side in from the right edge and out again (220 ms), and the left bar from the left screen edge (while the dock is still there, the bar passes over it). With the left bar, the left ruler glides along; with the right side, the rulers stay as they are. The side is moved at its full size: it grabs the side with `effect.grab()`, so KWin's *Scale* effect does not also scale it up from 80 % (with `setData(…, effect)` the grab never reached KWin, and at normal speed the side visibly grew while it slid in). At the same time it animates every window that the script or KWin moves because of the side. Windows that change width, such as maximised windows, are morphed from the old size to the new one, the same way KWin's own maximise effect does it. Their right edge travels with the side, so no wallpaper gap opens. All durations go through `animationTime()`. With *Animation speed: Instant* (reduced motion) KWin returns 1 ms, and then nothing is animated.

raster-left's surfaces are told apart by their window type, which raster-left sets through the layer-shell namespace (KWin gives scripts and effects the type, not the namespace): the left bar and the left ruler alone are `dock` and slide; the tablet bar is a `dock` too, anchored at the top across the whole screen, and is grabbed at once without any animation (a hard cut, it lies exactly on the panel); the preview column is `utility` and appears in place. None of them is a normal window, so *Scale* and *Fade* never take them. Before, the bar was a normal window and was recognised by its width; when *Scale* heard of it before this effect, the bar zoomed in like a new window (first opening after login). The top ruler (raster-rulers, face and reserve) is a `dock` too: it slides up under the bar above it when it goes (tablet mode, Meta+R, full screen) and down from under it when it comes, the windows below gliding along with the 16 px of its zone. If KWin moves it while it slides in (its place right of the left ruler is known only once raster-left is back), it goes on from the painted height at its new x, without a sideways glide.

*Interrupted slides* (Block 4, PR A). Everything uses one curve, OutCubic (`1 − (1 − t)³`). That curve is self-similar: started again from any point with the time that is left, it is the same curve. So a move that joins late (KWin fits a maximised window, `raster-rulers` places the left ruler after a D-Bus round trip) still runs on the bar's track and arrives with it. The effect keeps where each slide and glide started and ends, and so knows where a window is painted at any moment. When the bar is toggled again while it slides, the closing window that is still sliding out is dropped and the new one starts at its place; the time is cut to the distance that is left, so the speed stays the same. Windows and rulers start from where they are painted. The left ruler is placed on the bar's track: from where it was painted when the bar toggled, at the point the bar has reached. Sometimes KWin moves a window or the ruler for the next toggle before the effect hears of that toggle; such a move back keeps it on its old track until the toggle comes. `Date.now()` counts whole milliseconds, so at the start of a turn the ruler can be 1–4 px off the bar for a frame; the gap closes towards the common end.

**3. Edge line next to maximised windows.** The window was not covering the side: the side sits in the dock layer, above all normal windows. There were two separate problems:

- **The line was never drawn.** kitty 0.48 draws a background image with layout `clamped` once, at its own size. It does not stretch the edge pixels. The 2×1 `raster-line.png` therefore showed up as one grey dot in the top-left corner, next to every window, not only maximised ones. Fix: `raster-edge.png` is as large as the panel can get (1200×1920 physical px, portrait included), with a 1 px `#262626` line on the left and at the top, drawn with layout `tiled`.

  ```fish
  kitten @ set-background-image --layout tiled ~/.config/kitty/raster-edge.png
  ```

- **The side was 14 px wider than its zone.** `--columns=640px` gives a 654 px wide surface: kitty adds the padding to it. `--exclusive-zone=640` reserved only 640 px, so maximised windows reached 14 px under the side, and with them their scrollbars. Fix: `--columns=627px` gives exactly 640 px. Drop `--override-exclusive-zone --exclusive-zone=…`, because kitty then reserves its real width by itself. (Today the side is `--columns=563px`, 576 px wide, so that it starts at the 1200 mark of the top ruler; see `../right-side/README.md`.)

  ```fish
  kitten panel --edge=right --columns=563px --layer=top --focus-policy=on-demand --single-instance --instance-group=raster-right --toggle-visibility fish ~/.config/kitty/raster-right.fish
  ```

  Both fixes live with the right side: `theme/raster/right-side/` on branch `raster-right` (`raster-edge.png`, `make_edge.py`, `raster-right.fish`, README).

**4. KRunner centred** (script). KRunner positions itself in the middle of the free area, so with the side open it sat left of the screen's centre. The script moves it to the screen's centre, snapped to a physical pixel, right under the top bar (top of the maximise area). It does this every time KRunner opens or changes size, and it stays above the side.

**5. Rulers** (script, Block 2). The rulers are drawn by `raster-rulers` (see [`../rulers/`](../rulers/)), a layer-shell client that learns neither where KWin put it nor where the pointer is. The script tells it over D-Bus (`org.raster.Rulers`):

- `geometry`: where each ruler's reserve is, on every change (side opens/closes, rotation)
- `cursor`: every pointer move (`workspace.cursorPosChanged`, about 0.02–0.04 ms each; measured 13–139 events/s). `raster-rulers` drops moves that stay on the same pixel and paints at most once per frame.
- `fullScreen`: whether a full-screen window is up on eDP-1 (the rulers hide)
- positions go as integers in 1/256 px: `callDBus` sends whole JS numbers as `int32` and others as `double`, so plain numbers would change the signature from call to call

It also keeps free windows out of the ruler strips with the same rule as for the sides (and puts them back when the rulers are switched off), and registers the shortcut **Meta+R** (*Raster: Toggle Rulers*, changeable in *System Settings → Keyboard → Shortcuts → KWin*).

**6. Left bar** (script, Block 4). The left bar `raster-left` is recognised by its window class in the dock layer. The script registers **Meta+Backspace** (*Raster: Toggle Left Sidebar*), which calls `toggle` on `org.raster.Left` (D-Bus activation starts the program if needed). KWin's own *Window Restore* had this key; `../left/install.fish` takes it away and gives it back on `--remove`. While the bar is open, the top ruler is reported from the bar's left edge, so it runs on under the bar (see point 5). Since point 12 `raster-left` draws the left ruler in its own surface: closed, the surface is the ruler alone (16 px, it only holds the zone, no side); open, bar + ruler (a side, wider than 20 px). The script reports the top ruler from `raster-left`'s left edge, tells `raster-rulers` where `raster-left` ends (the corner), and tells `raster-left` where it is, the pointer, full screen and Meta+R. The top left screen corner is not a KWin screen edge (that would show KDE's glow there): within 120 px of eDP-1's corner the script sends the pointer to `raster-left` (`corner(x, y)`, offsets in 1/256 px; `-1, -1` once when it leaves, also while a window is dragged or resized or a full-screen window is up); `raster-left` toggles the bar in the corner and publishes how near the pointer is for the panel icon. The effect tells the two surfaces apart by width: the wide one slides so that its ruler starts or ends where the narrow one is; the narrow one vanishes at once when the bar opens and stays hidden while the bar slides out.

**7. Layers** (script, Block 4, A2). The left bar lists the windows as layers in stacking order. What KWin 6.8.4 lets a script do here (checked before building):

| What | How |
| --- | --- |
| read the order | `workspace.stackingOrder` (bottom first), `w.stackingOrder`, per-window signal `stackingOrderChanged` (there is no such signal on `workspace` in 6.8) |
| any order | `workspace.raiseWindow(w)` from the bottom up: synchronous, focus unchanged |
| lower one window | only the active one (`slotWindowLower`); not needed, raising covers it |
| hold a window in place | `workspace.constrain(below, above)` / `unconstrain`: activating or raising a window does not take it past the constraint |
| always in front | `w.keepAbove` |

The script sends the order (window ids, front first) to `org.raster.Left` (`setStack`) on every change. A script cannot receive D-Bus calls, so the bar invokes the internal shortcut *Raster (internal): apply window order* (registered without a key) over kglobalaccel, and the script fetches the request with `stackRequest()`: a new order (raised from the bottom up), a window to activate (dragged to the very top), the pinned windows. A pinned window is held with `constrain` against every other window of its layer: those below it now stay below, those above stay above; new windows open above it. Pinned in front: `keepAbove`, set back when the pin goes. If `workspace.constrain` is missing, pins are only a place in the bar's list (plus `keepAbove` in front) and the script writes one journal line. The preview column goes right of `raster-left`, where `surfaceGeometry` says it is.

For tablet mode the script tells `raster-left` whether the right side is open (`setRightSide`), when it opens or closes and when the bar starts; `raster-left` closes it while folded and opens it again afterwards.

*Reloading the script.* KWin keeps a window's `keepAbove` and the constraints when a script is unloaded, but the new one starts empty: a window pinned in front kept *keep above* after a reload, also when the pin went. Now the script tells `raster-left` what it holds (`setPinHold`: the pinned windows it holds with constraints, the windows it set to `keepAbove` itself). `raster-left` keeps that, with the pins, in `$XDG_RUNTIME_DIR/raster-left/pins.json` (gone with the session, like the window ids). On load the script fetches it (`pinState`), removes the old constraints, takes `keepAbove` back from windows that are no longer pinned and holds the pins again; a window whose *keep above* was turned off by hand in the meantime is left alone. When `raster-left` starts, it sends the pins it has (none after a login), so a restart of the bar does not leave anything behind either. Tested: pinned in front → reload → unpin; unpin while the script is unloaded → load; restart `raster-left` while pinned → unpin: each time *keep above* goes. With the script from before, the first case kept *keep above* (reproduced).

**8. Drag a window onto the bar = minimise** (script, Block 4). While a window is moved, KWin has the pointer and the bar sees no hover; the script watches `cursorPos` and tells `raster-left` the window while the pointer is over the open bar (`windowDrag(id)`, `""` when it leaves). The bar draws a solid line where the window will go in *Windows* (after the visible ones, in front of the minimised ones), dims its row and shows *Release to minimize* at the bottom. No card, no outline. Released over the bar, the window goes back to where the drag started (maximised or tiled again if it was) and is minimised. Escape cancels: the window is where it was, nothing is minimised. Resizing does not count.

KWin measures its quick tile zones from the maximise area, which starts right of the bar, so the whole bar counted as the left screen edge: KWin showed its tile outline (left half) and tiled the window on release, also on Escape. While the pointer is over the bar the script switches `options.electricBorderTiling` and `electricBorderMaximize` off (in memory, not in `kwinrc`) and back when it leaves or the drag ends. If the script is unloaded in the middle of such a drag, they stay off until KWin reads its configuration again (next login or *System Settings → Apply*).

Tested with KWin's keyboard move (*Move window*, arrow keys move window and pointer, Enter drops, Escape cancels; a virtual keyboard over `/dev/uinput`): free, maximised and quick-tiled windows dropped on the bar are minimised and come back as they were; dropped outside the bar they just move; Escape over the bar changes nothing; no tile outline over the bar. Not tested: a real mouse drag (the same KWin move, started by the title bar).

**9. Tablet mode: windows** (script). `raster-left` switches and tells the script through two internal shortcuts (*Raster (internal): tablet mode on/off*, invoked over kglobalaccel; a script gets no D-Bus calls), before it takes the bar and the sides away or brings them back; on load the script asks `isTablet`. Folded, every application window (normal, not transient, maximisable) is maximised, the ones there and every new one, and a maximised window has no title bar (`noBorder`; taken out of maximised it gets it back). Folded back, each gets back what it had: its place and size, maximised or tiled, its title bar, and its place from before it made room for a side. A window that came while folded goes back to where KWin first put it. Dialogs stay as they are. The old state is in memory only: if the script is reloaded while folded, the windows stay maximised when folded back.

The effect lets the left ruler alone (`raster-left`'s narrow surface) slide in from the left screen edge and out to it when it comes or goes on its own (tablet mode, Meta+R), with the top ruler going up or down at the same time. `raster-left` closes the narrow surface before it shows the bar, so a closing ruler starts sliding out and the bar, arriving in the same moment, cuts it off.

**Minimise to the left** (effect `rasterminimize`). The minimise button is an arrow to the left (`../decoration/`): minimised windows live in the left bar. A minimised window shrinks to 60 % about its centre, slides until its right edge is on the left edge of its screen and fades out (InCubic, 260 ms through `animationTime()`); unminimised, it comes back the same way (OutCubic). Turned round half-way, the running animation goes back from where it is. The bar sits in the dock layer, so while it is open the window slides in under it. Same `X-KWin-Exclusive-Category` (`minimize`) as Squash and Magic Lamp, so System Settings offers them as either-or. Tested with a 10× slower animation speed: KWrite minimised and unminimised by a script.

**10. Rooms** (script `rasterrooms`, fractal window manager stage 1, KWin side). On every virtual desktop, on eDP-1; each desktop has its own room tree, zoom and history. Windows dock to each other; the room tree is KWin's own tile tree of the desktop (`workspace.rootTile(screen, desktop)`, tiles in tiles at any depth, saved by KWin in `kwinrc` `[Tiling][desktop][screen]`).
- **a new window docks by itself at the left**, in a raster of at most four quarters, 0.34 s:

  | Windows | |
  |---|---|
  | 1 | left half, the rest stays free |
  | 2 | new left half, the older one right half |
  | 3 | new left half, the one before right top, the oldest right bottom |
  | 4 | new left top, the one before moves down in its column, the right side stays |
  | 5 and more | as 4; the oldest docked window is minimised first (later: a tile) |

  What already lies right stays, also its sizes. A window brought back from minimised gets its old place if it is there and there is room, otherwise it comes as a new one. Minimum sizes: the halves get uneven if that is enough (Firefox, 500 px, beside anything up to what is left); otherwise the oldest windows are minimised until it fits; does it not fit next to the newest one either, the new window stays free. Dialogs, transient windows, windows of a fixed size and the programs in `Exclude=` stay free. A window sent to another desktop docks there as a new one
- drag a window to the edge of the free paper (24 px): it docks next to everything on that side, as wide as it is (15–50 %)
- drag it to the edge of another window (the outer 30 %): docked, it docks beside it (half of its place; at the edge two docked neighbours share there is one target, in between, each gives a third); free-floating, the two make a room (alone on the paper it fills it, otherwise it docks next to everything on the side where the floating window is). The middle does nothing yet (tabs, stage 3)
- no gaps: from two shown docked windows on (minimised ones do not count) they fill the whole free paper; two that come together get half each (left + right = half each); only a single docked window leaves the rest free. A window that is undocked, moved, minimised or closed gives its place to its neighbours (half each if there is one on both sides)
- minimum sizes are kept (KWin's tiles have one of their own, 15 % of the free paper): along a room's direction they add up, across it the biggest counts. A dock that would not fit is not offered (no outline; released there, the window stays free). If the free paper shrinks later (a side opens), what does not fit keeps its minimum size and reaches over its neighbour
- the outline is where the window will really be: the drop is tried on a copy of the model
- while it is dragged, the veil shows where it will go: raster-left dims the rest of the screen (black at 28 %) and draws a line round that room that reads on any window (#111111 inside its edge, #f4f4f2 outside, 2 device px each), on a surface that clicks and drags go through (`setVeil`; KWin's own outline is always dark); KWin's drag-to-edge tiling and maximising are off during the drag (restored after the other scripts' handlers)
- every edge between two tiles lies on whole device pixels (and whole logical px: at 125 % on multiples of 4 px). Otherwise KWin rounds each window on its own and a hairline of paper shows between two of them
- when the free paper changes (a side or the left bar opens) and when a desktop comes, the tiles are built again: KWin moves its tiles, but not the windows in them, and not the windows of a desktop that is not shown
- docked windows sit flush (tile padding 0). Resizing a docked window moves the edge into the room: the neighbour on that side gives or takes the difference (KWin itself takes a window out of its tile when it is resized; the script docks it again). The neighbours follow on release, not live
- minimised: its place goes to the neighbours; back: the same place. Dragged away: undocked, KWin gives it its own size back. Escape puts it back into its room
- not docked: dialogs and transient windows, windows that cannot move or resize, the sides, rulers, KRunner, and the resource classes in `[Script-rasterrooms] Exclude=` (comma separated)
- **Meta+Alt+F** *Raster Rooms: Float All / Dock Again*: every window back where it was before it docked, and back into the rooms again (for the session; the script starts docked)
- the script keeps its own model and builds KWin's tiles from it after each change (a tile can only be split while it has no children: windows out of all tiles first, then the tiles go, then split again). On load it reads the model from KWin's tiles, so a reload keeps the rooms; a tree without windows is cleared. Debug log: `[Script-rasterrooms] Debug=true`

- **zoom** (stage 2): a room or a window fills the free paper; its windows come to the front, the other docked windows stay out of the tiles, behind it. The zoom is kept as the windows it shows (the smallest room that holds them), so it survives rooms being tidied up; a window of it that closes or undocks leaves the rest zoomed. A docked window outside the zoom that becomes active (bar, Alt+Tab) zooms out until it is in it. Dragging a window shows everything again first

  | Keys | Gesture | |
  |---|---|---|
  | Meta+Shift+↑ | Meta + 2 fingers together | one level out |
  | Meta+Shift+↓ | Meta + 2 fingers apart | one level in: to the smallest room round the window under the pointer that holds at least two windows (no window there: the active one; a floating one: nothing). A window alone only with Meta+Z or a double click in the minimap |
  | Meta+Z | | the active window alone; again: back |
  | Meta+Shift+Z | | everything (Meta+Escape is System Monitor's) |
  | Meta+Ctrl+, / Meta+Ctrl+. | | back / forward (the last 50 zooms) |
  | Meta+Alt+, / Meta+Alt+. | | the room before / after on the same level |

  While Meta is held (alone, or with Shift, and while pinching), the veil (as for docking) shows the room one level in would open; it follows the pointer and each pinch step. InputActions tells the script: a keyboard trigger on Meta (and Meta+Shift) invokes the internal shortcuts `RasterRoomsMetaDown` / `RasterRoomsMetaUp`. InputActions ends that trigger at any further key, so after Meta+Shift+↓ the outline is gone until Meta (or Shift) is pressed again; a pinch does not end it

  The pinch comes from InputActions (`inputactions-rooms.yaml`, put into `~/.config/inputactions/config.yaml` by `rooms.fish`, under `touchpad: gestures:`, and `inputactions-rooms-keyboard.yaml` under `keyboard: gestures:`; Meta held; **3 fingers up** = one level out, and where everything is shown already (or the rooms are off) KWin's Overview; **3 fingers down** = the Overview closes if it is open, otherwise into the room under the pointer (nothing with one or two docked windows: there is no room inside); they invoke the internal shortcuts `RasterRoomsSwipeUp` / `RasterRoomsSwipeDown`): one step for each quarter of pinch, as long as Meta is held. Without Meta, two fingers pinch as before (zoom in the browser)
- **motion**: the effect `rasterroomsglide` lets windows glide 0.34 s (OutCubic, as `rasterslide`) to where the script puts them: docking, undocking neighbours, Escape, zoom. Before it changes the tiles, the script invokes the internal shortcut `RasterRoomsGlide` over kglobalaccel; the reply comes after the effect is armed, so the script changes the tiles in the reply (without the effect: after 150 ms). Changes that come within 0.4 s glide, those from 0.2 s before too. A window moved or resized by hand is left alone. With *Animation speed: Instant* nothing glides

- **minimap**: after each change the script sends raster-left the layout of the whole room tree (as without zoom, minimums kept) in parts of the free paper, with the zoom (`setRooms`); the bar shows it under *Windows* and asks back over the internal shortcut `RasterRoomsRequest` (`in` toward a window, `alone` (on the window already alone: one level out), `all`, `dock` next to a window on a side, `undock` one or several, `swap` two windows (or a free-floating one takes a docked one's place, which floats), `preview`: what a drop would give, worked out on a copy and reported back (`preview` in the report), `divide`: a divider moved, live, `show`: only the selected windows (a zoom that leaves out the others, their arrangement among each other kept, nothing changes in the rooms), `group`: several windows moved as one room, `restore`: a maximised window back; the report carries the dividers, the right side, the free-floating windows back to front (`floating`, with their geometry and `front`: no docked window they overlap lies above them; fields and floating windows carry `covers`: the windows above them that overlap them, for the dashed parts of their outlines; sent again when they move, come forward or go) and the selection shown (`only`); the minimap's paper runs from the free paper's left edge to the screen's right edge)
- **rooms moved together** in the minimap are kept as rooms (`keep`): they are not merged into a room of the same direction around them
- **one layout**: the tiles, the veil, the minimap and its preview are all worked out by `layoutOf`, so a preview cannot show anything else than what comes out. KWin leaves a tile as it is when it or its neighbour would get smaller than 15 % on the way, so the script splits off one tile after the other and sizes each at once. Sizes are read back from KWin only when a hand changed them
- **tablet mode** has priority: `raster-left` first tells the rooms (*RasterRoomsTabletOn*) to let go of their windows, then point 9 maximises them. Folded, the rooms do nothing but remember; unfolded, point 9 gives the windows back, then the rooms are built again and windows that opened meanwhile dock as new ones
- **maximise**: a docked window that is maximised is restored at once and shown alone; maximised again, the zoom before

Not yet (stage 2): the path in the top bar; too small windows as paper, icon and title, too small rooms as a tile with their lines, double click to zoom in (the QML scene effect from stage 0).

Model tests without KWin: `node tools/rooms-test.js`.

`rooms.fish` stops at the first step that fails, with what the tool said and exit code 1, and ends with one line that says what is installed, switched on and running. KWin keeps its list of packages for about 30 s: right after a first install the script is asked for again until KWin finds it (up to 40 s). The InputActions config is changed on a copy, checked (YAML, no empty section) and put in place with one `mv` (`inputactions.fish`, also used by `../left/install.fish`); if InputActions then finds an error, the file from before comes back.

Install: `fish rooms.fish` (script and effect; copies, once each, the `[Tiling]` groups of all desktops to `~/.local/share/raster/rooms-tiling-before.ini` and `config.yaml` of InputActions to `config.yaml.bak-raster-zoom` and `config.yaml.bak-raster-swipe`; the swipes that opened the Overview are commented out between marks). Remove: `fish rooms.fish --remove` (script and effect off and gone, their shortcuts unregistered, the blocks out of the InputActions config and the swipes back, the tile copy of all desktops written back to `kwinrc`; KWin reads it at the next login).

Tested on desktop 2 with test windows, keyboard moves (KWin 6.8.4): left edge docks with free paper right of it; right edge docks with free paper in between; beside a docked window from the free paper; resize moves the edge; minimise and back to the same place; Escape back into the room; dragged into the middle of a window: free again at its own size; reload keeps the rooms.

Tested in a nested KWin (`kwin_wayland --virtual`, 1536 × 960 at 125 %, its own session bus, data and settings) with real pointer drags in the minimap: every field onto the middle and the four edges of every other one, out of the minimap and back in, the preview compared with the windows' places afterwards, with 3 and 4 windows, with big minimum sizes and with the field held 0.7 s first; 1 to 5 new windows, closing, minimising and back, a dialog, a window of fixed size, two desktops, tablet mode (`tabletTest`), the veil with Meta against the room that opens. A nested KWin needs a session bus without service activation, otherwise the bus starts portals that have no display and crash. Not tested: the 3-finger swipes (no touchpad there).

## Testing

`tools/kwin-run.sh file.js name` loads a single script file. `console.warn()` goes to `journalctl --user`. The script has two config keys for testing (`kwinrc`, group `Script-raster`): `Debug=true` logs every step, and `OnlyClass=<window class>` limits the windows that make room to one class, so tests can use throw-away windows.

Tested on arndwork (KWin 6.8.3, 1536×960 logical at 125 %), with kitty test windows, test panels in their own instance group and the real side toggled:

- side open → windows in the strip move flush to it (882 px with the old 640 px side), a too-wide one gets narrower, others stay; side closed → all back to the exact old geometry
- slow-motion run (3 s): side and windows travel together; with the morph no gap opens next to a maximised window
- *Animation speed: Instant* → no animation at all (0 ms)
- KRunner with the side open: centre at 767.9 / 768 (half-pixel snap), y = 36, stays there while results grow; it sits above the side
- edge line with `tiled` image: 1 px `#262626` at the left and top edge, via config and via `kitten @`
- `--columns=627px` without zone override: surface 640 px, reserved 640 px

Block 4 (left bar, KWin 6.8.4): the right side gives exactly the same geometry as before the change (test windows open and closed); the left bar, both sides together and every order of closing were tested with test windows, see `../left/README.md`.

Not tested: dragging windows by hand (cannot be simulated), screen rotation, multiple screens.
