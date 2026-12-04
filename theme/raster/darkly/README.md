# Raster · application style (Darkly)

Qt / KDE apps use [Darkly](https://github.com/Bali10050/Darkly) (COPR `deltacopy/darkly`, tested with 0.5.49 on Fedora 45, Plasma 6.8.3). Windows are all paper: colours come from `../Raster.colors` (title bars and tool bars `#f4f4f2`, same active and inactive; title `#111111` active, `#8a8a8a` inactive).

`darklyrc` sets only what differs from Darkly's defaults:

| Key | Value | Why |
| --- | --- | --- |
| `[Common] CornerRadius` | `0` | corners 0 |
| `[Style] TabBarAltStyle` | `true` | tabs are words with a line under them, no boxes |
| `[Style] TabDrawHighlight` | `false` | no extra highlight bar on top of a tab |

## Install

```fish
sudo dnf copr enable deltacopy/darkly
sudo dnf install darkly
cp darklyrc ~/.config/darklyrc
kwriteconfig6 --notify --file kdeglobals --group KDE --key widgetStyle Darkly
```

Open apps pick up the style when they restart.

## Back

```fish
kwriteconfig6 --notify --file kdeglobals --group KDE --key widgetStyle Breeze
rm ~/.config/darklyrc
sudo dnf remove darkly
sudo dnf copr remove deltacopy/darkly
```

## Not yet as designed (Darkly 0.5.49 without a patch)

The design: words on paper, one continuous fine line `#dcdcdc`, active tab `#111111` with a 2 px line under it, inactive `#666666`, corners 0, no boxes. Darkly's code (`kstyle/darklystyle.cpp`, `darklyhelper.cpp`) draws it differently, and none of it is a setting:

- active tab line 4 px, in the focus colour (`DecorationFocus`, `#111111`), with rounded ends
- inactive tab line 2 px, black at 12 % (about `#d7d7d5` on paper), 1 px above the bottom, rounded at the first and last tab
- no line after the last tab: the tab bar base is empty (except in Dolphin / Konsole)
- inactive tab text: `WindowText` at 50 % / 75 % (about `#838382` / `#4d4d4c`), not `#666666`
- separator lines (header, tool bars): black at 6 % (about `#e5e5e3`), not `#dcdcdc`

Getting it exact needs a small patch to Darkly and our own build.
