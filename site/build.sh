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
# The game browser: one search index of every game, and one file per
# platform with its games and their releases (names, regions, languages,
# status, files with size, CRC32 and SHA-1), fetched when opened.
rm -rf "$out/p"; mkdir -p "$out/p"
if [ -d "$data/games" ]; then
    find "$data/games" -name '*.jsonl' -exec cat {} + |
        jq -n -c 'reduce inputs as $g ({}; .[$g.platform] += [[$g.title, ($g.year // 0 | tonumber? // 0), ($g.releases | length), $g.id[($g.platform | length) + 1:]]])' > "$out/search.json"
    jq -r '.[] | select(.games > 0) | .id' "$tmp/platforms.json" | while IFS= read -r pid; do
        jq -n -c --slurpfile g <(find "$data/games" -path "$data/games/$pid.jsonl" -o -path "$data/games/$pid/*.jsonl" | xargs -r cat) \
            --slurpfile r <(find "$data/releases" -path "$data/releases/$pid.jsonl" -o -path "$data/releases/$pid/*.jsonl" | xargs -r cat) '
            ($r | map({key: .id, value: ({id: .id, n: .name, sy: .system, r: .regions, l: .languages, s: .status, v: .version, ra: .retroachievements,
                f: [.files[]? | {n: (.name // ("." + (.ext // "?"))), s: .size, c: .crc32, h: .sha1}]}
                | with_entries(select(.value != null and .value != [])))}) | from_entries) as $R
            | [$g[] | {id, t: .title, tl: .title_local, y: .year, d: .developer, p: .publisher, w: .wikidata, ig: .igdb, m: .media, ld: .lead, wk: .work,
                du: (.dumped // true), rel: [.releases[] | $R[.] // empty]} | with_entries(select(.value != null)) ]
            | sort_by(.t | ascii_downcase)' > "$out/p/$pid.json"
        # Over 2 MB: one file per initial of the game id (a-z, 0, _), as in data/.
        if [ "$(stat -c %s "$out/p/$pid.json")" -gt 2000000 ]; then
            mkdir -p "$out/p/$pid"
            jq -c --arg pid "$pid" 'group_by(.id[($pid | length) + 1:][0:1] | if test("[a-z]") then . elif test("[0-9]") then "0" else "_" end)
                | .[] | [(.[0].id[($pid | length) + 1:][0:1] | if test("[a-z]") then . elif test("[0-9]") then "0" else "_" end), .]' "$out/p/$pid.json" |
                while IFS= read -r line; do
                    jq -c '.[1]' <<< "$line" > "$out/p/$pid/$(jq -r '.[0]' <<< "$line").json"
                done
            echo '{"split":true}' > "$out/p/$pid.json"
        fi
    done
else
    echo '[]' > "$out/search.json"
fi

touch "$out/.nojekyll"
echo "site: $out ($(jq '.platforms | length' "$out/site.json") platforms, $(jq '.open | length' "$out/site.json") open conflicts)"
# The page carries its data, so it renders without a second request.
sed 's#</#<\\/#g' "$out/site.json" >"$tmp/embed.json"
awk -v f="$tmp/embed.json" '/@DATA@/ { while ((getline l < f) > 0) d = d l; sub(/@DATA@/, ""); i = index($0, "<script type=\"application/json\" id=\"data\">") + 42; print substr($0, 1, i - 1) d substr($0, i); next } 1' "$root/site/index.html" >"$out/index.html"
