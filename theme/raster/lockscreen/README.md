# Raster lock screen: the vault door

Dot grid on black (exactly the `frame` grid of `wallpaper/tools/make_dots.py`: 20 device px at 125 %,
from the screen edge), the gear as a vault door with a dial, below it one quiet line (time · date,
or a message) and the password as lit 2×2 dot blocks.

- Typing turns the dial left / right, deleting turns it back.
- Fingerprint (runs next to the password): the dial makes one turn, then the door opens.
- Correct: the gear turns half a revolution, then the screen unlocks.
- Wrong: marks, pointer, knob and blocks turn red, the gear shakes, then one red line.
- Click / tap: the hint („Passwort tippen oder Finger auflegen“) – help only when asked for.
- Bottom edge: keyboard layout (only with more than one), on-screen keyboard (only touch / tablet mode,
  and only if one is set up in System Settings → Keyboard → Virtual Keyboard).
- No snow on the lock screen (only the twinkle).
- Reduced motion (animation speed „Instant“): no twinkle, states change at once.

## Install

```fish
fish install.fish            # install / update the package, does not switch anything
fish install.fish --test     # greeter test mode (kscreenlocker_greet --testing); type any made-up word
fish install.fish --enable   # real lock screen, from the next login on
fish install.fish --disable  # back to Breeze, from the next login on
fish install.fish --remove   # --disable and delete the package
```

How it is switched on: since Plasma 6 the lock screen QML belongs to the Plasma **shell** package, and
`kscreenlocker_greet` takes the shell from `plasmashellrc [Shell] ShellPackage`, else
`$PLASMA_DEFAULT_SHELL`, else `org.kde.plasma.desktop`. plasmashell reads the same key for the desktop,
so `--enable` sets the variable only for KWin (which starts the greeter), through
`~/.config/systemd/user/plasma-kwin_wayland.service.d/raster-lockscreen.conf`. The desktop, the global
theme and all other settings stay as they are. If the QML ever fails to load, kscreenlocker falls back
to its built-in lock screen.

**Emergency** (lock screen hangs): Ctrl+Alt+F3 → log in → `loginctl unlock-sessions`, then
`fish install.fish --disable` and log in again.

Package: `~/.local/share/plasma/shells/org.arndrath.raster/` with only `contents/lockscreen/`
(`frame/RasterFrame.qml` is copied in on install).

## Preview without the greeter

```fish
env QT_QPA_PLATFORM=offscreen QT_SCALE_FACTOR=1.25 /usr/lib64/qt6/bin/qml preview/Preview.qml -- /tmp/raster
```

Writes `1-rest.png` … `5-opening.png` (no authentication involved).

## Security

The password text is only passed to `authenticator.respond()`, as in Breeze; the UI uses only its
length. No logging, no files, no network, no external commands.

## Credits

Authentication, wake / fade logic and `PasswordSync.qml` come from the Breeze lock screen of
[plasma-desktop](https://invent.kde.org/plasma/plasma-desktop) (`org.kde.plasma.desktop` shell
package, `contents/lockscreen/`) by Aleix Pol Gonzalez, David Edmundson, Yifan Zhu, Kristen McWilliam
and the KDE community, GPL-2.0-or-later / LGPL-2.0-or-later. This folder is GPL-2.0-or-later.
