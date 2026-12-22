#!/usr/bin/env bash
# GameAtlas tests: synthetic sources only (invented games and hashes), run
# through build, sqlite and site, plus the IGDB fetcher against a fake curl.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/gameatlas-test.XXXXXX")"
if [ -n "${KEEP_TEST:-}" ]; then echo "test dir: $T" >&2; else trap 'rm -rf "$T"' EXIT; fi

# Never touch the real home: every test runs in a sandbox.
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_CACHE_HOME="$T/home/.cache" \
    XDG_DATA_HOME="$T/home/.local/share" XDG_STATE_HOME="$T/home/.local/state" XDG_RUNTIME_DIR="$T/run"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
unset IGDB_CLIENT_ID IGDB_CLIENT_SECRET GAMEATLAS_KEEP
export GAMEATLAS_CACHE="$T/cache" GAMEATLAS_DATA="$T/data" GAMEATLAS_DECISIONS="$T/decisions" GA_PAUSE=0 GA_IGDB_PAUSE=0

pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); printf 'FAIL: %s\n' "$*"; }
check() {   # check <description> <command...>
    local d="$1"; shift
    if "$@" > /dev/null 2>&1; then ok; else bad "$d"; fi
}
jqt() {   # jqt <description> <file> <jq expression that must be true>
    if [ "$(jq -s "$3" "$2" 2> /dev/null)" = true ]; then ok; else bad "$1 ($3)"; fi
}
mkzip() {   # mkzip <zip> <dir>: the dir's contents, stored with their paths
    (cd "$2" && if command -v zip > /dev/null; then zip -qr "$1" -- *; else bsdtar -a -cf "$1" -- *; fi)
}

# ---------------------------------------------------------------- fixtures
C="$GAMEATLAS_CACHE"
mkdir -p "$C/nointro" "$T/ni/No-Intro" "$C/redump" "$T/rd" "$C/wikidata" "$C/igdb" "$GAMEATLAS_DECISIONS"
mkdir -p "$C/retool-data"/{clonelists,metadata,annotations,retroachievements,mias}

cat > "$T/ni/No-Intro/Nintendo - Nintendo Entertainment System (DB Export) (20260101-000000).xml" << 'EOF'
<?xml version="1.0" encoding="utf-8"?>
<header>
	<version>20260101-000000</version>
</header>
<datafile>
	<game name="Test Quest (USA)">
		<archive number="0001" clone="P" regions_1g1r="USA" name="Test Quest" region="USA" languages="En" langchecked="yes" categories="Games" details="{&quot;Developer&quot;:&quot;Fictional Soft&quot;,&quot;Year&quot;:&quot;1985&quot;,&quot;Wikidata ID&quot;:&quot;Q900001&quot;}"/>
		<source>
			<details section="Trusted Dump" d_date="2020-01-01" region="USA" dumper="Someone" link1="http://example.invalid/"/>
			<serials media_serial1="TQ-USA"/>
			<file id="1" extension="nes" size="16" crc32="00000001" md5="00000000000000000000000000000001" sha1="0000000000000000000000000000000000000001" sha256="01"/>
		</source>
	</game>
	<game name="Test Quest (Japan)">
		<archive number="0002" clone="0001" regions_1g1r="Japan" name="Test Quest" name_alt="テストクエスト" region="Japan" languages="Ja" categories="Games"/>
		<source>
			<details section="Trusted Dump" region="Japan"/>
			<file id="2" extension="nes" size="16" crc32="00000002" md5="00000000000000000000000000000002" sha1="0000000000000000000000000000000000000002"/>
		</source>
	</game>
	<game name="Test Quest II (Europe) (En,Fr,De)">
		<archive number="0003" clone="P" name="Test Quest II" region="Europe" languages="En,Fr" categories="Games"/>
		<release>scene stuff that must not appear</release>
		<source>
			<details section="Trusted Dump" region="Europe"/>
			<file id="3" extension="nes" size="16" crc32="00000003" md5="00000000000000000000000000000003" sha1="0000000000000000000000000000000000000003"/>
		</source>
	</game>
	<game name="Sequel Quest (USA)">
		<archive number="0004" clone="P" name="Sequel Quest" region="USA" languages="En" categories="Games"/>
		<source><details section="Trusted Dump"/><file id="4" extension="nes" size="16" crc32="00000004" sha1="0000000000000000000000000000000000000004"/></source>
	</game>
	<game name="Sequel Quest (Japan)">
		<archive number="0005" clone="P" name="Sequel Quest" region="Japan" languages="Ja" categories="Games"/>
		<source><details section="Trusted Dump"/><file id="5" extension="nes" size="16" crc32="00000005" sha1="0000000000000000000000000000000000000005"/></source>
	</game>
