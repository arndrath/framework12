# Raster · right side

Kitty as a panel on the right edge (reserves its width, maximised windows make room). Two tabs: **Terminal | Notizen**. Notes are plain Markdown in `~/Nextcloud/Notizen` (subfolders = Nextcloud Notes categories), edited with [micro](https://micro-editor.github.io/).

| File | Goes to |
| --- | --- |
| `notes.fish`, `note.fish` | `~/.config/fish/functions/` |
| `raster-edge.png` | `~/.config/kitty/` (fine line on the left, from the tab line down; no line at the top; made by `make_edge.py`) |
| `raster-right.fish` | `~/.config/kitty/` (needs `allow_remote_control yes` in `kitty.conf`) |

Toggle (gesture / shortcut):

```
kitten panel --edge=right --columns=563px --layer=top --focus-policy=on-demand --single-instance --instance-group=raster-right --toggle-visibility fish ~/.config/kitty/raster-right.fish
```

- `--columns=563px` gives a panel exactly 576 px wide (kitty adds its 13 px padding to the value). On the Framework 12 (1536 logical px, 1920 device px at 125 %) its left edge sits at 960 logical px, exactly on the **1200** mark of the top ruler (the ruler counts device pixels). Width in px = 1536 − 1200 / 1.25 − 13. Without `--exclusive-zone` kitty reserves its real width itself, so maximised windows never reach under the panel.
- No `--margin-top`: KWin already places the panel below the 36 px top bar. A margin would leave a 36 px gap.
- The top edge is the line under the tabs (`../kitty/tab_bar.py`): it runs from the left edge of the panel on the last device row of the rulers, so it continues their lower edge.
- The line: kitty draws a `clamped` background image only once at its own size and does not stretch its edges. So `raster-edge.png` is as large as the panel can get (1200×1920 px) and is drawn `tiled`.

- `notes` – list with search and preview; Enter opens, Ctrl+N creates from what you typed
- `note Einkauf/Wochenende` – new note in category „Einkauf“

- Ctrl+Alt+Enter (in the panel) – open the current folder in a normal kitty window (maximise, full screen). Hide the panel with the gesture / Meta+Enter.
