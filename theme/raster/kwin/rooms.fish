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
# A step that fails stops it with what the tool said and exit code 1; at the end one line says
# what is installed and running. Running it again is safe.

set here (dirname (status filename))
set backup ~/.local/share/raster/rooms-tiling-before.ini
source $here/inputactions.fish
or exit 1
set shortcuts RasterRoomsFloat RasterRoomsOut RasterRoomsIn RasterRoomsAlone RasterRoomsAll RasterRoomsBack RasterRoomsAhead RasterRoomsGlide RasterRoomsMetaDown RasterRoomsMetaUp RasterRoomsPrevious RasterRoomsNext RasterRoomsRequest RasterRoomsTabletOn RasterRoomsTabletOff RasterRoomsSwipeUp RasterRoomsSwipeDown

# run a command quietly; if it fails, show what it said and stop
function must
    set -l said ($argv 2>&1)
    set -l rc $status
    test $rc -eq 0; and return 0
    echo "failed ($rc): $argv" >&2
    test -n "$said"; and printf '  %s\n' $said >&2
    echo "rooms.fish: stopped, not everything is installed" >&2
    exit 1
end

# The changes to the InputActions config, all on the copy $ia_new (inputactions.fish).
# The raster-rooms blocks out:
function pinch_out
    ia_filter awk '/# raster-rooms begin/ { skip = 1 } !skip { print } /# raster-rooms end/ { skip = 0 }'
end

# 3-finger swipes up / down to KWin's Overview: commented out (between marks), and back again
function overview_off
    grep -q '# raster-rooms off begin' $ia_new; and return 0
    ia_filter awk '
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
        END { flush() }'
end
function overview_on
    ia_filter sed -e '/# raster-rooms off begin/d' -e '/# raster-rooms off end/d' -e 's/^#~ //'
end

# a block under "<section>:" "  gestures:"; without that section, a section of its own (inside the block)
function block_in --argument-names section file
    if grep -q "^$section:" $ia_new
        ia_filter awk -v s="$section:" -v f=$file '{ print } $0 == s { in_s = 1 } in_s && /^  gestures:/ && !done { while ((getline l < f) > 0) print l; done = 1 }'
    else
        begin
            head -1 $file
            echo "$section:"
            echo "  gestures:"
            tail -n +2 $file
        end >> $ia_new
    end
end

# install or update a KWin package: type, id
function package --argument-names type id
    set -l dir scripts
    test $type = KWin/Effect; and set dir effects
    if test -e ~/.local/share/kwin/$dir/$id
        must kpackagetool6 --type=$type -u $here/$id
    else
        must kpackagetool6 --type=$type -i $here/$id
    end
end
function plugin_on --argument-names key
    test "$(kreadconfig6 --file kwinrc --group Plugins --key $key)" = true
end
function kwin_says --argument-names path method id      # KWin answers true
    gdbus call --session -d org.kde.KWin -o $path -m $method $id 2>/dev/null | string match -q '*true*'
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
    if ia_begin
        pinch_out; and overview_on; and ia_commit
        or echo "the gestures of the rooms may still be in $ia" >&2
    end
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
if not grep -q '^# all desktops' $backup 2>/dev/null; and test -e ~/.config/kwinrc
    mkdir -p (dirname $backup)
    touch $backup
    awk 'FNR == NR { if (/^\[/) have[$0] = 1; next }
         /^\[/ { on = index($0, "[Tiling][") == 1 && !($0 in have) } on && NF' $backup ~/.config/kwinrc > $backup.new
    cat $backup.new >> $backup
    rm $backup.new
    echo "# all desktops" >> $backup
end

package KWin/Script rasterrooms
package KWin/Effect rasterroomsglide
must kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsEnabled true
must kwriteconfig6 --file kwinrc --group Plugins --key rasterroomsglideEnabled true
unload
gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.unloadEffect rasterroomsglide >/dev/null
kwin_reconfigure
gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.loadEffect rasterroomsglide >/dev/null

# gestures: the blocks go in again under "touchpad: gestures:" and "keyboard: gestures:", all in
# one step (inputactions.fish)
set gestures "no InputActions, no gestures"
if test -e $ia
    test -e $ia.bak-raster-zoom; or must cp $ia $ia.bak-raster-zoom
    test -e $ia.bak-raster-swipe; or must cp $ia $ia.bak-raster-swipe
    ia_begin
    and pinch_out
    and overview_off
    and block_in touchpad $here/inputactions-rooms.yaml
    and block_in keyboard $here/inputactions-rooms-keyboard.yaml
    and ia_commit
    or begin
        echo "rooms.fish: stopped, the gestures are not installed" >&2
        exit 1
    end
    set gestures "gestures in place"
end

# Is it all there?
set wrong
diff -rq $here/rasterrooms ~/.local/share/kwin/scripts/rasterrooms >/dev/null 2>&1; or set -a wrong "script not installed"
diff -rq $here/rasterroomsglide ~/.local/share/kwin/effects/rasterroomsglide >/dev/null 2>&1; or set -a wrong "effect not installed"
plugin_on rasterroomsEnabled; or set -a wrong "script not switched on"
plugin_on rasterroomsglideEnabled; or set -a wrong "effect not switched on"

# KWin loads the script a moment after it reads its settings. It keeps its list
# of packages for about 30 s, though: a package that was not there when it last looked is not
# found until then. So it is asked again until both run.
function running
    kwin_says /Scripting org.kde.kwin.Scripting.isScriptLoaded rasterrooms
    and kwin_says /Effects org.kde.kwin.Effects.isEffectLoaded rasterroomsglide
end
for i in (seq 400)   # 40 s
    set -q wrong[1]; or running; and break
    test $i -eq 20; and echo "waiting for KWin to find the new packages (up to 40 s) ..."
    if test (math $i % 30) -eq 20
        kwin_reconfigure
        gdbus call --session -d org.kde.KWin -o /Effects -m org.kde.kwin.Effects.loadEffect rasterroomsglide >/dev/null
    end
    sleep 0.1
end
kwin_says /Scripting org.kde.kwin.Scripting.isScriptLoaded rasterrooms; or set -a wrong "script not running"
kwin_says /Effects org.kde.kwin.Effects.isEffectLoaded rasterroomsglide; or set -a wrong "effect not running"
if set -q wrong[1]
    echo "rooms.fish: "(string join ", " $wrong) >&2
    exit 1
end
echo "rooms.fish: script and effect installed, switched on and running; $gestures"
