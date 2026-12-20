"""Build data/ from the cached sources.

Layers, as IGDB has them:
  platforms   curated/platforms.tsv, with the source systems feeding each one
  releases    one per dump-level product (a No-Intro entry, a Redump disc)
  games       a platform's releases of one title (clones, revisions, regions)
  works       games across platforms (one Wikidata item, or the game alone)

Every aggregated field keeps the claims of each source. When sources
disagree the build writes a conflict; a reviewer checks it and records a
decision in decisions/, which then outranks every source.
"""

import collections
import json
import os
import re
import time
from pathlib import Path

from . import names, platforms as plat, util
from . import src_nointro, src_redump, src_retool, src_wikidata

# Who wins a field when sources disagree, strongest first.
LANG_RANK = ["decision", "annotation", "no-intro-checked", "no-intro", "redump-db", "name", "region"]


# ---------------------------------------------------------------- decisions

def load_decisions(root=None):
    """conflict id -> decision; decisions/*.jsonl, one object per line."""
    root = Path(root or os.environ.get("GAMEATLAS_DECISIONS") or util.REPO / "decisions")
    out = {}
    for path in sorted(root.glob("*.jsonl")):
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if not line.strip():
                continue
            d = json.loads(line)
            for key in ("conflict", "value", "evidence", "checked"):
                if key not in d:
                    raise ValueError(f"{path}:{n}: a decision needs {key!r}")
            out[d["conflict"]] = d
    return out


# ---------------------------------------------------------------- retool clone lists

class CloneList:
    """Retool's clone list for one DAT: maps release names to groups."""

    def __init__(self, variants):
        self.short, self.full, self.free, self.regex = {}, {}, {}, []
        for v in variants:
            group = v.get("group")
            for t in v.get("titles", []):
                term = t.get("searchTerm")
                if not term or not group:
                    continue
                kind = t.get("nameType", "short")
                entry = (group, t)
                if kind == "full":
                    self.full[term] = entry
                elif kind == "regionFree":
                    self.free[term.lower()] = entry
                elif kind == "regex":
                    try:
                        self.regex.append((re.compile(term), entry))
                    except re.error:
                        pass
                else:
                    self.short.setdefault(term.lower(), entry)

    def match(self, name, regions):
        hit = (self.full.get(name) or self.free.get(names.region_free_name(name).lower())
               or self.short.get(names.short_name(name)))
        if not hit:
            for pat, entry in self.regex:
                if pat.search(name):
                    hit = entry
                    break
        if not hit:
            return None
        group, title = hit
        for f in title.get("filters", []) or []:
            cond = (f.get("conditions") or {}).get("matchRegions")
            if cond and set(cond) & set(regions):
                group = (f.get("results") or {}).get("group", group)
        return group


# ---------------------------------------------------------------- releases

def lang_set(values):
    """Language codes compared loosely: Zh-Hant and Zh agree, so do En-GB and En."""
    return frozenset(v.split("-")[0] for v in values)


def resolve_languages(claims):
    """The strongest claim's value, and whether the explicit claims disagree."""
    explicit = [c for c in claims if c["from"] != "region" and c["value"]]
    chosen = None
    for rank in LANG_RANK:
        for c in claims:
            if c["from"] == rank and c["value"]:
                chosen = c
                break
        if chosen:
            break
    disagree = len({lang_set(c["value"]) for c in explicit}) > 1
    return (chosen["value"] if chosen else []), (chosen["from"] if chosen else None), disagree


def status_of(parsed, devstatus, categories):
    st = set(parsed["status"])
    ds = (devstatus or "").lower()
    for word, kind in (("beta", "beta"), ("proto", "proto"), ("alpha", "alpha"), ("demo", "demo"),
                       ("trial", "demo"), ("sample", "demo"), ("promo", "promo"), ("pirate", "pirate")):
        if word in ds:
            st.add(kind)
    if "Preproduction" in categories and not st & {"beta", "proto", "alpha"}:
        st.add("preproduction")
    return sorted(st)


