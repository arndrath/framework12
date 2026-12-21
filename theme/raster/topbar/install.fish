#!/usr/bin/env fish
# Raster top bar: the program icons (rasterapps) and CPU / RAM / battery (rasterstats) in the
# Plasma panel at the top, and a tidy system tray.
#   fish install.fish            install / update; running it again adds nothing twice
#   fish install.fish --remove   both widgets away, the name and the tray as they were
# No sudo. Stops at the first error and says where. Writes:
#   ~/.local/share/plasma/plasmoids/org.arndrath.{rasterapps,rasterstats}   the two widgets
#   ~/.local/share/plasma/plasmoids/org.arndrath.{rasterleft,rastersearch}  updated (name can be
#                                  switched off; "Search" exactly in the middle)
#   ~/.local/share/locale/de/LC_MESSAGES/plasma_applet_org.arndrath.{rasterapps,rasterstats}.mo
#   ~/.local/share/raster/topbar-tray.json   the tray's settings from before, for --remove
#   the panel's layout (~/.config/plasma-org.kde.plasma.desktop-appletsrc), through Plasma;
#   backup once: *.bak-raster-topbar
# Restarts plasmashell (the panel is away for a moment) when a widget's files have changed: Plasma
# keeps loaded QML. Needs raster-left from the same version (../left/install.fish): it owns the
# program list and starts the programs.

set here (realpath (dirname (status filename)))
set plasmoids ~/.local/share/plasma/plasmoids
set locale_de ~/.local/share/locale/de/LC_MESSAGES
set appletsrc ~/.config/plasma-org.kde.plasma.desktop-appletsrc
set tray_before ~/.local/share/raster/topbar-tray.json
set ours org.arndrath.rasterapps org.arndrath.rasterstats

function fail
    echo "topbar: FAILED: $argv" >&2
    exit 1
end

# Nothing is written or deleted with an empty path.
for name in HOME here plasmoids locale_de appletsrc tray_before ours
    test -n "$$name"; or fail "\$$name is empty, nothing was changed"
end
string match -q '/*' -- $HOME; or fail "\$HOME is not a full path, nothing was changed"

# Runs JavaScript in plasmashell and prints what it prints. A script error is a failure here too
# (gdbus reports it as a D-Bus error).
function plasma_script -a js
    set -l out (gdbus call --session -d org.kde.plasmashell -o /PlasmaShell -m org.kde.PlasmaShell.evaluateScript $js)
    or return 1
    # ('text',) -> text
    string join \n -- $out | string replace -r "^\(['\"]" '' | string replace -r "['\"],\)\$" ''
    return 0
end

function wait_for_shell
    for i in (seq 100)
        set -l n (plasma_script 'print(panels().filter(p => p.location === "top").length)' 2>/dev/null)
        string match -qr '^[1-9]' -- "$n"; and return 0
        sleep 0.2
    end
    return 1
end

function restart_shell
    systemctl --user restart plasma-plasmashell.service; and wait_for_shell
end

# Installs or updates a widget; sets $changed if its files were different.
function install_widget -a dir
    set -l id (basename $dir)
    diff -rq $dir $plasmoids/$id >/dev/null 2>&1; and return 0
    if test -d $plasmoids/$id
        kpackagetool6 --type=Plasma/Applet -u $dir >/dev/null
    else
        kpackagetool6 --type=Plasma/Applet -i $dir >/dev/null
    end
    or return 1
    diff -rq $dir $plasmoids/$id >/dev/null; or return 1
    set -g changed yes
end

wait_for_shell; or fail "plasmashell does not answer, or there is no panel at the top"

switch "$argv[1]"
    case --remove
        set -l old null
        test -s $tray_before; and set old (cat $tray_before | string collect)
        plasma_script '
            const before = '"$old"';
            for (const p of panels().filter(p => p.location === "top")) {
                for (const id of ["org.arndrath.rasterapps", "org.arndrath.rasterstats"])
                    for (const w of p.widgets(id)) w.remove();
                for (const w of p.widgets("org.arndrath.rasterleft")) {
                    w.currentConfigGroup = ["General"];
                    w.writeConfig("showName", true);
                }
                if (before) for (const w of p.widgets("org.kde.plasma.systemtray")) {
                    w.currentConfigGroup = ["General"];
                    w.writeConfig("shownItems", before.shown);
                    w.writeConfig("hiddenItems", before.hidden);
                }
            }' >/dev/null
        or fail "the panel could not be changed"
        for id in $ours
            if test -d $plasmoids/$id
                kpackagetool6 --type=Plasma/Applet -r $id >/dev/null; or fail "$id could not be uninstalled"
            end
        end
        # only these two translations, spelled out; raster-left's own stay
        rm -f ~/.local/share/locale/de/LC_MESSAGES/plasma_applet_org.arndrath.rasterapps.mo
        rm -f ~/.local/share/locale/de/LC_MESSAGES/plasma_applet_org.arndrath.rasterstats.mo
        rm -f ~/.local/share/raster/topbar-tray.json
        if test "$old" = null
            echo "topbar: removed, the name is back. No saved tray settings found: the tray stays as it is."
        else
            echo "topbar: removed, the name is back, the tray as before."
        end
        exit 0
    case ''
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end

