# Raster · right side

Kitty as a panel on the right edge (reserves its width, maximised windows make room). Two tabs: **Terminal | Notizen**. Notes are plain Markdown in `~/Nextcloud/Notizen` (subfolders = Nextcloud Notes categories), edited with [micro](https://micro-editor.github.io/).

| File | Goes to |
| --- | --- |
| `notes.fish`, `note.fish` | `~/.config/fish/functions/` |
| `raster-right.session` | `~/.config/kitty/` |

Toggle (gesture / shortcut):

```
kitten panel --edge=right --columns=640px --layer=top --focus-policy=on-demand --override-exclusive-zone --exclusive-zone=640 --single-instance --instance-group=raster-right --toggle-visibility -o startup_session=~/.config/kitty/raster-right.session
```

- `notes` – list with search and preview; Enter opens, Ctrl+N creates from what you typed
- `note Einkauf/Wochenende` – new note in category „Einkauf“
