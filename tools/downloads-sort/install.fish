#!/usr/bin/env fish
# Downloads sort: a suggestion for every new download, old installers to the trash.
#   fish install.fish            install / update and start
#   fish install.fish --test     show the suggestions for nine test files in a test folder, with a vault
#                                of its own; goes away at the end; needs no install, does not touch ~/Downloads, ~/Nextcloud, ~/Vaults
#   fish install.fish --remove   undo; the config and the sorted folders stay, asks about the learned rules
# No sudo. Writes:
#   ~/.local/bin/downloads-sort                      the script
#   ~/.config/fish/functions/tresor.fish             the command tresor: open and close the vault
#   ~/.config/systemd/user/downloads-sort*           path + service, timer + service
#   ~/.config/downloads-sort/config                  from config.example, if there is none or it was never edited
#   ~/.config/downloads-sort/config.bak-vor-tresor   the config from before the vault
#   ~/.config/downloads-sort/learned                 written by the script: rules from your clicks
#   ~/.local/state/downloads-sort/seen               files that were already suggested

set here (realpath (dirname (status filename)))
set script ~/.local/bin/downloads-sort
set tresor ~/.config/fish/functions/tresor.fish
set units_dir ~/.config/systemd/user
set config ~/.config/downloads-sort/config
set learned ~/.config/downloads-sort/learned
set state ~/.local/state/downloads-sort
# config.example of the first version, without places and model
set first_config 3c45810f529a02d351b4aee938163b50ae5caef15a0f05af3ac5c909ec23c401
# and of the one before the vault
set second_config 87406ab43a933daf710b04a58b10b30060a6144c329ffa00d56d51ca10613261
set active downloads-sort.path downloads-sort-cleanup.timer
set units $active downloads-sort.service downloads-sort-cleanup.service

