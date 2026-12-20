"""Shared helpers: cache directory, HTTP, JSON Lines, slugs."""

import gzip
import http.cookiejar
import json
import os
import re
import sys
import time
import unicodedata
import urllib.parse
import urllib.request
from pathlib import Path

USER_AGENT = "GameAtlas/0.1 (+https://github.com/DarkCTO/GameAtlas)"
REPO = Path(__file__).resolve().parent.parent


def cache_dir(*parts):
    """Where downloads live: $GAMEATLAS_CACHE, else $XDG_CACHE_HOME/gameatlas."""
    base = os.environ.get("GAMEATLAS_CACHE")
    if not base:
        xdg = os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache")
        base = os.path.join(xdg, "gameatlas")
    path = Path(base, *parts)
    path.mkdir(parents=True, exist_ok=True)
    return path


def data_dir(*parts):
    """Where the build writes: $GAMEATLAS_DATA, else the repository's data/."""
    base = os.environ.get("GAMEATLAS_DATA") or str(REPO / "data")
    return Path(base, *parts)


def log(*args):
    print(*args, file=sys.stderr, flush=True)


class Http:
    """A small client with a cookie jar, retries and a polite pause."""

    def __init__(self, pause=1.0):
        self.jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self.jar))
        self.pause = pause
        self._last = 0.0

    def request(self, url, data=None, headers=None, timeout=300, tries=3):
        if not url.startswith(("https://", "http://127.0.0.1", "file://")):
            raise ValueError(f"refusing a non-HTTPS address: {url}")
        body = urllib.parse.urlencode(data).encode() if isinstance(data, dict) else data
        hdrs = {"User-Agent": USER_AGENT, "Accept-Encoding": "gzip"}
        hdrs.update(headers or {})
        for attempt in range(tries):
            wait = self.pause - (time.monotonic() - self._last)
            if wait > 0:
                time.sleep(wait)
            try:
                req = urllib.request.Request(url, data=body, headers=hdrs)
                with self.opener.open(req, timeout=timeout) as resp:
                    raw = resp.read()
                    if resp.headers.get("Content-Encoding") == "gzip":
                        raw = gzip.decompress(raw)
                    self._last = time.monotonic()
                    return raw, resp.headers
            except Exception as exc:  # network errors and 5xx: retry
                self._last = time.monotonic()
                code = getattr(exc, "code", None)
                if code is not None and 400 <= code < 500 and code != 429:
                    raise
                if attempt == tries - 1:
                    raise
                log(f"  retrying {url} after {exc}")
                time.sleep(5 * (attempt + 1))
        raise RuntimeError("unreachable")

    def get(self, url, **kw):
        return self.request(url, **kw)[0]


def write_jsonl(path, records, key="id"):
    """Write records sorted by key, one compact JSON object per line, so diffs stay small."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
        for rec in sorted(records, key=lambda r: natural_key(r[key])):
            fh.write(json.dumps(prune(rec), ensure_ascii=False, sort_keys=True, separators=(",", ":")))
            fh.write("\n")
    os.replace(tmp, path)


def read_jsonl(path):
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            if line.strip():
                yield json.loads(line)


def write_json(path, obj):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(obj, fh, ensure_ascii=False, sort_keys=True, indent=1)
        fh.write("\n")
    os.replace(tmp, path)


def prune(obj):
    """Drop empty values so records only carry what a source said."""
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            v = prune(v)
            if v is None or v is False or v == "" or v == [] or v == {}:
                continue
            out[k] = v
        return out
    if isinstance(obj, list):
        return [prune(v) for v in obj]
    return obj


def natural_key(text):
    return [int(p) if p.isdigit() else p for p in re.split(r"(\d+)", str(text))]


def slug(text):
    """ASCII, lowercase, dash-separated; falls back to a hex form for scripts with no ASCII."""
    norm = unicodedata.normalize("NFKD", text)
    ascii_ = norm.encode("ascii", "ignore").decode()
    out = re.sub(r"[^a-z0-9]+", "-", ascii_.lower()).strip("-")
    if not out:
        out = "u" + text.encode("utf-8").hex()[:24]
    return out
