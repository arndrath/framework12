# Downloads sort

Every new file in `~/Downloads` gets a suggestion where it belongs: a Plasma notification, e.g. *„Halter.3mf → 3D“*, with **[→ 3D]**, often a second folder, **[Anderer Ordner…]** and **[Liegen lassen]**. A click on the text opens the folder in Dolphin. Nothing is moved without a click. Files in `~/Downloads/Installer` that are older than 14 days go to the trash once a day.

| File | What |
| --- | --- |
| `downloads-sort` | the script (Python 3, standard library only) |
| `config.example` | folders and where they are, extensions, words in names, model |
| `downloads-sort.path` / `.service` | watches the folder, looks for finished downloads |
| `downloads-sort-cleanup.timer` / `.service` | daily: old installers to the trash |
| `install.fish` | install, `--test`, `--remove` |
| `test_downloads_sort.py` | tests in an own home folder, with stand-ins for notification, dialog and model |

## Where a suggestion comes from

1. **Learned** (`~/.config/downloads-sort/learned`): you moved a file with this name pattern, or a PDF from this sender, before.
2. **Fixed rules** of the config: the extension, if it is clear (`.stl` → 3D). For files whose extension says little (PDFs, pictures, unknown kinds) the words in the name (`Rechnung…`, `Invoice…`, `Kontoauszug…`).
3. **The local model** ([`tools/local-ai`](../local-ai/)), if 1 and 2 give nothing. It gets the file name, the text of the first page of a PDF and the list of folders. It picks one or names a topic for a new folder, only in `~/Nextcloud/Documents`. Such a button says *(neu)*; the folder is created by the click.

If the model is off or needs more than 15 s, the suggestion comes from the extension, as before. An unknown kind of file then gets none.

The model only fills in a form: folder (from the list), topic, sender. It moves nothing, and a text in a PDF that tells it to has no way to do so. The file name and the first page go to the address in `~/.config/local-ai/config`; on this laptop nothing leaves the machine.

### Learning

Every click on a folder is kept, also one chosen over **Anderer Ordner…**, unless the fixed rules say the same anyway:

```
name: schreiben_*.pdf = ~/Nextcloud/Documents/Rechnungen
sender: stadtwerke musterstadt gmbh = ~/Nextcloud/Documents/Rechnungen
```

Numbers become `*`; names that say nothing (`scan_001.pdf`, `IMG_2041.jpg`) are not learned. The sender must really be in the text of the PDF, and is not learned for the general folder and for `Masterarbeit`. A name counts before a sender, the last click before an older one. Edit or delete lines freely.

Firefox does not save the web page a file came from (no `user.xdg.origin.url` on 51 files), so there is no rule for web pages.

### How good is it

Gemma 4 E4B, 38 made-up files with names that say nothing: 34 right. Of the 10 that were not looked at while tuning, 9. About 4.5 s for a file, 7–8 s if the model has to be loaded.

## Install

No sudo. Needs `notify-send` (libnotify), `kioclient`, `kdialog`, `gdbus`, `pdftotext`, `python3`: all there on Fedora KDE. The model is optional.

```fish
fish tools/downloads-sort/install.fish --test    # optional: six suggestions from a test folder
fish tools/downloads-sort/install.fish
```

Files that are in the folder at the first install count as known and are not suggested.

| Path | What |
| --- | --- |
| `~/.local/bin/downloads-sort` | the script |
| `~/.config/systemd/user/downloads-sort*` | the four units |
| `~/.config/downloads-sort/config` | created from `config.example`; an edited one is never overwritten |
| `~/.config/downloads-sort/learned` | the learned rules |
| `~/.local/state/downloads-sort/seen` | names that were already suggested |

## Config

`~/.config/downloads-sort/config`:

- `[settings]`: `base` (watched folder), `keep_days` (14), `installers` (the folder that is cleared out), `ask_seconds` (30), `never` (never a target: `Backups`, `Notizen`; also not over the dialog or a symlink)
- `[places]`: `folder = path`; a folder that is not listed is in `base`
- `[folders]`: `folder = .ext .ext …`
- `[names]`: `folder = word word …`, beginnings of words in the file name
- `[ai]`: on/off, time limit, `unclear` (folders that say little), `new_in` (where new folders may be suggested)
- `[hints]`: the folders the model can choose from, with a hint; `[only_with]`: suggested only if one of these words is on the page (`Masterarbeit`)

To see what would be suggested, without a notification: `downloads-sort suggest FILE`

Changes count from the next download on. Only after a change of `base` run `install.fish` again (the path is in the unit).

## How it behaves

- Only plain files directly in the folder. Ignored: hidden files, `.part`, `.crdownload`, `.download`, `.tmp` and empty files (Firefox holds the final name with one while it loads). A file is suggested when its size has not changed for two seconds.
- Missing folders are created by the click. If `~/Nextcloud` itself is missing, nothing is moved.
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

Stops and removes the units, the script and the list of known files, and asks whether the learned rules go too. The config and the sorted folders stay. Installers in the trash can be restored in Dolphin under `trash:/`.

## Later

Suggestions in the transfers widget of `raster-left`, in addition to the notification or instead of it.
