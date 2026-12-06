#!/usr/bin/env fish
# Raster window decoration (Aurorae theme): install (or update) and switch to it.
#   fish install.fish            build, install / update and use it
#   fish install.fish --remove   back to Breeze and uninstall
# Nothing outside ~/.local/share/aurorae and ~/.config/kwinrc is touched. No sudo.

set here (dirname (status filename))
set dest ~/.local/share/aurorae/themes/Raster

function kwin_reconfigure
    gdbus call --session -d org.kde.KWin -o /KWin -m org.kde.KWin.reconfigure >/dev/null
end

if test "$argv[1]" = --remove
    kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key library org.kde.breeze
    kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key theme Breeze
    kwin_reconfigure
    rm -r $dest
    exit
end

python3 $here/make_theme.py >/dev/null; or exit 1
rm -rf $dest
mkdir -p (dirname $dest)
cp -r $here/Raster $dest

kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key library org.kde.kwin.aurorae.v2
kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key theme __aurorae__svg__Raster
kwin_reconfigure
