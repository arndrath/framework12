#!/usr/bin/env python3
"""Tests for downloads-sort:  python3 test_downloads_sort.py

Everything happens in an own home folder in /tmp. Notification, folder dialog and model are stand-ins.
"""

import http.server
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import zipfile

HERE = pathlib.Path(__file__).resolve().parent


FAKE_IBAN = "DE02 1203 0000 0000 2020 51"
# Plasma Vault: says "fine" to everything; opens only if somebody types the password
BUSCTL = """echo "$@" >> "$HOME/busctl.log"
case "$*" in
*availableDevices*) printf '{"type":"a(sssqsasb)","data":[[["Andere","/x","",2,"",[],false],["Tresor","%s/enc","",2,"",[],false]]]}' "$HOME";;
*"openVault s $HOME/enc") test -e "$HOME/password" && gocryptfs -q -passfile "$HOME/password" "$HOME/enc" "$HOME/Vaults/Tresor";;
*"closeVault s $HOME/enc") fusermount3 -u "$HOME/Vaults/Tresor";;
esac
true"""


def pdf(*lines):
    page = b"BT /F1 12 Tf 60 760 Td 16 TL " + b" ".join(b"(" + line.encode("cp1252") + b") Tj T*" for line in lines) + b" ET"
    return (b"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n"
            b"3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n"
            b"4 0 obj<</Length " + str(len(page)).encode() + b">>stream\n" + page + b"\nendstream endobj\n"
            b"5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>endobj\n"
            b"trailer<</Size 6/Root 1 0 R>>\n%%EOF")


needs_gocryptfs = unittest.skipUnless(shutil.which("gocryptfs") and shutil.which("fusermount3"), "needs gocryptfs")


class Model(http.server.BaseHTTPRequestHandler):
    reply, delay, requests = {}, 0, []

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        Model.requests.append(body)
        time.sleep(Model.delay)
        data = json.dumps({"choices": [{"message": {"content": json.dumps({'private': False, **Model.reply})}}]}).encode()
        try:
            self.send_response(200)
            self.end_headers()
            self.wfile.write(data)
        except OSError:
            pass

    def log_message(self, *args):
        pass


