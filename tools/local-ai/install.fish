#!/usr/bin/env fish
# Local AI: llama-server as a systemd user service, the command "ki" for the terminal.
#   fish install.fish            install and start; asks before it downloads the model
#   fish install.fish --update   get the current llama.cpp release, restart the service
#   fish install.fish --test     one short question: answer and tokens per second
#   fish install.fish --remove   undo; asks before it deletes tools.conf and the models
# No sudo. Writes:
#   ~/.local/share/local-ai/bin/               llama.cpp (official release, Vulkan build)
#   ~/.local/share/local-ai/version            its build number
#   ~/.local/share/local-ai/models/            the models (GGUF)
#   ~/.config/local-ai/config, models.ini, tools.conf   only if there are none
#   ~/.config/systemd/user/local-ai.service
#   ~/.local/bin/ki, local-ai-mcp              the command for the terminal, its tools (MCP server)

# the standard model
set model gemma-4-E4B-it-qat-UD-Q4_K_XL
set model_url https://huggingface.co/unsloth/gemma-4-E4B-it-qat-GGUF/resolve/main/$model.gguf
set model_sha df0fd4ee07072c607c29a0a1cb4f98918426cca12f45a2776bdd6ee6d09a4de3
set model_info "4.2 GB, licence Apache 2.0"

set here (realpath (dirname (status filename)))
set data ~/.local/share/local-ai
set config_dir ~/.config/local-ai
set config $config_dir/config
set unit ~/.config/systemd/user/local-ai.service
set programs ~/.local/bin/ki ~/.local/bin/local-ai-mcp
# ki was a fish function first; it would hide the script
set old_function ~/.config/fish/functions/ki.fish

function setting -a key
    string match -rg "^\s*$key\s*=\s*(.*?)\s*\$" < $config | head -n 1
end

# Puts the build of the newest stable release into $data/bin, the old one into $data/bin.old.
# Stable releases have no files of their own, their notes name the build ("Nightly build: b12977").
function fetch_program
    set -l api https://api.github.com/repos/ggml-org/llama.cpp/releases
    set -l build (curl -fsSL $api/latest | jq -r .body | string match -rg 'Nightly build:\W*(b\d+)')[1]
    if test -z "$build"
        echo "cannot find the build of the newest llama.cpp release" >&2
        return 1
    end
    if test -x $data/bin/llama-server; and test "$build" = "$(cat $data/version 2>/dev/null)"
        echo "llama.cpp $build is current"
        return 0
    end
    set -l name llama-$build-bin-ubuntu-vulkan-x64.tar.gz
    set -l asset (curl -fsSL $api/tags/$build | jq -r --arg name $name '.assets[] | select(.name == $name) | .browser_download_url, .digest')
    if test (count $asset) -ne 2; or not string match -q 'sha256:*' $asset[2]
        echo "no $name with a checksum in release $build" >&2
        return 1
    end
    echo "getting llama.cpp $build"
    set -l new $data/bin.new
    rm -rf $new
    mkdir -p $new; or return 1
    curl -fL --progress-bar -o $new/archive $asset[1]
    and echo (string replace sha256: '' $asset[2])"  $new/archive" | sha256sum --quiet -c
    and tar -xzf $new/archive -C $new --strip-components 1
    and rm $new/archive
    and $new/llama-server --version 2>/dev/null
    or begin
        rm -rf $new
        echo "llama.cpp $build could not be installed" >&2
        return 1
    end
    rm -rf $data/bin.old
    if test -d $data/bin
        mv $data/bin $data/bin.old
        mv $data/version $data/version.old 2>/dev/null
    end
    mv $new $data/bin
    echo $build > $data/version
end

# Yes or no at the terminal; without one it is a no
function confirm -a question
    isatty stdin; or return 1
    read -l -P "$question [y/N] " answer; or return 1
    string match -qi y -- "$answer"
end

# restarts the service and waits until it answers
function start_service -a port
    systemctl --user restart local-ai; or return 1
    for i in (seq 40)
        curl -fs -o /dev/null http://127.0.0.1:$port/health; and return 0
        sleep 0.25
    end
    echo "the service does not answer: journalctl --user -u local-ai" >&2
    return 1
end

function local_port
    set -l port (string match -rg '^http://(?:127\.0\.0\.1|localhost):(\d+)/*$' -- (setting url))
    # address on another machine: the local service keeps the standard port
    test -n "$port"; and echo $port; or echo 8081
end