</datafile>
EOF
# PSP digital: a game, its patch by title id, an add-on naming it, add-ons of
# a game nobody dumped, a game Wikidata ties to a disc of another name, and
# a game No-Intro gave the first game's id by mistake, an unidentified DLC
# ("zzzUNK - ...") and an add-on sharing only its game's first title part.
cat > "$T/ni/No-Intro/Sony - PlayStation Portable (PSN) (DB Export) (20260101-000000).xml" << 'EOF'
<?xml version="1.0" encoding="utf-8"?>
<datafile>
	<game name="Skate Fixture (Europe)">
		<archive number="0001" name="Skate Fixture" region="Europe" languages="En" gameid1="EP0001-ULES09901_00-SKATEFIXTURE0001" physical="0"/>
		<source><details section="Trusted Dump"/><file id="11" extension="pkg" size="16" crc32="00000011" sha1="0000000000000000000000000000000000000011"/></source>
	</game>
	<game name="Skate Fixture (Europe) (v1.01 Patch)">
		<archive number="0002" name="Skate Fixture" region="Europe" languages="En" version1="v1.01 Patch" gameid1="EP0001-ULES09901_00-SKATEFIXTURE0001" physical="0"/>
		<source><details section="Trusted Dump"/><file id="12" extension="pkg" size="16" crc32="00000012" sha1="0000000000000000000000000000000000000012"/></source>
	</game>
	<game name="Skate Fixture - Bonus Park (Europe) (DLC)">
		<archive number="0003" name="Skate Fixture - Bonus Park" region="Europe" languages="En" physical="0"/>
		<source><details section="Trusted Dump"/><file id="13" extension="pkg" size="16" crc32="00000013" sha1="0000000000000000000000000000000000000013"/></source>
	</game>
	<game name="Lost Racer - Extra Tracks (Europe) (DLC)">
		<archive number="0004" name="Lost Racer - Extra Tracks" region="Europe" languages="En" gameid1="EP0001-ULES09903_00-LOSTRACERDLC0001" physical="0"/>
		<source><details section="Trusted Dump"/><file id="14" extension="pkg" size="16" crc32="00000014" sha1="0000000000000000000000000000000000000014"/></source>
	</game>
	<game name="Lost Racer - More Cars (Europe) (DLC)">
		<archive number="0005" name="Lost Racer - More Cars" region="Europe" languages="En" gameid1="EP0001-ULES09903_00-LOSTRACERDLC0002" physical="0"/>
		<source><details section="Trusted Dump"/><file id="15" extension="pkg" size="16" crc32="00000015" sha1="0000000000000000000000000000000000000015"/></source>
	</game>
	<game name="Pocket Hero (Japan)">
		<archive number="0006" name="Pocket Hero" region="Japan" languages="Ja" gameid1="JP0001-NPJH59901_00-0000000000000000" physical="0" details="{&quot;Wikidata ID&quot;:&quot;Q900010&quot;}"/>
		<source><details section="Trusted Dump"/><file id="16" extension="pkg" size="16" crc32="00000016" sha1="0000000000000000000000000000000000000016"/></source>
	</game>
	<game name="Moved Game (Japan)">
		<archive number="0007" name="Moved Game" region="Japan" languages="Ja" physical="0"/>
		<source><details section="Trusted Dump"/><file id="17" extension="pkg" size="16" crc32="00000017" sha1="0000000000000000000000000000000000000017"/></source>
	</game>
	<game name="Wrong Racer (Europe)">
		<archive number="0008" name="Wrong Racer" region="Europe" languages="En" gameid1="EP0001-ULES09901_00-SKATEFIXTURE0001" physical="0"/>
		<source><details section="Trusted Dump"/><file id="18" extension="pkg" size="16" crc32="00000018" sha1="0000000000000000000000000000000000000018"/></source>
	</game>
	<game name="zzzUNK - Skate Fixture - EP0001-ULES09901_00-SKATEFIXDLC00009 (Europe) (DLC)">
		<archive number="0009" name="zzzUNK - Skate Fixture - EP0001-ULES09901_00-SKATEFIXDLC00009" region="Europe" languages="En" gameid1="EP0001-ULES09901_00-SKATEFIXDLC00009" physical="0"/>
		<source><details section="Trusted Dump"/><file id="19" extension="pkg" size="16" crc32="00000019" sha1="0000000000000000000000000000000000000019"/></source>
	</game>
	<game name="Skate Fixture II (Europe)">
		<archive number="0012" name="Skate Fixture II" region="Europe" languages="En" gameid1="EP0001-ULES09901_00-SKATEFIXTURE0002" physical="0"/>
		<source><details section="Trusted Dump"/><file id="22" extension="pkg" size="16" crc32="00000022" sha1="0000000000000000000000000000000000000022"/></source>
	</game>
	<game name="Hero Saga - First Chapter (Japan)">
		<archive number="0010" name="Hero Saga - First Chapter" region="Japan" languages="Ja" gameid1="JP0001-NPJH59910_00-HEROSAGA00000001" physical="0"/>
		<source><details section="Trusted Dump"/><file id="20" extension="pkg" size="16" crc32="00000020" sha1="0000000000000000000000000000000000000020"/></source>
	</game>
	<game name="Hero Saga - Bonus Armor (Japan) (DLC)">
		<archive number="0011" name="Hero Saga - Bonus Armor" region="Japan" languages="Ja" gameid1="JP0001-NPJH59910_00-HEROSAGADLC00001" physical="0"/>
		<source><details section="Trusted Dump"/><file id="21" extension="pkg" size="16" crc32="00000021" sha1="0000000000000000000000000000000000000021"/></source>
	</game>
