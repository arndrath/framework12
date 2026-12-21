# Raster top bar

Two widgets for the Plasma panel at the top, and a tidy tray:

`sidebar icon | program icons` … `Search` … `CPU · RAM · BAT · devices when relevant · arrow · clock`

![The four states of an icon](screenshots/apps.png)
![Normal, warning, critical, hover on the mains](screenshots/stats.png)

## Program icons (`org.arndrath.rasterapps`)

- First the programs at the top of the left bar, in its order. `raster-left` owns that list (`~/.config/rasterleftrc`, `[Tools] Apps`) and publishes it on D-Bus (property `apps`); a change there shows here at once.
- After a gap the other programs with a window on the current desktop, in the order they were opened. When it gets tight before *Search*, the ones opened last are left out.
- One icon per program, 36 px wide, icon 16 px. Icons come from `raster-left` too, with its stand-in where the theme has none.

| State | Icon | Line |
| --- | --- | --- |
| not started | topmuted | none |
| open | topink | none |
| active | topink | solid, 20 px, 2 device px |
| all windows minimised | topmuted | dotted |

| Click | |
| --- | --- |
| left | start; bring the window used last to the front; active with one window: minimise; active with several: the next one |
| middle | new window |
| right | *New window*, *Close* (of several windows the one used last), the list of windows if there are several |

## CPU, RAM, battery (`org.arndrath.rasterstats`)

- CPU and RAM: the last minute as 12 columns, one per 5 s, the newest on the right. A column is the mean of its 5 s and keeps the colour of its own value.
- BAT: a level line, its rest in topline.
- The percentage takes the word's place on hover and from the warning range on. Nothing moves, nothing blinks.
- Click: System Monitor. Tooltip: CPU, RAM, battery with the time left.
- All sizes are whole device pixels. In tablet mode nothing is drawn (the tablet bar is over it).

| Range | CPU / RAM | BAT, not plugged in | Colour |
| --- | --- | --- | --- |
| normal | below 75 % | above 20 % | topink `#f2f2f2` |
| warning | from 75 % | 20 % and less | warn `#c6a100` |
| critical | from 90 % | 10 % and less | sig `#d71921` |

The thresholds are in the widget's settings. Plugged in, BAT is always topink.

Load, measured over 60 s each with and without the widget: plasmashell +0.17 %, `ksystemstats` +0.18 % of one core.

**Test mode:** the settings key `testValues` takes fixed values as JSON, so no real load is needed (every key is optional, empty = off):

```fish
set js 'for (const p of panels()) for (const w of p.widgets("org.arndrath.rasterstats")) { w.currentConfigGroup = ["General"]; w.writeConfig("testValues", "{\"cpu\":[12,18,22,35,48,77,92,81,60,52,71,79],\"bat\":8,\"plugged\":false,\"hover\":\"ram\"}") }'
gdbus call --session -d org.kde.plasmashell -o /PlasmaShell -m org.kde.PlasmaShell.evaluateScript $js
```

## "Search" in the middle

Plasma's two spacers only come near the middle (3 to 9 px off, more the more the two sides differ). The search field makes up the rest itself, and the icons keep the spacer's smallest width free.

## Tray

*Disks & Devices* shows when relevant, everything else is behind the arrow; notifications still pop up. The devices icon belongs to the tray, so it appears between BAT and the arrow. Tray icons of programs are known only while they run: for a new program run the installer again.

## Install

```fish
fish ../left/install.fish    # first: raster-left with the program list
fish install.fish            # again after an update; adds nothing twice
```

No sudo. plasmashell restarts if a widget changed. A backup of the panel layout is made once (`~/.config/plasma-org.kde.plasma.desktop-appletsrc.bak-raster-topbar`), the tray's settings are kept in `~/.local/share/raster/topbar-tray.json`.

## Remove

```fish
fish install.fish --remove
```

Both widgets go, the name next to the sidebar icon is back, the tray is as before. The left bar and the search field keep their new version, which looks as before. Do not use `../left/install.fish --remove` for this: it removes the whole left bar.
