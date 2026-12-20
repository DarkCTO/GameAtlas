# GameAtlas

A catalog of every game the preservation databases know about, aggregated
into one model and rebuilt daily. Every fact records which source said it, and
when sources disagree the disagreement is kept, checked, and settled with
evidence instead of silently picking one.

No ROMs, images or other game content: names, hashes, and facts about the
releases, like a DAT file.

## The model

Like IGDB, from the broadest layer down:

| Layer | What it is | Where |
|---|---|---|
| **work** | One game across platforms, a Wikidata item when one matches (Street Fighter II on SNES, Genesis, PC Engine…), else the platform game alone | `data/works.jsonl` |
| **platform** | A system, with every source's names for it and its Wikidata items | `curated/platforms.tsv`, `data/platforms.json` |
| **game** | One title on one platform: its clones, revisions, regional releases | `data/games/<platform>.jsonl` |
| **release** | One dump-level product: a No-Intro entry or a Redump disc, with its files and hashes | `data/releases/<platform>.jsonl` (large platforms split by initial) |
| **conflict** | A place where sources disagree, open or decided | `data/conflicts/<platform>.jsonl` |

`data/summary.json` has the counts. Each daily run also publishes all of it as
one SQLite file, `gameatlas.sqlite.gz`, on the
[latest release](../../releases/tag/latest), with files indexed by CRC32,
MD5, SHA-1 and SHA-256:

```sql
SELECT r.name, g.title, w.title AS work, w.igdb
FROM files f JOIN releases r ON r.id = f.release
JOIN games g ON g.id = r.game JOIN works w ON w.id = g.work
WHERE f.sha1 = :sha1;   -- the dump's SHA-1, lowercase
```

### Releases

A release keeps what its source states: name, title and local-script title,
regions, languages, categories, development status (beta, proto, demo…),
version, licensed/aftermarket/BIOS flags, serials, dump dates, developer,
publisher and year where No-Intro has them, every file with size and hashes,
the No-Intro parent, Retool's clone-list group, and whether
RetroAchievements supports it.

Languages carry their claims:

```json
"claims": {"languages": [
  {"from": "no-intro-checked", "value": ["Ja"]},
  {"from": "name", "value": ["Ja"]},
  {"from": "region", "value": ["Ja"]}]},
"languages": ["Ja"], "languages_from": "no-intro-checked"
```

Until a conflict is decided, the strongest claim wins, in this order:
a **decision** in `decisions/` › an **annotation** verified in the game
(oxyromon-metadata) › No-Intro's database, **checked** in the game ›
No-Intro's database › **Redump**'s database › the **name**'s tag › the
language the **region** implies (never counted as a disagreement).

### Games

No-Intro releases group by No-Intro's own parent/clone relation. Redump has
none, so Redump discs group by Retool's clone lists, else by Retool's default
group name (the title before the first bracket, lowercase, versions removed).

### Works

A game links to a Wikidata item by, strongest first: a Wikidata ID in
No-Intro's data, Wikidata's Redump ID property (P5290) matching a disc, or a
unique match of any of its titles against the labels and aliases of Wikidata's
games on that platform. Through the link a work gets its first release date,
developers, publishers, genres, series, and its IGDB, MobyGames,
RetroAchievements and ScreenScraper IDs.

## When sources disagree

The build writes a conflict whenever:

| Kind | Disagreement |
|---|---|
| `languages` | Explicit language claims differ (Zh and Zh-Hant agree) |
| `grouping-merge` | Retool's clone list joins titles No-Intro keeps as separate games |
| `link` | No-Intro, Redump IDs and title matches point at different Wikidata items, or a title matches several |
| `year` | A release is dated before Wikidata's first release of the work |
| `developer` | No-Intro's developer shares no name with Wikidata's |

A conflict stays `open` until someone checks it, against the game itself or a
better source, and records a decision in `decisions/<kind>.jsonl`:

```json
{"conflict": "languages:ni:atari-atari-st:3733", "value": ["Sv"],
 "evidence": "Swedish language disk; 'Sw' in the name is Swahili's code, Swedish is Sv",
 "checked": "2026-12-20", "by": "reviewer"}
```

A decision outranks every source, and the conflict shows as `decided`.
For `grouping-merge`, the value is `"merge"` (one game) or `"separate"`
(No-Intro's split stands). A single release can also be moved with a
`grouping:<release id>` decision whose value is the release id whose game it
joins, or `null` to stand alone.

## Sources

| Source | What | Terms |
|---|---|---|
| [No-Intro](https://datomatic.no-intro.org) | Daily DB export of all sets: cartridges, digital, Non-Redump, Unofficial, Source Code, Non-Game | Data Usage License: free reuse, no attribution needed. The terms gate is accepted on the repository owner's behalf. |
| [Redump](https://redump.info) | Every system's DAT | Metadata is public domain |
| [Retool data](https://github.com/alucryd/oxyromon-metadata) | Clone lists, Redump languages and local names, verified annotations, RetroAchievements and MIA lists | BSD-3-Clause |
| [Wikidata](https://www.wikidata.org) | Works, platforms, dates, companies, genres, series, cross-database IDs | CC0 |

Dumper names and links and scene release records are left out. See
[NOTICE](NOTICE).

## Running it

Python 3.10+, standard library only.

```sh
python3 -m atlas fetch            # all sources into ~/.cache/gameatlas
python3 -m atlas fetch nointro    # or some of them
python3 -m atlas build            # data/ from the cache
python3 -m atlas sqlite out.sqlite
python3 -m unittest discover -s tests
```

`GAMEATLAS_CACHE`, `GAMEATLAS_DATA` and `GAMEATLAS_DECISIONS` move the cache,
the output and the decisions; `GAMEATLAS_RETOOL_REPO` points at another fork
of the Retool data. A source missing from the cache stops the build rather
than emptying its part of `data/`.

A new system in a source stops the build until `curated/platforms.tsv` maps
it to a platform.
