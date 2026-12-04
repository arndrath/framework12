function notes --description 'Notizen durchsuchen und öffnen (Enter), neu anlegen (Ctrl+N)'
    set -l dir ~/Nextcloud/Notizen
    mkdir -p $dir
    while true
        set -l pick (fd --type f -e md -e txt --base-directory $dir | sort | \
            fzf --prompt 'Notizen › ' --layout=reverse \
                --header 'Enter öffnen · Ctrl+N neu (Kategorie/Titel) · Esc zurück · in der Notiz: Ctrl+S speichern, Ctrl+Q zurück' \
                --preview "bat --style=plain --color=always $dir/{}" \
                --preview-window 'down,60%,wrap' \
                --print-query --expect ctrl-n)
        set -l rc $status
        # Esc / Ctrl+C
        test $rc -eq 130; and return
        set -l query $pick[1]
        set -l key $pick[2]
        set -l sel $pick[3]
        if test "$key" = ctrl-n; or test -z "$sel"
            test -n "$query"; or continue
            note $query
        else
            micro $dir/$sel
        end
    end
end