</datafile>
EOF
mkzip "$C/nointro/daily-db.zip" "$T/ni"
echo "No-Intro test pack" > "$C/nointro/daily-db.name"

cat > "$T/rd/Sony - PlayStation - Datfile (2) (2026-01-01).dat" << 'EOF'
<?xml version="1.0"?>
<datafile>
	<header>
		<name>Sony - PlayStation</name>
		<version>2026-01-01 00-00-00</version>
	</header>
	<game name="Disc Saga (USA) (Disc 1)" id="70001">
		<category>Games</category>
		<serial>SLUS-99901</serial>
		<rom name="Disc Saga (USA) (Disc 1).bin" size="100" crc="0000000a" md5="0000000000000000000000000000000a" sha1="000000000000000000000000000000000000000a"/>
	</game>
	<game name="Disc Saga (USA) (Disc 2)" id="70002">
		<category>Games</category>
		<rom name="Disc Saga (USA) (Disc 2).bin" size="100" crc="0000000b" md5="0000000000000000000000000000000b" sha1="000000000000000000000000000000000000000b"/>
	</game>
	<game name="Disc Saga (Europe) (En,Fr) (Disc 1)" id="70003">
		<category>Games</category>
		<rom name="Disc Saga (Europe) (En,Fr) (Disc 1).bin" size="100" crc="0000000c" md5="0000000000000000000000000000000c" sha1="000000000000000000000000000000000000000c"/>
	</game>
	<game name="Rally Fixture (Europe)" id="70005">
		<category>Games</category>
		<rom name="Rally Fixture (Europe).bin" size="100" crc="0000000e" md5="0000000000000000000000000000000e" sha1="000000000000000000000000000000000000000e"/>
	</game>
	<game name="Test Quest (USA)" id="70004">
		<category>Games</category>
		<rom name="Test Quest (USA).bin" size="100" crc="0000000d" md5="0000000000000000000000000000000d" sha1="000000000000000000000000000000000000000d"/>
	</game>
