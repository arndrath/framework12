"""What the tools of ki may read:  python3 test_ki.py   (own home folder in /tmp, needs no model)"""

import importlib.machinery
import importlib.util
import os
import pathlib
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("ki", str(pathlib.Path(__file__).with_name("ki")))
loader_spec = importlib.util.spec_from_loader("ki", loader)
ki = importlib.util.module_from_spec(loader_spec)
loader.exec_module(ki)
ki.report = lambda text: None


class Reading(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = pathlib.Path(folder.name)
        before = os.environ["HOME"]
        self.addCleanup(os.environ.__setitem__, "HOME", before)
        os.environ["HOME"] = folder.name
        for name in ("Downloads/a.txt", "Downloads/.env", "Downloads/server.pem", "Downloads/.git/config", "Downloads/ID_RSA",
                     "Downloads/sub/b.txt", "Downloads-2/c.txt", ".ssh/id_ed25519", ".ssh/config", "private.txt"):
            path = self.home / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f"SECRET wort {name}")
        down = self.home / "Downloads"
        (down / "ssh").symlink_to(self.home / ".ssh")
        (down / "harmless.txt").symlink_to(self.home / ".ssh/config")
        (down / "out.txt").symlink_to(self.home / "private.txt")
        (down / "in.txt").symlink_to(down / "a.txt")
        os.mkfifo(down / "pipe")
        self.tools = ki.Tools({"read": ["~/Downloads"]})

    def closed(self, name, **arguments):
        result = self.tools.call(name, ki.json.dumps(arguments))
        self.assertTrue(result.startswith("Abgelehnt"), result)
        self.assertNotIn("SECRET", result)

    def result(self, name, **arguments):
        return self.tools.call(name, ki.json.dumps(arguments))

    def test_open(self):
        for path in ("~/Downloads/a.txt", "Downloads/a.txt", f"{self.home}/Downloads/sub/../a.txt", "~/Downloads/in.txt"):
            self.assertIn("wort Downloads/a.txt", self.result("read_file", path=path))

    def test_closed_files(self):
        for path in ("~/.ssh/config", "~/Downloads/../.ssh/config", "~/Downloads/ssh/config", "~/Downloads/harmless.txt",
                     "~/Downloads/out.txt", "~/Downloads/.env", "~/Downloads/server.pem", "~/Downloads/ID_RSA",
                     "~/Downloads/.git/config", "~/Downloads-2/c.txt", "~/private.txt", "/etc/passwd", "/proc/self/environ",
                     "~/does-not-exist"):
            with self.subTest(path):
                self.closed("read_file", path=path)

    def test_closed_folders(self):
        for path in ("~/.ssh", "~/Downloads/ssh", "~/Downloads/ssh/", "~/Downloads/..", "~", "/", "~/Downloads/.git"):
            with self.subTest(path):
                self.closed("list_dir", path=path)
                self.closed("search_files", pattern="SECRET", folder=path)

    def test_listing_and_search_leave_out_closed_files(self):
        for result in (self.result("list_dir", path="~/Downloads"), self.result("search_files", pattern="wort", folder="~/Downloads"),
                       self.result("search_files", pattern="s", folder="~/Downloads")):
            for name in ("ssh", "harmless", "out.txt", ".env", "pem", ".git", "ID_RSA"):
                self.assertNotIn(name, result)
        self.assertIn("sub/b.txt", self.result("search_files", pattern="wort", folder="~/Downloads"))

    def test_blocked_stays_closed_when_opened(self):
        self.tools = ki.Tools({"read": ["~", "~/.ssh", "/"]})
        self.closed("read_file", path="~/.ssh/config")
        self.closed("list_dir", path="~/.ssh")
        self.closed("read_file", path="~/Downloads/harmless.txt")
        self.assertIn("SECRET", self.result("read_file", path="~/private.txt"))

    def test_odd_calls(self):
        for name, arguments in (("read_file", "{}"), ("read_file", "no json"), ("rm", '{"path": "x"}'), ("read_file", "[]"),
                                ("read_file", '{"path": "~/Downloads/pipe"}'), ("read_file", '{"path": "~/Downloads"}'),
                                ("read_file", '{"path": "a\\u0000b"}'), ("read_file", '{"path": ""}'), ("list_dir", '{"path": null}')):
            with self.subTest(arguments):
                self.assertRegex(self.tools.call(name, arguments), "^(Fehler|Abgelehnt)")

    def test_pattern_is_no_option(self):
        (self.home / "Downloads/sub/b.txt").write_text("--pre=x")
        self.assertIn("b.txt", self.result("search_files", pattern="--pre=x", folder="~/Downloads"))

    def test_search_is_plain_text(self):
        (self.home / "Downloads/sub/b.txt").write_text("def waermepumpe(a[0]): 1+1 = 2.0\n")
        for pattern in ("Wärmepumpe", "a[0]", "1+1", "(a[", "= 2.0"):
            self.assertIn("b.txt", self.result("search_files", pattern=pattern, folder="~/Downloads"), pattern)
        self.assertIn("nichts gefunden", self.result("search_files", pattern="w.ermepumpe", folder="~/Downloads"))

    def test_search_single_words(self):
        (self.home / "Downloads/sub/b.txt").write_text("Das Fahrrad muss\nin die Werkstatt")
        self.assertRegex(self.result("search_files", pattern="Fahrrad Werkstatt", folder="~/Downloads"), "(?s)einzelne.*b.txt")

    def test_name_not_utf8(self):
        with open(os.fsencode(self.home) + b"/Downloads/\xff wort.txt", "w") as file:
            file.write("wort")
        for result in (self.result("list_dir", path="~/Downloads"), self.result("search_files", pattern="wort", folder="~/Downloads")):
            self.assertIn("wort.txt", ki.printable(result).encode().decode())

    def test_pdf(self):
        page = b"BT /F1 12 Tf 60 700 Td (Abschlag 87,50 Euro) Tj ET"
        (self.home / "Downloads/brief.pdf").write_bytes(
            b"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n"
            b"3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n"
            b"4 0 obj<</Length " + str(len(page)).encode() + b">>stream\n" + page + b"\nendstream endobj\n"
            b"5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\ntrailer<</Size 6/Root 1 0 R>>\n%%EOF")
        self.assertIn("Abschlag 87,50 Euro", self.result("read_file", path="~/Downloads/brief.pdf"))

    def test_limits(self):
        (self.home / "Downloads/long.txt").write_text("ä" * 50000)
        self.assertLess(len(self.result("read_file", path="~/Downloads/long.txt")), 12200)
        for _ in range(4):
            last = self.result("read_file", path="~/Downloads/long.txt")
        self.assertLess(len(last), 200)

    def test_no_control_characters(self):
        self.assertEqual(ki.printable("a\x1b[2Jb\x9b1m‮c\n"), "a[2Jb1mc\n")


if __name__ == "__main__":
    unittest.main()
