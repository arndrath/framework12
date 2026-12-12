# Local AI

A language model on the laptop: offline, free, nothing leaves the machine. `llama-server` (llama.cpp) runs as a systemd user service, only on `127.0.0.1`, and loads the model when somebody asks. In the terminal: `ki`.

```fish
ki "Wie heißt die Hauptstadt von Frankreich?"
cat notiz.txt | ki "fasse zusammen"
```

| File | What |
| --- | --- |
| `local-ai.service` | the service: router mode, starts at login |
| `config.example` | address and standard model, for `ki` and all later scripts |
| `models.ini` | settings for llama-server: idle time, context, thinking |
| `ki.fish` | the command for the terminal |
| `install.fish` | install, `--update`, `--test`, `--remove` |

## Install

No sudo. Needs `curl`, `jq`, `tar`, `sha256sum` and a Vulkan driver (Mesa).

```fish
fish tools/local-ai/install.fish           # asks before it downloads the model (4.2 GB)
fish tools/local-ai/install.fish --test    # one question: answer and tokens per second
fish tools/local-ai/install.fish --update  # current llama.cpp release; goes back if it does not start
```

| Path | What |
| --- | --- |
| `~/.local/share/local-ai/bin/`, `version` | llama.cpp, official Vulkan build, and its number |
| `~/.local/share/local-ai/models/` | the models (GGUF) |
| `~/.config/local-ai/config`, `models.ini` | created once, never overwritten |
| `~/.config/systemd/user/local-ai.service` | the service |
| `~/.config/fish/functions/ki.fish` | `ki` |

Why the official binary: the Fedora package (b9840) is built for AMD (ROCm) only, without Vulkan. The stable releases of llama.cpp have no files of their own; their notes name the build, and `install.fish` takes that one and checks its checksum.

## Config

`~/.config/local-ai/config`: `url` and `model`. Scripts read the address **only from here**, so a move to another machine is one line. The API is the one of OpenAI: `$url/v1/chat/completions`.

`~/.config/local-ai/models.ini`: every long option of `llama-server` works as a key. Set here: unload after 300 s without a request, context 8192 tokens, no thinking before the answer. After a change: `systemctl --user restart local-ai`.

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
- Thinking is off. With it the folder question took Qwen 37.5 s instead of 0.4 s, with the same answer; for Gemma the switch made no difference.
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

Removes the service, llama.cpp, the config and `ki`. Shows the size of the models and asks before it deletes them.

## Later

- A timer that ends the process of an unloaded model (`POST /models/unload`) and frees the last 0.3–0.7 GB. The next request would take about 0.3 s longer (measured with Qwen).
- Downloads sort: ask the model for a folder when the extension is not enough.
- Chat in the right side.
- Move to the SFF PC with Wake-on-LAN.
