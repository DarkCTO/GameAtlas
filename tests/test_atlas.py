"""Offline tests on synthetic data. Every test runs with HOME, the XDG
directories, the cache, data and decisions pointed at a fresh temp dir."""

import http.server
import io
import json
import os
import sqlite3
import sys
import tempfile
import threading
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from atlas import build, names, sqlite_out, src_nointro, src_redump, util  # noqa: E402

NES = "Nintendo - Nintendo Entertainment System"


def h(n, width):
    return format(n, "0%dx" % width)


def ni_game(num, name, title, region, langs, clone="P", checked=True, extra=""):
    f = int(num)
    return f"""	<game name="{name}">
		<archive number="{num}" clone="{clone}" name="{title}" region="{region}" languages="{langs}"{' langchecked="yes"' if checked else ''}{extra}/>
		<source>
			<details id="{f}" section="Trusted Dump" d_date="2001-01-0{f % 9 + 1}" region="{region}" dumper="Someone" link1="https://example.invalid/" originalformat="Default"/>
			<serials/>
			<file id="{f}" extension="nes" size="{1000 + f}" crc32="{h(f, 8)}" md5="{h(f, 32)}" sha1="{h(f, 40)}" sha256="{h(f, 64)}" format="Default"/>
		</source>
	</game>
"""


def make_nointro_zip(path):
    body = "".join([
        ni_game("0001", "Alpha Quest (USA)", "Alpha Quest", "USA", "En"),
        ni_game("0002", "Alpha Quest (Japan)", "Alpha Quest", "Japan", "Ja", clone="0001"),
        ni_game("0003", "Beta Land (Europe) (En,Fr)", "Beta Land", "Europe", "En", checked=False,
                extra=' details="{&quot;Developer&quot;:&quot;Fictional Works&quot;,&quot;Year&quot;:&quot;1990&quot;}"'),
        ni_game("0004", "Gamma Run (Japan) (Disc 2) (Ni)", "Gamma Run", "Japan", "Ja"),
    ])
    xml = ('<?xml version="1.0" encoding="utf-8"?>\n<header>\n\t<version>20260101-000000</version>\n</header>\n'
           f'<datafile>\n{body}</datafile>\n').encode()
    xml = xml.replace(b"Gamma Run (Japan)", b"Gamma Run (Japan)\x00", 0)  # no-op guard
    xml = xml.replace(b'originalformat="Default"/>', b'originalformat="Default" comment="a\x00b"/>', 1)
    with zipfile.ZipFile(path, "w") as zf:
        zf.writestr(f"No-Intro/{NES} (DB Export) (20260101-000000).xml", xml)
        zf.writestr("index.txt", "")


def make_redump_zip(path):
    dat = """<?xml version="1.0"?>
<datafile>
	<header><name>Sony - PlayStation</name><version>2026-01-01 00-00-00</version></header>
	<game name="Delta Drive (USA)" id="11"><category>Games</category><serial>SLUS-00001</serial>
		<description>Delta Drive (USA)</description>
		<rom name="Delta Drive (USA).bin" size="100" crc="aaaaaaaa" md5="00000000000000000000000000000011" sha1="0000000000000000000000000000000000000011"/>
	</game>
	<game name="Delta Drive (Europe) (En,Fr,De)" id="12"><category>Games</category>
		<description>Delta Drive (Europe) (En,Fr,De)</description>
		<rom name="Delta Drive (Europe) (En,Fr,De).bin" size="100" crc="bbbbbbbb" md5="00000000000000000000000000000012" sha1="0000000000000000000000000000000000000012"/>
	</game>
</datafile>
"""
    with zipfile.ZipFile(path, "w") as zf:
        zf.writestr("Sony - PlayStation - Datfile (2) (2026-01-01).dat", dat)


def make_retool(root):
    (root / "clonelists").mkdir(parents=True)
    (root / "metadata").mkdir()
    (root / "clonelists" / "Sony - PlayStation (Redump).json").write_text(json.dumps(
        {"description": {}, "variants": [{"group": "Delta Drive", "titles": [{"searchTerm": "Delta Drive"}]}]}))
    (root / "metadata" / "Sony - PlayStation (Redump).json").write_text(json.dumps(
        {"Delta Drive (Europe) (En,Fr,De)": {"languages": ["En", "Fr"]}}))