# raster-left must know the program list for the top bar (property apps)
busctl --user get-property org.raster.Left /left org.raster.Left apps >/dev/null 2>&1
or fail "raster-left is missing or too old. First: fish "(realpath $here/../left)"/install.fish"

if test -e $appletsrc; and not test -e $appletsrc.bak-raster-topbar
    cp -p $appletsrc $appletsrc.bak-raster-topbar; or fail "no backup of the panel layout"
end

mkdir -p $locale_de; or fail "$locale_de"
for id in $ours
    msgfmt -o $locale_de/plasma_applet_$id.mo $here/po/de/plasma_applet_$id.po; or fail "translation of $id"
end

set -g changed no
for dir in $here/plasmoid/* $here/../left/plasmoid/org.arndrath.rasterleft $here/../plasmoids/org.arndrath.rastersearch
    install_widget (realpath $dir); or fail (basename $dir)" could not be installed"
end
if test $changed = yes
    restart_shell; or fail "plasmashell did not come back: systemctl --user status plasma-plasmashell"
end

# the widgets in their places: rasterapps right of the left bar's icon, rasterstats left of the tray
plasma_script '
    for (const p of panels().filter(p => p.location === "top")) {
        const one = (id, index) => {
            const have = p.widgets(id);
            const w = have.length ? have[0] : p.addWidget(id);
            for (const more of have.slice(1)) more.remove();
            if (!have.length) w.index = index();
        };
        const left = p.widgets("org.arndrath.rasterleft")[0], tray = p.widgets("org.kde.plasma.systemtray")[0];
        one("org.arndrath.rasterapps", () => left ? left.index + 1 : 0);
        one("org.arndrath.rasterstats", () => tray ? tray.index : p.widgets().length - 1);
        if (left) { left.currentConfigGroup = ["General"]; left.writeConfig("showName", false); }
    }' >/dev/null
or fail "the widgets could not be put into the panel"
for id in $ours
    set -l n (plasma_script "print(panels().filter(p => p.location === 'top').reduce((n, p) => n + p.widgets('$id').length, 0))")
    test "$n" = 1; or fail "$id is not in the panel exactly once"
end

# The tray: "Disks & Devices" when relevant, everything else behind the arrow. Before that its
# settings are kept once, for --remove. Entries set to "disabled" stay that. Tray icons of programs
# are known only while they run: a new program's icon is hidden by running this again.
if not test -s $tray_before
    set -l now (plasma_script '
        const w = panels().filter(p => p.location === "top")[0].widgets("org.kde.plasma.systemtray")[0];
        if (w) {
            w.currentConfigGroup = ["General"];
            const list = k => [].concat(w.readConfig(k, [])).join(",").split(",").filter(x => x);
            print(JSON.stringify({shown: list("shownItems"), hidden: list("hiddenItems")}));
        }')
    or fail "the tray's settings could not be read"
    if test -n "$now"
        mkdir -p (dirname $tray_before); and echo $now > $tray_before; or fail "$tray_before"
    end
end
set items
for item in (busctl --user get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null | string match -ra '"[^"]+"' | string trim -c '"')
    set -l at (string split -m 1 / $item)
    set -l id (busctl --user get-property $at[1] /$at[2] org.kde.StatusNotifierItem Id 2>/dev/null | string match -rg '^s "([^"\\\\]+)"$')
    test -n "$id"; and set -a items "\"$id\""
end
set items (string join , -- $items | string collect)
plasma_script '
    const running = ['"$items"'];
    for (const p of panels().filter(p => p.location === "top"))
        for (const w of p.widgets("org.kde.plasma.systemtray")) {
            w.currentConfigGroup = ["General"];
            const list = k => [].concat(w.readConfig(k, [])).join(",").split(",").filter(x => x);
            const off = list("disabledStatusNotifiers");
            const all = list("hiddenItems").concat(list("extraItems"), running)
                .filter((x, i, a) => a.indexOf(x) === i && x !== "org.kde.plasma.devicenotifier" && !off.includes(x));
            w.writeConfig("shownItems", []);
            w.writeConfig("hiddenItems", all);
        }' >/dev/null
or fail "the tray could not be set"

echo "topbar: installed."
echo "  rasterapps    program icons, right of the left bar's icon (the name is off)"
echo "  rasterstats   CPU, RAM, BAT, left of the tray"
echo "  tray          only Disks & Devices shows, when relevant; the rest behind the arrow"
echo "  backup        $appletsrc.bak-raster-topbar"
echo "  back          fish $here/install.fish --remove"
