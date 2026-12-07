# Raster · window decoration

Aurorae theme **Raster** (SVG, rendered by `org.kde.kwin.aurorae.v2`). It replaces Breeze because Breeze's button glyphs cannot be changed. It looks like the Breeze title bar it replaces: paper (`#f4f4f2`), title in the window title font (Glass TTY from `kdeglobals`), centred, app icon on the left, soft shadow, square corners.

| Button | Glyph |
| --- | --- |
| Minimise | arrow to the left: minimised windows live in the left bar (the effect `../kwin/rasterminimize/` slides them out to the left) |
| Maximise | four corners pointing out |
| Restore | four corners pointing in |
| Close | X; red circle under the pointer |

Sized after macOS: the circle is 14 px (half the 28 px title bar), the glyph about half of it (close smaller), 1 px lines. Under the pointer a button gets a desk-grey circle (`#e0e0de`), pressed a darker one (`#c8c8c6`). Close gets a red circle (`#d71921`, pressed `#a8141a`) with a paper X.

`make_theme.py` writes the theme (`Raster/`: `Rasterrc`, `decoration.svg`, one SVG per button, `metadata.json`); `Raster/` is generated and not tracked. Change sizes, colours and glyphs there.

```fish
fish install.fish            # build, install to ~/.local/share/aurorae/themes/Raster and use it
fish install.fish --remove   # back to Breeze, uninstall
```

The theme then also shows up in *System Settings → Colors & Themes → Window Decorations*.

Notes:

- Aurorae v2 draws the shadow from the frame's padding (`PaddingLeft` … in `Rasterrc`): `decoration.svg` holds it as gradients in the corner and edge elements. Maximised windows use the `decoration-maximized` elements: paper, no shadow.
- Every button state has an invisible full-size rect, so all states have the same bounds and the glyph does not jump.
