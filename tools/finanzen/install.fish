#!/usr/bin/env fish
# finanzen: evaluate bank exports on this machine.
#   fish install.fish            install / update
#   fish install.fish --remove   the command goes; the config and everything in the private folder stay
# No sudo. Writes:
#   ~/.local/bin/finanzen        the command
#   ~/.config/finanzen/config    from config.example, if there is none; the private folder is taken from
#                                the config of tools/downloads-sort

set here (realpath (dirname (status filename)))
set script ~/.local/bin/finanzen
set config ~/.config/finanzen/config
set sorter ~/.config/downloads-sort/config

switch "$argv[1]"
    case --remove
        rm -f $script
        echo "removed: $script"
        if test -e $config
            echo "stays:   $config"
            set folder (string match -rg '^folder\s*=\s*(.+?)\s*$' < $config)
            echo "stays:   $folder: exports, finanzen.sqlite, regeln.conf, dashboard.html"
        end
        echo "stays:   a short overview that was written somewhere else with --nach"
        exit 0
    case ''
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end

command -q python3; or begin
    echo "missing: python3" >&2
    exit 1
end
command -q pdftotext; or echo "pdftotext is missing: statements as PDF will be skipped"
command -q firefox; or echo "firefox is missing: the dashboard has to be opened by hand"

if not test -e $config
    set vault (test -e $sorter; and string match -rg '^vault\s*=\s*(.+?)\s*$' < $sorter)
    if test -z "$vault[1]"
        echo "no private folder found in $sorter" >&2
        echo "copy $here/config.example to $config and put the path in for @VAULT@" >&2
        exit 1
    end
    mkdir -p (dirname $config); or exit 1
    string replace -a @VAULT@ $vault[1] < $here/config.example > $config; or exit 1
end
mkdir -p (dirname $script); or exit 1
install -m 755 $here/finanzen $script; or exit 1
echo "installed: $script"
echo "config:    $config"
echo "next:      tresor auf; finanzen import; finanzen kategorien; finanzen dashboard"
