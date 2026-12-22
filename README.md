# GameAtlas

A catalog of every known game, dumped or not, aggregated from the
preservation databases (No-Intro, Redump, Retool data), Wikidata and IGDB into
one model and rebuilt daily. It's meant for curating a library the way Retool
does, and for tracking a collection. Every fact records which source said it, and
when sources disagree the disagreement is kept, checked, and settled with
evidence instead of silently picking one.

No ROMs, images or other game content: names, hashes, and facts about the
releases, like a DAT file.

## The model

Like IGDB, from the broadest layer down:

| Layer | What it is | Where |
|---|---|---|
| **work** | One game across platforms: a Wikidata item when one matches (Street Fighter II on SNES, Genesis, PC Engine…), else an IGDB game, else the platform game alone | `data/works/<initial>.jsonl` |
| **platform** | A system, with every source's names for it and its Wikidata items; IGDB platforms no dump source covers (iOS, Android…) are added | `curated/platforms.tsv`, `curated/igdb-platforms.tsv`, `data/platforms.json` |
| **game** | One title on one platform: its clones, revisions, regional releases. IGDB games nobody has dumped are games with no releases (`"dumped": false`) | `data/games/<platform>.jsonl` (large platforms split by initial) |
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

Add-ons (DLC, updates, themes, avatars, unlock keys; `"addon": true` on the
release) belong to the game they extend. Releases sharing a title ID (Sony's
`ULES00986` or `CUSA33388`, a 3DS title's unique ID) are one game when their
titles agree, one being the other plus a subtitle ("Ghost of Tsushima -
Director's Cut"): a digital game's versions, its DLC and updates, and the disc
whose serial names it. No-Intro sometimes copies an ID onto the wrong entry
(its Crash Team Racing carries Red Dead Redemption 2's), so the ID alone
joins nothing; "Modern Warfare II" and "III" stay two games. An add-on with
no title ID, or whose title only starts like its game's ("Kidou Senshi Gundam
- Ma Kube"), joins the one game its title names ("Resident Evil 4 - Separate
Ways"); No-Intro's unidentified DLC ("zzzUNK - Rock Band 4 - ...") counts
under its game's title. A game is named by its base release; when only add-ons are
dumped, by the title they share.

Games of one platform that link to the same Wikidata item are one game (a
game's demo, PSN copy and disc under different names), and so are games that
link to the same IGDB game and no Wikidata item. Two Wikidata items stay two
games (a game and its remake), and so do coverdiscs, magazines and video
discs.

### Works

A game links to a Wikidata item by, strongest first: a Wikidata ID in
No-Intro's data, Wikidata's Redump ID property (P5290) matching a disc, or a
unique match of any of its titles against the labels and aliases of Wikidata's
games on that platform. Through the link a work gets its first release date,
developers, publishers, genres, series, and its IGDB, MobyGames,
RetroAchievements and ScreenScraper IDs.

A game links to an IGDB game through the Wikidata item's IGDB ID, else by a
unique match of its titles against IGDB's names and alternative names on that
platform. The work then carries `igdb_game`: IGDB's name, type (main game,
DLC, remake, port…), first release date, release dates per platform and
region, developers, publishers, porting studios, genres, franchises,
collections, alternative names, and its parent and version-parent games.
Every IGDB game on a platform that no dump matched becomes a game there with
no releases, so the catalog covers games nobody has dumped yet.

## When sources disagree

The build writes a conflict whenever:

| Kind | Disagreement |
|---|---|
| `languages` | Explicit language claims differ (Zh and Zh-Hant agree) |
| `grouping` | A release No-Intro files under one game and Retool's clone list under another |
| `link` | No-Intro, Redump IDs and title matches point at different Wikidata items, or a title matches several |
| `igdb` | Wikidata's IGDB game isn't on the platform, while IGDB's title match is |
| `year` | A release is dated before the work's first release on Wikidata or IGDB |
| `developer` | No-Intro's developer shares no name with Wikidata's developers or IGDB's developers and porting studios |

A conflict stays `open` until someone checks it, against the game itself or a
better source, and records a decision in `decisions/<kind>.jsonl`:

```json
{"conflict": "languages:ni:atari-atari-st:3733", "value": ["Sv"],
 "evidence": "Swedish language disk; 'Sw' in the name is Swahili's code, Swedish is Sv",
 "checked": "2026-12-20", "by": "reviewer"}
```

A decision outranks every source, and the conflict shows as `decided`.
For `grouping` (`grouping:<release id>`), the value is `"no-intro"` (it
stays in No-Intro's game), `"retool"` (it moves to the clone list's game), a
release id whose game it joins, or `null` to stand alone. For `link` and
`igdb` it is the Wikidata QID or IGDB game id, or `null` for none.
For `year` it is the game's first release year on that platform (`"1991"`),
for `developer` the developer of that platform's version (`"Aspect"`, when
No-Intro names the porting studio and the others credit the original's).

Game ids can shift when games join or split (`psp:final-fantasy-2` becomes
part of `psp:final-fantasy-20th-anniversary-edition`), so a `link`, `igdb`,
`year` or `developer` decision also lists the game's `releases`. It applies
to the game with its id while that game still holds one of them, else to
whichever game holds them.

The open queue and every decision with its evidence are on the
[web page](https://darkcto.github.io/GameAtlas/), rebuilt after each run.

## Sources

| Source | What | Terms |
|---|---|---|
| [No-Intro](https://datomatic.no-intro.org) | Daily DB export of all sets: cartridges, digital, Non-Redump, Unofficial, Source Code, Non-Game | Data Usage License: free reuse, no attribution needed. The terms gate is accepted on the repository owner's behalf. |
| [Redump](https://redump.info) | Every system's DAT | Metadata is public domain |
| [Retool data](https://github.com/alucryd/oxyromon-metadata) | Clone lists, Redump languages and local names, verified annotations, RetroAchievements and MIA lists | BSD-3-Clause |
| [Wikidata](https://www.wikidata.org) | Works, platforms, dates, companies, genres, series, cross-database IDs | CC0 |
| [IGDB](https://www.igdb.com) | Every game it knows on every platform, alternative names, release dates, companies, genres, franchises | [Twitch Developer Services Agreement](https://www.twitch.tv/p/legal/developer-agreement/), non-commercial use, attributed |

Dumper names and links and scene release records are left out. See
[NOTICE](NOTICE).

## Running it

Bash with GNU awk, jq, curl, unzip and git; sqlite3 for the SQLite file.

```sh
./gameatlas fetch                 # all sources into ~/.cache/gameatlas
./gameatlas fetch nointro igdb    # or some of them
./gameatlas build                 # data/ from the cache (about a minute)
./gameatlas sqlite out.sqlite
./gameatlas site _site            # the web page
tests/run.sh
```

IGDB needs a Twitch application (dev.twitch.tv, "Applications"): put its
client ID and secret in `~/.config/gameatlas/igdb.conf`, mode 600:

```sh
IGDB_CLIENT_ID=...
IGDB_CLIENT_SECRET=...
```

or in the environment (the daily workflow reads the repository secrets
`IGDB_CLIENT_ID` and `IGDB_CLIENT_SECRET`). Without them IGDB is skipped.

`GAMEATLAS_CACHE`, `GAMEATLAS_DATA` and `GAMEATLAS_DECISIONS` move the cache,
the output and the decisions; `GAMEATLAS_RETOOL_REPO` points at another fork
of the Retool data; `GAMEATLAS_KEEP=1` keeps the build's intermediate tables.
A missing No-Intro or Redump cache stops the build rather than emptying its
part of `data/`.

A new system in a source stops the build until `curated/platforms.tsv` maps
it to a platform.
