# Downloads sort

Every new file in `~/Downloads` gets a suggestion where it belongs: a Plasma notification, e.g. *„Halter.3mf → 3D“*, with **[Verschieben]** and **[Liegen lassen]**. A click on the text opens the folder in Dolphin. Nothing is moved without a click. Files in `~/Downloads/Installer` that are older than 14 days go to the trash once a day.

| File | What |
| --- | --- |
| `downloads-sort` | the script (Python 3, standard library only) |
| `config.example` | folders, extensions, days |
| `downloads-sort.path` / `.service` | watches the folder, looks for finished downloads |
| `downloads-sort-cleanup.timer` / `.service` | daily: old installers to the trash |
| `install.fish` | install, `--test`, `--remove` |

## Install

No sudo. Needs `notify-send` (libnotify), `kioclient`, `gdbus`, `python3`: all there on Fedora KDE.

```fish
fish tools/downloads-sort/install.fish --test    # optional: five suggestions from a test folder
fish tools/downloads-sort/install.fish
```

Files that are in the folder at the first install count as known and are not suggested.

| Path | What |
| --- | --- |
| `~/.local/bin/downloads-sort` | the script |
| `~/.config/systemd/user/downloads-sort*` | the four units |
| `~/.config/downloads-sort/config` | created from `config.example`, never overwritten |
| `~/.local/state/downloads-sort/seen` | names that were already suggested |

## Config

`~/.config/downloads-sort/config`:

- `[settings]`: `base` (watched folder), `keep_days` (14), `installers` (the folder that is cleared out), `ask_seconds` (30)
- `[folders]`: `folder = .ext .ext …`

Changes count from the next download on. Only after a change of `base` run `install.fish` again (the path is in the unit).

## How it behaves

- Only plain files directly in the folder. Ignored: hidden files, `.part`, `.crdownload`, `.download`, `.tmp`, empty files (Firefox holds the final name with one while it loads) and unknown extensions. A file is suggested when its size has not changed for two seconds.
- If the name is taken in the target folder, the file becomes `name (2).ext`. Nothing is overwritten.
- A suggestion stays for `ask_seconds`. Plasma takes the buttons away when a notification expires, so the copy in the history cannot move anything any more. Not answered means left alone; the file is not suggested again. A new download with the same name is, once the old file is gone.
- Every suggestion waits in a unit of its own (`downloads-sort-ask-…`), so several downloads do not hold each other up.
- Moving a file to `Installer` sets its date to now, so the 14 days count from there and not from the date the server sent. Files you put there yourself count by their modification date.
- The cleanup takes files directly in `Installer`, no subfolders, and uses the trash (`kioclient move … trash:/`), never `rm`.

## Log

```fish
journalctl --user -u downloads-sort            # suggestions and answers
journalctl --user -u downloads-sort-cleanup
systemctl --user status downloads-sort.path downloads-sort-cleanup.timer
```

## Way back

```fish
fish tools/downloads-sort/install.fish --remove
```

Stops and removes the units, the script and the list of known files. The config and the sorted folders stay. Installers in the trash can be restored in Dolphin under `trash:/`.

## Later

Suggestions in the transfers widget of `raster-left`, in addition to the notification or instead of it.