</datafile>
EOF
mkzip "$C/redump/PSX.zip" "$T/rd"
mkdir -p "$T/rdp"
cat > "$T/rdp/Sony - PlayStation Portable - Datfile (2) (2026-01-01).dat" << 'EOF'
<?xml version="1.0"?>
<datafile>
	<header><name>Sony - PlayStation Portable</name><version>2026-01-01 00-00-00</version></header>
	<game name="Skate Fixture (Europe) (En,Fr)" id="71001">
		<category>Games</category>
		<serial>ULES-09901</serial>
		<rom name="Skate Fixture (Europe) (En,Fr).iso" size="100" crc="00000021" md5="00000000000000000000000000000021" sha1="0000000000000000000000000000000000000021"/>
	</game>
	<game name="Pocket Hero Portable (USA)" id="71002">
		<category>Games</category>
		<serial>ULUS-19902</serial>
		<rom name="Pocket Hero Portable (USA).iso" size="100" crc="00000022" md5="00000000000000000000000000000022" sha1="0000000000000000000000000000000000000022"/>
	</game>
</datafile>
EOF
mkzip "$C/redump/PSP.zip" "$T/rdp"

# Retool's clone list puts both Sequel Quests in one group: No-Intro keeps
# them apart, so that's a grouping conflict.
cat > "$C/retool-data/clonelists/Nintendo - Nintendo Entertainment System (No-Intro).json" << 'EOF'
{"variants": [{"group": "Sequel Quest", "titles": [{"searchTerm": "Sequel Quest"}]}]}
EOF
cat > "$C/retool-data/metadata/Sony - PlayStation (Redump).json" << 'EOF'
{"Disc Saga (Europe) (En,Fr) (Disc 1)": {"languages": ["En", "Fr", "De"], "localName": "Disc Saga EU"}}
EOF
echo '{"releases": [{"name": "Test Quest (USA)", "sha1": ["0000000000000000000000000000000000000001"], "refresh_rate": "60"}]}' \
    > "$C/retool-data/annotations/Nintendo - Nintendo Entertainment System (No-Intro).json"
echo '{"retroachievements": [{"sha1": "0000000000000000000000000000000000000001"}]}' \
    > "$C/retool-data/retroachievements/Nintendo - Nintendo Entertainment System.json"
echo '{"mias": [{"crc": "0000000B"}]}' > "$C/retool-data/mias/Sony - PlayStation (Redump).json"

cat > "$C/wikidata/Q172742.json" << 'EOF'
{"qid": "Q172742", "fetched": "2026-01-01", "items": [
 {"id": "Q900001", "label": "Test Quest", "label_ja": null, "aliases": [], "platforms": ["Q172742"], "date": "1989-06-01",
  "redump": [], "igdb": "test-quest", "mobygames": null, "retroachievements": null, "screenscraper": null,
  "developers": ["Q900100"], "publishers": [], "genres": [], "series": []}]}
EOF
cat > "$C/wikidata/Q10677.json" << 'EOF'
{"qid": "Q10677", "fetched": "2026-01-01", "items": [
 {"id": "Q900002", "label": "Disc Saga", "label_ja": null, "aliases": [], "platforms": ["Q10677"], "date": "1999",
  "redump": ["70001"], "igdb": "disc-saga-arcade", "mobygames": null, "retroachievements": null, "screenscraper": null,
  "developers": [], "publishers": [], "genres": [], "series": []},
 {"id": "Q900003", "label": "Rally Fixture", "label_ja": null, "aliases": [], "platforms": ["Q10677"], "date": "1998",
  "redump": ["70005"], "igdb": "rally-fixture-pc", "mobygames": null, "retroachievements": null, "screenscraper": null,
  "developers": [], "publishers": [], "genres": [], "series": []}]}
EOF
cat > "$C/wikidata/Q170325.json" << 'EOF'
{"qid": "Q170325", "fetched": "2026-01-01", "items": [
 {"id": "Q900010", "label": "Pocket Hero Portable", "label_ja": null, "aliases": [], "platforms": ["Q170325"], "date": "2006",
  "redump": ["71002"], "igdb": null, "mobygames": null, "retroachievements": null, "screenscraper": null,
  "developers": [], "publishers": [], "genres": [], "series": []},
 {"id": "Q900011", "label": "Moved Game Deluxe", "label_ja": null, "aliases": [], "platforms": ["Q170325"], "date": "2007",
  "redump": [], "igdb": null, "mobygames": null, "retroachievements": null, "screenscraper": null,
  "developers": [], "publishers": [], "genres": [], "series": []}]}
