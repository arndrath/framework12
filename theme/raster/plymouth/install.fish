#!/usr/bin/env fish
# Raster Plymouth theme (boot and shutdown). ⚠️ needs sudo, rebuilds the initramfs.
#
#   fish install.fish                 install the theme and make it the default (initramfs rebuilt)
#   fish install.fish --test          show boot: 6 s turning, then a test password prompt
#                                     (right word: richtig), then quit. Run it on a text console
#                                     (Ctrl+Alt+F3, log in), not inside Plasma: KWin holds the screen.
#   fish install.fish --test-shutdown show the shutdown effect (also on a text console)
#   fish install.fish --remove        back to the previous theme (initramfs rebuilt), delete raster
#
# Before installing: sudo snapper -c root create -d "vor Raster Plymouth"
#
# Touches:
#   /usr/share/plymouth/themes/raster/       (the theme)
#   plymouth default theme via plymouth-set-default-theme (writes /etc/plymouth/plymouthd.conf)
#   the initramfs (rebuilt by plymouth-set-default-theme -R)
#   ~/.local/state/raster/plymouth-previous  (the theme to go back to)
#
# Images: raster/ holds frames for 1920 × 1200 at 125 % (the Framework 12 panel). For another
# panel, the script renders them again with tools/make_frames.py (needs python3-pillow).

set here (realpath (dirname (status filename)))
set dest /usr/share/plymouth/themes/raster
set state ~/.local/state/raster
set prev_file $state/plymouth-previous

function need_script_plugin
    if not rpm -q plymouth-plugin-script >/dev/null 2>&1
        echo "installing plymouth-plugin-script (sudo dnf)"
        sudo dnf install -y plymouth-plugin-script; or exit 1
    end
end

function panel_size
    # first mode of the internal panel, e.g. 1920x1200
    for m in /sys/class/drm/card*-eDP-*/modes
        head -n1 $m
        return
    end
end

function frames_dir
    set size (panel_size)
    if test -z "$size" -o "$size" = 1920x1200
        echo $here/raster
        return
    end
    set w (string split x $size)[1]
    set h (string split x $size)[2]
    set tmp (mktemp -d)
    cp $here/raster/raster.plymouth $here/raster/raster.script $tmp/
    echo "panel $size: rendering frames (scale 1.25)" >&2
    python3 $here/tools/make_frames.py $w $h 1.25 $tmp >&2; or exit 1
    echo $tmp
end

function install_theme
    need_script_plugin
    set src (frames_dir)
    sudo rm -rf $dest
    sudo mkdir -p $dest
    sudo cp $src/raster.plymouth $src/raster.script $src/*.png $dest/
    echo "installed $dest"
end

switch "$argv[1]"
    case ''
        install_theme
        mkdir -p $state
        set cur (plymouth-set-default-theme)
        if test "$cur" != raster
            echo $cur > $prev_file
            echo "previous theme: $cur (saved in $prev_file)"
        end
        echo "setting raster as default and rebuilding the initramfs (takes a minute) …"
        sudo plymouth-set-default-theme -R raster; or exit 1
        echo "done: visible from the next boot on"
    case --test
        install_theme
        sudo plymouthd --mode=boot; or exit 1
        sudo plymouth show-splash
        sleep 6
        sudo plymouth ask-for-password --prompt="Test" --command="grep -qx richtig" --number-of-tries=3
        sleep 6
        sudo plymouth quit
    case --test-shutdown
        install_theme
        sudo plymouthd --mode=shutdown; or exit 1
        sudo plymouth show-splash
        sleep 4
        sudo plymouth quit
    case --remove
        set prev bgrt
        test -f $prev_file; and set prev (cat $prev_file)
        echo "back to $prev, rebuilding the initramfs …"
        sudo plymouth-set-default-theme -R $prev; or exit 1
        sudo rm -rf $dest
        rm -f $prev_file
        echo "removed $dest"
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end
