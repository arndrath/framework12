#!/usr/bin/env python3
"""Tests for finanzen:  python3 test_finanzen.py

  python3 test_finanzen.py --demo FOLDER     a dashboard from made-up bookings, to look at

Everything is made up: names, IBAN, amounts. The files in testdata have the layout of a real export,
one in cp1252 and one in UTF-8. The vault is a plain folder in /tmp, except in the test with gocryptfs.
"""
import contextlib
import datetime
import http.server
import importlib.machinery
import importlib.util
import io
import json
import random
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("finanzen", str(HERE / "finanzen"))
finanzen = importlib.util.module_from_spec(importlib.util.spec_from_loader("finanzen", loader))
loader.exec_module(finanzen)
really_mounted = finanzen.vault_mounted

FAKE_IBAN = "DE02 1203 0000 0000 2020 51"
HEADER = "Buchung;Wertstellungsdatum;Auftraggeber/Empfänger;Buchungstext;Verwendungszweck;Referenz;Saldo;Währung;Betrag;Währung"


def export(rows, start=100000, newest_first=True, iban=FAKE_IBAN, header=HEADER):
    """An export like that of the ING. rows: [(day, payee, purpose, cents)], oldest first"""
    lines, saldo = [], start
    for day, payee, purpose, amount in rows:
        saldo += amount
        kind = "Lastschrift" if amount < 0 else "Gutschrift"
        lines.append(f"{day};{day};{payee};{kind};{purpose};REF-GEHEIM;{finanzen.euro(saldo)[:-2]};EUR;{finanzen.euro(amount)[:-2]};EUR".replace("−", "-"))
    if newest_first:
        lines.reverse()
    head = ["Umsatzanzeige;Datei erstellt am: 13.12.2026 15:00", "", f"IBAN;{iban}", "Kontoname;Girokonto", "Bank;ING",
            "Kunde;Erika Beispielfrau", "Zeitraum;01.10.2026 - 30.11.2026", "Saldo;1.000,00;EUR", "", "Sortierung;Datum absteigend", "",
            "In der CSV-Datei finden Sie alle bereits gebuchten Umsätze.", ""]
    return "\n".join([*head, header, *lines, ""])


class Model(http.server.BaseHTTPRequestHandler):
    requests, reply = [], None

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        Model.requests.append(body)
        number = body["response_format"]["json_schema"]["schema"]["minItems"]
        content = json.dumps(["Lebensmittel"] * number) if Model.reply is None else Model.reply
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps({"choices": [{"message": {"content": content}}]}).encode())

    def log_message(self, *args):
        pass