EOF
echo '{"Q900100": "Other Studio"}' > "$C/wikidata/labels.json"

# IGDB: Test Quest (linked through Wikidata), a game nobody dumped, and a
# phone-only game on a platform we don't track yet.
cd "$C/igdb" || exit 1
cat > platforms.jsonl << 'EOF'
{"id":18,"name":"Nintendo Entertainment System","abbreviation":"NES","slug":"nes","platform_type":1}
{"id":7,"name":"PlayStation","slug":"ps","platform_type":1}
{"id":39,"name":"iOS","slug":"ios","platform_type":4}
EOF
cat > games.jsonl << 'EOF'
{"id":5001,"name":"Test Quest","slug":"test-quest","first_release_date":612662400,"platforms":[18],"cover":{"id":1,"image_id":"cotest1"},"screenshots":[{"id":2,"image_id":"sctest1"}],"videos":[{"id":3,"video_id":"yt0000001","name":"Trailer"}],"involved_companies":[{"id":1,"company":72,"developer":true}]}
{"id":5002,"name":"Never Dumped","slug":"never-dumped","first_release_date":631152000,"platforms":[18,39],"alternative_names":[{"id":2,"name":"Nie Gedumpt"}]}
{"id":5003,"name":"Phone Only","slug":"phone-only","platforms":[39],"genres":[8]}
{"id":5004,"name":"Never Dumped","slug":"never-dumped--1","game_type":11,"parent_game":5002,"platforms":[7]}
{"id":5005,"name":"Disc Saga","slug":"disc-saga","first_release_date":1420070400,"platforms":[39]}
{"id":5006,"name":"Disc Saga","slug":"disc-saga-arcade","platforms":[]}
{"id":5007,"name":"Disc Saga","slug":"disc-saga--1","game_type":11,"parent_game":5006,"platforms":[7]}
{"id":5008,"name":"Rally Fixture","slug":"rally-fixture-pc","platforms":[39]}
{"id":5009,"name":"Rally Fixture","slug":"rally-fixture","platforms":[7]}
EOF
printf '%s\n' '{"id":70,"name":"Fictional Soft"}' '{"id":72,"name":"Other Studio"}' > companies.jsonl
echo '{"id":8,"name":"Puzzle"}' > genres.jsonl
: > franchises.jsonl; : > collections.jsonl; : > game_types.jsonl; : > release_date_regions.jsonl
echo 2026-01-01 > fetched
cd "$ROOT" || exit 1

cat > "$GAMEATLAS_DECISIONS/test.jsonl" << 'EOF'
{"conflict": "languages:rd:70003", "value": ["En", "Fr", "De"], "evidence": "Test: the box lists German too.", "checked": "2026-01-01", "by": "test"}
{"conflict": "link:psp:moved-game-old-id", "value": "Q900011", "evidence": "Test: made when the game had another id.", "checked": "2026-01-01", "by": "test", "releases": ["ni:sony-playstation-portable-psn:0007"]}
{"conflict": "year:nes:old-test-quest-id", "value": "1985", "evidence": "Test: decided when the game had another id.", "checked": "2026-01-01", "by": "test", "releases": ["ni:nintendo-nintendo-entertainment-system:0001"]}
EOF

