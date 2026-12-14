#!/usr/bin/env fish
# Raster Rooms: install (or update) the KWin script "rasterrooms" and its effect
# "rasterroomsglide" for this user.
#   fish rooms.fish            install / update, switch on, (re)load
#   fish rooms.fish --remove   switch off, uninstall, put back the tile layouts of all desktops
# No sudo. Writes ~/.local/share/kwin/scripts/rasterrooms, ~/.local/share/kwin/effects/
# rasterroomsglide, ~/.config/kwinrc ([Plugins] rasterroomsEnabled, rasterroomsglideEnabled,
# KWin's own [Tiling] groups of the desktops through the script), the shortcuts
# (kglobalshortcutsrc: Meta+Alt+F, Meta+Shift+Up/Down, Meta+Z, Meta+Shift+Z, Meta+Ctrl+,/., Meta+Alt+,/.) and
# two blocks in ~/.config/inputactions/config.yaml, each between "raster-rooms begin" and "end":
# the Meta + 2-finger pinch and the 3-finger swipes up and down (inputactions-rooms.yaml, under
# touchpad: gestures:) and Meta held
# (inputactions-rooms-keyboard.yaml, under keyboard: gestures:, a keyboard: section of its own if
# there is none). 3-finger swipes up / down that opened KWin's Overview are commented out, between
# "raster-rooms off begin" and "off end"; --remove brings them back. Copies, once each:
# config.yaml.bak-raster-zoom (before the pinch), config.yaml.bak-raster-swipe (before the swipes).
# Before the first install it copies the [Tiling] groups of all virtual desktops from kwinrc to
#   ~/.local/share/raster/rooms-tiling-before.ini
# (an older install had only the second desktop in there: the others are added).
# The script clears a tile layout without windows; --remove writes that copy back (KWin reads it
# at the next login).

set here (dirname (status filename))
set backup ~/.local/share/raster/rooms-tiling-before.ini
set ia ~/.config/inputactions/config.yaml
set shortcuts RasterRoomsFloat RasterRoomsOut RasterRoomsIn RasterRoomsAlone RasterRoomsAll RasterRoomsBack RasterRoomsAhead RasterRoomsGlide RasterRoomsMetaDown RasterRoomsMetaUp RasterRoomsPrevious RasterRoomsNext RasterRoomsRequest RasterRoomsTabletOn RasterRoomsTabletOff

# the raster-rooms blocks out of the InputActions config
function pinch_out
    test -e $ia; or return
    awk '/# raster-rooms begin/ { skip = 1 } !skip { print } /# raster-rooms end/ { skip = 0 }' $ia > $ia.tmp
    and mv $ia.tmp $ia
end

# 3-finger swipes up / down to KWin's Overview: commented out (between marks), and back again
function overview_off
    grep -q '# raster-rooms off begin' $ia; and return
    awk '
        function flush() {
            if (n && all ~ /type: swipe/ && all ~ /fingers: 3/ && all ~ /direction: (up|down)/ && all ~ /kwin,Overview/) {
                print "    # raster-rooms off begin"
                for (i = 1; i <= n; i++) print "#~ " item[i]
                print "    # raster-rooms off end"
            } else for (i = 1; i <= n; i++) print item[i]
            n = 0; all = ""
        }
        /^    - / { flush(); n = 1; item[1] = $0; all = $0; next }
        n && /^      / { item[++n] = $0; all = all "\n" $0; next }
        { flush(); print }
        END { flush() }' $ia > $ia.tmp
    and mv $ia.tmp $ia
end
function overview_on
    test -e $ia; and sed -i -e '/# raster-rooms off begin/d' -e '/# raster-rooms off end/d' -e 's/^#~ //' $ia
end

# a block under "<section>:" "  gestures:"; without that section, a section of its own (inside the block)
function block_in --argument-names section file
    if grep -q "^$section:" $ia
        awk -v s="$section:" -v f=$file '{ print } $0 == s { in_s = 1 } in_s && /^  gestures:/ && !done { while ((getline l < f) > 0) print l; done = 1 }' $ia > $ia.tmp
        and mv $ia.tmp $ia
    else
        begin
            head -1 $file
            echo "$section:"
            echo "  gestures:"
            tail -n +2 $file
        end >> $ia
    end
end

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

if test "$argv[1]" = --remove
    kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsEnabled --delete
    kwin_reconfigure
    unload
    kpackagetool6 --type=KWin/Script -r rasterrooms >/dev/null
    kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsglideEnabled --delete
    gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.unloadEffect rasterroomsglide >/dev/null
    kpackagetool6 --type=KWin/Effect -r rasterroomsglide >/dev/null
    # its shortcuts out of kglobalshortcutsrc
    for s in $shortcuts
        gdbus call --session -d org.kde.kglobalaccel -o /kglobalaccel -m org.kde.KGlobalAccel.unregister kwin $s >/dev/null
    end
    pinch_out
    overview_on
    inputactions config reload >/dev/null 2>&1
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
        echo "tile layouts of the desktops put back from $backup: active after the next login"
    end
    exit
end

# copy of the tile layouts from before (once; the groups that are not in there yet)
if not grep -q '^# all desktops' $backup 2>/dev/null
    mkdir -p (dirname $backup)
    touch $backup
    awk 'FNR == NR { if (/^\[/) have[$0] = 1; next }
         /^\[/ { on = index($0, "[Tiling][") == 1 && !($0 in have) } on && NF' $backup ~/.config/kwinrc > $backup.new
    cat $backup.new >> $backup
    rm $backup.new
    echo "# all desktops" >> $backup
end

kpackagetool6 --type=KWin/Script -u $here/rasterrooms >/dev/null 2>&1
or kpackagetool6 --type=KWin/Script -i $here/rasterrooms >/dev/null
kpackagetool6 --type=KWin/Effect -u $here/rasterroomsglide >/dev/null 2>&1
or kpackagetool6 --type=KWin/Effect -i $here/rasterroomsglide >/dev/null
kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsEnabled true
kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsglideEnabled true
unload
gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.unloadEffect rasterroomsglide >/dev/null
kwin_reconfigure
gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.loadEffect rasterroomsglide >/dev/null

# gestures: the blocks go in again under "touchpad: gestures:" and "keyboard: gestures:"
if test -e $ia
    test -e $ia.bak-raster-zoom; or cp $ia $ia.bak-raster-zoom
    test -e $ia.bak-raster-swipe; or cp $ia $ia.bak-raster-swipe
    pinch_out
    overview_off
    block_in touchpad $here/inputactions-rooms.yaml
    block_in keyboard $here/inputactions-rooms-keyboard.yaml
    inputactions config reload >/dev/null 2>&1
end
