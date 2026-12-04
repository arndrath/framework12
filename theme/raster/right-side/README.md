# Raster · right side

Kitty as a panel on the right edge (reserves its width, maximised windows make room). Two tabs: **Terminal | Notizen**. Notes are plain Markdown in `~/Nextcloud/Notizen` (subfolders = Nextcloud Notes categories), edited with [micro](https://micro-editor.github.io/).

| File | Goes to |
| --- | --- |
| `notes.fish`, `note.fish` | `~/.config/fish/functions/` |
| `raster-line.png` | `~/.config/kitty/` (fine line on the left edge) |
| `raster-right.fish` | `~/.config/kitty/` (needs `allow_remote_control yes` in `kitty.conf`) |

Toggle (gesture / shortcut):

```
kitten panel --edge=right --margin-top=36 --columns=640px --layer=top --focus-policy=on-demand --override-exclusive-zone --exclusive-zone=640 --single-instance --instance-group=raster-right --toggle-visibility fish ~/.config/kitty/raster-right.fish
```

- `notes` – list with search and preview; Enter opens, Ctrl+N creates from what you typed
- `note Einkauf/Wochenende` – new note in category „Einkauf“

- Ctrl+Alt+Enter (in the panel) – open the current folder in a normal kitty window (maximise, full screen). Hide the panel with the gesture / Meta+Enter.