# ---------------------------------------------------------------- build
"$ROOT/gameatlas" build > "$T/build.log" 2>&1 || { cat "$T/build.log"; bad "build failed"; }
D="$GAMEATLAS_DATA"
NES="$D/releases/nes.jsonl" PSX="$D/releases/ps1.jsonl"
check "every output line is JSON" bash -c "find '$D' -name '*.jsonl' -exec cat {} + | jq -e -c . > /dev/null"
jqt "No-Intro releases" "$NES" 'length == 5'
jqt "Redump releases" "$PSX" 'length == 5'
jqt "scene release records are left out" "$NES" 'map(tostring) | all(contains("scene") | not)'
jqt "dumper names are left out" "$NES" 'map(tostring) | all(contains("Someone") | not)'
jqt "clone joins its parent's game" "$NES" 'map(select(.number == "0001" or .number == "0002") | .game) | unique == ["nes:test-quest"]'
jqt "langchecked claim" "$NES" '.[] | select(.number == "0001") | .languages_from == "no-intro-checked"'
jqt "refresh rate from the annotations" "$NES" '.[] | select(.number == "0001") | .refresh_rate == "60"'
jqt "RetroAchievements by hash" "$NES" '.[] | select(.number == "0001") | .retroachievements == true'
jqt "MIA by CRC, any case" "$PSX" '.[] | select(.number == "70002") | .mia == true'
jqt "Redump discs group into one game" "$PSX" 'map(select(.number != "70004" and .number != "70005") | .game) | unique == ["ps1:disc-saga"]'
jqt "Redump local name" "$PSX" '.[] | select(.number == "70003") | .title_local == "Disc Saga EU"'
jqt "decision outranks the sources" "$PSX" '.[] | select(.number == "70003") | .languages == ["En","Fr","De"] and .languages_from == "decision"'
jqt "name vs No-Intro languages: conflict" "$D/conflicts/nes.jsonl" 'map(select(.id == "languages:ni:nintendo-nintendo-entertainment-system:0003")) | length == 1'
jqt "grouping conflict per release" "$D/conflicts/nes.jsonl" 'map(select(.kind == "grouping")) | length == 1 and .[0].status == "open"'
jqt "decided conflicts say so" "$D/conflicts/ps1.jsonl" 'map(select(.id == "languages:rd:70003")) | .[0].status == "decided"'
jqt "Wikidata link by No-Intro's ID" "$D/games/nes.jsonl" '.[] | select(.id == "nes:test-quest") | .wikidata == "Q900001" and .link == "id"'
jqt "Wikidata link by Redump ID" "$D/games/ps1.jsonl" '.[] | select(.id == "ps1:disc-saga") | .wikidata == "Q900002"'
jqt "IGDB media IDs" "$D/games/nes.jsonl" '.[] | select(.id == "nes:test-quest") | .media == {cover: "cotest1", screenshots: ["sctest1"], videos: [{id: "yt0000001", name: "Trailer"}]}'
jqt "IGDB through Wikidata" "$D/games/nes.jsonl" '.[] | select(.id == "nes:test-quest") | .igdb == 5001 and .igdb_link == "wikidata"'
jqt "Wikidata names the original, the platform has its port" "$D/games/ps1.jsonl" 'any(.id == "ps1:disc-saga" and .igdb == 5007 and .igdb_link == "wikidata-port")'
jqt "no conflict for a port" "$D/conflicts/ps1.jsonl" 'all(.kind != "igdb")'
jqt "Wikidata's IGDB game off the platform, IGDB has the title on it" "$D/games/ps1.jsonl" 'any(.id == "ps1:rally-fixture" and .igdb == 5009 and .igdb_link == "title-on-platform")'
jqt "year conflict (1985 here, 1989 elsewhere), decided through its releases" "$D/conflicts/nes.jsonl" 'any(.id == "year:nes:test-quest" and .status == "decided")'
jqt "developer conflict" "$D/conflicts/nes.jsonl" 'any(.id == "developer:nes:test-quest")'
jqt "undumped IGDB game on a tracked platform" "$D/games/nes.jsonl" 'any(.id == "nes:never-dumped" and .dumped == false and .releases == [])'
jqt "new platform from IGDB" "$D/platforms.json" '.[0] | any(.id == "ios" and .source == "igdb" and .games == 4)'
jqt "an IGDB port joins its original" "$D/works/n.jsonl" 'map(select(.id == "igdb:never-dumped")) | length == 1 and (.[0].platforms | sort) == ["ios","nes","ps1"]'
jqt "same title, no source says they differ: one work" "$D/works/t.jsonl" 'any(.id == "Q900001" and (.games | sort) == ["nes:test-quest","ps1:test-quest"])'
jqt "the game names its joined work" "$D/games/ps1.jsonl" 'any(.id == "ps1:test-quest" and .work == "Q900001")'
jqt "same title 16 years apart: two works" "$D/works/d.jsonl" 'map(select(.platforms == ["ps1"] or .platforms == ["ios"])) | length == 2'
jqt "two games of one name on one platform stay apart" "$D/works/s.jsonl" 'map(select(.platforms == ["nes"])) | length == 2'
jqt "Wikidata work carries IGDB" "$D/works/t.jsonl" 'any(.id == "Q900001" and .igdb_game.developers == ["Other Studio"])'
jqt "summary" "$D/summary.json" '.[0] | .releases == 24 and .games_undumped == 6 and .decisions == 3'
P="$D/games/psp.jsonl"
jqt "a patch joins its game by title id" "$P" 'any(.id == "psp:skate-fixture" and (.releases | index("ni:sony-playstation-portable-psn:0002")))'
jqt "an add-on naming a game joins it" "$P" 'any(.id == "psp:skate-fixture" and (.releases | index("ni:sony-playstation-portable-psn:0003")))'
jqt "a disc joins the digital game of its serial" "$P" 'any(.id == "psp:skate-fixture" and (.releases | index("rd:71001")))'
jqt "the game is named by its base release, not an add-on" "$P" 'any(.id == "psp:skate-fixture" and .lead == "ni:sony-playstation-portable-psn:0001" and .title == "Skate Fixture")'
jqt "add-ons are marked" "$D/releases/psp.jsonl" 'map(select(.addon == true) | .number) | sort == ["0003","0004","0005","0009","0011"]'
jqt "add-ons alone: one game named by the title they share" "$P" 'map(select(.releases | index("ni:sony-playstation-portable-psn:0004"))) | length == 1 and .[0].id == "psp:lost-racer" and (.[0].releases | length) == 2'
jqt "one Wikidata item, two names: one game" "$P" 'any(.id == "psp:pocket-hero" and .wikidata == "Q900010" and (.releases | sort) == ["ni:sony-playstation-portable-psn:0006","rd:71002"])'
jqt "a decision follows its releases to the game's new id" "$P" 'any(.id == "psp:moved-game" and .wikidata == "Q900011" and .link == "decision")'
jqt "an id on a game of another title joins nothing" "$P" 'any(.id == "psp:wrong-racer" and .releases == ["ni:sony-playstation-portable-psn:0008"]) and any(.id == "psp:skate-fixture-ii" and (.releases | length) == 1)'
jqt "No-Intro's unidentified DLC joins its game" "$P" 'any(.id == "psp:skate-fixture" and (.releases | index("ni:sony-playstation-portable-psn:0009")))'
jqt "an add-on joins the one game of its id with the same first title part" "$P" 'any(.id == "psp:hero-saga-first-chapter" and (.releases | sort) == ["ni:sony-playstation-portable-psn:0010","ni:sony-playstation-portable-psn:0011"])'
jqt "join counts" "$D/summary.json" '.[0] | .addons_joined == 4 and .games_joined_by_link == 1'

