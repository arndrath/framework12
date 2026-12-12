function ki --description 'Ask the local AI: ki "Frage", or: echo text | ki "fasse zusammen"'
    set -l config ~/.config/local-ai/config
    set -l url (string match -rg '^\s*url\s*=\s*(.*?)/*\s*$' < $config)[1]
    set -l model (string match -rg '^\s*model\s*=\s*(.*?)\s*$' < $config)[1]
    if test -z "$url" -o -z "$model"
        echo "ki: no url or model in $config" >&2
        return 1
    end

    # question from the arguments, text from a pipe, or both
    set -l text
    # only pipes and files: an open socket as stdin (some launchers) would block for ever.
    # "command": the test of fish itself does not see the pipe of a function
    if command test -p /dev/stdin; or command test -f /dev/stdin
        read -z text
    end
    set -l prompt (string join \n\n -- (string join ' ' -- $argv) $text | string collect)
    if test -z (string trim -- "$prompt" | string collect)
        echo 'usage: ki "Frage"   or   echo text | ki "fasse zusammen"' >&2
        return 2
    end

    # the answer comes as lines "data: {…}", an error as plain JSON
    printf %s "$prompt" | jq -Rsc --arg model $model '{model: $model, stream: true, messages: [{role: "user", content: .}]}' \
        | curl -sN --fail-with-body --connect-timeout 5 -H 'Content-Type: application/json' --data-binary @- $url/v1/chat/completions \
        | jq --unbuffered -Rj '
            ltrimstr("data: ") | fromjson? | objects
            | if .error then "ki: \(.error.message? // .error)\n" | halt_error(1)
              else .choices[0]?.delta.content // empty end'
    set -l result $pipestatus
    echo
    switch $result[3]
        case 0
            return $result[4]
        case 6 7 28
            echo "ki: no answer from $url (systemctl --user status local-ai)" >&2
            return 1
        case '*'
            return 1
    end
end
