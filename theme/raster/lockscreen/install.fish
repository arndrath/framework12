#!/usr/bin/env fish
# Raster lock screen (vault door). No sudo.
#
#   fish install.fish            install / update the package (does not switch the lock screen yet)
#   fish install.fish --test     show it in the greeter's test mode (kscreenlocker_greet --testing)
#   fish install.fish --enable   use it for the real lock screen, from the next login on
#   fish install.fish --disable  back to the Breeze lock screen, from the next login on
#   fish install.fish --remove   --disable and delete the package
#
# Why a shell package and an environment variable: since Plasma 6.x the lock screen QML lives in the
# Plasma *shell* package. kscreenlocker_greet picks it from plasmashellrc [Shell] ShellPackage, else
# $PLASMA_DEFAULT_SHELL, else org.kde.plasma.desktop. plasmashell reads the same key for the
# desktop, so setting it would also swap the desktop shell (and its panel layout). Instead
# --enable gives only KWin (which starts the greeter) PLASMA_DEFAULT_SHELL=org.arndrath.raster,
# through a drop-in for plasma-kwin_wayland.service. Global theme and everything else stay.
#
# Touches only:
#   ~/.local/share/plasma/shells/org.arndrath.raster/
#   ~/.config/systemd/user/plasma-kwin_wayland.service.d/raster-lockscreen.conf

set here (realpath (dirname (status filename)))
set pkg ~/.local/share/plasma/shells/org.arndrath.raster
set dropin_dir ~/.config/systemd/user/plasma-kwin_wayland.service.d
set dropin $dropin_dir/raster-lockscreen.conf

function install_pkg
    rm -rf $pkg
    mkdir -p $pkg/contents/lockscreen
    cp $here/metadata.json $pkg/
    cp $here/contents/lockscreen/* $pkg/contents/lockscreen/
    cp $here/../frame/RasterFrame.qml $pkg/contents/lockscreen/
    echo "installed $pkg"
end

function disable
    if test -e $dropin
        rm -f $dropin
        rmdir $dropin_dir 2>/dev/null
        systemctl --user daemon-reload
        echo "disabled: Breeze lock screen again from the next login on"
    end
end

switch "$argv[1]"
    case ''
        install_pkg
    case --test
        install_pkg
        echo "test mode: close with the password (or Ctrl+C here)"
        /usr/libexec/kscreenlocker_greet --testing --shell org.arndrath.raster
    case --enable
        install_pkg
        mkdir -p $dropin_dir
        printf '%s\n' '# Raster lock screen (theme/raster/lockscreen/install.fish)' \
            '[Service]' 'Environment=PLASMA_DEFAULT_SHELL=org.arndrath.raster' > $dropin
        systemctl --user daemon-reload
        echo "enabled: log out and in again, then lock (Meta+L) to see it"
    case --disable
        disable
    case --remove
        disable
        rm -rf $pkg
        echo "removed $pkg"
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end