# A conflict decided twice stops the build: SQLite keys decisions by it.
mkdir -p "$T/dup"; cp "$GAMEATLAS_DECISIONS"/*.jsonl "$T/dup/"; head -1 "$T/dup/test.jsonl" > "$T/dup/again.jsonl"
if GAMEATLAS_DECISIONS="$T/dup" GAMEATLAS_DATA="$T/dupdata" "$ROOT/gameatlas" build > "$T/dup.log" 2>&1; then bad "a conflict decided twice must stop the build"; else check "the build names the twice-decided conflict" grep -q "decided twice: languages:rd:70003" "$T/dup.log"; fi

# ---------------------------------------------------------------- sqlite, site
if command -v sqlite3 > /dev/null; then
    "$ROOT/gameatlas" sqlite "$T/atlas.sqlite" > /dev/null 2>&1 || bad "sqlite failed"
    [ "$(sqlite3 "$T/atlas.sqlite" "SELECT count(*) FROM releases")" = 24 ] && ok || bad "sqlite releases"
    [ "$(sqlite3 "$T/atlas.sqlite" "SELECT game FROM releases JOIN files ON files.release = releases.id WHERE sha1 = '0000000000000000000000000000000000000002'")" = nes:test-quest ] && ok || bad "sqlite hash lookup"
    [ "$(sqlite3 "$T/atlas.sqlite" "SELECT count(*) FROM games WHERE dumped = 0")" = 6 ] && ok || bad "sqlite undumped games"
fi
"$ROOT/gameatlas" site "$T/site" > /dev/null 2>&1 || bad "site failed"
jqt "site data" "$T/site/site.json" '.[0] | .summary.releases == 24 and (.open | length) > 0'
check "site page carries its data" grep -q '"repo":' "$T/site/index.html"
jqt "search lists a work once, with its platforms" "$T/site/s/te.json" '.[0] | map(select(.[1] == "Q900001")) | length == 1 and (.[0][5] | split(" ") | sort) == ["nes","ps1"]'
if command -v node > /dev/null; then
    h=$(node -e 'let h = 0; for (const b of new TextEncoder().encode(process.argv[1])) h = (h * 31 + b) % 2048; console.log(h.toString(16).padStart(3, "0"))' Q900001)
    jqt "work file where the page looks for it" "$T/site/w/$h.json" '.[0] | any(.[0] == "Q900001" and (.[3] | sort) == ["nes:test-quest","ps1:test-quest"])'
fi

# ---------------------------------------------------------------- IGDB fetch
# A fake curl: Twitch's token endpoint and two pages of games. It records
# its arguments, so the test can check the secret never shows in them.
mkdir -p "$T/bin" "$XDG_CONFIG_HOME/gameatlas"
cat > "$T/bin/curl" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_LOG"
url="${!#}" body=""
for ((i = 1; i <= $#; i++)); do [ "${!i}" = --data-binary ] && { j=$((i + 1)); body="${!j}"; }; done
case "$body" in @*) body="$(cat "${body#@}")" ;; esac
case "$url" in
    *oauth2/token) grep -q 'client_secret=s3cret-value' <<< "$body" && echo '{"access_token":"tok"}' ;;
    */games)   # 1201 games; answers "highest id" and "where id > a & id <= b"
        if grep -q 'sort id desc' <<< "$body"; then echo '[{"id":1201}]'; exit; fi
        lo="$(grep -o 'id > [0-9]*' <<< "$body" | grep -o '[0-9]*')"; hi="$(grep -o 'id <= [0-9]*' <<< "$body" | grep -o '[0-9]*')"
        jq -n -c --argjson lo "$lo" --argjson hi "${hi:-1201}" '[range($lo + 1; ([$hi, 1201] | min) + 1)] | .[:500] | map({id: ., name: "Game \(.)", slug: "game-\(.)"})' ;;
    */*) echo '[{"id":1,"name":"One"}]' ;;
esac
EOF
chmod +x "$T/bin/curl"
printf 'IGDB_CLIENT_ID=client-x\nIGDB_CLIENT_SECRET="s3cret-value"\nIGDB_EVIL=$(touch %s/pwned)\n' "$T" > "$XDG_CONFIG_HOME/gameatlas/igdb.conf"
export FAKE_LOG="$T/curl.log"
PATH="$T/bin:$PATH" GAMEATLAS_IGDB_URL=http://igdb.invalid/v4 GAMEATLAS_TWITCH_URL=http://twitch.invalid/oauth2/token \
    "$ROOT/gameatlas" fetch igdb > "$T/fetch.log" 2>&1 || { cat "$T/fetch.log"; bad "igdb fetch failed"; }
[ "$(wc -l < "$C/igdb/games.jsonl")" = 1201 ] && ok || bad "igdb pages: $(wc -l < "$C/igdb/games.jsonl")"
[ "$(jq -s 'map(.id) == ([range(1; 1202)])' "$C/igdb/games.jsonl")" = true ] && ok || bad "igdb workers: every id once, in order"
check "the secret never shows in curl's arguments" bash -c "! grep -q s3cret '$FAKE_LOG'"
check "the secret never shows in the log" bash -c "! grep -q s3cret '$T/fetch.log'"
check "the config file is read, not run" test ! -e "$T/pwned"
rm "$XDG_CONFIG_HOME/gameatlas/igdb.conf"
PATH="$T/bin:$PATH" "$ROOT/gameatlas" fetch igdb > "$T/fetch2.log" 2>&1 && grep -q 'no credentials' "$T/fetch2.log" && ok || bad "no credentials: skip"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
