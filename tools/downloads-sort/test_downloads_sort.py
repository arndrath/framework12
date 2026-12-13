#!/usr/bin/env python3
"""Tests for downloads-sort:  python3 test_downloads_sort.py

Everything happens in an own home folder in /tmp. Notification, folder dialog and model are stand-ins.
"""

import http.server
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = pathlib.Path(__file__).resolve().parent


def pdf(*lines):
    page = b"BT /F1 12 Tf 60 760 Td 16 TL " + b" ".join(b"(" + line.encode("cp1252") + b") Tj T*" for line in lines) + b" ET"
    return (b"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n"
            b"3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n"
            b"4 0 obj<</Length " + str(len(page)).encode() + b">>stream\n" + page + b"\nendstream endobj\n"
            b"5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>endobj\n"
            b"trailer<</Size 6/Root 1 0 R>>\n%%EOF")


class Model(http.server.BaseHTTPRequestHandler):
    reply, delay, requests = {}, 0, []

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        Model.requests.append(body)
        time.sleep(Model.delay)
        data = json.dumps({"choices": [{"message": {"content": json.dumps(Model.reply)}}]}).encode()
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
        for name in ("Downloads", "Nextcloud/Documents/Uni", "Nextcloud/Notizen", "Nextcloud/Backups", "bin", "own"):
            (self.home / name).mkdir(parents=True)
        for name, text in {"notify-send": 'printf "%s\\n" "$@" > "$HOME/notified"; cat "$HOME/click" 2>/dev/null',
                           "kdialog": 'printf "%s\\n" "$@" > "$HOME/dialog"; cat "$HOME/chosen" 2>/dev/null || exit 1'}.items():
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

    def ask(self, name, click="", content=b"x", check=True):
        """Puts the file there, clicks; returns the buttons that were shown."""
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
        self.assertEqual(self.ask("Kündigung.pdf")[0], "→ Verträge (neu)")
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
        Model.reply = {"sender": "", "folder": "neuer Ordner", "topic": "Steuer 2026"}
        self.assertEqual(self.ask("bescheid.pdf"), ["→ Steuer 2026 (neu)", "→ Dokumente"])
        self.assertFalse((self.cloud / "Documents/Steuer 2026").exists())
        self.ask("bescheid.pdf", "move0")
        self.assertTrue((self.cloud / "Documents/Steuer 2026/bescheid.pdf").exists())
        self.assertEqual(self.ask("zweiter-bescheid.pdf"), ["→ Steuer 2026", "→ Dokumente"])
        self.assertIn("Steuer 2026", Model.requests[-1]["response_format"]["json_schema"]["schema"]["properties"]["folder"]["enum"])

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
        self.assertEqual(self.ask("b.pdf", "", b"a scan"), ["→ Dokumente"])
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
        self.ask("Gehaltszettel_01.pdf", "other")
        self.assertTrue((self.home / "own/Gehaltszettel_01.pdf").exists())
        self.assertEqual(self.learned(), ["name: gehaltszettel_*.pdf = ~/own"])
        self.assertEqual(self.ask("Gehaltszettel_02.pdf"), ["→ own", "→ Dokumente"])
        (self.home / "chosen").unlink()
        self.ask("Gehaltszettel_03.pdf", "other")
        self.assertTrue((self.down / "Gehaltszettel_03.pdf").exists())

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
            self.ask("Rechnung.pdf", "move0", content)
        folder = self.cloud / "Documents/Rechnungen"
        self.assertEqual([(folder / n).read_bytes() for n in ("Rechnung.pdf", "Rechnung (2).pdf")], [b"one", b"two"])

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

    def test_old_config(self):
        (self.home / "config").write_text("[settings]\nbase = ~/Downloads\nkeep_days = 14\n[folders]\nDokumente = .pdf\n")
        self.assertEqual(self.ask("bescheid.pdf", "move0"), ["→ Dokumente (neu)"])
        self.assertTrue((self.down / "Dokumente/bescheid.pdf").exists())
        self.assertEqual(Model.requests, [])


if sys.argv[1:] == ["--pdf"]:  # for install.fish --test
    sys.stdout.buffer.write(pdf("Stadtwerke Musterstadt GmbH", "Ihr Abschlag für Strom: 87,50 Euro", "Bitte zahlen Sie bis 15.1.2027"))
    sys.exit()

if __name__ == "__main__":
    unittest.main()
