#!/usr/bin/env fish
# Raster: install (or update) the KWin script "raster" and the effect "rasterslide" for this user.
#   fish install.fish            install / update and switch both on
#   fish install.fish --remove   switch off and uninstall
# Nothing outside ~/.local/share/kwin and ~/.config/kwinrc is touched. No sudo.

set here (dirname (status filename))

function kwin_reconfigure
    gdbus call --session -d org.kde.KWin -o /KWin -m org.kde.KWin.reconfigure >/dev/null
end

if test "$argv[1]" = --remove
    kwriteconfig6 --file kwinrc --group Plugins --key rasterEnabled --delete
    kwriteconfig6 --file kwinrc --group Plugins --key rasterslideEnabled --delete
    kwin_reconfigure
    kpackagetool6 --type=KWin/Script -r raster
    kpackagetool6 --type=KWin/Effect -r rasterslide
    exit
end

for pkg in KWin/Script:raster KWin/Effect:rasterslide
    set type (string split : $pkg)[1]
    set id (string split : $pkg)[2]
    # upgrade if it is there, install otherwise (-s does not tell reliably)
    kpackagetool6 --type=$type -u $here/$id >/dev/null 2>&1
    or kpackagetool6 --type=$type -i $here/$id
end

kwriteconfig6 --file kwinrc --group Plugins --key rasterEnabled true
kwriteconfig6 --file kwinrc --group Plugins --key rasterslideEnabled true
kwin_reconfigure

# KWin keeps a loaded script until it is unloaded: reload so an update takes effect now.
gdbus call --session -d org.kde.KWin -o /Scripting -m org.kde.kwin.Scripting.unloadScript raster >/dev/null
gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.unloadEffect rasterslide >/dev/null
for i in (seq 50)   # unloading is asynchronous
    gdbus call --session -d org.kde.KWin -o /Scripting -m org.kde.kwin.Scripting.isScriptLoaded raster | string match -q '*false*'
    and break
    sleep 0.1
end
kwin_reconfigure
gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.loadEffect rasterslide >/dev/null
