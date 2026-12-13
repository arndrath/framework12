#!/usr/bin/env fish
# Downloads sort: a suggestion for every new download, old installers to the trash.
#   fish install.fish            install / update and start
#   fish install.fish --test     show the suggestions for six test files in a test folder;
#                                needs no install, does not touch ~/Downloads or ~/Nextcloud
#   fish install.fish --remove   undo; the config and the sorted folders stay, asks about the learned rules
# No sudo. Writes:
#   ~/.local/bin/downloads-sort                      the script
#   ~/.config/systemd/user/downloads-sort*           path + service, timer + service
#   ~/.config/downloads-sort/config                  from config.example, if there is none or it was never edited
#   ~/.config/downloads-sort/learned                 written by the script: rules from your clicks
#   ~/.local/state/downloads-sort/seen               files that were already suggested

set here (realpath (dirname (status filename)))
set script ~/.local/bin/downloads-sort
set units_dir ~/.config/systemd/user
set config ~/.config/downloads-sort/config
set learned ~/.config/downloads-sort/learned
set state ~/.local/state/downloads-sort
# config.example of the first version, without places and model
set first_config 3c45810f529a02d351b4aee938163b50ae5caef15a0f05af3ac5c909ec23c401
set active downloads-sort.path downloads-sort-cleanup.timer
set units $active downloads-sort.service downloads-sort-cleanup.service

switch "$argv[1]"
    case --remove
        set base ~/Downloads
        test -x $script; and test -e $config; and set base ($script base)
        systemctl --user disable --now $active 2>/dev/null
        systemctl --user stop downloads-sort.service downloads-sort-cleanup.service 'downloads-sort-ask-*' 2>/dev/null
        rm -f $units_dir/$units $script $state/seen $state/seen.new $state/ai.lock $learned.lock $learned.new
        test -d $state; and rmdir $state
        # the timer's "last run" stamp
        rm -f ~/.local/share/systemd/timers/stamp-downloads-sort-cleanup.timer
        systemctl --user daemon-reload
        echo "removed: units, script, list of known files"
        if test -e $learned
            set answer
            isatty stdin; and read -P "delete the "(string match -rv '^\s*(#|$)' < $learned | count)" learned rules ($learned)? [y/N] " answer
            if string match -qi y -- "$answer"
                rm $learned
                echo "removed: learned rules"
            else
                echo "stays:   $learned"
            end
        end
        echo "stays:   $config"
        echo "stays:   the sorted folders, with everything in them"
        echo "Installers in the trash can be restored in Dolphin (trash:/)."
        exit 0
    case --test
        set dir (mktemp -d -t downloads-sort-test.XXXXXX); or exit 1
        mkdir $dir/Downloads
        string replace -a '~/Downloads' $dir/Downloads < $here/config.example | string replace -a '~/Nextcloud' $dir/Nextcloud > $dir/config
        for name in Halter.3mf Programm.rpm Rechnung.pdf Quellen.tar.gz
            echo test > $dir/Downloads/$name
        end
        # these must stay silent
        echo test > $dir/Downloads/Film.pdf.part
        touch $dir/Downloads/Leer.pdf
        # these two go to the model, if it runs: an invoice without "Rechnung" in its name, a picture
        $here/test_downloads_sort.py --pdf > $dir/Downloads/schreiben_4711.pdf; or exit 1
        echo test > $dir/Downloads/Foto.jpg
        echo "six suggestions should appear, two of them a few seconds later; none for .part and the empty file"
        $here/downloads-sort --config $dir/config --learned $dir/learned --seen $dir/seen scan; or exit 1
        echo "test folder: $dir/Downloads"
        echo "look at the result: find $dir -type f; learned: $dir/learned"
        echo "away with it:       rm -r $dir"
        exit 0
    case ''
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end

for command in notify-send kioclient gdbus systemd-run python3 pdftotext kdialog
    command -q $command; or begin
        echo "missing: $command" >&2
        exit 1
    end
end

mkdir -p (dirname $script) $units_dir (dirname $config); or exit 1
install -m 755 $here/downloads-sort $script; or exit 1
if not test -e $config
    cp $here/config.example $config; or exit 1
else if test (sha256sum < $config | string split -f 1 ' ') = $first_config
    cp $here/config.example $config; or exit 1
    # this version also looks at files of unknown kinds: what is there now was not meant
    test -e $state/seen; and begin; $script baseline; or exit 1; end
    echo "config: new version with places, names and model (the old one was never edited)"
else if not string match -qr '^\[places\]' < $config
    echo "your config was edited and stays as it is: folders in base, no model."
    echo "For the new sections see $here/config.example"
end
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