class Finances(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.vault = self.home / "vault"
        self.folder = self.vault / "Finanzen"
        self.exports = self.folder / "ING"
        self.exports.mkdir(parents=True)
        (self.home / "config").write_text((HERE / "config.example").read_text().replace("@VAULT@", str(self.vault)))
        (self.home / "ai").write_text("url = http://127.0.0.1:9\nmodel = test\n")
        patch = mock.patch.object(finanzen, "vault_mounted", lambda vault: True)
        patch.start()
        self.addCleanup(patch.stop)

    def run_it(self, *arguments, answers=(), fails=False):
        """What was printed. answers: one per question, then the end of the input"""
        out = io.StringIO()
        with mock.patch("builtins.input", side_effect=[*answers, EOFError]), \
                contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            try:
                finanzen.main(["--config", str(self.home / "config"), "--local-ai", str(self.home / "ai"), *map(str, arguments)])
                code = None
            except SystemExit as e:
                code = e.code
        self.assertEqual(bool(code), fails, f"{code}\n{out.getvalue()}")
        return out.getvalue() + str(code or "")

    def put(self, name, text, encoding="cp1252"):
        (self.exports / name).write_bytes(text.encode(encoding))

    def testdata(self):
        for path in (HERE / "testdata").glob("*.csv"):
            shutil.copy(path, self.exports)

    def bookings(self):
        db = finanzen.sqlite3.connect(self.folder / "finanzen.sqlite")
        try:
            return finanzen.all_bookings(db)
        finally:
            db.close()

    def start_model(self):
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Model)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        Model.requests, Model.reply = [], None
        (self.home / "ai").write_text(f"url = http://127.0.0.1:{server.server_port}\nmodel = test\n")

    # --- reading

    def test_two_overlapping_files(self):
        with self.assertRaises(UnicodeDecodeError):
            (HERE / "testdata/export_cp1252.csv").read_bytes().decode()
        self.testdata()
        out = self.run_it("import")
        self.assertIn("10 Buchungen, davon 10 neu", out)
        self.assertIn("letzte Buchung vom 28.11.2026", out)
        self.assertIn("lückenlos", out)
        rows = self.bookings()
        self.assertEqual([b.payee for b in rows].count("Bäckerei Krümel"), 2)  # twice on the same day, in both files
        # by hand: October 2500 - 850 - 45,30; November 2500 + 10 - 850 - 2,50 - 2,50 - 1234,56 - 60
        sums = finanzen.Sums(rows, [])
        self.assertEqual([(sums.income[m], sums.expenses[m], sums.saldo(m)) for m in ("2026-10", "2026-11")],
                         [(250000, 89530, 160470), (251000, 214956, 36044)])
        self.assertEqual(rows[-1].saldo, 296514)
        self.assertIn("10 Buchungen, davon 0 neu", self.run_it("import"))
        self.assertEqual(self.bookings(), rows)

    def test_nothing_from_above_the_header(self):
        self.testdata()
        out = self.run_it("import")
        self.run_it("dashboard", "--nicht-oeffnen")
        kept = out.encode() + b"".join(p.read_bytes() for p in self.folder.iterdir() if p.is_file())
        for secret in ("1203", "Beispielfrau", "REF-GEHEIM"):
            self.assertNotIn(secret.encode(), kept)

    def test_any_order_gives_the_same(self):
        rows = [("01.10.2026", "A", "x", -250), ("01.10.2026", "A", "x", 250), ("01.10.2026", "A", "x", -250),
                ("02.10.2026", "B", "y", -100), ("02.10.2026", "B", "y", -100), ("03.10.2026", "C", "z", 5000)]
        whole, early, late = export(rows), export(rows[:4]), export(rows[3:], 100000 - 250 - 100 + 100)
        for files in ((whole, early, late), (early, whole), (early, late, whole), (whole,)):
            with self.subTest(len(files)):
                (self.folder / "finanzen.sqlite").unlink(missing_ok=True)
                for old in self.exports.iterdir():
                    old.unlink()
                for i, text in enumerate(files):  # one after the other, as over the months
                    self.put(f"{i}.csv", text)
                    self.run_it("import")
                # with the balance in the key one of the first and third would be lost: both are at 997,50
                self.assertEqual([b.amount for b in self.bookings()], [-250, 250, -250, -100, -100, 5000])

    def test_day_sorted_anew_by_the_bank(self):
        """The balances of the day differ then. With the balance in the key, these would be four bookings."""
        self.put("a.csv", export([("01.10.2026", "A", "x", -100), ("01.10.2026", "B", "y", -200)]))
        self.put("b.csv", export([("01.10.2026", "B", "y", -200), ("01.10.2026", "A", "x", -100)]))
        self.assertIn("2 Buchungen", self.run_it("import"))

    def test_missing_booking(self):
        rows = [("01.10.2026", "A", "x", -100), ("05.10.2026", "B", "y", -2000), ("09.10.2026", "C", "z", -300)]
        lines = export(rows).split("\n")
        self.put("a.csv", "\n".join(line for line in lines if ";B;" not in line))
        out = self.run_it("import")
        self.assertIn("zwischen 01.10.2026 und 09.10.2026 fehlen Buchungen über zusammen −20,00 €", out)
        self.run_it("dashboard", "--nicht-oeffnen")
        self.assertIn('class="warning"', (self.folder / "dashboard.html").read_text())
        self.put("b.csv", export(rows))
        self.assertIn("lückenlos", self.run_it("import"))
        self.run_it("dashboard", "--nicht-oeffnen")
        self.assertNotIn('class="warning"', (self.folder / "dashboard.html").read_text())

    def test_numbers(self):
        for text, value in {"-1.234,56": -123456, "0,05": 5, "-0,05": -5, "12345,00": 1234500, "1.234.567,89": 123456789}.items():
            self.assertEqual(finanzen.cents(text), value)
        for text in ("", "1,5", "1.5", "1.23,00", "1234.56", "EUR", "--1,00", "1,00 EUR"):
            with self.assertRaises(ValueError, msg=text):
                finanzen.cents(text)
        self.assertEqual([finanzen.euro(n) for n in (-123456, 5, -5, 0)], ["−1.234,56 €", "0,05 €", "−0,05 €", "0,00 €"])

    def test_one_day_in_both_directions(self):
        rows = [("01.10.2026", "A", "x", -100), ("01.10.2026", "B", "y", -200), ("01.10.2026", "C", "z", -300)]
        for newest_first in (True, False):
            bookings, _ = finanzen.read_csv(export(rows, newest_first=newest_first).encode())
            self.assertEqual([b.payee for b in bookings], ["A", "B", "C"])

    def test_strange_texts(self):
        rows = [("01.10.2026", '"Kiosk', "a", -100), ("02.10.2026", "Café", "Text; mit; Semikolon", -200)]
        bookings, _ = finanzen.read_csv(export(rows).encode("cp1252").replace(b"\n", b"\r\n"))
        self.assertEqual([(b.payee, b.purpose) for b in bookings], [('"Kiosk', "a"), ("Café", "Text; mit; Semikolon")])
        quoted = "\n".join(";".join(f'"{f}"' for f in line.split(";")) for line in export([rows[0][:1] + ("A", "b", -100)]).split("\n"))
        self.assertEqual(finanzen.read_csv(quoted.encode())[0][0].amount, -100)

    def test_changed_format(self):
        good = export([("01.10.2026", "Geheimname", "x", -100)])
        self.put("good.csv", good)
        for bad in (good.replace("Betrag;Währung", "Betrag"), good.replace("Saldo;Währung", "Währung;Saldo"), good.replace(HEADER, "x"),
                    good.replace("01.10.2026;", "2026-10-01;"), good.replace("-1,00", "-1.00"), good.replace("-1,00;EUR", "-1,00;USD")):
            self.assertNotEqual(bad, good)
            self.put("x_DE02120300000000202051.csv", bad)
            out = self.run_it("import", fails=True)
            self.assertIn("ING-Format geändert", out)
            self.assertNotIn("Geheimname", out)
            self.assertNotIn("1203", out)
            self.assertFalse((self.folder / "finanzen.sqlite").exists())

    def test_two_accounts(self):
        self.put("a.csv", export([("01.10.2026", "A", "x", -100)]))
        self.put("b.csv", export([("01.10.2026", "A", "x", -100)], iban="DE12 5001 0517 0648 4898 90"))
        self.assertIn("2 verschiedenen Konten", self.run_it("import", fails=True))

    def test_file_in_the_wrong_place(self):
        name = "Umsatzanzeige_DE02120300000000202051.csv"
        (self.vault / name).write_bytes(export([("01.10.2026", "A", "x", -100)]).encode("cp1252"))
        (self.vault / "other.csv").write_text("a;b\n")
        self.put(name, export([("02.10.2026", "B", "y", -100)], 99900))
        out = self.run_it("import", answers=["n"])
        self.assertIn("1 ING-Datei außerhalb von Finanzen/ING", out)
        self.assertNotIn("1203", out)
        self.assertEqual(len(self.bookings()), 1)
        self.run_it("import", answers=["j"])
        self.assertEqual((len(self.bookings()), len(list(self.exports.iterdir()))), (2, 2))
        self.assertTrue((self.vault / "other.csv").exists())

    def test_statement_as_pdf(self):
        text = ("ING                  Kontoauszug September 2026\n   Alter Saldo     1.050,00 Euro\n   Neuer Saldo     1.000,00 Euro\n\n"
                " 02.09.2026    Lastschrift Stadtwerke Süd                  -87,50\n 02.09.2026    Abschlag September\n               Vertrag 12\n\n"
                " 30.09.2026    Gutschrift Erika                             37,50\n\n   Seite 1\n")
        bookings = finanzen.bookings_from_text(text)
        self.assertEqual([(b.payee, b.purpose, b.amount, b.saldo) for b in bookings],
                         [("Stadtwerke Süd", "Abschlag September Vertrag 12", -8750, 96250), ("Erika", "", 3750, 100000)])
        self.assertIsNone(finanzen.bookings_from_text(text.replace("-87,50", "-87,00")))
        self.assertIsNone(finanzen.bookings_from_text("Ein Brief"))
        self.put("a.csv", export([("01.10.2026", "A", "x", -100)]))
        self.put("a.pdf", "x")
        with mock.patch.object(finanzen, "read_pdf", lambda path: bookings):
            self.assertIn("3 Buchungen, davon 3 neu, 2 aus PDF", self.run_it("import"))
            self.run_it("dashboard", "--nicht-oeffnen")
            self.assertIn("2 Buchungen aus PDF", (self.folder / "dashboard.html").read_text())
            # the same time as CSV: it takes the place of the PDF
            self.put("b.csv", export([("02.09.2026", "Stadtwerke Süd", "Abschlag", -8750), ("30.09.2026", "Erika", "", 3750)], 105000))
            out = self.run_it("import")
        self.assertIn("3 Buchungen", out)
        self.assertNotIn("aus PDF", out)
        self.assertIn("1 PDF übersprungen", self.run_it("import"))  # the real one is only an "x"

    def test_vault_closed(self):
        with mock.patch.object(finanzen, "vault_mounted", lambda vault: False):
            for command in ("import", "kategorien", "dashboard"):
                self.assertIn("tresor auf", self.run_it(command, fails=True))
        self.assertEqual(list(self.folder.iterdir()), [self.exports])

    @unittest.skipUnless(shutil.which("gocryptfs") and shutil.which("fusermount3"), "needs gocryptfs")
    def test_real_vault(self):
        encrypted = self.home / "enc"
        encrypted.mkdir()
        (self.home / "password").write_text("test\n")
        self.assertFalse(really_mounted(self.vault))
        shutil.rmtree(self.vault)
        self.vault.mkdir()
        options = ["-q", "-passfile", self.home / "password"]
        subprocess.run(["gocryptfs", "-init", "-scryptn", "10", *options, encrypted], check=True)
        subprocess.run(["gocryptfs", *options, encrypted, self.vault], check=True)
        try:
            self.exports.mkdir(parents=True)
            self.testdata()
            command = [sys.executable, "-I", HERE / "finanzen", "--config", self.home / "config"]
            for arguments in (["import"], ["dashboard", "--nicht-oeffnen"]):
                done = subprocess.run([*command, *arguments], capture_output=True, text=True, stdin=subprocess.DEVNULL)
                self.assertEqual(done.returncode, 0, done.stderr)
            self.assertEqual((self.folder / "dashboard.html").stat().st_mode & 0o77, 0)
        finally:
            subprocess.run(["fusermount3", "-u", self.vault], check=True)
        done = subprocess.run([*command, "import"], capture_output=True, text=True)
        self.assertIn("tresor auf", done.stderr)
        self.assertEqual(list(self.vault.iterdir()), [])

    # --- categories

    def rules(self, text):
        (self.folder / "regeln.conf").write_text(text)
        return finanzen.read_rules(finanzen.Config(self.home / "config"))

    def test_rules(self):
        rules = self.rules("# x\nREWE = Lebensmittel\nREWE Reisen = Freizeit\nPayPal = Sonstiges\nPayPal + Musikdienst = Abos\nMiete = Wohnen\n"
                           "Bäckerei = Lebensmittel\n")
        for payee, purpose, category in (("REWE SAGT DANKE 40123", "", "Lebensmittel"), ("Rewe Reisen 12", "", "Freizeit"),
                                         ("PayPal Europe", "Ihr Einkauf bei Musikdienst", "Abos"), ("PAYPAL", "x", "Sonstiges"),
                                         ("Hausverwaltung", "Miete 11/2026", "Wohnen"), ("BAECKEREI K", "", "Lebensmittel"),
                                         ("REWE", "Miete Waschmaschine", "Lebensmittel"), ("Brewery", "Mieterverein", None), ("", "", None)):
            self.assertEqual(finanzen.category_of(finanzen.Booking("", "", payee, "", purpose, -1, 0), rules), category, payee)
        for bad in ("REWE = Essn\n", "REWE\n", " = Wohnen\n"):
            with self.assertRaises(finanzen.Problem):
                self.rules(bad)

    def test_confirmed_becomes_a_rule(self):
        self.start_model()
        self.testdata()
        self.run_it("import")
        out = self.run_it("kategorien", answers=["1 7", "2 Woh", "99 1", "5 -", ""])
        self.assertIn("nicht verstanden", out)
        rules = finanzen.read_rules(finanzen.Config(self.home / "config"))
        self.assertEqual(len(rules), 4)
        self.assertEqual(finanzen.category_of(self.bookings()[0], rules), "Einkommen")
        self.assertEqual(finanzen.category_of(self.bookings()[1], rules), "Wohnen")
        self.assertIn("1 Name noch ohne Kategorie", out)
        asked = len(Model.requests)
        self.assertIn("Alle Buchungen haben", self.run_it("kategorien", answers=[""]))
        self.assertEqual(len(Model.requests), asked + 1)
        self.assertEqual(len(finanzen.read_rules(finanzen.Config(self.home / "config"))), 5)

    def test_nothing_saved_without_yes(self):
        self.start_model()
        self.testdata()
        self.run_it("import")
        for answers in ([], ["q"], ["1 1"]):
            self.run_it("kategorien", answers=answers)
            self.assertFalse((self.folder / "regeln.conf").exists())

    def test_what_the_model_gets(self):
        self.start_model()
        self.put("a.csv", export([("01.10.2026", "Laden Süd", f"Kauf {FAKE_IBAN} Kunde 987654321 GB29NWBK60161331926819 " + "x" * 200, -4711),
                                  ("02.10.2026", "Laden DE02120300000000202051", "FR14 2004 1010 0505 0001 3M02 606", 815)], 7654300))
        self.run_it("import")
        self.run_it("kategorien", answers=["q"])
        prompt = Model.requests[0]["messages"][0]["content"]
        for secret in ("1203", "2020", "987654321", "NWBK", "3M02", "REF-GEHEIM", "76.", "47,11", "4711", "8,15", "Beispielfrau", "x" * 81):
            self.assertNotIn(secret, prompt)
        for needed in ("Laden Süd", "Kauf", "Lastschrift", "Ausgabe", "Einnahme"):
            self.assertIn(needed, prompt)

    def test_without_model(self):
        self.testdata()
        self.run_it("import")
        out = self.run_it("kategorien", answers=["1 Einkommen", ""])
        self.assertIn("Keine Vorschläge", out)
        self.assertIn("1 Regel gespeichert", out)
        self.start_model()
        for Model.reply in ("[]", '{"a": 1}', "Unsinn", '["Essen", "x", "y", 5]'):
            self.run_it("kategorien", answers=["q"])
        (self.home / "ai").write_text("url = http://192.0.2.1:8081\nmodel = test\n")
        self.assertIn("nicht auf diesem Rechner", self.run_it("kategorien"))
        (self.home / "ai").unlink()
        self.run_it("kategorien", answers=["q"])

    # --- dashboard

    def test_recurring(self):
        def rows(payee, days, amounts):
            return [finanzen.Booking(d, d, payee, "", "", -a, 0) for d, a in zip(days, amounts)]
        months = ["2026-08-01", "2026-09-01", "2026-10-02", "2026-11-02"]
        bookings = [*rows("Film", months, [999, 999, 1099, 1099]), *rows("Zweimal", months[2:], [500, 500]),
                    *rows("Beendet", ["2026-05-01", "2026-06-01", "2026-07-01"], [700] * 3),
                    *rows("Laden", ["2026-10-05", "2026-10-12", "2026-10-20", "2026-11-03"], [2000] * 4),
                    *rows("Bahn", months[1:], [3600, 3700, 3668]), *rows("Bahn", ["2026-09-09", "2026-10-11", "2026-10-30"], [900, 1500, 7000]),
                    *rows("Schwankt", months, [1000, 3000, 9000, 27000])]
        hits = finanzen.recurring(sorted(bookings, key=lambda b: b.day))
        self.assertEqual([(b.payee, b.amount, n) for b, n in hits], [("Film", -1099, 4)])

    def test_dashboard_needs_nothing_from_outside(self):
        demo(self.folder)
        text = (self.folder / "dashboard.html").read_text()
        self.assertNotRegex(text, r"(?i)<script|<link|<img|<iframe|https?:|url\(|@import|\son\w+=")
        self.assertIn("default-src 'none'", text)

    def test_texts_are_escaped(self):
        self.put("a.csv", export([("01.10.2026", "<script>alert(1)</script>", "<b>x", -100)]))
        self.run_it("import")
        self.run_it("dashboard", "--nicht-oeffnen")
        text = (self.folder / "dashboard.html").read_text()
        self.assertNotIn("<script", text)
        self.assertNotIn("<b>", text)

    def test_opens_in_a_private_window(self):
        self.testdata()
        self.run_it("import")
        with mock.patch.object(finanzen.subprocess, "Popen") as popen:
            self.run_it("dashboard")
        self.assertEqual(popen.call_args[0][0][:2], ["firefox", "--private-window"])

    def test_short_version_without_names(self):
        bookings = demo(self.folder)
        target = self.home / "cloud.html"
        self.run_it("dashboard", "--kurz", "--nach", target)
        text = target.read_text()
        self.assertIn("Lebensmittel", text)
        for booking in bookings:
            for secret in (booking.payee, booking.purpose):
                if secret:
                    self.assertFalse(secret.lower() in text.lower(), secret)
        self.assertIsNone(finanzen.IBAN.search(text))
        self.assertNotIn(finanzen.euro(bookings[-1].saldo), text)
        self.run_it("dashboard", "--kurz", "--nach", target)  # its own file may be written again

    def test_short_version_stops(self):
        self.testdata()
        self.run_it("import")
        target, config = self.home / "cloud.html", self.home / "config"
        original = config.read_text()
        for category in ("Miete Hausverwaltung Müller", "HAUSVERWALTUNG MUELLER", "Konto DE02 1203 0000 0000 2020 51", "GB29NWBK60161331926819"):
            config.write_text(original + f"{category} = x\n")
            self.rules(f"Hausverwaltung = {category}\n")
            self.assertIn("Abgebrochen", self.run_it("dashboard", "--kurz", "--nach", target, fails=True))
            self.assertFalse(target.exists())
        config.write_text(original)
        self.rules("")
        target.write_text("something else")
        self.assertIn("gibt es schon", self.run_it("dashboard", "--kurz", "--nach", target, fails=True))
        self.assertEqual(target.read_text(), "something else")
        self.assertIn("nur mit --kurz", self.run_it("dashboard", "--nach", self.home / "x.html", fails=True))
        self.assertFalse((self.home / "x.html").exists())


