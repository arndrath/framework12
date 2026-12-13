# Finanzen

Evaluates the CSV exports of an ING account **on this machine** and makes a dashboard from them: one HTML file, no server, no cloud, no script in it. Everything that comes from the bank stays in a private folder, an encrypted Plasma Vault. While that is closed, the command reads and writes nothing.

| File | What |
| --- | --- |
| `finanzen` | the command (Python 3, standard library only) |
| `config.example` | private folder, categories |
| `install.fish` | install, `--remove` |
| `test_finanzen.py` | tests; `--demo FOLDER` makes a dashboard from made-up bookings |
| `testdata/` | two made-up exports that overlap, one in cp1252, one in UTF-8 |

## Install

```fish
fish tools/finanzen/install.fish
```

No sudo. The path of the private folder is taken from the config of [`tools/downloads-sort`](../downloads-sort/) and can be changed in `~/.config/finanzen/config`. `pdftotext` (statements as PDF), Firefox and the local model ([`tools/local-ai`](../local-ai/)) are optional.

## Use

1. ING web banking → account → **Umsatzanzeige** → choose the period → **Export → CSV**. For the comparison with the year before: 13 months or more. Later exports may overlap; better a few days too many than a gap.
2. `downloads-sort` suggests the right folder for it. By hand: `Finanzen/ING` in the private folder.
3. Then:

```fish
tresor auf
finanzen import        # exports → finanzen.sqlite
finanzen kategorien    # who belongs to which category
finanzen dashboard     # writes dashboard.html, opens it in Firefox
tresor zu
```

Exports of **one** account only. With two different IBANs in the folder the import stops.

### import

- Looks for the line with the column names itself. What is above it (name, IBAN, balance) is not kept; the IBAN is only compared in memory. The column `Referenz` is not kept either.
- UTF-8 first, then cp1252. The columns are read by position, because `Währung` is there twice. If they are not exactly as expected, it stops with *„ING-Format geändert“* and changes nothing.
- **Balance check:** balance before + amount must be the balance after. If not, it says between which days how much is missing, also in the dashboard. Export that time again, then import again.
- File names are never shown, because they can contain the IBAN. *„CSV 2 von 3“* counts in the order of the names.
- Exports somewhere else in the private folder are counted, and moved after a question.
- **Statements as PDF** are only a stopgap for times without a CSV. The layout is guessed, and a statement only counts if old balance + all bookings = new balance. A CSV for the same time takes its place.

**Duplicates.** Equal bookings (date, value date, amount, payee, kind, purpose) are counted per file, and the highest count wins. So an overlap adds nothing, and twice 2,50 at the baker on one day stays twice. The balance is *not* part of the comparison. It looks like the better key, but fails twice in the tests: −2,50 / +2,50 / −2,50 on one day gives the same balance twice, so one booking would be lost; and if the bank sorts a day in another order, all balances of that day differ and everything would be there twice.

### kategorien

Rules come first, from `regeln.conf` in the private folder:

```
Supermarkt Beispiel = Lebensmittel
PayPal + Musikdienst = Abos
```

Whole words; capitals and numbers with three digits and more do not matter. The name of the other side counts before the purpose, then the longest rule wins. With ` + ` all parts must be there.

For names without a rule, the local model suggests a category. The list shows name, number of bookings, sum, category. `3 2` or `3 Leben` changes line 3, `3 -` leaves it open, **Enter** saves the list as rules, `q` stops. Nothing is saved without Enter.

The model gets: payee, kind, purpose (80 characters), and whether money came or went. No amount, no balance, no `Referenz`; IBANs and long numbers are taken out. It must run on this machine (`127.0.0.1` in `~/.config/local-ai/config`), otherwise it is not asked. Without it everything works, only without suggestions.

The categories are in the config. Who renames one must do the same in `regeln.conf`; a rule with an unknown category is reported with its line.

### dashboard

Balance, income and expenses of the last 12 months, expenses by category against the same month of the year before, recurring payments with their sum per year, the largest items of the month. *Month* is the month of the last booking.

- All sums come from the script, in whole cents, none from the model.
- **Income** is everything that comes in, **expenses** everything that goes out. A refund counts as income, and so does money from your own savings account; money to it counts as an expense.
- **Recurring:** same name, amounts up to 15 % apart, every month, at least three times, the last one not more than 40 days ago. Per year = last amount × 12. Quarterly and yearly payments are not found.
- The file needs no network: no script, no web fonts, and a policy in it forbids loading anything. IBM Plex is used if it is installed.
- Firefox opens it in a private window, so that no history and no preview picture stays outside the private folder. `--nicht-oeffnen` only writes the file.

### A short version for the cloud

Only if you ask for it:

```fish
finanzen dashboard --kurz --nach ~/Cloud/Finanzen-Uebersicht.html
```

Only sums per month and category: no names, purposes, single items or balance of the account. Before it is written, the result is searched for an IBAN and for the name of every payee; if there is one, nothing is written. The names of your categories are in it, so do not name one after a person. The whole dashboard cannot be written to another place.

## Test

```fish
python3 tools/finanzen/test_finanzen.py
python3 tools/finanzen/test_finanzen.py --demo /tmp/finanzen-demo    # then open dashboard.html in there
```

## Way back

```fish
fish tools/finanzen/install.fish --remove
```

The command goes. The config and everything in the private folder stay; delete `Finanzen/finanzen.sqlite`, `regeln.conf`, `dashboard.html` there by hand if you want. To start anew, delete only `finanzen.sqlite` and import again.

## Later

- A read-only tool for `local-ai-mcp` that answers with sums only (category X in month Y), no single bookings.
- The dashboard on the right side or in a Raster window.
