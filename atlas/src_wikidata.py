"""Wikidata (CC0): works across platforms, with dates, companies, genres,
series and the IDs other databases use (IGDB, MobyGames, RetroAchievements,
ScreenScraper, Redump)."""

import json
import time

from . import util

ENDPOINT = "https://query.wikidata.org/sparql"
TYPES = "wd:Q7889 wd:Q4393107 wd:Q865493"  # video game, compilation, expansion

QUERY_A = """
SELECT ?g
  (SAMPLE(?en) AS ?label_en) (SAMPLE(?mul) AS ?label_mul) (SAMPLE(?ja) AS ?label_ja)
  (GROUP_CONCAT(DISTINCT ?alias; separator="\\u001f") AS ?aliases)
  (GROUP_CONCAT(DISTINCT STRAFTER(STR(?p), "entity/"); separator=" ") AS ?platforms)
  (MIN(?date) AS ?first_date)
  (GROUP_CONCAT(DISTINCT ?rd; separator=" ") AS ?redump)
  (SAMPLE(?igdb) AS ?igdb_id) (SAMPLE(?moby) AS ?moby_id) (SAMPLE(?ra) AS ?ra_id) (SAMPLE(?ss) AS ?ss_id)
WHERE {
  VALUES ?t { %(types)s }
  ?g wdt:P31 ?t; wdt:P400 wd:%(qid)s.
  ?g wdt:P400 ?p.
  OPTIONAL { ?g rdfs:label ?en FILTER(LANG(?en) = "en") }
  OPTIONAL { ?g rdfs:label ?mul FILTER(LANG(?mul) = "mul") }
  OPTIONAL { ?g rdfs:label ?ja FILTER(LANG(?ja) = "ja") }
  OPTIONAL { ?g skos:altLabel ?alias FILTER(LANG(?alias) IN ("en", "mul")) }
  OPTIONAL { ?g wdt:P577 ?date }
  OPTIONAL { ?g wdt:P5290 ?rd }
  OPTIONAL { ?g wdt:P5794 ?igdb }
  OPTIONAL { ?g wdt:P11688 ?moby }
  OPTIONAL { ?g wdt:P11393 ?ra }
  OPTIONAL { ?g wdt:P7756 ?ss }
}
GROUP BY ?g
"""

# Companies, genres and series as QIDs; their names come from LABELS.
QUERY_B = """
SELECT ?g ?prop ?v WHERE {
  VALUES ?t { %(types)s }
  VALUES ?prop { "developers" "publishers" "genres" "series" }
  ?g wdt:P31 ?t; wdt:P400 wd:%(qid)s.
  { ?g wdt:P178 ?v. BIND("developers" AS ?prop) } UNION
  { ?g wdt:P123 ?v. BIND("publishers" AS ?prop) } UNION
  { ?g wdt:P136 ?v. BIND("genres" AS ?prop) } UNION
  { ?g wdt:P179 ?v. BIND("series" AS ?prop) }
}
"""

LABELS = """
SELECT ?v (SAMPLE(?l) AS ?label) WHERE {
  VALUES ?v { %(values)s }
  ?v rdfs:label ?l FILTER(LANG(?l) IN ("en", "mul"))
} GROUP BY ?v
"""

SEP = "\u001f"


def _val(b, k):
    return b.get(k, {}).get("value") or None


def _q(uri):
    return uri.rsplit("/", 1)[1] if uri else None


def _sparql(http, query):
    raw = http.get(ENDPOINT, data={"query": query},
                   headers={"Accept": "application/sparql-results+json"}, timeout=120)
    return json.loads(raw)["results"]["bindings"]


def query_platform(http, qid):
    """Games of one platform QID; related entities stay QIDs."""
    out = {}
    for b in _sparql(http, QUERY_A % {"types": TYPES, "qid": qid}):
        q = _q(_val(b, "g"))
        date = _val(b, "first_date")
        out[q] = {
            "id": q,
            "label": _val(b, "label_en") or _val(b, "label_mul") or _val(b, "label_ja"),
            "label_ja": _val(b, "label_ja"),
            "aliases": sorted(set(filter(None, (_val(b, "aliases") or "").split(SEP)))),
            "platforms": sorted((_val(b, "platforms") or "").split()),
            "date": date[:10] if date else None,
            "redump": sorted((_val(b, "redump") or "").split()),
            "igdb": _val(b, "igdb_id"), "mobygames": _val(b, "moby_id"),
            "retroachievements": _val(b, "ra_id"), "screenscraper": _val(b, "ss_id"),
        }
    for b in _sparql(http, QUERY_B % {"types": TYPES, "qid": qid}):
        q, prop, v = _q(_val(b, "g")), _val(b, "prop"), _q(_val(b, "v"))
        if q in out and v:
            out[q].setdefault(prop, [])
            if v not in out[q][prop]:
                out[q][prop].append(v)
    for it in out.values():
        for k in ("developers", "publishers", "genres", "series"):
            it[k] = sorted(it.get(k, []))
    return list(out.values())


def resolve_labels(http, qids, known=None):
    """QID -> English (or multilingual) label, in batches."""
    known = dict(known or {})
    todo = sorted(q for q in qids if q not in known)
    for i in range(0, len(todo), 400):
        batch = todo[i:i + 400]
        for b in _sparql(http, LABELS % {"values": " ".join("wd:" + q for q in batch)}):
            known[_q(_val(b, "v"))] = _val(b, "label")
        for q in batch:
            known.setdefault(q, None)
    return known


def fetch(platforms, http=None):
    """Query every platform's QIDs; one cached JSON file per QID."""
    http = http or util.Http(pause=3.0)
    dest = util.cache_dir("wikidata")
    done = set()
    for p in platforms.values():
        for qid in p["wikidata"]:
            if qid in done:
                continue
            done.add(qid)
            try:
                items = query_platform(http, qid)
            except Exception as exc:
                util.log(f"  Wikidata {qid} ({p['id']}): {exc}; keeping the cached copy")
                continue
            util.write_json(dest / f"{qid}.json", {"qid": qid, "fetched": time.strftime("%Y-%m-%d"), "items": items})
            util.log(f"  Wikidata {qid} ({p['id']}): {len(items)} games")
    labels_path = dest / "labels.json"
    known = json.loads(labels_path.read_text(encoding="utf-8")) if labels_path.exists() else {}
    wanted = set()
    for path in dest.glob("Q*.json"):
        for it in json.loads(path.read_text(encoding="utf-8"))["items"]:
            for k in ("developers", "publishers", "genres", "series"):
                wanted.update(it.get(k, []))
    known = resolve_labels(http, wanted, {k: v for k, v in known.items() if v})
    util.write_json(labels_path, known)
    return dest


def load(platforms):
    """QID -> item, merged over every cached platform file, plus
    platform id -> set of QIDs of its games."""
    dest = util.cache_dir("wikidata")
    labels_path = dest / "labels.json"
    labels = json.loads(labels_path.read_text(encoding="utf-8")) if labels_path.exists() else {}
    items, per_platform = {}, {}
    for p in platforms.values():
        for qid in p["wikidata"]:
            path = dest / f"{qid}.json"
            if not path.exists():
                continue
            for it in json.loads(path.read_text(encoding="utf-8"))["items"]:
                for k in ("developers", "publishers", "genres", "series"):
                    it[k] = sorted({labels.get(q) or q for q in it.get(k, [])})
                items.setdefault(it["id"], it)
                per_platform.setdefault(p["id"], set()).add(it["id"])
    return items, per_platform
