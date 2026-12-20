"""No-Intro: the daily DB export from DAT-o-MATIC.

DAT-o-MATIC asks every visitor to accept its terms
(https://datomatic.no-intro.org/terms.html); the owner of this repository has.
Its Data Usage License lets anyone reuse the data for any lawful purpose.

What we keep: each entry's archive facts (names, regions, languages, flags,
parent), its dumps' files and hashes, serials, dump dates. What we leave out:
dumper names and links (personal), and scene release records.
"""

import html
import json
import re
import xml.etree.ElementTree as ET
import zipfile

from . import util

SITE = "https://datomatic.no-intro.org/index.php"
# The download page of any one system serves the daily pack of all of them.
DAILY = SITE + "?page=download&op=daily&s=64"
SETS = {"1": "No-Intro", "2": "Source Code", "3": "Unofficial", "4": "Non-Redump", "5": "Non-Game"}
BAD_XML_CHARS = re.compile(rb"[\x00-\x08\x0b\x0c\x0e-\x1f]")
CSRF = re.compile(r'name="csrf_token" value="([0-9a-f]+)"')


def _csrf(page):
    m = CSRF.search(page)
    if not m:
        raise RuntimeError("DAT-o-MATIC changed: no csrf_token on the page")
    return m.group(1)


def fetch(http=None, site=SITE):
    """Download today's DB export of all sets. Returns the zip's path."""
    http = http or util.Http(pause=2.0)
    daily = site + "?page=download&op=daily&s=64"
    page = http.get(daily).decode("utf-8", "replace")
    if 'name="terms_accept"' in page:
        page = http.get(daily, data={"csrf_token": _csrf(page), "terms_accept": "I accept"}).decode("utf-8", "replace")
    form = {"csrf_token": _csrf(page), "dat_type": "db", "include_standard": "Ok",
            "include_aftermarket": "Ok", "download_request": "Request"}
    form.update({f"set[{k}]": "Ok" for k in SETS})
    raw, headers = http.request(daily, data=form)
    page = raw.decode("utf-8", "replace")
    m = re.search(r"page=manager&(?:amp;)?download=(\d+)", page) or re.search(r"download=(\d+)", headers.get("Location", "") or "")
    manager = f"{site}?page=manager&download={m.group(1)}" if m else None
    if not manager:
        raise RuntimeError("DAT-o-MATIC changed: no prepared download after the request")
    raw, headers = http.request(manager, data={"csrf_token": _csrf(page), "download_file": "Download!!"}, timeout=1800)
    disp = headers.get("Content-Disposition", "")
    if not raw.startswith(b"PK"):
        raise RuntimeError("DAT-o-MATIC sent something other than a zip")
    name = re.search(r'filename="([^"]+)"', disp)
    dest = util.cache_dir("nointro") / "daily-db.zip"
    dest.write_bytes(raw)
    (dest.parent / "daily-db.name").write_text(name.group(1) if name else "", encoding="utf-8")
    util.log(f"No-Intro: {len(raw) // 1048576} MiB, {name.group(1) if name else 'unnamed'}")
    return dest


FILE_RE = re.compile(r"^(?P<set>[^/]+)/(?P<system>.+) \(DB Export\) \((?P<version>[0-9-]+)\)\.xml$")
DROP_DETAILS = {"dumper", "link1", "link2", "link3", "nfoname", "nfo_size", "nfo_crc32",
                "dirname", "archivename", "group", "id"}
FILE_KEYS = ("size", "crc32", "md5", "sha1", "sha256")


def _int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _details(text):
    if not text:
        return {}
    try:
        data = json.loads(html.unescape(text))
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def systems(zip_path):
    """(set, system, version, member) for every DAT in the pack."""
    with zipfile.ZipFile(zip_path) as zf:
        for member in sorted(zf.namelist()):
            m = FILE_RE.match(member)
            if m:
                yield m.group("set"), m.group("system"), m.group("version"), member


def read_system(zip_path, member):
    """Yield one record per No-Intro entry of a DAT in the pack."""
    # The export holds two top-level elements (<header> and <datafile>), so it
    # is fed to the parser inside a root of our own.
    parser = ET.XMLPullParser(events=("end",))
    parser.feed(b"<export>")
    with zipfile.ZipFile(zip_path) as zf, zf.open(member) as fh:
        first = True
        while chunk := fh.read(1 << 20):
            if first:
                chunk = re.sub(rb"^\s*<\?xml[^>]*\?>", b"", chunk)
                first = False
            parser.feed(BAD_XML_CHARS.sub(b"", chunk))
            yield from _games(parser)
    parser.feed(b"</export>")
    yield from _games(parser)
    parser.close()


def _games(parser):
    for _, el in parser.read_events():
        if el.tag == "game":
            yield _entry(el)
            el.clear()


def _entry(game):
    arch = game.find("archive")
    a = dict(arch.attrib) if arch is not None else {}
    det = _details(a.pop("details", None))
    rec = {
        "number": a.get("number"),
        "name": game.get("name"),
        "title": a.get("name"),
        "title_alt": a.get("name_alt"),
        "names": a.get("names"),
        "region": a.get("region"),
        "regions_1g1r": [r.strip() for r in a.get("regions_1g1r", "").split(",") if r.strip()],
        "languages": [x.strip() for x in a.get("languages", "").split(",") if x.strip()],
        "langchecked": a.get("langchecked") == "yes",
        "parent": None if a.get("clone") in (None, "", "P") else a.get("clone"),
        "categories": [c.strip() for c in a.get("categories", "").split(",") if c.strip()],
        "devstatus": a.get("devstatus"),
        "version": " ".join(v for v in (a.get("version1"), a.get("version2")) if v),
        "special": " ".join(v for v in (a.get("special1"), a.get("special2")) if v),
        "additional": a.get("additional"),
        "licensed": _int(a.get("licensed")),
        "aftermarket": a.get("aftermarket") == "1",
        "physical": _int(a.get("physical")),
        "complete": _int(a.get("complete")),
        "bios": a.get("bios") == "1",
        "adult": a.get("adult") == "1",
        "note": a.get("sticky_note"),
        "gameid": [g for g in (a.get("gameid1"), a.get("gameid2")) if g],
        "developer": det.get("Developer"),
        "publisher": det.get("Publisher") or det.get("publisher"),
        "year": det.get("Year") or det.get("Release Date") or det.get("Release date") or det.get("year"),
        "genre": det.get("genre"),
        "wikidata": det.get("Wikidata ID"),
        "dumps": [],
    }
    seen = {}
    for src in game.findall("source"):
        d = src.find("details")
        info = {k: v for k, v in (d.attrib.items() if d is not None else []) if k not in DROP_DETAILS}
        ser = src.find("serials")
        files = []
        for f in src.findall("file"):
            fid = f.get("id")
            entry = {"ext": f.get("extension"), "format": f.get("format"), "bad": f.get("bad") == "1",
                     "mia": f.get("mia") == "1", "serial": f.get("serial"), "header": f.get("header")}
            for k in FILE_KEYS:
                entry[k] = _int(f.get(k)) if k == "size" else f.get(k)
            seen.setdefault(fid, entry)
            files.append(fid)
        rec["dumps"].append({
            "section": info.get("section"), "dumped": info.get("d_date"), "released": info.get("r_date"),
            "region": info.get("region"), "origin": info.get("origin"), "project": info.get("project"),
            "tool": info.get("tool"), "format": info.get("originalformat"),
            "serials": dict(ser.attrib) if ser is not None else {}, "files": files,
        })
    rec["files"] = seen
    return rec
