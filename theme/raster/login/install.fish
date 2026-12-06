#!/usr/bin/env fish
# Raster login screen background (Plasma Login Manager). Needs root: the greeter runs as the
# user "plasmalogin" and reads neither your home nor your settings.
#
#   sudo fish install.fish            install / update and switch the login background to Raster
#   sudo fish install.fish --remove   back to the image set in System Settings, delete the package
#
# Touches only:
#   /usr/local/share/plasma/wallpapers/org.arndrath.raster.door/
#   /etc/plasmalogin.conf.d/raster.conf   ([Greeter] WallpaperPlugin=org.arndrath.raster.door)
# Takes effect the next time the login screen starts (log out, or reboot).

set here (realpath (dirname (status filename)))
set id org.arndrath.raster.door
set pkg /usr/local/share/plasma/wallpapers/$id
set conf /etc/plasmalogin.conf.d/raster.conf

if test (id -u) -ne 0
    echo "needs root: sudo fish "(status filename)" $argv" >&2
    exit 1
end

switch "$argv[1]"
    case ''
        rm -rf $pkg
        mkdir -p $pkg/contents/ui
        cp $here/$id/metadata.json $pkg/
        cp $here/$id/contents/ui/main.qml $here/../frame/RasterFrame.qml $pkg/contents/ui/
        chmod -R u=rwX,go=rX $pkg
        mkdir -p (dirname $conf)
        printf '%s\n' '# Raster login background (theme/raster/login/install.fish)' \
            '[Greeter]' "WallpaperPlugin=$id" > $conf
        chmod 644 $conf
        echo "installed $pkg and $conf: log out (or reboot) to see it"
    case --remove
        rm -rf $pkg $conf
        echo "removed: the login screen uses the image from System Settings again"
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end
