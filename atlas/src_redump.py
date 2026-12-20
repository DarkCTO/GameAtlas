"""Redump: the per-system DATs from redump.info (the site moved there from
redump.org). Redump calls its metadata public domain (https://redump.info/about)."""

import io
import re
import xml.etree.ElementTree as ET
import zipfile

from . import util

SITE = "https://redump.info"
LINK = re.compile(r'href="/datfile/([A-Za-z0-9_-]+)/?"')


def list_codes(http, site=SITE):
    page = http.get(site + "/downloads").decode("utf-8", "replace")
    codes = sorted(set(LINK.findall(page)))
    if not codes:
        raise RuntimeError("redump.info changed: no DAT links on /downloads")
    return codes


def fetch(http=None, site=SITE, only=None):
    """Download every system's DAT zip into the cache. Returns the paths."""
    http = http or util.Http(pause=2.0)
    out = []
    for code in list_codes(http, site):
        if only and code not in only:
            continue
        raw, headers = http.request(f"{site}/datfile/{code}/", timeout=900)
        if not raw.startswith(b"PK"):
            util.log(f"  Redump {code}: not a zip, skipped")
            continue
        dest = util.cache_dir("redump") / f"{code}.zip"
        dest.write_bytes(raw)
        out.append(dest)
        util.log(f"  Redump {code}: {len(raw) // 1024} KiB")
    return out


def read_zip(path):
    """(system name, version, iterator of entries) for one cached DAT zip."""
    with zipfile.ZipFile(path) as zf:
        member = next(n for n in zf.namelist() if n.lower().endswith(".dat"))
        data = zf.read(member)
    root = ET.parse(io.BytesIO(data)).getroot()
    head = root.find("header")
    system = head.findtext("name")
    version = head.findtext("version")
    entries = []
    for game in root.findall("game"):
        files = []
        for rom in game.findall("rom"):
            files.append({"name": rom.get("name"), "size": int(rom.get("size") or 0),
                          "crc32": rom.get("crc"), "md5": rom.get("md5"), "sha1": rom.get("sha1"),
                          "sha256": rom.get("sha256")})
        entries.append({
            "id": game.get("id"),
            "name": game.get("name"),
            "description": game.findtext("description"),
            "categories": [c.text for c in game.findall("category") if c.text],
            "serial": game.findtext("serial"),
            "version": game.findtext("version"),
            "parent": game.get("cloneof"),
            "files": files,
        })
    return system, version, entries