class Sandbox(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="gameatlas-test-"))
        self.env = dict(os.environ)
        for var in ("HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_RUNTIME_DIR"):
            d = self.tmp / var.lower()
            d.mkdir()
            os.environ[var] = str(d)
        os.environ["GAMEATLAS_CACHE"] = str(self.tmp / "cache")
        os.environ["GAMEATLAS_DATA"] = str(self.tmp / "data")
        os.environ["GAMEATLAS_DECISIONS"] = str(self.tmp / "decisions")
        (self.tmp / "decisions").mkdir()

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self.env)
        import shutil
        shutil.rmtree(self.tmp, ignore_errors=True)


class Names(unittest.TestCase):
    def test_regions_languages_and_disc_words(self):
        p = names.parse("Metal Gear Solid (Japan) (Disc 2) (Ni)")
        self.assertEqual(p["regions"], ["Japan"])
        self.assertEqual(p["languages"], [])
        p = names.parse("Zhijixing (China) (Disc 1) (Yi)")
        self.assertEqual(p["languages"], [])
        p = names.parse("Game (Europe) (En,Fr,De) (Rev 1) (Beta)")
        self.assertEqual(p["languages"], ["En", "Fr", "De"])
        self.assertEqual(p["versions"], ["Rev 1"])
        self.assertEqual(p["status"], ["beta"])

    def test_group_and_short_names(self):
        self.assertEqual(names.group_name("Title v1.1 (USA) (Disc A)"), "title")
        self.assertEqual(names.short_name("Title (USA) (Disc A)"), "title (disc 1)")
        self.assertEqual(names.match_key("Legend of Zelda, The"), names.match_key("The Legend of Zelda"))
        self.assertEqual(names.match_key("Final Fantasy III"), names.match_key("Final Fantasy 3"))
        self.assertNotEqual(names.match_key("Ravi"), names.match_key("Ra6"))


class NoIntro(Sandbox):
    def test_reads_two_roots_and_strips_bad_characters(self):
        z = self.tmp / "pack.zip"
        make_nointro_zip(z)
        systems = list(src_nointro.systems(z))
        self.assertEqual([s[1] for s in systems], [NES])
        entries = list(src_nointro.read_system(z, systems[0][3]))
        self.assertEqual(len(entries), 4)
        self.assertEqual(entries[1]["parent"], "0001")
        self.assertEqual(entries[2]["developer"], "Fictional Works")
        dump = entries[0]["dumps"][0]
        self.assertNotIn("dumper", json.dumps(dump))
        self.assertNotIn("example.invalid", json.dumps(entries[0]))

    def test_fetch_accepts_terms_then_downloads(self):
        z = self.tmp / "pack.zip"
        make_nointro_zip(z)
        payload = z.read_bytes()
        seen = []

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def _send(self, body, ctype="text/html", headers=()):
                self.send_response(200)
                self.send_header("Content-Type", ctype)
                for k, v in headers:
                    self.send_header(k, v)
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self):
                seen.append(("GET", self.path))
                self._send(b'<form><input type="hidden" name="csrf_token" value="ab12" />'
                           b'<input type="submit" name="terms_accept" value="I accept" /></form>')

            def do_POST(self):
                form = self.rfile.read(int(self.headers["Content-Length"])).decode()
                seen.append(("POST", self.path, form))
                if "terms_accept" in form:
                    self._send(b'<input type="hidden" name="csrf_token" value="cd34" /> daily form')
                elif "download_request" in form:
                    self._send(b'<a href="index.php?page=manager&download=77">x</a>'
                               b'<input type="hidden" name="csrf_token" value="ef56" />')
                elif "download_file" in form:
                    self._send(payload, "application/zip",
                               [("Content-Disposition", 'attachment; filename="pack (2026-01-01).zip"')])

        srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            site = f"http://127.0.0.1:{srv.server_port}/index.php"
            dest = src_nointro.fetch(util.Http(pause=0), site=site)
        finally:
            srv.shutdown()
            srv.server_close()
        self.assertEqual(dest.read_bytes(), payload)
        self.assertTrue(str(dest).startswith(os.environ["GAMEATLAS_CACHE"]))
        posts = [s for s in seen if s[0] == "POST"]
        self.assertIn("terms_accept", posts[0][2])
        self.assertIn("dat_type=db", posts[1][2])
        self.assertIn("download=77", posts[2][1])