class Sorting(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = pathlib.Path(folder.name)
        self.down, self.cloud = self.home / "Downloads", self.home / "Nextcloud"
        for name in ("Downloads", "Vaults/Tresor", "Nextcloud/Documents/Uni", "Nextcloud/Notizen", "Nextcloud/Backups", "bin", "own"):
            (self.home / name).mkdir(parents=True)
        for name, text in {"notify-send": 'printf "%s\\n" "$@" > "$HOME/notified"; cat "$HOME/click" 2>/dev/null',
                           "kdialog": 'printf "%s\\n" "$@" > "$HOME/dialog"; cat "$HOME/chosen" 2>/dev/null || exit 1',
                           "busctl": BUSCTL}.items():
            (self.home / "bin" / name).write_text(f"#!/bin/sh\n{text}\n")
            (self.home / "bin" / name).chmod(0o755)
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Model)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        Model.reply, Model.delay, Model.requests = {"sender": "", "folder": "Dokumente", "topic": ""}, 0, []
        (self.home / "ai").write_text(f"url = http://127.0.0.1:{self.server.server_port}\nmodel = test\n")
        (self.home / "config").write_text((HERE / "config.example").read_text().replace("seconds = 15", "seconds = 1"))

    def run_it(self, command, name, click="", check=True):
        (self.home / "click").write_text(click)
        (self.home / "notified").unlink(missing_ok=True)
        done = subprocess.run(
            [sys.executable, "-I", HERE / "downloads-sort", "--config", self.home / "config", "--learned", self.home / "learned",
             "--local-ai", self.home / "ai", "--seen", self.home / "state/seen", command, self.down / name],
            env={"HOME": str(self.home), "PATH": f"{self.home}/bin:{os.environ['PATH']}"}, capture_output=True, text=True, timeout=30)
        if check:
            self.assertEqual(done.returncode, 0, done.stderr)
        return done

    def ask(self, name, click="", content=None, check=True):
        """Puts the file there, clicks; returns the buttons that were shown."""
        if content is None:
            content = pdf("Ein Text") if name.endswith(".pdf") else b"x"
        (self.down / name).write_bytes(content)
        self.run_it("ask", name, click, check)
        shown = self.home / "notified"
        return [line.split("=", 2)[2] for line in shown.read_text().splitlines() if line.startswith("--action=")][1:-2] if shown.exists() else None

    def learned(self):
        path = self.home / "learned"
        return [line for line in path.read_text().splitlines() if not line.startswith("#")] if path.exists() else []

    def test_extension_alone(self):
        self.assertEqual(self.ask("Halter.3mf", "move0"), ["→ 3D (neu)"])
        self.assertTrue((self.cloud / "3D/Halter.3mf").exists())
        self.assertEqual(self.ask("Teil.stl"), ["→ 3D"])
        self.assertEqual(self.ask("Folien.pptx"), ["→ Präsentationen (neu)"])
        self.ask("app.rpm", "move0")
        self.assertTrue((self.down / "Installer/app.rpm").exists())
        self.assertEqual((Model.requests, self.learned()), ([], []))

    def test_name(self):
        self.assertEqual(self.ask("Rechnung_Telekom_2026-11.pdf"), ["→ Rechnungen (neu)", "→ Dokumente"])
        self.assertEqual(self.ask("TelekomRechnung.pdf")[0], "→ Rechnungen (neu)")
        self.assertEqual(Model.requests, [])
        self.assertEqual(self.ask("Berechnung.pdf"), ["→ Dokumente"])
        self.assertEqual(len(Model.requests), 1)

    def test_nothing_without_click(self):
        for click in ("", "leave"):
            self.ask("Rechnung.pdf", click)
            self.assertTrue((self.down / "Rechnung.pdf").exists())
        self.assertEqual((os.listdir(self.cloud / "Documents"), self.learned()), (["Uni"], []))

    def test_model_then_learned(self):
        page = pdf("Stadtwerke Musterstadt GmbH", "Bitte zahlen Sie 87,50 Euro")
        Model.reply = {"sender": "Stadtwerke Musterstadt GmbH", "folder": "Rechnungen", "topic": ""}
        self.assertEqual(self.ask("schreiben_4711.pdf", "move0", page), ["→ Rechnungen (neu)", "→ Dokumente"])
        self.assertTrue((self.cloud / "Documents/Rechnungen/schreiben_4711.pdf").exists())
        self.assertEqual(self.learned(), ["name: schreiben_*.pdf = ~/Nextcloud/Documents/Rechnungen",
                                          "sender: stadtwerke musterstadt gmbh = ~/Nextcloud/Documents/Rechnungen"])
        self.assertIn("87,50", Model.requests[0]["messages"][0]["content"])
        self.assertEqual(self.ask("schreiben_4712.pdf"), ["→ Rechnungen", "→ Dokumente"])
        self.assertEqual(self.ask("4713.pdf", "", page), ["→ Rechnungen", "→ Dokumente"])
        self.assertEqual(len(Model.requests), 1)

    def test_last_click_counts(self):
        self.ask("Rechnung_Auto_1.pdf", "move1")
        self.assertEqual(self.learned(), ["name: rechnung_auto_*.pdf = ~/Nextcloud/Documents"])
        self.assertEqual(self.ask("Rechnung_Auto_2.pdf", "move1"), ["→ Dokumente", "→ Rechnungen (neu)"])
        self.assertEqual(self.learned(), ["name: rechnung_auto_*.pdf = ~/Nextcloud/Documents/Rechnungen"])

    def test_invented_sender_is_not_learned(self):
        Model.reply = {"sender": "Telekom", "folder": "Rechnungen", "topic": ""}
        self.ask("4711.pdf", "move0", pdf("Bitte zahlen"))
        self.assertEqual(self.learned(), [])

    def test_new_folder(self):
        Model.reply = {"sender": "", "folder": "neuer Ordner", "topic": "Garten 2026"}
        self.assertEqual(self.ask("bescheid.pdf"), ["→ Garten 2026 (neu)", "→ Dokumente"])
        self.assertFalse((self.cloud / "Documents/Garten 2026").exists())
        self.ask("bescheid.pdf", "move0")
        self.assertTrue((self.cloud / "Documents/Garten 2026/bescheid.pdf").exists())
        self.assertEqual(self.ask("zweiter-bescheid.pdf"), ["→ Garten 2026", "→ Dokumente"])
        self.assertIn("Garten 2026", Model.requests[-1]["response_format"]["json_schema"]["schema"]["properties"]["folder"]["enum"])

    def test_bad_names_for_new_folders(self):
        for name in ("", "..", "/etc", "../../x", "Notizen", "backups", ".versteckt", "x" * 31, "\n"):
            Model.reply = {"sender": "", "folder": "neuer Ordner", "topic": name}
            with self.subTest(name):
                for button in self.ask("bescheid.pdf"):
                    self.assertIn(button, ("→ Dokumente", "→ etc (neu)", "→ versteckt (neu)"))
        Model.reply["topic"] = "rechnungen"
        self.assertEqual(self.ask("bescheid.pdf")[0], "→ Rechnungen (neu)")

    def test_topic_instead_of_general_folder(self):
        Model.reply = {"sender": "", "folder": "Dokumente", "topic": "Rezepte"}
        self.assertEqual(self.ask("a.pdf", "", pdf("Linsensuppe")), ["→ Rezepte (neu)", "→ Dokumente"])
        self.assertEqual(self.ask("b.jpg"), ["→ Dokumente", "→ Bilder (neu)"])
        Model.reply["topic"] = "Dokumente"
        self.assertEqual(self.ask("a.pdf", "", pdf("Linsensuppe")), ["→ Dokumente"])

    def test_thesis_only_when_clear(self):
        Model.reply = {"sender": "", "folder": "Masterarbeit", "topic": ""}
        self.assertEqual(self.ask("a.pdf", "", pdf("Ein Brief")), ["→ Dokumente"])
        self.assertEqual(self.ask("a.pdf", "", pdf("Abstract", "We show")), ["→ Masterarbeit (neu)", "→ Dokumente"])

    def test_without_model(self):
        (self.home / "ai").write_text("url = http://127.0.0.1:9\nmodel = test\n")
        self.assertEqual(self.ask("bescheid.pdf", "move0"), ["→ Dokumente"])
        self.assertEqual(self.learned(), [], "the general folder must not stick because the model was off")
        (self.home / "ai").unlink()
        self.assertEqual(self.ask("bescheid.pdf"), ["→ Dokumente"])
        self.assertIsNone(self.ask("etwas.xyz"))

    def test_slow_or_broken_model(self):
        Model.delay = 5
        start = time.monotonic()
        self.assertEqual(self.ask("bescheid.pdf"), ["→ Dokumente"])
        self.assertLess(time.monotonic() - start, 3)
        Model.delay, Model.reply = 0, {"folder": "/etc"}
        self.assertEqual(self.ask("bescheid.pdf"), ["→ Dokumente"])
        Model.reply = {"sender": 5, "folder": [], "topic": None}
        self.assertEqual(self.ask("bescheid.pdf"), ["→ Dokumente"])

    def test_other_folder(self):
        (self.home / "chosen").write_text(f"{self.home}/own\n")
        self.ask("Bastelbogen_01.pdf", "other")
        self.assertTrue((self.home / "own/Bastelbogen_01.pdf").exists())
        self.assertEqual(self.learned(), ["name: bastelbogen_*.pdf = ~/own"])
        self.assertEqual(self.ask("Bastelbogen_02.pdf"), ["→ own", "→ Dokumente"])
        (self.home / "chosen").unlink()
        self.ask("Bastelbogen_03.pdf", "other")
        self.assertTrue((self.down / "Bastelbogen_03.pdf").exists())

    def test_never_a_target(self):
        (self.cloud / "Documents/Trick").symlink_to(self.cloud / "Notizen")
        for folder in ("Nextcloud/Notizen", "Nextcloud/Backups/alt", "Nextcloud/Documents/Trick"):
            (self.home / "chosen").write_text(f"{self.home}/{folder}\n")
            self.ask("Brief.pdf", "other", check=False)
            self.assertTrue((self.down / "Brief.pdf").exists())
        self.assertEqual((os.listdir(self.cloud / "Notizen"), self.learned()), ([], []))
        (self.home / "learned").write_text("name: brief.pdf = ~/Nextcloud/Notizen\n")
        self.assertEqual(self.ask("Brief.pdf"), ["→ Dokumente"])
        self.assertNotIn("Trick", Model.requests[-1]["messages"][0]["content"])

    def test_cloud_folder_gone(self):
        self.cloud.rename(self.home / "away")
        self.ask("Rechnung.pdf", "move0", check=False)
        self.assertTrue((self.down / "Rechnung.pdf").exists())
        self.assertFalse(self.cloud.exists())

    def test_no_overwriting(self):
        for content in (b"one", b"two"):
            self.ask("Rechnung.txt", "move0", content)
        folder = self.cloud / "Documents/Rechnungen"
        self.assertEqual([(folder / n).read_bytes() for n in ("Rechnung.txt", "Rechnung (2).txt")], [b"one", b"two"])

    def test_name_patterns(self):
        for name, rule in {"Invoice-88213 (2).pdf": "invoice-*.pdf", "a=b Testlauf [x] 1.pdf": "a=b testlauf ?x? *.pdf",
                           "Brief\n1.pdf": "brief *.pdf"}.items():
            (self.home / "learned").unlink(missing_ok=True)
            buttons = self.ask(name)
            self.ask(name, f"move{buttons.index('→ Dokumente')}")
            self.assertEqual(self.learned(), [f"name: {rule} = ~/Nextcloud/Documents"])
            self.assertEqual(self.ask(name)[0], "→ Dokumente")
        for name in ("scan_001.pdf", "Download.pdf", "4711.pdf", "IMG_2041.jpg", "ab12cd34.pdf"):
            (self.home / "learned").unlink(missing_ok=True)
            self.ask(name, "move0")
            self.assertEqual(self.learned(), [], name)

    # --- private files

    def open_vault(self):
        """A real gocryptfs: what counts for the script is the list of mounts."""
        (self.home / "enc").mkdir(exist_ok=True)
        (self.home / "password").write_text("test\n")
        subprocess.run(["gocryptfs", "-q", "-init", "-scryptn", "10", "-passfile", self.home / "password", self.home / "enc"], check=True)
        self.addCleanup(subprocess.run, ["fusermount3", "-u", self.vault], capture_output=True)

    def mount(self):
        self.open_vault()
        subprocess.run(["gocryptfs", "-q", "-passfile", self.home / "password", self.home / "enc", self.vault], check=True)

    @property
    def vault(self):
        return self.home / "Vaults/Tresor"

    def why(self, name, content=b"x"):
        (self.down / name).write_bytes(content)
        return self.run_it("suggest", name).stdout

    def assertPrivate(self, name, content=b"x", private=True):
        out = self.why(name, content)
        (self.assertNotIn if private else self.assertIn)("[private: no]", out, name)
        if private:
            self.assertNotIn("Nextcloud", out)
            self.assertIn("~/Vaults/Tresor", out)
        return out

    @needs_gocryptfs
    def test_private_files_from_the_order(self):
        self.mount()
        csv = f"IBAN;{FAKE_IBAN}\nKunde;Jörg Muster\n\nBuchung;Valuta;Auftraggeber/Empfänger;Betrag\n01.11.2026;;X;-1.234,56\n".encode("cp1252")
        for name, content, buttons in (
                ("Kontoauszug_2026_11.pdf", pdf("Seite"), ["→ Kontoauszüge (neu)"]),
                ("scan_0042.pdf", pdf("Hallo", FAKE_IBAN), ["→ Sonstiges (neu)"]),
                ("Umsatzanzeige.csv", csv, ["→ Kontoauszüge (neu)"]),
                ("export.csv", csv, ["→ Kontoauszüge (neu)"]),
                ("Rechnung_Telekom.pdf", pdf("Ihre Rechnung"), ["→ Rechnungen (neu)", "→ Dokumente"]),
                ("Halter.3mf", b"x", ["→ 3D (neu)"])):
            with self.subTest(name):
                self.assertEqual(self.ask(name, "", content), buttons)
                self.assertEqual("Privat: " in (self.home / "notified").read_text(), "Nextcloud" not in str(buttons) and name not in ("Rechnung_Telekom.pdf", "Halter.3mf"))
        self.ask("Kontoauszug_2026_11.pdf", "move0")
        self.assertTrue((self.vault / "Finanzen/ING/Kontoauszug_2026_11.pdf").exists())
        self.ask("Rechnung_Auto.pdf", "move0", pdf("Rechnung", FAKE_IBAN))
        self.assertTrue((self.vault / "Rechnungen/Rechnung_Auto.pdf").exists())
        self.assertEqual((os.listdir(self.cloud / "Documents"), self.learned()), (["Uni"], []))

    @needs_gocryptfs
    def test_bank_files_always_go_to_the_bank_folder(self):
        self.mount()
        (self.home / "learned").write_text("name: *.csv = ~/Vaults/Tresor\nname: *.pdf = ~/Vaults/Tresor/Steuer\n")
        Model.reply = {"sender": "", "folder": "neuer Ordner", "topic": "Finanzen", "private": True}
        csv = (f"Umsatzanzeige;Datei erstellt am: 13.12.2026 15:00\n\nIBAN;{FAKE_IBAN}\n\n"
               "Buchung;Wertstellungsdatum;Auftraggeber/Empfänger;Buchungstext;Verwendungszweck;Referenz;Saldo;Währung;Betrag;Währung\n"
               "30.11.2026;30.11.2026;Krankenkasse Muster;Lastschrift;Vertrag;R1;1.000,00;EUR;-2,50;EUR\n").encode("cp1252")
        page = pdf("ING", "Kontoauszug November 2026", "Krankenkasse Muster -20,00", "Mietvertrag -500,00", "Neuer Saldo 1.000,00")
        name = f"Umsatzanzeige_{FAKE_IBAN.replace(' ', '')}_20261213.csv"
        for file, content in ((name, csv), ("export.csv", csv), ("a.pdf", page)):
            self.assertEqual(self.ask(file, "", content), ["→ Kontoauszüge (neu)"])
            self.assertNotIn("1203", (self.home / "notified").read_text())
        self.assertEqual(Model.requests, [])

    @needs_gocryptfs
    def test_never_loose_in_the_vault(self):
        self.mount()
        (self.home / "chosen").write_text(f"{self.vault}\n")
        self.ask("scan.pdf", "other", pdf(FAKE_IBAN), check=False)
        self.assertIn("nicht den Tresor selbst", (self.home / "notified").read_text())
        self.assertTrue((self.down / "scan.pdf").exists())
        (self.home / "learned").write_text("name: scan.pdf = ~/Vaults/Tresor\n")
        self.assertEqual(self.ask("scan.pdf", "move0", pdf(FAKE_IBAN)), ["→ Sonstiges (neu)"])
        self.assertTrue((self.vault / "Sonstiges/scan.pdf").exists())

    def test_what_is_private(self):
        for text in (FAKE_IBAN, FAKE_IBAN.replace(" ", ""), FAKE_IBAN.lower(), "Ihre IBAN fehlt", "Steuerliche Identifikationsnummer: 12 345 678 901",
                     "IdNr. 12345678901", "Versicherter A123456780", "Ihre Krankenkasse", "Finanzamt Musterstadt", "MIETVERTRAG", "ING", "Umsätze"):
            self.assertPrivate("a.pdf", pdf(text))
        for text in ("DE03 1203 0000 0000 2020 51", "Umsatzsteuer-Identifikationsnummer: DE123456789 12 34", "Artikel A123456789",
                     "Dipl.-Ing. Muster", "Das lohnt sich", "Training", "zzgl. Umsatzsteuer"):
            self.assertPrivate("a.pdf", pdf(text), private=False)
        for name in ("Personalausweis.jpg", "ing_2026.txt", "Lohnsteuer2026.pdf", "MietVertrag.docx", "Steuer_2026.zip", "Kündigung.pdf"):
            self.assertPrivate(name, pdf("x"))

    def test_no_text_is_private(self):
        self.assertIn("nicht lesbar", self.assertPrivate("a.pdf", b"a scan"))
        self.assertIn("nicht lesbar", self.assertPrivate("a.docx", b"with a password"))
        self.assertPrivate("a.txt", b"", private=False)

    def test_office_files(self):
        for name, part in (("a.docx", "word/document.xml"), ("a.odt", "content.xml"), ("a.xlsx", "xl/sharedStrings.xml")):
            with zipfile.ZipFile(self.down / name, "w") as archive:
                archive.writestr(part, f"<x><w:p><w:t>{FAKE_IBAN[:9]}</w:t><w:t>{FAKE_IBAN[9:]}</w:t></w:p></x>")
            self.assertIn("IBAN auf Seite 1", self.assertPrivate(name, (self.down / name).read_bytes()))

    def test_model_only_makes_it_stricter(self):
        Model.reply = {"sender": "", "folder": "Rechnungen", "topic": "", "private": False}
        self.assertIn("Rechnungen", self.assertPrivate("a.pdf", pdf(FAKE_IBAN)))
        self.assertPrivate("a.pdf", pdf("Ein Brief"), private=False)
        Model.reply["private"] = True
        self.assertIn("laut Modell", self.assertPrivate("a.pdf", pdf("Ein Brief")))
        for reply in ({"folder": "Steuer"}, {"folder": "neuer Ordner", "topic": "Steuer 2027"}):
            Model.reply = {"sender": "", "topic": "", "private": False, **reply}
            self.assertIn("~/Vaults/Tresor/Steuer ", self.assertPrivate("a.pdf", pdf("Ein Brief")))

    def test_learned_rules_into_the_cloud(self):
        (self.home / "learned").write_text("name: a.pdf = ~/Nextcloud/Documents/Uni\nname: b.pdf = ~/Nextcloud/Documents/Steuer/2025\n")
        self.assertPrivate("a.pdf", pdf(FAKE_IBAN))
        self.assertIn("~/Vaults/Tresor/Steuer ", self.assertPrivate("b.pdf", pdf("Ein Brief")))
        self.assertIn("Uni", self.assertPrivate("a.pdf", pdf("Ein Brief"), private=False))

    def test_vault_closed(self):
        shown = self.ask_closed("leave")
        self.assertIn("Tresor ist geschlossen", shown)
        self.assertIn("--action=open=Tresor öffnen", shown)
        self.assertNotIn("→", shown)
        self.assertFalse((self.home / "busctl.log").exists())
        config = self.home / "config"
        config.write_text(config.read_text().replace("open_seconds = 180", "open_seconds = 1"))
        self.assertIn("bleibt in Downloads", self.ask_closed("open"))  # no password typed
        self.assertIn(f"openVault s {self.home}/enc", (self.home / "busctl.log").read_text())
        self.assertEqual(os.listdir(self.vault), [])

    def ask_closed(self, click):
        (self.down / "Kontoauszug.pdf").write_bytes(pdf("x"))
        self.run_it("ask", "Kontoauszug.pdf", click)
        self.assertTrue((self.down / "Kontoauszug.pdf").exists())
        return (self.home / "notified").read_text()

    @needs_gocryptfs
    def test_vault_opened_by_the_click(self):
        self.open_vault()
        (self.home / "bin/notify-send").write_text(
            '#!/bin/sh\ncase "$*" in *action=open*) echo open;; *) echo move0;; esac\n')
        (self.down / "Kontoauszug.pdf").write_bytes(pdf("x"))
        self.run_it("ask", "Kontoauszug.pdf")
        self.assertTrue((self.vault / "Finanzen/ING/Kontoauszug.pdf").exists())
        self.assertFalse((self.down / "Kontoauszug.pdf").exists())

    def test_nothing_into_the_plain_folder(self):
        (self.home / "chosen").write_text(f"{self.vault}/Privat\n")
        self.ask("Brief.pdf", "other", check=False)
        self.assertTrue((self.down / "Brief.pdf").exists())
        self.assertEqual(os.listdir(self.vault), [])

    @needs_gocryptfs
    def test_private_into_the_cloud_asks_again(self):
        self.mount()
        (self.home / "trick").symlink_to(self.cloud / "Documents")
        kdialog = self.home / "bin/kdialog"
        for folder, code, moved in (("Nextcloud/Documents/Uni", 2, False), ("trick/Uni", 2, False), ("Nextcloud/Documents/Uni", 0, True)):
            kdialog.write_text(f'#!/bin/sh\ncase "$*" in *getexisting*) echo "$HOME/{folder}";; *) echo "$*" > "$HOME/warned"; exit {code};; esac\n')
            (self.home / "warned").unlink(missing_ok=True)
            self.ask("Kontoauszug.pdf", "other")
            self.assertIn("Private Datei, wirklich in die Cloud?", (self.home / "warned").read_text())
            self.assertEqual((self.cloud / "Documents/Uni/Kontoauszug.pdf").exists(), moved)
        self.assertEqual(self.learned(), [])
        (self.home / "warned").unlink()
        self.ask("Brief.pdf", "other")  # not private: no question
        self.assertFalse((self.home / "warned").exists())

    @needs_gocryptfs
    def test_learns_what_belongs_in_the_vault(self):
        self.mount()
        (self.home / "chosen").write_text(f"{self.vault}/Gesundheit\n")
        Model.reply = {"sender": "Praxis Muster", "folder": "Dokumente", "topic": ""}
        self.ask("praxis_01.pdf", "other", pdf("Praxis Muster"))
        self.assertEqual(self.learned(), ["name: praxis_*.pdf = ~/Vaults/Tresor/Gesundheit"])
        self.assertIn("gelernt", self.assertPrivate("praxis_02.pdf", pdf("x")))

    @needs_gocryptfs
    def test_command(self):
        def vault(*action, code=0):
            done = subprocess.run([sys.executable, "-I", HERE / "downloads-sort", "--config", self.home / "config", "vault", *action],
                                  env={"HOME": str(self.home), "PATH": f"{self.home}/bin:{os.environ['PATH']}"}, capture_output=True, text=True, timeout=30)
            self.assertEqual(done.returncode, code, done.stderr)
            return done.stdout + done.stderr
        self.open_vault()
        self.assertIn("ist zu", vault())
        self.assertIn("ist offen", vault("auf"))
        self.assertIn("ist offen", vault())
        with open(self.vault / "offen.txt", "w"):
            self.assertIn("noch etwas daraus geöffnet: python", vault("zu", code=1))
        self.assertIn("ist zu", vault("zu"))
        self.assertIn("ist zu", vault("zu"))

    def test_check_cloud(self):
        folder = self.home / "Testwolke"
        for name, content in {"Uni/scan.pdf": pdf(FAKE_IBAN), "Uni/Folien.pdf": pdf("Vortrag"), "Gesundheit/IMG_1.jpg": b"x", ".sync/IBAN.txt": b"IBAN"}.items():
            (folder / name).parent.mkdir(parents=True, exist_ok=True)
            (folder / name).write_bytes(content)
        before = sorted(folder.rglob("*"))
        for where, argument in ((self.home, folder), (folder, ".")):
            done = subprocess.run([sys.executable, "-I", HERE / "downloads-sort", "--config", self.home / "config", "--check-cloud", argument],
                                  cwd=where, env={"HOME": str(self.home), "PATH": os.environ["PATH"]}, capture_output=True, text=True, timeout=30)
            self.assertEqual(done.returncode, 0, done.stderr)
            lines = done.stdout.splitlines()
            self.assertEqual(len(lines), 2, lines)
            self.assertRegex(lines[0], "IMG_1.jpg  –  liegt in „Gesundheit“$")
            self.assertRegex(lines[1], "scan.pdf  –  IBAN auf Seite 1$")
            self.assertNotIn("1203", done.stdout)
            self.assertIn("2 von 3", done.stderr)
        self.assertEqual((sorted(folder.rglob("*")), Model.requests), (before, []))

    def test_old_config(self):
        (self.home / "config").write_text("[settings]\nbase = ~/Downloads\nkeep_days = 14\n[folders]\nDokumente = .pdf\n")
        self.assertEqual(self.ask("bescheid.pdf", "move0"), ["→ Dokumente (neu)"])
        self.assertTrue((self.down / "Dokumente/bescheid.pdf").exists())
        self.assertEqual(Model.requests, [])


if sys.argv[1:2] == ["--pdf"]:  # for install.fish --test
    sys.stdout.buffer.write(pdf(*{
        "schreiben_4711.pdf": ("Stadtwerke Musterstadt GmbH", "Ihr Abschlag für Strom: 87,50 Euro", "Bitte zahlen Sie bis 15.1.2027"),
        "Kontoauszug_2026_11.pdf": ("Musterbank", "Kontoauszug November 2026", "Max Muster"),
        "scan_0042.pdf": ("Max Muster, Musterweg 1", f"Bitte überweisen Sie auf {FAKE_IBAN}"),
        "Rechnung_Telekom.pdf": ("Telekom", "Ihre Rechnung für November 2026: 39,95 Euro")}[sys.argv[2]]))
    sys.exit()

if __name__ == "__main__":
    unittest.main()