def nointro_releases(zip_path, by_name, retool):
    """Yield (platform id, release) for every entry of the No-Intro pack."""
    for set_name, system, version, member in src_nointro.systems(zip_path):
        pid, quals = plat.resolve(by_name, system)
        if not pid:
            raise ValueError(f"No platform for No-Intro system {system!r}: add it to curated/platforms.tsv")
        stem = f"{system} (No-Intro)"
        clones = CloneList(retool.clonelist(stem)) if retool else None
        annotations = _annotations(retool, stem)
        ra = retool.retroachievements(system) if retool else set()
        mias = retool.mias(stem) if retool else set()
        sys_slug = util.slug(system)
        for e in src_nointro.read_system(zip_path, member):
            name = e["name"]
            parsed = names.parse(name)
            files = [dict(f, id=fid) for fid, f in e["files"].items()]
            claims = []
            if e["languages"]:
                claims.append({"from": "no-intro-checked" if e["langchecked"] else "no-intro", "value": e["languages"]})
            if parsed["languages"]:
                claims.append({"from": "name", "value": parsed["languages"]})
            implied = names.implied_languages(parsed["regions"])
            if implied:
                claims.append({"from": "region", "value": implied})
            ann = _annotation_for(annotations, files)
            if ann and ann.get("languages"):
                claims.append({"from": "annotation", "value": ann["languages"], "note": ann.get("source")})
            rid = f"ni:{sys_slug}:{e['number']}"
            yield pid, {
                "id": rid,
                "source": "no-intro",
                "set": set_name,
                "system": system,
                "system_version": version,
                "distribution": quals,
                "number": e["number"],
                "name": name,
                "title": e["title"] or parsed["title"],
                "title_local": e["title_alt"],
                "regions": [r.strip() for r in (e["region"] or "").split(",") if r.strip()] or parsed["regions"],
                "regions_1g1r": e["regions_1g1r"],
                "claims": {"languages": claims},
                "parent": f"ni:{sys_slug}:{e['parent']}" if e["parent"] else None,
                "categories": e["categories"],
                "status": status_of(parsed, e["devstatus"], e["categories"]),
                "version": e["version"] or " ".join(parsed["versions"]),
                "special": e["special"],
                "licensed": e["licensed"],
                "aftermarket": e["aftermarket"],
                "physical": e["physical"],
                "bios": e["bios"],
                "adult": e["adult"],
                "developer": e["developer"],
                "publisher": e["publisher"],
                "year": e["year"],
                "wikidata": e["wikidata"],
                "note": e["note"],
                "dumps": e["dumps"],
                "files": [_file(f) for f in files],
                "retool_group": clones.match(name, parsed["regions"]) if clones else None,
                "retroachievements": any((f.get("sha1") or "") in ra or (f.get("md5") or "") in ra for f in files),
                "mia": any(f.get("mia") for f in files) or any((f.get("crc32") or "") in mias for f in files),
            }


def _file(f):
    return {k: f.get(k) for k in ("id", "ext", "size", "crc32", "md5", "sha1", "sha256", "format", "header", "serial", "bad")}


def _annotations(retool, stem):
    if not retool:
        return {}
    out = {}
    for rel in retool.annotations(stem):
        key = frozenset(s.lower() for s in rel.get("sha1", []))
        if key:
            out[key] = rel
    return out


def _annotation_for(annotations, files):
    if not annotations:
        return None
    have = {(f.get("sha1") or "").lower() for f in files}
    for key, rel in annotations.items():
        if key <= have:
            return rel
    return None


