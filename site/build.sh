#!/usr/bin/env bash
# Builds the GitHub Pages site into OUT (default _site) from data/ and
# decisions/: a static page plus site.json, which the page renders.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
data=${GAMEATLAS_DATA:-$root/data}
out=${1:-$root/_site}
mkdir -p "$out"

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# Open conflicts, smallest fields only (the full records stay in data/).
if compgen -G "$data/conflicts/*.jsonl" >/dev/null; then
    cat "$data"/conflicts/*.jsonl | jq -c 'select(.status == "open") | {id, kind, platform, summary}' >"$tmp/open.jsonl"
else
    : >"$tmp/open.jsonl"
fi
if compgen -G "$root/decisions/*.jsonl" >/dev/null; then
    cat "$root"/decisions/*.jsonl | jq -c . >"$tmp/decisions.jsonl"
else
    : >"$tmp/decisions.jsonl"
fi

# One entry per data commit: the summary as it was then.
: >"$tmp/history.jsonl"
if git -C "$root" rev-parse -q --verify HEAD >/dev/null 2>&1; then
    git -C "$root" log -n 90 --format='%H %cs' -- data/summary.json | while read -r sha day; do
        git -C "$root" show "$sha:data/summary.json" 2>/dev/null |
            jq -c --arg day "$day" --arg sha "${sha:0:7}" '{day: $day, commit: $sha, summary: .}' >>"$tmp/history.jsonl" || true
    done
fi

[ -f "$data/summary.json" ] && cp "$data/summary.json" "$tmp/summary.json" || echo null >"$tmp/summary.json"
[ -f "$data/platforms.json" ] && cp "$data/platforms.json" "$tmp/platforms.json" || grep -v "^#" "$root/curated/platforms.tsv" | jq -R -s -c '[split("\n")[] | select(length > 0) | split("\t") | {id: .[0], kind: .[1], name: .[2], maker: .[3]}]' >"$tmp/platforms.json"

jq -n -c \
    --arg generated "$(date -u +%Y-%m-%dT%H:%MZ)" \
    --arg repo "${GITHUB_REPOSITORY:-DarkCTO/GameAtlas}" \
    --slurpfile summary "$tmp/summary.json" \
    --slurpfile platforms "$tmp/platforms.json" \
    --slurpfile open "$tmp/open.jsonl" \
    --slurpfile decisions "$tmp/decisions.jsonl" \
    --slurpfile history "$tmp/history.jsonl" \
    '{generated: $generated, repo: $repo, summary: $summary[0],
      platforms: [$platforms[0][] | {id, name, kind, maker, releases, games, games_undumped, conflicts_open}],
      open: $open, decisions: $decisions, history: $history}' >"$out/site.json"
# The game browser (see site/pages.awk): one file of games per platform (or
# per initial on big platforms) with their releases, and a search index
# split by the first two letters of each title word. jq streams compact rows,
# awk joins games to releases, one sort orders every file.
rm -rf "$out/p" "$out/s" "$out/w" "$out/search.json"; mkdir -p "$out/p" "$out/s" "$out/w"
if [ -d "$data/games" ]; then
    find "$data/releases" -name '*.jsonl' -exec cat {} + | jq -r '.id + "\t" + ({id, n: .name, sy: .system, r: .regions, l: .languages, s: .status,
        v: .version, ra: .retroachievements, f: [.files[]? | {n: (.name // ("." + (.ext // "?"))), s: .size, c: .crc32, h: .sha1}]}
        | with_entries(select(.value != null and .value != [] and .value != false)) | tojson)' > "$tmp/releases.tsv"
    find "$data/games" -name '*.jsonl' -exec cat {} + | jq -r '[.platform, .id, .title, (.year // ""), (.releases | length),
        (if .dumped != false then "" elif .igdb_type == "Mod" then "m" elif .igdb_status == "Cancelled" then "c" else "u" end),
        (.releases | join(" ")),
        ({id, t: .title, tl: .title_local, y: .year, d: .developer, p: .publisher, w: .wikidata, ig: .igdb, m: .media, ld: .lead,
          ty: .igdb_type, st: .igdb_status, wk: .work, du: (.dumped != false)} | with_entries(select(.value != null)) | tojson),
        (.work // "")]
        | map(tostring | gsub("[\t\n\r]"; " ")) | join("\t")' > "$tmp/games.tsv"
    find "$data/works" -name '*.jsonl' -exec cat {} + | jq -r '[.id, (.title // .label // .igdb_game.name // "")] | map(tostring | gsub("[\t\n\r]"; " ")) | join("\t")' > "$tmp/works.tsv"
    LC_ALL=C awk -f "$root/lib/json.awk" -f "$root/lib/names.awk" -f "$root/site/pages.awk" \
        "$tmp/releases.tsv" "$tmp/works.tsv" "$tmp/games.tsv" "$tmp/games.tsv" 2> "$tmp/split.tsv" |
        LC_ALL=C sort -t$'\t' -k1,1 -k2,2 -S 25% |
        LC_ALL=C awk -F'\t' -v out="$out" '
            $1 != path { if (path != "") { print "]" > f; close(f) } path = $1; f = out "/" path; d = f; sub(/\/[^\/]*$/, "", d)
                         if (!(d in made)) { system("mkdir -p \"" d "\""); made[d] = 1 } printf "[" > f; sep = "" }
            { i = index($0, "\t"); j = index(substr($0, i + 1), "\t"); printf "%s%s", sep, substr($0, i + j + 1) > f; sep = "," }
            END { if (path != "") print "]" > f }'
    while IFS=$'\t' read -r path _ json; do printf '%s\n' "$json" > "$out/$path"; done < "$tmp/split.tsv"
fi

touch "$out/.nojekyll"
echo "site: $out ($(jq '.platforms | length' "$out/site.json") platforms, $(jq '.open | length' "$out/site.json") open conflicts)"
# The page carries its data, so it renders without a second request.
sed 's#</#<\\/#g' "$out/site.json" >"$tmp/embed.json"
awk -v f="$tmp/embed.json" '/@DATA@/ { while ((getline l < f) > 0) d = d l; sub(/@DATA@/, ""); i = index($0, "<script type=\"application/json\" id=\"data\">") + 42; print substr($0, 1, i - 1) d substr($0, i); next } 1' "$root/site/index.html" >"$out/index.html"
