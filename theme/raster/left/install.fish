#!/usr/bin/env fish
# Raster Left: build raster-left, install it for this user and wire it up.
#   fish install.fish             build, install / update, panel icon, shortcut, gesture, (re)start
#   fish install.fish --rebuild   same, from a clean build folder (after a Qt / Plasma update)
#   fish install.fish --stop      stop the running bar (it comes back on the next toggle or login)
#   fish install.fish --restart   stop and start the installed bar again, no build
#   fish install.fish --remove    undo everything below except the KWin script (see README)
# No sudo. Writes:
#   ~/.local/share/raster/bin/raster-left             the program
#   ~/.local/share/applications/raster-left.desktop   app id + X-KDE-Wayland-Interfaces
#   ~/.config/autostart/raster-left.desktop           start at login (closed)
#   ~/.local/share/dbus-1/services/org.raster.Left.service   start on the first toggle
#   ~/.local/share/plasma/plasmoids/org.arndrath.rasterleft  panel icon, replaces the launcher
#   ~/.local/share/locale/<lang>/LC_MESSAGES/{raster-left,plasma_applet_org.arndrath.rasterleft}.mo
#                                                     translations, built from po/ (German)
#   kglobalaccel: Meta+Backspace -> "Raster: Toggle Left Sidebar" instead of KWin's "Window Restore"
#   ~/.config/inputactions/config.yaml                3 fingers right (block between markers)
# and runs ../kwin/install.fish (script + effect: windows make room, slide, shortcut).
# Backups (once, before the first change): *.bak-raster-left next to the panel layout, the
# shortcut file and the gesture file.

set here (realpath (dirname (status filename)))
set bin ~/.local/share/raster/bin/raster-left
set app ~/.local/share/applications/raster-left.desktop
set autostart ~/.config/autostart/raster-left.desktop
set service ~/.local/share/dbus-1/services/org.raster.Left.service
set gestures ~/.config/inputactions/config.yaml
set appletsrc ~/.config/plasma-org.kde.plasma.desktop-appletsrc
set shortcuts ~/.config/kglobalshortcutsrc
set toggle "busctl --user call org.raster.Left /left org.raster.Left toggle"
set meta_backspace 285212675   # Qt key code of Meta+Backspace
set locale_dir ~/.local/share/locale
set domains raster-left plasma_applet_org.arndrath.rasterleft

function stop_bar
    pkill -x raster-left
    for i in (seq 50)
        pgrep -x raster-left >/dev/null; or break
        sleep 0.1
    end
end

function start_bar
    setsid $bin >/dev/null 2>&1 </dev/null &
    disown
end

function backup -a file
    test -e $file; and not test -e $file.bak-raster-left; and cp -p $file $file.bak-raster-left
end

function plasma_script -a js
    gdbus call --session -d org.kde.plasmashell -o /PlasmaShell -m org.kde.PlasmaShell.evaluateScript $js >/dev/null
end

function set_keys -a action friendly keys
    gdbus call --session -d org.kde.kglobalaccel -o /kglobalaccel -m org.kde.KGlobalAccel.setShortcut \
        "['kwin', '$action', 'KWin', '$friendly']" "@ai [$keys]" 4 >/dev/null   # 4: take these keys
end

switch "$argv[1]"
    case --stop
        stop_bar
        exit 0
    case --restart
        stop_bar
        start_bar
        exit 0
    case --remove
        stop_bar
        # panel: the application launcher back in front, the icon away
        plasma_script '
            for (const p of panels().filter(p => p.location === "top")) {
                if (!p.widgets("org.kde.plasma.kickoff").length) p.addWidget("org.kde.plasma.kickoff").index = 0;
                for (const w of p.widgets("org.arndrath.rasterleft")) w.remove();
            }'
        kpackagetool6 --type=Plasma/Applet -r org.arndrath.rasterleft >/dev/null 2>&1
        # shortcut: Meta+Backspace back to "Window Restore"
        set_keys RasterLeftToggle 'Raster: Toggle Left Sidebar' ''
        set_keys 'Window Restore' 'Restore Window' $meta_backspace
        # gesture block
        test -e $gestures; and sed -i '/# raster-left begin/,/# raster-left end/d' $gestures
        rm -f $bin $app $autostart $service ~/.config/rasterleftrc
        for po in $here/po/*/*.po
            rm -f $locale_dir/(basename (dirname $po))/LC_MESSAGES/(basename $po .po).mo
        end
        rmdir ~/.local/share/raster/bin ~/.local/share/raster ~/.local/share/dbus-1/services ~/.local/share/dbus-1 2>/dev/null
        echo "removed. Log out and in again for the gesture. The KWin script keeps its left-bar code (harmless without the bar)."
        exit 0
    case --rebuild
        rm -rf $here/build
    case ''
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end

cmake -S $here -B $here/build -DCMAKE_BUILD_TYPE=Release >/dev/null; or exit 1
cmake --build $here/build >/dev/null; or exit 1

# program, desktop files, D-Bus activation
mkdir -p (dirname $bin) (dirname $app) (dirname $autostart) (dirname $service)
stop_bar
install -m 755 $here/build/raster-left $bin
string replace @BIN@ $bin < $here/raster-left.desktop > $app
string replace @BIN@ $bin < $here/raster-left.desktop > $autostart
string replace @BIN@ $bin < $here/org.raster.Left.service > $service
gdbus call --session -d org.freedesktop.DBus -o /org/freedesktop/DBus -m org.freedesktop.DBus.ReloadConfig >/dev/null

# translations (po/<lang>/<domain>.po); English needs none
for po in $here/po/*/*.po
    set lang (basename (dirname $po))
    mkdir -p $locale_dir/$lang/LC_MESSAGES
    msgfmt -o $locale_dir/$lang/LC_MESSAGES/(basename $po .po).mo $po; or exit 1
end

# KWin script + effect: room, slide, Meta+Backspace
fish $here/../kwin/install.fish

# panel icon in place of the application launcher
backup $appletsrc
kpackagetool6 --type=Plasma/Applet -u $here/plasmoid/org.arndrath.rasterleft >/dev/null 2>&1
or kpackagetool6 --type=Plasma/Applet -i $here/plasmoid/org.arndrath.rasterleft >/dev/null
plasma_script '
    for (const p of panels().filter(p => p.location === "top")) {
        if (!p.widgets("org.arndrath.rasterleft").length) p.addWidget("org.arndrath.rasterleft").index = 0;
        for (const w of p.widgets("org.kde.plasma.kickoff")) w.remove();
    }'

# Meta+Backspace: from "Window Restore" to the bar
backup $shortcuts
set_keys 'Window Restore' 'Restore Window' ''
set_keys RasterLeftToggle 'Raster: Toggle Left Sidebar' $meta_backspace

# gesture: 3 fingers right (InputActions reads it at login)
if test -e $gestures; and not grep -q '# raster-left begin' $gestures
    backup $gestures
    printf '%s\n' \
        '' \
        '    # raster-left begin' \
        '    # 3 fingers right -> left sidebar open/closed' \
        '    - type: swipe' \
        '      fingers: 3' \
        '      direction: right' \
        '      actions:' \
        '        - on: begin' \
        "          command: $toggle" \
        '    # raster-left end' >> $gestures
    echo "gesture added: log out and in again to use it"
end

start_bar