def redump_releases(paths, by_name, retool):
    for path in sorted(paths):
        system, version, entries = src_redump.read_zip(path)
        pid, quals = plat.resolve(by_name, system)
        if not pid:
            raise ValueError(f"No platform for Redump system {system!r}: add it to curated/platforms.tsv")
        stem = f"{system} (Redump)"
        clones = CloneList(retool.clonelist(stem)) if retool else None
        meta = retool.metadata(stem) if retool else {}
        annotations = _annotations(retool, stem)
        ra = retool.retroachievements(system) if retool else set()
        mias = retool.mias(stem) if retool else set()
        for e in entries:
            name = e["name"]
            parsed = names.parse(name)
            m = meta.get(name, {})
            claims = []
            if m.get("languages"):
                claims.append({"from": "redump-db", "value": m["languages"]})
            if parsed["languages"]:
                claims.append({"from": "name", "value": parsed["languages"]})
            implied = names.implied_languages(parsed["regions"])
            if implied:
                claims.append({"from": "region", "value": implied})
            ann = _annotation_for(annotations, e["files"])
            if ann and ann.get("languages"):
                claims.append({"from": "annotation", "value": ann["languages"], "note": ann.get("source")})
            yield pid, {
                "id": f"rd:{e['id']}",
                "source": "redump",
                "set": "Redump",
                "system": system,
                "system_version": version,
                "distribution": quals,
                "number": e["id"],
                "name": name,
                "title": parsed["title"],
                "title_local": m.get("localName"),
                "regions": parsed["regions"],
                "claims": {"languages": claims},
                "parent": f"rd:{e['parent']}" if e.get("parent") else None,
                "categories": e["categories"],
                "status": status_of(parsed, None, e["categories"]),
                "version": e.get("version") or " ".join(parsed["versions"]),
                "serials": e.get("serial"),
                "disc": parsed["disc"],
                "files": e["files"],
                "retool_group": clones.match(name, parsed["regions"]) if clones else None,
                "retroachievements": any((f.get("sha1") or "") in ra or (f.get("md5") or "") in ra for f in e["files"]),
                "mia": any((f.get("crc32") or "") in mias for f in e["files"]),
            }


# ---------------------------------------------------------------- games

def build_games(pid, releases, conflicts, decisions):
    """Group a platform's releases into games and report where the
    grouping sources disagree."""
    by_id = {r["id"]: r for r in releases}
    groups = collections.defaultdict(list)
    for r in releases:
        if r["source"] == "no-intro":
            root = r["parent"] if r["parent"] in by_id else r["id"]
            key = ("ni", r["system"], root)
        else:
            key = ("rg", r["system"], (r["retool_group"] or names.group_name(r["name"])).lower())
        groups[key].append(r)

    # Decisions can move a release to another game: value = the release id
    # whose game it joins, or null to make it its own game.
    for r in releases:
        d = decisions.get(f"grouping:{r['id']}")
        if d is None:
            continue
        for k, members in list(groups.items()):
            if r in members:
                members.remove(r)
        target = d["value"]
        if target and target in by_id:
            for k, members in groups.items():
                if by_id[target] in members:
                    members.append(r)
                    break
        else:
            groups[("decision", r["system"], r["id"])].append(r)
    groups = {k: v for k, v in groups.items() if v}

    # Disagreement 1: No-Intro keeps apart what Retool's clone list joins.
    by_retool = collections.defaultdict(set)
    for key, members in groups.items():
        for r in members:
            if r["source"] == "no-intro" and r.get("retool_group"):
                by_retool[(r["system"], r["retool_group"])].add(key)
    for (system, rg), keys in by_retool.items():
        if len(keys) > 1:
            parents = sorted(k[2] for k in keys)
            cid = f"grouping-merge:{parents[0]}"
            conflicts.append({
                "id": cid, "kind": "grouping-merge", "platform": pid, "subject": parents,
                "summary": f"Retool's clone list puts {len(keys)} No-Intro parents in one group {rg!r}",
                "claims": [{"from": "retool-clonelist", "value": rg},
                           {"from": "no-intro", "value": [by_id[p]["name"] if p in by_id else p for p in parents]}],
                "status": "decided" if cid in decisions else "open",
            })

    # A decided grouping-merge: "merge" joins the parents' games into the
    # first parent's, "separate" keeps No-Intro's split.
    for (system, rg), keys in by_retool.items():
        if len(keys) < 2:
            continue
        parents = sorted(k[2] for k in keys)
        d = decisions.get(f"grouping-merge:{parents[0]}")
        if d and d["value"] == "merge":
            keys = sorted(keys, key=lambda k: k[2])
            target = groups.setdefault(keys[0], [])
            for k in keys[1:]:
                target.extend(groups.pop(k, []))

    games = []
    used = collections.Counter()
    for key, members in sorted(groups.items(), key=lambda kv: util.natural_key(kv[0][2])):
        lead = _lead(members, by_id, key)
        base = util.slug(lead.get("retool_group") if key[0] == "rg" and lead.get("retool_group") else lead["title"])
        used[base] += 1
        gid = f"{pid}:{base}" if used[base] == 1 else f"{pid}:{base}-{used[base]}"
        langs = set()
        for r in members:
            r["game"] = gid
            langs.update(r.get("languages") or [])
        years = sorted(y for y in (_year(r.get("year")) for r in members) if y)
        games.append({
            "id": gid,
            "platform": pid,
            "title": lead.get("retool_group") if key[0] == "rg" and lead.get("retool_group") else lead["title"],
            "title_local": next((r["title_local"] for r in members if r.get("title_local")), None),
            "lead": lead["id"],
            "releases": sorted(r["id"] for r in members),
            "regions": sorted({x for r in members for x in r.get("regions", [])}),
            "languages": sorted(langs),
            "categories": sorted({x for r in members for x in r.get("categories", [])}),
            "year": str(years[0]) if years else None,
            "developer": _most(r.get("developer") for r in members),
            "publisher": _most(r.get("publisher") for r in members),
            "wikidata_claims": sorted({r["wikidata"] for r in members if r.get("wikidata")}),
            "redump_ids": sorted(r["number"] for r in members if r["source"] == "redump"),
            "retroachievements": any(r.get("retroachievements") for r in members),
            "titles": sorted({t for r in members for t in (r["title"], r.get("title_local"), r.get("retool_group")) if t}),
        })
    return games


