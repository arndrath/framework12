# Raster lock screen: the vault door

The whole screen is the vault door: dot grid on black (exactly the `frame` grid of
`wallpaper/tools/make_dots.py`: 20 device px at 125 %, from the screen edge), rivets along the edge,
a pull handle and two bolts on the left, the gear in the middle as the wheel (four spokes, hub).
Below it one quiet line (time · date, or a message) and the password as lit 2×2 dot blocks.

- Typing does not move the wheel; only the password blocks grow.
- Both outcomes start alike: the wheel winds up a little to the left, then turns right.
- Wrong: it gets stuck just past its start, spokes, hub and blocks turn red, then it goes back to
  rest and one red line appears. No shaking.
- Correct (password or finger): the turn goes on (half a revolution), the bolts slide in and the
  door slides off to the right while the wheel turns (≈ 1.5 s), then the screen unlocks. Behind the
  door is the desktop's paper grid (as `make_dots.py paper`): while locked, KWin shows nothing but
  the lock screen, so the real desktop appears after unlocking, exactly on that grid.
- Click / tap: the hint („Passwort tippen oder Finger auflegen“) – help only when asked for.
- Bottom edge: keyboard layout (only with more than one), on-screen keyboard (only touch / tablet mode,
  and only if one is set up in System Settings → Keyboard → Virtual Keyboard).
- No snow and no twinkle on the lock screen: at rest nothing moves and it costs no CPU.
- Reduced motion (animation speed „Instant“): no motion, wrong = red at once, correct = unlock at once.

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

Writes `1-rest.png` … `7-sliding.png` (no authentication involved).

## Security

The password text is only passed to `authenticator.respond()`, as in Breeze; the UI uses only its
length. No logging, no files, no network, no external commands.

## Credits

Authentication, wake / fade logic and `PasswordSync.qml` come from the Breeze lock screen of
[plasma-desktop](https://invent.kde.org/plasma/plasma-desktop) (`org.kde.plasma.desktop` shell
package, `contents/lockscreen/`) by Aleix Pol Gonzalez, David Edmundson, Yifan Zhu, Kristen McWilliam
and the KDE community, GPL-2.0-or-later / LGPL-2.0-or-later. This folder is GPL-2.0-or-later.
