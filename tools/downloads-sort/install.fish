#!/usr/bin/env fish
# Downloads sort: a suggestion for every new download, old installers to the trash.
#   fish install.fish            install / update and start
#   fish install.fish --test     show the suggestions for five test files in a test folder;
#                                needs no install, does not touch ~/Downloads
#   fish install.fish --remove   undo; the config and the sorted folders stay
# No sudo. Writes:
#   ~/.local/bin/downloads-sort                      the script
#   ~/.config/systemd/user/downloads-sort*           path + service, timer + service
#   ~/.config/downloads-sort/config                  from config.example, only if there is none
#   ~/.local/state/downloads-sort/seen               files that were already suggested

set here (realpath (dirname (status filename)))
set script ~/.local/bin/downloads-sort
set units_dir ~/.config/systemd/user
set config ~/.config/downloads-sort/config
set state ~/.local/state/downloads-sort
set active downloads-sort.path downloads-sort-cleanup.timer
set units $active downloads-sort.service downloads-sort-cleanup.service

switch "$argv[1]"
    case --remove
        set base ~/Downloads
        test -x $script; and test -e $config; and set base ($script base)
        systemctl --user disable --now $active 2>/dev/null
        systemctl --user stop downloads-sort.service downloads-sort-cleanup.service 'downloads-sort-ask-*' 2>/dev/null
        rm -f $units_dir/$units $script $state/seen $state/seen.new
        test -d $state; and rmdir $state
        # the timer's "last run" stamp
        rm -f ~/.local/share/systemd/timers/stamp-downloads-sort-cleanup.timer
        systemctl --user daemon-reload
        echo "removed: units, script, list of known files"
        echo "stays:   $config"
        echo "stays:   the sorted folders in $base, with everything in them"
        echo "Installers in the trash can be restored in Dolphin (trash:/)."
        exit 0
    case --test
        set dir (mktemp -d -t downloads-sort-test.XXXXXX); or exit 1
        mkdir $dir/Downloads
        string replace -r '^base *=.*' "base = $dir/Downloads" < $here/config.example > $dir/config
        for name in Halter.3mf Programm.rpm Foto.jpg Rechnung.pdf Quellen.tar.gz
            echo test > $dir/Downloads/$name
        end
        # these must stay silent
        echo test > $dir/Downloads/Film.pdf.part
        echo test > $dir/Downloads/Unbekannt.xyz
        touch $dir/Downloads/Leer.pdf
        echo "five suggestions should appear in a moment; no suggestion for .part, .xyz and the empty file"
        $here/downloads-sort --config $dir/config --seen $dir/seen scan; or exit 1
        echo "test folder: $dir/Downloads"
        echo "look at the result: find $dir/Downloads -type f"
        echo "away with it:       rm -r $dir"
        exit 0
    case ''
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end

for command in notify-send kioclient gdbus systemd-run python3
    command -q $command; or begin
        echo "missing: $command" >&2
        exit 1
    end
end

mkdir -p (dirname $script) $units_dir (dirname $config); or exit 1
install -m 755 $here/downloads-sort $script; or exit 1
test -e $config; or cp $here/config.example $config; or exit 1
set base ($script base); or exit 1
if not test -d $base
    echo "no such folder: $base (set \"base\" in $config)" >&2
    exit 1
end

# what is there already is not suggested, only what comes from now on
test -e $state/seen; or $script baseline; or exit 1

for unit in $units
    # % is special in unit files. No "or exit": string replace fails when there is nothing to replace
    string replace @BASE@ (string replace -a % %% $base) < $here/$unit > $units_dir/$unit
end
systemctl --user daemon-reload
systemctl --user enable --quiet $active; or exit 1
systemctl --user restart $active; or exit 1

echo "installed, watching $base"
echo "config: $config"