switch "$argv[1]"
    case --remove
        systemctl --user disable --now local-ai 2>/dev/null
        rm -f $unit $programs $old_function $config $config_dir/models.ini
        if test -e $config_dir/tools.conf
            if confirm "delete $config_dir/tools.conf (the folders the tools may read)?"
                rm $config_dir/tools.conf
            else
                echo "stays:   $config_dir/tools.conf"
            end
        end
        test -d $config_dir; and rmdir --ignore-fail-on-non-empty $config_dir
        systemctl --user daemon-reload
        rm -rf $data/bin $data/bin.old $data/bin.new $data/version $data/version.old
        echo "removed: service, llama.cpp, config, ki"
        set -l files $data/models/*
        if test (count $files) -gt 0
            du -h $files
            if confirm "delete these models ("(du -sh $data/models | string split -f 1 \t)")?"
                rm -rf $data/models
                echo "removed: models"
            else
                echo "stays:   $data/models"
            end
        end
        test -d $data/models; and rmdir --ignore-fail-on-non-empty $data/models
        test -d $data; and rmdir --ignore-fail-on-non-empty $data
        exit 0
    case --test
        if not test -e $config
            echo "not installed yet: fish install.fish" >&2
            exit 1
        end
        set -l url (string replace -r '/+$' '' -- (setting url))
        echo "$url, model "(setting model)
        set -l answer (jq -nc --arg model (setting model) '{model: $model, max_tokens: 200, messages: [{role: "user", content: "Erkläre in zwei Sätzen, warum der Himmel blau ist."}]}' \
            | curl -sS --fail-with-body -H 'Content-Type: application/json' --data-binary @- $url/v1/chat/completions | string collect)
        if not string match -q '*"timings"*' -- "$answer"
            echo "no answer: $answer" >&2
            exit 1
        end
        echo $answer | jq -r '.choices[0].message.content, "", "\(.timings.predicted_per_second * 10 | round / 10) tokens/s answer, \(.timings.prompt_per_second * 10 | round / 10) tokens/s reading"'
        exit 0
    case --update
        if not test -e $unit
            echo "not installed yet: fish install.fish" >&2
            exit 1
        end
        set -l before (cat $data/version 2>/dev/null)
        fetch_program; or exit 1
        test "$before" = "$(cat $data/version)"; and exit 0
        if not start_service (local_port)
            echo "going back to $before" >&2
            rm -rf $data/bin
            mv $data/bin.old $data/bin
            mv $data/version.old $data/version
            start_service (local_port)
            exit 1
        end
        rm -rf $data/bin.old $data/version.old
        echo "updated: $before → "(cat $data/version)
        exit 0
    case ''
    case '*'
        echo "unknown option: $argv[1]" >&2
        exit 2
end

for command in curl jq tar sha256sum python3 fd rg pdftotext
    command -q $command; or begin
        echo "missing: $command" >&2
        exit 1
    end
end

mkdir -p $data/models $config_dir (dirname $unit) ~/.local/bin; or exit 1
test -e $config; or string replace @MODEL@ $model < $here/config.example > $config
test -e $config_dir/models.ini; or cp $here/models.ini $config_dir/; or exit 1
test -e $config_dir/tools.conf; or cp $here/tools.conf $config_dir/; or exit 1
# the context of the first version is too small for what ki reads
if string match -qr '^ctx-size = 8192$' < $config_dir/models.ini
    sed -i 's/^ctx-size = 8192$/ctx-size = 16384/' $config_dir/models.ini
    echo "changed: ctx-size = 16384 in $config_dir/models.ini"
end
# "off" alone does not always keep Gemma from thinking
if string match -qr '^reasoning = off$' < $config_dir/models.ini; and not string match -qr '^\s*reasoning-budget\s*=' < $config_dir/models.ini
    sed -i 's/^reasoning = off$/&\nreasoning-budget = 0/' $config_dir/models.ini
    echo "changed: reasoning-budget = 0 in $config_dir/models.ini"
end

set port (local_port)
# our own running service may hold the port, nobody else
if not systemctl --user is-active --quiet local-ai; and test -n "$(ss -Hltn "sport = :$port")"
    echo "port $port is taken; set another one in $config (url) and run this again" >&2
    exit 1
end

# an existing program stays, --update gets a new one
test -x $data/bin/llama-server; or fetch_program; or exit 1

set file $data/models/$model.gguf
if test "$(setting model)" = $model; and not test -e $file
    echo "standard model: $model, $model_info"
    echo "from $model_url"
    if confirm "download it?"
        # -C -: goes on where a broken download stopped
        curl -fL -C - --progress-bar -o $file.part $model_url; or exit 1
        if not echo "$model_sha  $file.part" | sha256sum --quiet -c
            rm $file.part
            echo "wrong checksum, download deleted" >&2
            exit 1
        end
        mv $file.part $file
    else
        echo "no model yet; put a .gguf file into $data/models/ and its name into $config"
    end
end

string replace @PORT@ $port < $here/local-ai.service > $unit
install -m 755 $here/ki $here/local-ai-mcp ~/.local/bin/; or exit 1
rm -f $old_function
systemctl --user daemon-reload
systemctl --user enable --quiet local-ai; or exit 1
start_service $port; or exit 1

echo "installed, llama.cpp "(cat $data/version)" on http://127.0.0.1:$port"
echo "config: $config"
echo "open for the tools (tools.conf): "(string match -rg '^\s*read\s*=\s*(.*?)\s*$' < $config_dir/tools.conf | string join ', ')
echo 'try:    ki "Wie heißt die Hauptstadt von Frankreich?"'
