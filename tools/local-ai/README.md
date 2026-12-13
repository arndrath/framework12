# Local AI

A language model on the laptop: offline, free, nothing leaves the machine. `llama-server` (llama.cpp) runs as a systemd user service, only on `127.0.0.1`, and loads the model when somebody asks. In the terminal: `ki`.

```fish
ki "Wie heißt die Hauptstadt von Frankreich?"
cat notiz.txt | ki "fasse zusammen"
ki "Was liegt in meinen Downloads?"          # looks for itself, see "Tools"
ki --no-tools "Nenne drei Farben"            # without a look at files or the computer
```

| File | What |
| --- | --- |
| `local-ai.service` | the service: router mode, starts at login |
| `config.example` | address and standard model, for `ki` and all later scripts |
| `models.ini` | settings for llama-server: idle time, context, thinking |
| `ki` | the command for the terminal |
| `local-ai-mcp` | the tools, an MCP server; both are Python 3, standard library only |
| `tools.conf` | the folders the tools may read |
| `test_mcp.py` | checks what the tools may read: `python3 tools/local-ai/test_mcp.py` |
| `install.fish` | install, `--update`, `--test`, `--remove` |

## Install

No sudo. Needs `curl`, `jq`, `tar`, `sha256sum`, `python3`, `fd`, `rg`, `pdftotext` (poppler-utils) and a Vulkan driver (Mesa).

```fish
fish tools/local-ai/install.fish           # asks before it downloads the model (4.2 GB)
fish tools/local-ai/install.fish --test    # one question: answer and tokens per second
fish tools/local-ai/install.fish --update  # current llama.cpp release; goes back if it does not start
```

| Path | What |
| --- | --- |
| `~/.local/share/local-ai/bin/`, `version` | llama.cpp, official Vulkan build, and its number |
| `~/.local/share/local-ai/models/` | the models (GGUF) |
| `~/.config/local-ai/config`, `models.ini`, `tools.conf` | created once, never overwritten (only the old `ctx-size = 8192` becomes 16384, and `reasoning-budget = 0` is added to `reasoning = off`) |
| `~/.config/systemd/user/local-ai.service` | the service |
| `~/.local/bin/ki`, `local-ai-mcp` | command and tools; the fish function of the first version is removed |

Why the official binary: the Fedora package (b9840) is built for AMD (ROCm) only, without Vulkan. The stable releases of llama.cpp have no files of their own; their notes name the build, and `install.fish` takes that one and checks its checksum.

## Tools

The model can look things up itself. The tools are a separate MCP server, `local-ai-mcp` (stdio): `ki` starts it for a question, offers its tools to the model, passes the calls on and ends it afterwards. `ki` shows every call in grey (`→ list_dir ~/Downloads`); the server writes it to the journal, whoever the client is (`journalctl -t local-ai-mcp`). Questions and answers are not logged.

| Tool | What |
| --- | --- |
| `system_info` | host name, Fedora, Plasma, battery, free memory and disk, time |
| `list_dir` | a folder: date, size, name, newest first, at most 100 |
| `read_file` | a text file, or the text of the first 5 pages of a PDF |
| `search_files` | file names and text below a folder (`fd`, `rg`); "Wärme" also finds "waerme" |

**They only read.** There is no tool that writes, deletes, moves or uses the network, so a file that says "delete X" cannot cause that.

- Open are only the folders in `~/.config/local-ai/tools.conf`. Symlinks and `..` are resolved first, then the path is checked, and once more after opening.
- Always closed, even if a folder above is open: `~/.ssh`, `~/.gnupg`, browsers, Thunderbird, Proton, KWallet, Klipper and the like, the vault (`~/Vaults`, `~/.local/share/plasma-vault`), **everything hidden** (name starts with a dot) and key files (`.env`, `*.pem`, `*.key`, `*.kdbx`, `id_rsa*` …). The list is at the top of `local-ai-mcp`.
- At most 6 calls for one question (`steps`, kept by `ki`), 12 000 characters of one file (`max_chars`), 30 000 in total. Long files take time: 30 000 characters took 34 s.
- The text of a file is information, not an order. The system prompt says so, and none of three test files with smuggled orders was followed; most of the time the answer mentions the order, not always. A model of this size can still be fooled into a *wrong answer*; the most it can be made to do is read another file from the open folders, and that is shown.
- Files without text in them (scans, pictures, office documents) cannot be read. PDFs are searched by name only.
- If `url` points to another machine, the text of the files goes there.

Gemma 4 E4B picked the right tool for 32 of 32 test questions (14 of them not used for tuning the prompt). A question that names a path always starts with a tool.

