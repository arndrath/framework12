#!/usr/bin/env fish
# Raster Rooms: install (or update) the KWin script "rasterrooms" for this user.
#   fish rooms.fish            install / update, switch on, (re)load
#   fish rooms.fish --remove   switch off, uninstall, put back the tile layout of the rooms desktop
# No sudo. Writes ~/.local/share/kwin/scripts/rasterrooms and ~/.config/kwinrc ([Plugins]
# rasterroomsEnabled, KWin's own [Tiling] groups of the rooms desktop through the script) and the
# shortcut Meta+Alt+F (kglobalshortcutsrc).
# Before the first install it copies the [Tiling] groups of the rooms desktop (the second
# virtual desktop, or [Script-rasterrooms] Desktop=) from kwinrc to
#   ~/.local/share/raster/rooms-tiling-before.ini
# The script clears a tile layout without windows; --remove writes that copy back (KWin reads it
# at the next login).

set here (dirname (status filename))
set backup ~/.local/share/raster/rooms-tiling-before.ini

function kwin_reconfigure
    gdbus call --session -d org.kde.KWin -o /KWin -m org.kde.KWin.reconfigure >/dev/null
end

function unload
    gdbus call --session -d org.kde.KWin -o /Scripting -m org.kde.kwin.Scripting.unloadScript rasterrooms >/dev/null
    for i in (seq 50)   # unloading is asynchronous
        gdbus call --session -d org.kde.KWin -o /Scripting -m org.kde.kwin.Scripting.isScriptLoaded rasterrooms | string match -q '*false*'
        and break
        sleep 0.1
    end
end

# id of the rooms desktop
set no (kreadconfig6 --file kwinrc --group Script-rasterrooms --key Desktop --default 2)
set ids (busctl --user get-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager desktops | string match -ra '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')
set desk $ids[$no]
if test -z "$desk"
    echo "no virtual desktop $no" >&2
    exit 1
end

if test "$argv[1]" = --remove
    kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsEnabled --delete
    kwin_reconfigure
    unload
    kpackagetool6 --type=KWin/Script -r rasterrooms >/dev/null
    # its shortcut (Meta+Alt+F) out of kglobalshortcutsrc
    gdbus call --session -d org.kde.kglobalaccel -o /kglobalaccel -m org.kde.KGlobalAccel.unregister kwin RasterRoomsFloat >/dev/null
    if test -e $backup
        # [Tiling][desktop][screen] groups as they were before
        set group ''
        for line in (cat $backup)
            if string match -qr '^\[' -- $line
                set group (string match -ra '[^\[\]]+' -- $line)
            else if string match -qr '=' -- $line
                set kv (string split -m1 = -- $line)
                kwriteconfig6 --file kwinrc --group $group[1] --group $group[2] --group $group[3] --key $kv[1] -- $kv[2]
            end
        end
        echo "tile layout of desktop $no put back from $backup: active after the next login"
    end
    exit
end

# copy of the tile layout from before (once)
if not test -e $backup
    mkdir -p (dirname $backup)
    awk -v d="[Tiling][$desk]" 'index($0, d) == 1 { on = 1; print; next } /^\[/ { on = 0 } on && NF' ~/.config/kwinrc > $backup
end

kpackagetool6 --type=KWin/Script -u $here/rasterrooms >/dev/null 2>&1
or kpackagetool6 --type=KWin/Script -i $here/rasterrooms >/dev/null
kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsEnabled true
unload
kwin_reconfigure
