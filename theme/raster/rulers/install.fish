#!/usr/bin/env fish
# Raster rulers: build raster-rulers, install it for this user and start it at login.
#   fish install.fish             build, install / update, autostart, (re)start
#   fish install.fish --rebuild   same, from a clean build folder (after a Qt / Plasma update)
#   fish install.fish --stop      stop the running rulers (they come back at the next login)
#   fish install.fish --restart   stop and start the installed rulers again, no build
#   fish install.fish --remove    stop and remove binary, autostart entry and setting
# Touches only ~/.local/share/raster, ~/.config/autostart and ~/.config/rasterrulersrc. No sudo.
# The pointer, the shortcut Meta+R and full screen come from the KWin script "raster":
# install it with ../kwin/install.fish.

set here (realpath (dirname (status filename)))
set bin ~/.local/share/raster/bin/raster-rulers
set autostart ~/.config/autostart/raster-rulers.desktop

function stop_rulers
    pkill -x raster-rulers
    for i in (seq 50)
        pgrep -x raster-rulers >/dev/null; or break
        sleep 0.1
    end
end

function start_rulers
    setsid $bin >/dev/null 2>&1 </dev/null &
    disown
end

switch "$argv[1]"
    case --stop
        stop_rulers
        exit 0
    case --restart
        stop_rulers
        start_rulers
        exit 0
    case --remove
        stop_rulers
        rm -f $bin $autostart ~/.config/rasterrulersrc
        rmdir ~/.local/share/raster/bin ~/.local/share/raster 2>/dev/null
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

mkdir -p (dirname $bin) (dirname $autostart)
stop_rulers
install -m 755 $here/build/raster-rulers $bin
string replace @BIN@ $bin < $here/raster-rulers.desktop > $autostart
start_rulers
