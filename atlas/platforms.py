"""Platforms: curated/platforms.tsv maps every source's system names to one id."""

import re

from . import util

PREFIXES = ("Non-Redump - ", "Source Code - ", "Unofficial - ")


def load(path=None):
    path = path or util.REPO / "curated" / "platforms.tsv"
    platforms, by_name = {}, {}
    with open(path, encoding="utf-8") as fh:
        for n, line in enumerate(fh, 1):
            if not line.strip() or line.startswith("#"):
                continue
            cols = line.rstrip("\n").split("\t")
            if len(cols) != 6:
                raise ValueError(f"{path}:{n}: expected 6 tab-separated columns, got {len(cols)}")
            pid, kind, name, maker, qids, names = cols
            if pid in platforms:
                raise ValueError(f"{path}:{n}: duplicate platform id {pid}")
            platforms[pid] = {"id": pid, "kind": kind, "name": name, "maker": maker,
                              "wikidata": qids.split(), "source_names": names.split("|")}
            for sn in names.split("|"):
                if sn in by_name:
                    raise ValueError(f"{path}:{n}: {sn!r} already maps to {by_name[sn]}")
                by_name[sn] = pid
    return platforms, by_name


def split_system(system):
    """'Unofficial - Sony - PlayStation Portable (PSN) (Decrypted)' ->
    ('Unofficial', 'Sony - PlayStation Portable', ['PSN', 'Decrypted'])."""
    prefix = None
    for p in PREFIXES:
        if system.startswith(p):
            prefix, system = p[:-3], system[len(p):]
            break
    quals = []
    while True:
        m = re.search(r"\s*\(([^()]*)\)$", system)
        if not m:
            break
        quals.insert(0, m.group(1))
        system = system[: m.start()]
    return prefix, system, quals


def resolve(by_name, system):
    """The platform id and the qualifiers of a source system name, or None."""
    _, base, quals = split_system(system)
    pid = by_name.get(base)
    return (pid, quals) if pid else (None, quals)
