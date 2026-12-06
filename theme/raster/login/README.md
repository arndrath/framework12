# Raster login screen: the door as background

The login screen (Plasma Login Manager, `plasmalogin`) cannot be themed: its QML is compiled
into `/usr/libexec/plasma-login-greeter`. What it does take is a **wallpaper plugin**
(`[Greeter] WallpaperPlugin`), drawn by `plasma-login-wallpaper` behind the form.

`org.arndrath.raster.door` is that plugin: the vault door of the lock screen
(`../frame/RasterFrame.qml`: dot grid on black, rivets along the edge, two bolts on the left)
**without the wheel**, because the login form (user, password) sits in the middle. A still
picture: no twinkle, no snow, no CPU. The form itself stays KDE's.

## Install

```fish
sudo fish install.fish            # install / update, switch the login background to Raster
sudo fish install.fish --remove   # back to the image from System Settings
```

Root is needed because the greeter runs as the user `plasmalogin` and reads neither your home
nor your settings. Touches only `/usr/local/share/plasma/wallpapers/org.arndrath.raster.door/`
and `/etc/plasmalogin.conf.d/raster.conf`. Shows the next time the login screen starts (log out
or reboot). Choosing another background in *System Settings → Login Screen* writes
`WallpaperPlugin` into `/etc/plasmalogin.conf`; that then decides, `--remove` cleans up the rest.

`RasterFrame.qml` is copied in on install; run the installer again after changing it.
