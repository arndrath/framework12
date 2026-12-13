# Framework 12 🚧 WIP

A collection of customizations for my **Framework Laptop 12** running **Fedora KDE Plasma** – theme, animations and setup.

> **Work in progress:** Things are still being built here. Not ready to be reused yet.

## Contents

| Folder | What |
| --- | --- |
| [`tux-animation/`](tux-animation/) | Tux walk cycle, drawn in Krita (12 frames) |
| [`theme/raster/`](theme/raster/) | KDE theme „Raster“ *(WIP)* |
| [`tools/downloads-sort/`](tools/downloads-sort/) | Suggests a folder for new downloads (learned, rules, local model), private files only into the vault (command `tresor`), old installers to the trash |
| [`tools/finanzen/`](tools/finanzen/) | Bank exports evaluated on the laptop: command `finanzen`, dashboard as one HTML file |
| [`tools/local-ai/`](tools/local-ai/) | Local language model with llama.cpp, command `ki` for the terminal, with read-only tools |

### theme/raster

Paper and frame: content on off-white paper, tools in a black frame, red as the only signal colour. See [`theme/raster/README.md`](theme/raster/README.md).

- colour scheme, Plasma Style overlay, dot-grid wallpaper
- `plasmoids/` – quiet search field for the panel (opens KRunner)
- `kitty/`, `micro/` – terminal and editor theme
- `right-side/` – kitty panel on the right edge with the tabs Terminal / Notizen
- `kwin/` – KWin script + effect: windows make room for the right side, which slides in and out

![Tux walk cycle – rough pass](tux-animation/TuxWalk_rough.gif)

### tux-animation

- `TuxWalk_setup.kra` – Krita project file with the duck reference
- `TuxWalk_rough.kra` – rough pass: the duck frames recolored as Tux, ready to draw over (12 frames, 20 fps). Layers: `Lineart`, `Color`, `Shadow` (blank keyframes on every frame), `Tux contour (Vorschlag)` (blue penguin contour), `Tux rough` (hidden, 50 %), `Duck reference` (30 %, locked), `Background`
- `TuxWalk_rough.gif` – preview of the rough pass
- `frame_00.png` – `frame_11.png` – individual frames of the duck reference
- `Walking-Duck.gif` – reference for the walk cycle (see credits)
- `rough-generator/` – scripts that generated the rough pass

## Credits & Attribution

- **Animation Reference:** Inspired by the viral *"Walking Duck"* meme GIF (original artist unknown). If you made this animation or know who did, please [open an issue](https://github.com/arndrath/framework12/issues) and I'll add proper credit.
- **Tux Design:** Based on the original Linux mascot **Tux** created by Larry Ewing (`lewing@isc.tamu.edu`) using [The GIMP](https://www.gimp.org/).
- **Tux Animation:** Arnd Rath ([arndrath.com](https://arndrath.com))

## License

Not decided yet.
