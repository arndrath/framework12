# Downloads sort

Every new file in `~/Downloads` gets a suggestion where it belongs: a Plasma notification, e.g. *„Halter.3mf → 3D“*, with **[→ 3D]**, often a second folder, **[Anderer Ordner…]** and **[Liegen lassen]**. A click on the text opens the folder in Dolphin. Nothing is moved without a click. **Private files (bank, tax, health, contracts …) only get folders in the vault**, see [below](#private-files). Files in `~/Downloads/Installer` that are older than 14 days go to the trash once a day.

| File | What |
| --- | --- |
| `downloads-sort` | the script (Python 3, standard library only) |
| `config.example` | folders and where they are, extensions, words in names, model |
| `downloads-sort.path` / `.service` | watches the folder, looks for finished downloads |
| `downloads-sort-cleanup.timer` / `.service` | daily: old installers to the trash |
| `tresor.fish` | the command `tresor`: open and close the vault |
| `install.fish` | install, `--test`, `--remove` |
| `test_downloads_sort.py` | tests in an own home folder, with stand-ins for notification, dialog and model |

## Where a suggestion comes from

1. **Learned** (`~/.config/downloads-sort/learned`): you moved a file with this name pattern, or a PDF from this sender, before.
2. **Fixed rules** of the config: the extension, if it is clear (`.stl` → 3D). For files whose extension says little (PDFs, pictures, unknown kinds) the words in the name (`Rechnung…`, `Invoice…`, `Kontoauszug…`).
3. **The local model** ([`tools/local-ai`](../local-ai/)), if 1 and 2 give nothing. It gets the file name, the first page of a PDF (or the beginning of a text, Word, Excel or OpenDocument file) and the list of folders. It picks one or names a topic for a new folder, only in `~/Nextcloud/Documents`. Such a button says *(neu)*; the folder is created by the click.

If the model is off or needs more than 15 s, the suggestion comes from the extension, as before. An unknown kind of file then gets none.

The model only fills in a form: folder (from the list), topic, sender, private yes/no. It moves nothing, and a text in a PDF that tells it to has no way to do so. The file name and the first page go to the address in `~/.config/local-ai/config`; on this laptop nothing leaves the machine. If that address is ever another machine, the first pages go there.

## Private files

Private files go into an encrypted folder, a Plasma Vault (gocryptfs) at `~/Vaults/Tresor`, not into the cloud. **What sounds private is private; when in doubt, too.** A file is private if one of these is true:

- a word from `[private_words]` or `words` in the file name or on the first page (`Kontoauszug`, `ING`, `IBAN`, `Finanzamt`, `Krankenkasse`, `Mietvertrag` …)
- an IBAN with correct check digits, a Steuer-ID or a Krankenversichertennummer on the first page
- a CSV with the columns `Buchung` and `Betrag`, or a statement of the ING as PDF: always `Finanzen/ING`, whatever the model or a learned rule says
- its folder is in the vault, by the words in `[names]` or a learned rule
- a PDF or office file whose first page cannot be read (scan without text, password)
- the local model says so. It can only make a file private, never the other way round; it is asked only if the rules above and the name say nothing.

Then the notification starts with *„Privat:“*, all folders offered are in the vault (never the vault itself; without a clear topic `Sonstiges` in it), an IBAN in the file name is shown as `DE…`, and an invoice with an IBAN goes to `Rechnungen` **in the vault**. Over **Anderer Ordner…** every folder can be chosen; for one in `~/Nextcloud` comes the question *„Private Datei, wirklich in die Cloud?“*.

**Vault closed:** the notification says so and offers **[Tresor öffnen]** and **[Liegen lassen]**. The first one shows the password window of Plasma; after that the usual suggestion appears. Until then nothing is moved, and never into the empty folder below the vault. If the question was missed: `downloads-sort ask FILE`.

```fish
tresor        # open or closed?
tresor auf    # password window of Plasma
tresor zu     # names the programs that still have something open in it
```

What it cannot see: the text in pictures. `IMG_2041.jpg` can be an identity card; only the name and the model's guess count. The other way round, an ordinary invoice with the word `Vertrag` or an IBAN on it goes into the vault. Both can be tuned in the config.

Names of private files are not written to the journal, and nothing is learned from them: both are not encrypted. One exception: a file that was *not* recognised and that you put into the vault yourself is remembered by its name pattern, so that the next one is private.

The file was in `~/Downloads` unencrypted before. Moving deletes it there, but an SSD and snapshots can keep the old data for a while. Only encryption of the whole disk helps against that.

### What is in the cloud already

```fish
downloads-sort --check-cloud            # looks through ~/Nextcloud
downloads-sort --check-cloud FOLDER
```

Lists files that would be private now, with the reason (`IBAN auf Seite 1`), never the number itself. It also names everything in a folder called `Steuer`, `Gesundheit` and so on. It moves nothing and does not ask the model. Moving is up to you.

**Afterwards empty two places in the web interface of Nextcloud**, otherwise the files stay on the server:

1. **Deleted files** (*Gelöschte Dateien*): delete the files there for good.
2. **Versions**: older versions of a file are kept with it (*Details → Versionen*) and go with it when it is deleted for good there. For a file that stays in the cloud but had private content before, delete its versions by hand.

Backups of the server are not reached by this.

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

No sudo. Needs `notify-send` (libnotify), `kioclient`, `kdialog`, `gdbus`, `busctl`, `pdftotext`, `python3`: all there on Fedora KDE. The model is optional. For private files: `plasma-vault` and `gocryptfs`, and a vault named `Tresor`, mounted at `~/Vaults/Tresor`. Its encrypted folder (`~/.local/share/plasma-vault/Tresor.enc`) belongs neither into Nextcloud nor into a repository.

```fish
fish tools/downloads-sort/install.fish --test    # optional: nine suggestions from a test folder with its own vault; both are gone afterwards
fish tools/downloads-sort/install.fish
```

Files that are in the folder at the first install count as known and are not suggested.

| Path | What |
| --- | --- |
| `~/.local/bin/downloads-sort` | the script |
| `~/.config/fish/functions/tresor.fish` | the command `tresor` |
| `~/.config/systemd/user/downloads-sort*` | the four units |
| `~/.config/downloads-sort/config` | created from `config.example`; an edited one is never overwritten. Without `[private]` in it, private files are **not** recognised; `install.fish` says so |
| `~/.config/downloads-sort/config.bak-vor-tresor` | the config from before the vault |
| `~/.config/downloads-sort/learned` | the learned rules |
| `~/.local/state/downloads-sort/seen` | names that were already suggested |

## Config

`~/.config/downloads-sort/config`:

- `[settings]`: `base` (watched folder), `keep_days` (14), `installers` (the folder that is cleared out), `ask_seconds` (30), `never` (never a target: `Backups`, `Notizen`; also not over the dialog or a symlink)
- `[places]`: `folder = path`; a folder that is not listed is in `base`
- `[folders]`: `folder = .ext .ext …`
- `[private]`: `vault`, `cloud` (asked twice before a private file goes there), `bank_export`, `words` (private, whatever the topic), `open_seconds`
- `[private_words]`: `folder = word word …`, whole words in the name or on the first page, `*` stands for any letters; a word in capitals counts on the page only in capitals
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

Stops and removes the units, the script, the command `tresor` and the list of known files, and asks whether the learned rules go too. The config, the vault and the sorted folders stay. Installers in the trash can be restored in Dolphin under `trash:/`.

Only back to the version before the vault: `git revert` the change, run `install.fish`, and take the old config back: `mv ~/.config/downloads-sort/config.bak-vor-tresor ~/.config/downloads-sort/config`.

## Plasma Vault over D-Bus

Tested with Plasma 6.8.4 and a throwaway vault. `openVault` and `closeVault` (`org.kde.kded6`, `/modules/plasmavault`) work with the id from `availableDevices`. They report success even for an unknown vault or one that is in use, and the mount point in `availableDevices` is always empty. So the script takes the path from the config, finds the vault by its name (the name of the folder) and believes only `/proc/self/mountinfo`.

## Later

- A lock symbol in `raster-left`: vault open or closed, a click switches.
- Suggestions in the transfers widget of `raster-left`, in addition to the notification or instead of it.
