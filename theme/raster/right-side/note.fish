function note --description 'Neue Notiz: note [Kategorie/]Titel'
    set -l dir ~/Nextcloud/Notizen
    set -l name (string join ' ' -- $argv)
    if test -z "$name"
        read -P 'Titel (Kategorie/Titel): ' name
        test -n "$name"; or return
    end
    set -l file $dir/$name.md
    mkdir -p (path dirname $file)
    # Erste Zeile = Titel (so zeigt ihn auch Nextcloud Notes)
    test -e $file; or printf '# %s\n\n' (path basename -- $name) >$file
    micro $file
end
