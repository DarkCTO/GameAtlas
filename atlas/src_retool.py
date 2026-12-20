"""Retool's clone lists and metadata, plus RetroAchievements and MIA lists.

Retool is no longer maintained; its data lives on in forks. The default is
alucryd/oxyromon-metadata, which keeps Retool's layout, regenerates the Redump
metadata from Redump's database and adds per-release annotations verified in
the game. BSD-3-Clause; see NOTICE.
"""

import json
import os
import subprocess
from pathlib import Path

from . import util

REPO_URL = os.environ.get("GAMEATLAS_RETOOL_REPO", "https://github.com/alucryd/oxyromon-metadata.git")


def fetch():
    dest = util.cache_dir() / "retool-data"
    if (dest / ".git").is_dir():
        subprocess.run(["git", "-C", str(dest), "fetch", "-q", "--depth", "1", "origin"], check=True)
        subprocess.run(["git", "-C", str(dest), "reset", "-q", "--hard", "FETCH_HEAD"], check=True)
    else:
        subprocess.run(["git", "clone", "-q", "--depth", "1", REPO_URL, str(dest)], check=True)
    rev = subprocess.run(["git", "-C", str(dest), "rev-parse", "HEAD"], check=True,
                         capture_output=True, text=True).stdout.strip()
    util.log(f"Retool data: {REPO_URL} at {rev[:12]}")
    return dest, rev


class RetoolData:
    """Lazy per-file access to a checkout of the data repository."""

    def __init__(self, root):
        self.root = Path(root)
        self._cache = {}

    def _load(self, sub, stem):
        key = (sub, stem)
        if key not in self._cache:
            path = self.root / sub / f"{stem}.json"
            try:
                self._cache[key] = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                self._cache[key] = None
        return self._cache[key]

    def clonelist(self, stem):
        data = self._load("clonelists", stem) or {}
        return data.get("variants", [])

    def metadata(self, stem):
        return self._load("metadata", stem) or {}

    def annotations(self, stem):
        data = self._load("annotations", stem) or {}
        return data.get("releases", [])

    def mias(self, stem):
        data = self._load("mias", stem) or {}
        return {(m.get("crc") or "").lower() for m in data.get("mias", [])}

    def retroachievements(self, system):
        data = self._load("retroachievements", system) or {}
        out = set()
        for e in data.get("retroachievements", []):
            for k in ("sha1", "md5"):
                if e.get(k):
                    out.add(e[k].lower())
        return out