switch "$argv[1]"
    case --remove
        set base ~/Downloads
        test -x $script; and test -e $config; and set base ($script base)
        systemctl --user disable --now $active 2>/dev/null
        systemctl --user stop downloads-sort.service downloads-sort-cleanup.service 'downloads-sort-ask-*' 2>/dev/null
        rm -f $units_dir/$units $script $tresor $state/seen $state/seen.new $state/ai.lock $learned.lock $learned.new
        test -d $state; and rmdir $state
        # the timer's "last run" stamp
        rm -f ~/.local/share/systemd/timers/stamp-downloads-sort-cleanup.timer
        systemctl --user daemon-reload
        echo "removed: units, script, command tresor, list of known files"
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
        test -e $config.bak-vor-tresor; and echo "stays:   $config.bak-vor-tresor (the config from before the vault)"
        echo "stays:   the vault and everything in it"
        echo "stays:   the sorted folders, with everything in them"
        echo "Installers in the trash can be restored in Dolphin (trash:/)."
        exit 0
    case --test
        set dir (mktemp -d -t downloads-sort-test.XXXXXX); or exit 1
        # whatever happens, also Ctrl+C: nothing stays mounted, the folder goes
        function test_end --on-event fish_exit --on-signal INT --on-signal TERM --on-signal HUP --inherit-variable dir
            test -d $dir; or return
            pkill -f -- "--config $dir/config"
            if findmnt $dir/Vaults/Tresor >/dev/null
                for try in 1 2 3 4 5
                    fusermount3 -u $dir/Vaults/Tresor 2>/dev/null; and break
                    sleep 0.5
                end
            end
            # a program still has something open in it
            findmnt $dir/Vaults/Tresor >/dev/null; and fusermount3 -uz $dir/Vaults/Tresor
            if findmnt $dir/Vaults/Tresor >/dev/null
                echo "STILL MOUNTED: $dir/Vaults/Tresor" >&2
            else
                rm -r $dir
                echo "test folder and test vault are gone"
            end
            exit
        end
        mkdir $dir/Downloads
        string replace -a '~/Downloads' $dir/Downloads < $here/config.example | string replace -a '~/Nextcloud' $dir/Nextcloud \
            | string replace -a '~/Vaults' $dir/Vaults > $dir/config
        # a vault for the test files, the password is "test"
        command -q gocryptfs; or begin; echo "missing: gocryptfs" >&2; exit 1; end
        mkdir -p $dir/Tresor.enc $dir/Vaults/Tresor
        echo test > $dir/password
        gocryptfs -q -init -scryptn 10 -passfile $dir/password $dir/Tresor.enc
        and gocryptfs -q -passfile $dir/password $dir/Tresor.enc $dir/Vaults/Tresor; or exit 1
        for name in Halter.3mf Programm.rpm Quellen.tar.gz
            echo test > $dir/Downloads/$name
        end
        # private: only folders in the vault; the invoice goes to Nextcloud
        for name in Kontoauszug_2026_11.pdf scan_0042.pdf Rechnung_Telekom.pdf
            $here/test_downloads_sort.py --pdf $name > $dir/Downloads/$name; or exit 1
        end
        printf '%s\n' 'IBAN;DE02 1203 0000 0000 2020 51' '' 'Buchung;Empfänger;Betrag' '01.11.2026;Max Muster;-1.234,56' > $dir/Downloads/Umsatzanzeige.csv
        # these must stay silent
        echo test > $dir/Downloads/Film.pdf.part
        touch $dir/Downloads/Leer.pdf
        # these two go to the model, if it runs: an invoice without "Rechnung" in its name, a picture
        $here/test_downloads_sort.py --pdf schreiben_4711.pdf > $dir/Downloads/schreiben_4711.pdf; or exit 1
        echo test > $dir/Downloads/Foto.jpg
        echo "nine suggestions should appear, some a few seconds later; none for .part and the empty file"
        echo "\"Privat\" for Kontoauszug, scan_0042 and Umsatzanzeige, perhaps for schreiben_4711"
        $here/downloads-sort --config $dir/config --learned $dir/learned --seen $dir/seen scan; or exit 1
        echo "waiting for your clicks, Ctrl+C ends the test"
        while pgrep -f -- "--config $dir/config" >/dev/null
            sleep 1
        end
        echo "the result:"
        find $dir/Downloads $dir/Vaults $dir/Nextcloud -type f -printf '  %P  (in %H)\n' 2>/dev/null | string replace -a $dir/ ''
        test -e $dir/learned; and echo "learned:"; and string match -v '#*' < $dir/learned
        exit 0
    case ''
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end

for command in notify-send kioclient gdbus systemd-run python3 pdftotext kdialog busctl
    command -q $command; or begin
        echo "missing: $command" >&2
        exit 1
    end
end

mkdir -p (dirname $script) (dirname $tresor) $units_dir (dirname $config); or exit 1
install -m 755 $here/downloads-sort $script; or exit 1
install -m 644 $here/tresor.fish $tresor; or exit 1
set sum (test -e $config; and sha256sum < $config | string split -f 1 ' ')
if not test -e $config
    cp $here/config.example $config; or exit 1
else if test "$sum" = $first_config
    cp $config $config.bak-vor-tresor; or exit 1
    cp $here/config.example $config; or exit 1
    # this version also looks at files of unknown kinds: what is there now was not meant
    test -e $state/seen; and begin; $script baseline; or exit 1; end
    echo "config: new version with places, names and model (the old one was never edited)"
else if test "$sum" = $second_config
    cp $config $config.bak-vor-tresor; or exit 1
    cp $here/config.example $config; or exit 1
    echo "config: new version with the vault for private files; the old one: $config.bak-vor-tresor"
else if not string match -qr '^\[private\]' < $config
    echo "YOUR CONFIG WAS EDITED AND STAYS AS IT IS: private files are NOT recognised yet." >&2
    echo "Take over [private], [private_words] and the vault folders in [places] from $here/config.example" >&2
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
echo "the vault: tresor, tresor auf, tresor zu"