class Build(Sandbox):
    def _sources(self):
        cache = Path(os.environ["GAMEATLAS_CACHE"])
        (cache / "nointro").mkdir(parents=True)
        (cache / "redump").mkdir()
        make_nointro_zip(cache / "nointro" / "daily-db.zip")
        make_redump_zip(cache / "redump" / "PSX.zip")
        make_retool(cache / "retool-data")

    def test_build_groups_claims_conflicts_and_decisions(self):
        self._sources()
        summary = build.run(use_wikidata=False)
        data = Path(os.environ["GAMEATLAS_DATA"])
        rels = {r["id"]: r for r in util.read_jsonl(data / "releases" / "nes.jsonl")}
        jp = rels[f"ni:{util.slug(NES)}:0002"]
        self.assertEqual(jp["game"], "nes:alpha-quest")
        self.assertEqual(jp["languages"], ["Ja"])
        # No-Intro's unchecked En against the name's En,Fr: a conflict, No-Intro wins for now.
        beta = rels[f"ni:{util.slug(NES)}:0003"]
        self.assertEqual(beta["languages"], ["En"])
        conflicts = {c["id"]: c for c in util.read_jsonl(data / "conflicts" / "nes.jsonl")}
        cid = f"languages:{beta['id']}"
        self.assertEqual(conflicts[cid]["status"], "open")
        # The Japanese disc word is not a language: no conflict for it.
        self.assertNotIn(f"languages:ni:{util.slug(NES)}:0004", conflicts)
        # Redump: the clone list groups both discs; Redump's database outranks the name.
        ps = {r["id"]: r for r in util.read_jsonl(data / "releases" / "ps1.jsonl")}
        self.assertEqual(ps["rd:11"]["game"], ps["rd:12"]["game"])
        self.assertEqual(ps["rd:12"]["languages"], ["En", "Fr"])
        self.assertEqual(summary["releases"], 6)

        # A checked decision outranks every source and closes the conflict.
        Path(os.environ["GAMEATLAS_DECISIONS"], "languages.jsonl").write_text(json.dumps(
            {"conflict": cid, "value": ["En", "Fr"], "evidence": "title screen offers both", "checked": "2026-01-01"}) + "\n")
        build.run(use_wikidata=False)
        rels = {r["id"]: r for r in util.read_jsonl(data / "releases" / "nes.jsonl")}
        self.assertEqual(rels[beta["id"]]["languages"], ["En", "Fr"])
        self.assertEqual(rels[beta["id"]]["languages_from"], "decision")
        conflicts = {c["id"]: c for c in util.read_jsonl(data / "conflicts" / "nes.jsonl")}
        self.assertEqual(conflicts[cid]["status"], "decided")

    def test_sqlite_finds_a_release_by_hash(self):
        self._sources()
        build.run(use_wikidata=False)
        out = self.tmp / "atlas.sqlite"
        sqlite_out.write(out)
        db = sqlite3.connect(out)
        row = db.execute("SELECT r.name, g.title FROM files f JOIN releases r ON r.id = f.release "
                         "JOIN games g ON g.id = r.game WHERE f.sha1 = ?", (h(2, 40),)).fetchone()
        self.assertEqual(row, ("Alpha Quest (Japan)", "Alpha Quest"))


class Links(unittest.TestCase):
    def test_wikidata_links_by_id_title_and_conflict(self):
        games = {"nes": [
            {"id": "nes:alpha", "title": "Alpha", "titles": ["Alpha"], "wikidata_claims": [], "redump_ids": []},
            {"id": "nes:beta", "title": "Beta", "titles": ["Beta"], "wikidata_claims": ["Q2"], "redump_ids": []},
            {"id": "nes:gamma", "title": "Gamma", "titles": ["Gamma"], "wikidata_claims": [], "redump_ids": []},
        ]}
        items = {
            "Q1": {"id": "Q1", "label": "Alpha", "aliases": [], "platforms": ["Q172742"]},
            "Q2": {"id": "Q2", "label": "Beta", "aliases": [], "platforms": ["Q172742"]},
            "Q3": {"id": "Q3", "label": "Gamma", "aliases": [], "platforms": ["Q172742"]},
            "Q4": {"id": "Q4", "label": "Gamma", "aliases": [], "platforms": ["Q172742"]},
        }
        conflicts = []
        works = build.link_works({}, games, items, {"nes": set(items)}, conflicts, {})
        g = {x["id"]: x for x in games["nes"]}
        self.assertEqual((g["nes:alpha"]["wikidata"], g["nes:alpha"]["link"]), ("Q1", "title"))
        self.assertEqual((g["nes:beta"]["wikidata"], g["nes:beta"]["link"]), ("Q2", "id"))
        self.assertIsNone(g["nes:gamma"]["wikidata"])
        self.assertEqual([c["id"] for c in conflicts], ["link:nes:gamma"])
        self.assertIn("Q1", works)


if __name__ == "__main__":
    unittest.main()