REGION_ORDER = ["USA", "World", "Europe", "UK", "Canada", "Australia", "Japan"]


def _lead(members, by_id, key):
    """The release that names the game: No-Intro's parent, else the first
    release in English-speaking-region order that isn't preproduction."""
    if key[0] == "ni" and key[2] in by_id and by_id[key[2]] in members:
        return by_id[key[2]]

    def rank(r):
        regions = r.get("regions") or []
        pos = min((REGION_ORDER.index(x) for x in regions if x in REGION_ORDER), default=len(REGION_ORDER))
        return (bool(r.get("status")), pos, util.natural_key(r["name"]))
    return sorted(members, key=rank)[0]


def _year(value):
    m = re.search(r"\b(19[5-9]\d|20[0-4]\d)\b", value or "")
    return int(m.group(1)) if m else None


def _most(values):
    c = collections.Counter(v for v in values if v)
    return c.most_common(1)[0][0] if c else None


# ---------------------------------------------------------------- works

def company_tokens(text):
    stop = {"co", "ltd", "inc", "corp", "corporation", "company", "kk", "games", "game", "entertainment",
            "software", "soft", "studio", "studios", "interactive", "the", "of", "and", "llc", "gmbh", "sa", "ag"}
    words = re.findall(r"[a-z0-9]+", (text or "").lower())
    return {w for w in words if w not in stop and len(w) > 1}