def demo(folder):
    """15 made-up months: files, database, rules and dashboard in `folder`. Returns the bookings."""
    chance = random.Random(12)
    rows, day = [], datetime.date(2025, 10, 1)
    monthly = {1: [("Hausverwaltung Müller", "Miete", -85000)], 3: [("Stadtwerke Musterstadt", "Abschlag Strom", -6400)],
               5: [("Filmdienst", "Monatsabo", -1399)], 8: [("Musikdienst GmbH", "Familientarif", -1099)], 12: [("Muster Fitness", "Beitrag", -2990)],
               15: [("Mobilfunk Beispiel", "Tarif", -1499)], 28: [("Muster Arbeit GmbH", "Gehalt", 265000)]}
    while day <= datetime.date(2026, 12, 11):
        today = list(monthly.get(day.day, []))
        for payee, purpose, low, high, often in (("Supermarkt Grün", "Einkauf 4711", 1200, 7800, 0.28), ("Bäckerei Krümel", "Brötchen", 250, 900, 0.25),
                                                 ("Bahn Beispiel", "Fahrkarte", 1500, 8900, 0.07), ("Gasthaus Zur Probe", "Essen", 1400, 5200, 0.1),
                                                 ("Apotheke am Markt", "", 600, 3000, 0.04), ("Versand Muster", "Bestellung", 1500, 18000, 0.06)):
            if chance.random() < often:
                today.append((payee, purpose, -chance.randint(low, high)))
        rows += [(f"{day:%d.%m.%Y}", *row) for row in today]
        day += datetime.timedelta(days=1)
    exports = folder / "ING"
    exports.mkdir(parents=True, exist_ok=True)
    (exports / "demo.csv").write_bytes(export(rows, 180000).encode("cp1252"))
    (folder / "regeln.conf").write_text("Hausverwaltung = Wohnen\nStadtwerke = Wohnen\nFilmdienst = Abos\nMusikdienst = Abos\nMobilfunk = Abos\n"
                                        "Muster Fitness = Freizeit\nGasthaus = Freizeit\nMuster Arbeit = Einkommen\nSupermarkt = Lebensmittel\n"
                                        "Bäckerei = Lebensmittel\nBahn = Mobilität\nApotheke = Gesundheit\n")
    config = folder / "demo.config"
    config.write_text((HERE / "config.example").read_text().replace("@VAULT@/Finanzen", str(folder)).replace("@VAULT@", str(folder)))
    with mock.patch.object(finanzen, "vault_mounted", lambda vault: True), contextlib.redirect_stdout(io.StringIO()):
        for command in (["import"], ["dashboard", "--nicht-oeffnen"], ["dashboard", "--kurz"]):
            finanzen.main(["--config", str(config), *command])
    db = finanzen.sqlite3.connect(folder / "finanzen.sqlite")
    try:
        return finanzen.all_bookings(db)
    finally:
        db.close()


if __name__ == "__main__":
    if sys.argv[1:2] == ["--demo"]:
        place = Path(sys.argv[2]).absolute()
        demo(place)
        print(place / "dashboard.html")
        sys.exit()
    unittest.main()