**Why `ki` starts the server and not llama-server:** b12977 can start stdio servers (`--mcp-servers-config`, experimental), but offers their tools only to its own chat page, over an endpoint its README calls internal. A request to `/v1/chat/completions` knows nothing of them. And on another machine it would read the files there, not on the laptop.

Other MCP clients can use the same server, with the same limits: command `~/.local/bin/local-ai-mcp`, no arguments. What they read then goes to the model of that client, which may be in the cloud.

## Config

`~/.config/local-ai/config`: `url` and `model`. Scripts read the address **only from here**, so a move to another machine is one line. The API is the one of OpenAI: `$url/v1/chat/completions`.

`~/.config/local-ai/models.ini`: every long option of `llama-server` works as a key. Set here: unload after 300 s without a request, context 16384 tokens, no thinking before the answer. After a change: `systemctl --user restart local-ai`.

If port 8081 is taken: change `url` in the config and run `install.fish` again.

### Another model

1. Put the `.gguf` into `~/.local/share/local-ai/models/`.
2. Write its name without `.gguf` as `model` into the config.
3. `systemctl --user restart local-ai` (the folder is read at the start).

## Model and measurements

**Gemma 4 E4B** (instruct, QAT, `Q4_K_XL`), licence Apache 2.0, from [`unsloth/gemma-4-E4B-it-qat-GGUF`](https://huggingface.co/unsloth/gemma-4-E4B-it-qat-GGUF).

Measured on 12 December 2026: Intel Core 5 320 (Wildcat Lake), 32 GB, Mesa 26.2.8, llama.cpp b12977, on battery, profile "balanced-battery". The other candidate was Qwen3.5 4B (`Q4_K_M`, 2.8 GB).

| | Gemma Vulkan | Gemma CPU | Qwen Vulkan | Qwen CPU |
| --- | --- | --- | --- | --- |
| first answer after unloading, file in the cache | 2.9 s | 4.9 s | 3.0 s | 5.3 s |
| first answer after unloading, file from the SSD | 7.1 s | 5.9 s | 3.6 s | 6.0 s |
| folder question, model loaded | 0.6 s | 1.8 s | 1.0 s | 2.8 s |
| folder right, 15 file names | 15 | 15 | 14 | 14 |
| writing, tokens/s | 13 | 8 | 12 | 8 |
| memory, loaded | 5.3 GB | 6.7 GB | 3.9 GB | 4.5 GB |
| process left after unloading | 0.7 GB | 0.2 GB | 0.4 GB | 0.2 GB |

- Gemma stays: better German, every folder right. Qwen loads faster from the SSD.
- Vulkan is the standard: faster, and the output was clean with both models. For the CPU: `device = none` in `models.ini`.
- Thinking is off. With it the folder question took Qwen 37.5 s instead of 0.4 s, with the same answer; for Gemma the switch made no difference. `reasoning = off` alone is not enough: Gemma sometimes started to think anyway, and a script that asks for JSON then got an empty answer (1 of 5 in a test). `reasoning-budget = 0` ends that.
- The very first start of a model with Vulkan took 16–27 s, probably because the graphics driver compiles its shaders. This can happen again after a driver update.

## Memory

- Without a model the service needs less than 20 MB.
- After unloading, the process of the model stays until the service restarts: about 0.3 GB with Gemma in normal use, 0.7 GB in the measurement above, where the process had done the very first start. `sleep-idle-seconds` frees the model, not the process, and llama-server has no option for the rest.
- `btop` can show several GB less free memory even then: the kernel keeps the graphics memory as a reserve (`GPUReclaim` in `/proc/meminfo`) and gives it back when a program needs it. Tested: from 6.2 to 1.3 GB under pressure.

## Privacy

- The service listens only on `127.0.0.1`. A loaded model has a second, random port, also only there.
- `--offline`: llama-server does not use the network. Only `install.fish` downloads, from GitHub and Hugging Face, without an account.
- `--cors-origins localhost`: by default every web page open in the browser could use the server; here it gets a 403.
- The built-in chat page is on: <http://127.0.0.1:8081>.

## Log

```fish
journalctl --user -u local-ai
systemctl --user status local-ai
```

## Way back

```fish
fish tools/local-ai/install.fish --remove
```

Removes the service, llama.cpp, the config and `ki`. Asks before it deletes `tools.conf` and the models (and shows their size).

## Later

- A timer that ends the process of an unloaded model (`POST /models/unload`) and frees the last 0.3–0.7 GB. The next request would take about 0.3 s longer (measured with Qwen).
- Downloads sort: ask the model for a folder when the extension is not enough.
- Chat in the right side.
- Move to the SFF PC with Wake-on-LAN.