def link_works(platforms, games_by_platform, wd_items, wd_per_platform, conflicts, decisions):
    """Link each game to a Wikidata item and gather works."""
    redump_index = collections.defaultdict(set)
    for it in wd_items.values():
        for rid in it.get("redump", []):
            redump_index[rid].add(it["id"])

    for pid, games in games_by_platform.items():
        candidates = wd_per_platform.get(pid, set())
        by_key = collections.defaultdict(set)
        for q in candidates:
            it = wd_items[q]
            for t in [it.get("label"), it.get("label_ja"), *it.get("aliases", [])]:
                if t:
                    by_key[names.match_key(t)].add(q)
        for g in games:
            strong = {}
            for q in g.get("wikidata_claims", []):
                strong.setdefault(q, []).append("no-intro")
            for rid in g.get("redump_ids", []):
                for q in redump_index.get(rid, ()):
                    strong.setdefault(q, []).append("wikidata-redump-id")
            title_hits = set()
            for t in g["titles"]:
                title_hits |= by_key.get(names.match_key(t), set())
            cid = f"link:{g['id']}"
            decided = decisions.get(cid)
            claims = [{"from": ",".join(sorted(set(v))), "value": q} for q, v in sorted(strong.items())]
            if title_hits:
                claims.append({"from": "title-match", "value": sorted(title_hits)})
            if decided is not None:
                g["wikidata"], g["link"] = decided["value"], "decision"
            elif len(strong) == 1:
                g["wikidata"], g["link"] = next(iter(strong)), "id"
            elif not strong and len(title_hits) == 1:
                g["wikidata"], g["link"] = next(iter(title_hits)), "title"
            else:
                g["wikidata"], g["link"] = None, None
            disagree = (len(strong) > 1 or (len(strong) == 1 and title_hits and next(iter(strong)) not in title_hits)
                        or (not strong and len(title_hits) > 1))
            if disagree:
                conflicts.append({
                    "id": cid, "kind": "link", "platform": pid, "subject": g["id"],
                    "summary": f"{g['title']!r}: sources point at different Wikidata items",
                    "claims": claims, "status": "decided" if decided is not None else "open",
                })
            # Facts Wikidata states about the work, checked against the release data.
            q = g.get("wikidata")
            it = wd_items.get(q) if q else None
            if it:
                wy = _year(it.get("date"))
                gy = _year(g.get("year"))
                if wy and gy and gy < wy:
                    cid = f"year:{g['id']}"
                    conflicts.append({
                        "id": cid, "kind": "year", "platform": pid, "subject": g["id"],
                        "summary": f"{g['title']!r}: released {gy} here, but Wikidata's first release is {wy}",
                        "claims": [{"from": "no-intro", "value": g["year"]}, {"from": "wikidata", "value": it["date"]}],
                        "status": "decided" if cid in decisions else "open",
                    })
                if g.get("developer") and it.get("developers"):
                    mine = company_tokens(g["developer"])
                    theirs = set().union(*(company_tokens(d) for d in it["developers"]))
                    if mine and theirs and not mine & theirs:
                        cid = f"developer:{g['id']}"
                        conflicts.append({
                            "id": cid, "kind": "developer", "platform": pid, "subject": g["id"],
                            "summary": f"{g['title']!r}: developer {g['developer']!r} vs Wikidata {it['developers']}",
                            "claims": [{"from": "no-intro", "value": g["developer"]},
                                       {"from": "wikidata", "value": it["developers"]}],
                            "status": "decided" if cid in decisions else "open",
                        })

    works = {}
    for pid, games in games_by_platform.items():
        for g in games:
            q = g.get("wikidata")
            wid = q if q else f"{g['id']}"
            g["work"] = wid
            w = works.get(wid)
            if w is None:
                it = wd_items.get(q, {}) if q else {}
                w = works[wid] = {
                    "id": wid,
                    "title": it.get("label") or g["title"],
                    "title_ja": it.get("label_ja"),
                    "wikidata": q,
                    "date": it.get("date"),
                    "developers": it.get("developers") or ([g["developer"]] if g.get("developer") else []),
                    "publishers": it.get("publishers") or [],
                    "genres": it.get("genres") or [],
                    "series": it.get("series") or [],
                    "igdb": it.get("igdb"), "mobygames": it.get("mobygames"),
                    "retroachievements": it.get("retroachievements"), "screenscraper": it.get("screenscraper"),
                    "wikidata_platforms": it.get("platforms") or [],
                    "games": [],
                }
            w["games"].append(g["id"])
    for w in works.values():
        w["games"].sort()
        w["platforms"] = sorted({gid.split(":", 1)[0] for gid in w["games"]})
    return works


# ---------------------------------------------------------------- main

SHARD_OVER = 20000  # releases; bigger platforms get one file per initial


def shard_of(game_id):
    c = game_id.split(":", 1)[1][:1]
    return c if c.isalpha() and c.isascii() else "0" if c.isdigit() else "_"


