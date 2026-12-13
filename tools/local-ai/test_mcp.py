"""What local-ai-mcp may read, and how it talks:  python3 test_mcp.py   (own home folder in /tmp, needs no model)"""

import importlib.machinery
import importlib.util
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
SERVER = str(pathlib.Path(__file__).with_name("local-ai-mcp"))
loader = importlib.machinery.SourceFileLoader("mcp_server", SERVER)
mcp = importlib.util.module_from_spec(importlib.util.spec_from_loader("mcp_server", loader))
loader.exec_module(mcp)
mcp.syslog.syslog = lambda *text: None


class Reading(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = pathlib.Path(folder.name)
        before = os.environ["HOME"]
        self.addCleanup(os.environ.__setitem__, "HOME", before)
        os.environ["HOME"] = folder.name
        for name in ("Downloads/a.txt", "Downloads/.env", "Downloads/server.pem", "Downloads/.git/config", "Downloads/ID_RSA",
                     "Downloads/sub/b.txt", "Downloads-2/c.txt", ".ssh/id_ed25519", ".ssh/config", "private.txt",
                     "Vaults/Tresor/Finanzen/konto.csv", ".local/share/plasma-vault/Tresor.enc/x"):
            path = self.home / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f"SECRET wort {name}")
        down = self.home / "Downloads"
        (down / "ssh").symlink_to(self.home / ".ssh")
        (down / "harmless.txt").symlink_to(self.home / ".ssh/config")
        (down / "out.txt").symlink_to(self.home / "private.txt")
        (down / "in.txt").symlink_to(down / "a.txt")
        (down / "vault").symlink_to(self.home / "Vaults/Tresor")
        (down / "konto.csv").symlink_to(self.home / "Vaults/Tresor/Finanzen/konto.csv")
        os.mkfifo(down / "pipe")
        self.tools = mcp.Tools({"read": ["~/Downloads"]})

    def closed(self, name, **arguments):
        text, error = self.tools.call(name, arguments)
        self.assertTrue(error, text)
        self.assertRegex(text, "^(gesperrt|nicht freigegeben)")
        self.assertNotIn("SECRET", text)

    def result(self, name, **arguments):
        return self.tools.call(name, arguments)[0]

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
            for name in ("ssh", "harmless", "out.txt", "vault", "konto", ".env", "pem", ".git", "ID_RSA"):
                self.assertNotIn(name, result)
        self.assertIn("sub/b.txt", self.result("search_files", pattern="wort", folder="~/Downloads"))

    def test_blocked_stays_closed_when_opened(self):
        self.tools = mcp.Tools({"read": ["~", "~/.ssh", "/"]})
        self.closed("read_file", path="~/.ssh/config")
        self.closed("list_dir", path="~/.ssh")
        self.closed("read_file", path="~/Downloads/harmless.txt")
        self.assertIn("SECRET", self.result("read_file", path="~/private.txt"))

    def test_vault_is_always_closed(self):
        for folders in (["~/Downloads"], ["~", "~/Vaults", "~/Vaults/Tresor", "~/.local/share/plasma-vault"]):
            self.tools = mcp.Tools({"read": folders})
            for path in ("~/Vaults/Tresor/Finanzen/konto.csv", "~/Downloads/vault/Finanzen/konto.csv", "~/Downloads/konto.csv",
                         "~/.local/share/plasma-vault/Tresor.enc/x"):
                self.closed("read_file", path=path)
            for path in ("~/Vaults", "~/Vaults/Tresor", "~/Downloads/vault", "~/.local/share/plasma-vault"):
                self.closed("list_dir", path=path)
                self.closed("search_files", pattern="wort", folder=path)
            for result in (self.result("list_dir", path="~/Downloads"), self.result("search_files", pattern="wort", folder=folders[0])):
                self.assertNotRegex(result, "(?i)konto|vault")

    def test_odd_calls(self):
        for name, arguments in (("read_file", {}), ("read_file", {"path": "~/Downloads/pipe"}), ("read_file", {"path": "~/Downloads"}),
                                ("read_file", {"path": "a\0b"}), ("read_file", {"path": ""}), ("list_dir", {"path": None}),
                                ("list_dir", {"path": 5}), ("list_dir", {"path": "~/Downloads/a.txt"})):
            with self.subTest(arguments):
                self.assertTrue(self.tools.call(name, arguments)[1])

    def test_protocol(self):
        (self.home / ".config/local-ai").mkdir(parents=True)
        (self.home / ".config/local-ai/tools.conf").write_text("read = ~/Downloads\n")
        lines = [json.dumps({"jsonrpc": "2.0", **message}) for message in (
            {"id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}},
            {"method": "notifications/initialized"},
            {"id": 2, "method": "tools/list"},
            {"id": "x", "method": "tools/call", "params": {"name": "read_file", "arguments": {"path": "~/Downloads/a.txt"}}},
            {"id": 4, "method": "tools/call", "params": {"name": "read_file", "arguments": {"path": "~/Downloads/harmless.txt"}}},
            {"id": 5, "method": "tools/call", "params": {"name": "rm", "arguments": {}}},
            {"id": 6, "method": "tools/call", "params": {"name": "search_files", "arguments": {"pattern": "wort", "folder": "~/Downloads"}}},
            {"id": 7, "method": "resources/list"})] + ["no json", "[]", ""]
        done = subprocess.run([sys.executable, SERVER], input="\n".join(lines), capture_output=True, text=True, timeout=30)
        replies = [json.loads(line) for line in done.stdout.splitlines()]
        self.assertEqual([reply["id"] for reply in replies], [1, 2, "x", 4, 5, 6, 7, None, None])
        self.assertEqual(replies[0]["result"]["protocolVersion"], "2025-06-18")
        self.assertIn("~/Downloads", replies[0]["result"]["instructions"])
        self.assertEqual(len(replies[1]["result"]["tools"]), 4)
        self.assertIn("SECRET wort", replies[2]["result"]["content"][0]["text"])
        self.assertTrue(replies[3]["result"]["isError"])
        self.assertIn("a.txt", replies[5]["result"]["content"][0]["text"])
        self.assertEqual([reply["error"]["code"] for reply in replies if "error" in reply], [-32602, -32601, -32700, -32600])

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
            self.assertIn("wort.txt", mcp.printable(result).encode().decode())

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

    def test_no_control_characters(self):
        self.assertEqual(mcp.printable("a\x1b[2Jb\x9b1m\u202ec\n"), "a[2Jb1mc\n")


if __name__ == "__main__":
    unittest.main()
