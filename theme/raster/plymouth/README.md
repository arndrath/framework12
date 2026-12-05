# Raster boot and shutdown (Plymouth)

Dot grid on black (the `frame` grid of `wallpaper/tools/make_dots.py`, 20 device px at 125 %, from
the screen edge), the gear in the middle (same place and shape as on the lock screen, without
spokes) turns while the system starts: one tooth every 1.2 s.

- **Disk password** (only if the disk is encrypted): the gear turns on to rest, one quiet line
  „Passwort für die Festplatte“, the password as 2×2 dot blocks (blinking cursor when empty).
  After Enter the gear waits still. Wrong: it turns red for a moment without moving, so do the
  blocks, „Falsches Passwort“ in red. Right: it winds up a little to the left and turns on.
- **Messages** (e.g. disk check) and offline updates („Updates 42 %“) use the same line.
- **Shutdown / reboot**: old-TV switch-off: still for 0.3 s, the picture squeezes to a bright line,
  the line to a dot, the dot fades (≈ 1.6 s). Then black until the machine is off.

![turning](screenshots/1-turning.png)
![password](screenshots/2-password.png)
![wrong](screenshots/4-wrong.png)
![switch-off](screenshots/6-off-line.png)

Screenshots: real `plymouthd` 24.004 with the X11 renderer at 1920 × 1200.

## Install (⚠️ sudo, rebuilds the initramfs)

```fish
sudo snapper -c root create -d "vor Raster Plymouth"
fish install.fish                  # install, make it the default, rebuild the initramfs
fish install.fish --test           # on a text console (Ctrl+Alt+F3): boot + test password (richtig)
fish install.fish --test-shutdown  # on a text console: shutdown effect
fish install.fish --remove         # back to the previous theme (usually bgrt), rebuild the initramfs
```

Needs `plymouth-plugin-script` (installed by the script if missing). The previous theme is saved
in `~/.local/state/raster/plymouth-previous`.

If something goes wrong at boot: Esc shows the text messages; the system starts anyway. To go
back without the theme: boot, `fish install.fish --remove` (or roll back the snapshot).

## Files

- `raster/raster.plymouth`, `raster/raster.script`: the theme (Plymouth script module).
- `raster/*.png`: images from `tools/make_frames.py 1920 1200 1.25 raster`: background grid, 24 gear
  frames 2.5° apart (the gear repeats every 60°), the gear in red, dot blocks. ≈ 550 kB in
  the initramfs. For another panel size `install.fish` renders them again (needs `python3-pillow`).

## Notes

- Plymouth draws in device pixels. If it ever picks a device scale of 2 (it does from about
  192 dpi; the Framework 12 has ≈ 186), set `DeviceScale=1` in `/etc/plymouth/plymouthd.conf`.
- The password logic only sees prompts: a prompt that comes back after Enter means the password
  was wrong. No prompt within 2.5 s means it was right and the gear turns on (checking a LUKS
  password takes about 1–2 s; if it is slower on the laptop, raise `WAIT` in the script).
- The script never sees or stores the password; Plymouth only passes the number of letters.
- No black gaps: without an encrypted disk Fedora starts Plymouth on simpledrm
  (`UseSimpledrmNoLuks=1`); when the real driver (xe) takes over at ≈ 2 s the screen goes black
  and the gear starts again. `install.fish` sets `UseSimpledrm=0` and `UseSimpledrmNoLuks=0`, so
  Plymouth waits for xe. It also makes `plymouth-quit.service` quit with `--retain-splash`, so the
  last frame stays until the login screen draws instead of ≈ 2–3 s of black. `--remove` undoes both.

SPDX-License-Identifier: GPL-2.0-or-later
