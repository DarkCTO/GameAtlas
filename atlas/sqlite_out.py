"""Pack data/ into one SQLite file, for lookups by hash, title, platform or work."""

import json
import os
import sqlite3
from pathlib import Path

from . import util

SCHEMA = """
CREATE TABLE platforms (id TEXT PRIMARY KEY, kind TEXT, name TEXT, maker TEXT,
  wikidata TEXT, releases INTEGER, games INTEGER, data TEXT);
CREATE TABLE works (id TEXT PRIMARY KEY, title TEXT, title_ja TEXT, wikidata TEXT, date TEXT,
  igdb TEXT, mobygames TEXT, retroachievements TEXT, screenscraper TEXT, data TEXT);
CREATE TABLE games (id TEXT PRIMARY KEY, platform TEXT, work TEXT, title TEXT, title_local TEXT,
  year TEXT, developer TEXT, publisher TEXT, wikidata TEXT, link TEXT, data TEXT);
CREATE TABLE releases (id TEXT PRIMARY KEY, platform TEXT, game TEXT, source TEXT, system TEXT,
  name TEXT, title TEXT, title_local TEXT, regions TEXT, languages TEXT, languages_from TEXT,
  status TEXT, parent TEXT, data TEXT);
CREATE TABLE files (release TEXT, name TEXT, size INTEGER, crc32 TEXT, md5 TEXT, sha1 TEXT, sha256 TEXT);
CREATE TABLE conflicts (id TEXT PRIMARY KEY, kind TEXT, platform TEXT, status TEXT, summary TEXT, data TEXT);
CREATE INDEX files_crc ON files(crc32);
CREATE INDEX files_md5 ON files(md5);
CREATE INDEX files_sha1 ON files(sha1);
CREATE INDEX files_sha256 ON files(sha256);
CREATE INDEX releases_game ON releases(game);
CREATE INDEX releases_name ON releases(name);
CREATE INDEX games_platform ON games(platform);
CREATE INDEX games_work ON games(work);
CREATE INDEX games_title ON games(title COLLATE NOCASE);
"""


def _jsonl_files(root):
    root = Path(root)
    return sorted(root.rglob("*.jsonl")) if root.is_dir() else []


def write(path, data=None):
    data = Path(data or util.data_dir())
    path = Path(path)
    tmp = path.with_suffix(".tmp")
    if tmp.exists():
        tmp.unlink()
    db = sqlite3.connect(tmp)
    db.executescript(SCHEMA)
    for p in json.loads((data / "platforms.json").read_text(encoding="utf-8")):
        db.execute("INSERT INTO platforms VALUES (?,?,?,?,?,?,?,?)",
                   (p["id"], p["kind"], p["name"], p.get("maker"), " ".join(p.get("wikidata", [])),
                    p.get("releases", 0), p.get("games", 0), json.dumps(p, ensure_ascii=False)))
    for w in util.read_jsonl(data / "works.jsonl"):
        db.execute("INSERT INTO works VALUES (?,?,?,?,?,?,?,?,?,?)",
                   (w["id"], w.get("title"), w.get("title_ja"), w.get("wikidata"), w.get("date"),
                    w.get("igdb"), w.get("mobygames"), w.get("retroachievements"), w.get("screenscraper"),
                    json.dumps(w, ensure_ascii=False)))
    for f in _jsonl_files(data / "games"):
        for g in util.read_jsonl(f):
            db.execute("INSERT INTO games VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                       (g["id"], g["platform"], g.get("work"), g.get("title"), g.get("title_local"),
                        g.get("year"), g.get("developer"), g.get("publisher"), g.get("wikidata"),
                        g.get("link"), json.dumps(g, ensure_ascii=False)))
    for f in _jsonl_files(data / "releases"):
        for r in util.read_jsonl(f):
            files = r.get("files", [])
            db.execute("INSERT INTO releases VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                       (r["id"], r["game"].split(":", 1)[0], r["game"], r["source"], r["system"], r["name"],
                        r.get("title"), r.get("title_local"), ",".join(r.get("regions", [])),
                        ",".join(r.get("languages", [])), r.get("languages_from"), ",".join(r.get("status", [])),
                        r.get("parent"), json.dumps({k: v for k, v in r.items() if k != "files"}, ensure_ascii=False)))
            db.executemany("INSERT INTO files VALUES (?,?,?,?,?,?,?)",
                           [(r["id"], x.get("name") or x.get("ext"), x.get("size"), x.get("crc32"), x.get("md5"),
                             x.get("sha1"), x.get("sha256")) for x in files])
    for f in _jsonl_files(data / "conflicts"):
        for c in util.read_jsonl(f):
            db.execute("INSERT INTO conflicts VALUES (?,?,?,?,?,?)",
                       (c["id"], c["kind"], c["platform"], c["status"], c["summary"], json.dumps(c, ensure_ascii=False)))
    db.commit()
    db.execute("VACUUM")
    db.close()
    os.replace(tmp, path)
    util.log(f"wrote {path} ({path.stat().st_size // 1048576} MiB)")