def run(out=None, nointro_zip=None, redump_dir=None, retool_dir=None, use_wikidata=True):
    started = time.time()
    out = Path(out or util.data_dir())
    platforms, by_name = plat.load()
    decisions = load_decisions()
    retool_root = Path(retool_dir or util.cache_dir() / "retool-data")
    retool = src_retool.RetoolData(retool_root) if retool_root.is_dir() else None
    nointro_zip = Path(nointro_zip or util.cache_dir("nointro") / "daily-db.zip")
    redump_paths = sorted(Path(redump_dir or util.cache_dir("redump")).glob("*.zip"))
    if not nointro_zip.exists() or not redump_paths:
        # A build without a source would delete its data from data/.
        raise SystemExit("No-Intro or Redump is missing from the cache: run `python3 -m atlas fetch` first")

    per_platform = collections.defaultdict(list)
    systems = collections.defaultdict(dict)
    if nointro_zip.exists():
        for pid, r in nointro_releases(nointro_zip, by_name, retool):
            per_platform[pid].append(r)
            systems[pid][r["system"]] = {"source": "no-intro", "version": r.pop("system_version")}
    if redump_paths:
        for pid, r in redump_releases(redump_paths, by_name, retool):
            per_platform[pid].append(r)
            systems[pid][r["system"]] = {"source": "redump", "version": r.pop("system_version")}
    util.log(f"releases: {sum(len(v) for v in per_platform.values())} on {len(per_platform)} platforms")

    conflicts = []
    for pid, rels in per_platform.items():
        for r in rels:
            claims = r["claims"]["languages"]
            cid = f"languages:{r['id']}"
            d = decisions.get(cid)
            if d is not None:
                claims.append({"from": "decision", "value": d["value"], "note": d["evidence"]})
            value, source, disagree = resolve_languages(claims)
            r["languages"], r["languages_from"] = value, source
            if disagree:
                conflicts.append({
                    "id": cid, "kind": "languages", "platform": pid, "subject": r["id"],
                    "summary": f"{r['name']}: sources list different languages",
                    "claims": [c for c in claims if c["from"] not in ("region", "decision")],
                    "status": "decided" if d is not None else "open",
                })

    games_by_platform = {pid: build_games(pid, rels, conflicts, decisions) for pid, rels in per_platform.items()}

    wd_items, wd_per_platform = ({}, {})
    if use_wikidata:
        wd_items, wd_per_platform = src_wikidata.load(platforms)
    works = link_works(platforms, games_by_platform, wd_items, wd_per_platform, conflicts, decisions)

    # Write.
    for sub in ("releases", "games", "conflicts"):
        d = out / sub
        if d.is_dir():
            for f in d.rglob("*.jsonl"):
                f.unlink()
            for f in sorted(d.glob("*/"), reverse=True):
                f.rmdir()
    for pid, rels in per_platform.items():
        if len(rels) <= SHARD_OVER:
            util.write_jsonl(out / "releases" / f"{pid}.jsonl", rels)
        else:
            shards = collections.defaultdict(list)
            for r in rels:
                shards[shard_of(r["game"])].append(r)
            for key, part in shards.items():
                util.write_jsonl(out / "releases" / pid / f"{key}.jsonl", part)
        util.write_jsonl(out / "games" / f"{pid}.jsonl", games_by_platform[pid])
    by_pf = collections.defaultdict(list)
    seen = set()
    for c in conflicts:
        if c["id"] in seen:
            continue
        seen.add(c["id"])
        by_pf[c["platform"]].append(c)
    for pid, cs in by_pf.items():
        util.write_jsonl(out / "conflicts" / f"{pid}.jsonl", cs)
    util.write_jsonl(out / "works.jsonl", works.values())
    plist = []
    for pid, p in sorted(platforms.items()):
        rels = per_platform.get(pid, [])
        plist.append(p | {"systems": systems.get(pid, {}), "releases": len(rels),
                          "games": len(games_by_platform.get(pid, [])),
                          "conflicts_open": sum(1 for c in by_pf.get(pid, []) if c["status"] == "open")})
    util.write_json(out / "platforms.json", plist)
    kinds = collections.Counter((c["kind"], c["status"]) for cs in by_pf.values() for c in cs)
    summary = {
        "releases": sum(len(v) for v in per_platform.values()),
        "games": sum(len(v) for v in games_by_platform.values()),
        "works": len(works),
        "works_linked": sum(1 for w in works.values() if w["wikidata"]),
        "conflicts": {f"{k}/{s}": n for (k, s), n in sorted(kinds.items())},
        "decisions": len(decisions),
    }
    util.write_json(out / "summary.json", summary)
    util.log(json.dumps(summary, indent=1))
    util.log(f"built in {time.time() - started:.0f}s")
    return summary
