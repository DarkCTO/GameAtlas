# GameAtlas fetchers: each downloads one source into $GA_CACHE.

# ---------------------------------------------------------------- No-Intro
# DAT-o-MATIC's daily DB export of every set. The site asks every visitor to
# accept its terms (https://datomatic.no-intro.org/terms.html); the owner of
# this repository has. Its Data Usage License allows any lawful reuse.

csrf_of() { grep -o 'name="csrf_token" value="[0-9a-f]*"' | head -n1 | sed 's/.*value="//; s/"$//'; }

fetch_nointro() {
    local dir="$GA_CACHE/nointro" jar page tok url id name
    mkdir -p "$dir"; jar="$GA_TMP/nointro.jar"
    url="$GA_NOINTRO?page=download&op=daily&s=64"
    page="$(http -c "$jar" -b "$jar" "$url")" || { log "No-Intro: no answer from $url"; return 1; }
    if grep -q 'name="terms_accept"' <<< "$page"; then
        tok="$(csrf_of <<< "$page")"
        page="$(http -c "$jar" -b "$jar" --data-urlencode "csrf_token=$tok" \
            --data-urlencode "terms_accept=I accept" "$url")" || { log "No-Intro: accepting the terms failed"; return 1; }
    fi
    tok="$(csrf_of <<< "$page")"
    [ -n "$tok" ] || { log "No-Intro: DAT-o-MATIC changed (no csrf_token)"; return 1; }
    # Type DB; sets No-Intro, Source Code, Unofficial, Non-Redump, Non-Game;
    # standard and aftermarket dumps.
    page="$(http -c "$jar" -b "$jar" -D "$GA_TMP/ni.hdr" --data-urlencode "csrf_token=$tok" \
        -d dat_type=db -d 'set[1]=Ok' -d 'set[2]=Ok' -d 'set[3]=Ok' -d 'set[4]=Ok' -d 'set[5]=Ok' \
        -d include_standard=Ok -d include_aftermarket=Ok -d download_request=Request "$url")" \
        || { log "No-Intro: the pack request failed"; return 1; }
    id="$( { printf '%s\n' "$page"; cat "$GA_TMP/ni.hdr"; } | grep -o 'download=[0-9]*' | head -n1 | cut -d= -f2)"
    [ -n "$id" ] || { log "No-Intro: DAT-o-MATIC changed (no prepared download)"; return 1; }
    tok="$(csrf_of <<< "$page")"
    http -c "$jar" -b "$jar" -D "$GA_TMP/ni2.hdr" -o "$GA_TMP/ni.zip" -m 1800 \
        --data-urlencode "csrf_token=$tok" --data-urlencode 'download_file=Download!!' \
        "$GA_NOINTRO?page=manager&download=$id" || { log "No-Intro: the download failed"; return 1; }
    [ "$(head -c 2 "$GA_TMP/ni.zip")" = PK ] && unzip -tqq "$GA_TMP/ni.zip" \
        || { log "No-Intro: the download isn't a whole zip"; return 1; }
    name="$(tr -d '\r' < "$GA_TMP/ni2.hdr" | sed -n 's/^[Cc]ontent-[Dd]isposition:.*filename="\([^"]*\)".*/\1/p' | tail -n1)"
    mv -f "$GA_TMP/ni.zip" "$dir/daily-db.zip" && printf '%s\n' "$name" > "$dir/daily-db.name"
    log "No-Intro: $(( $(stat -c %s "$dir/daily-db.zip") / 1048576 )) MiB, ${name:-unnamed}"
}

# ---------------------------------------------------------------- Redump
# Every system's DAT from redump.info (Redump moved there from redump.org).
# Redump calls its metadata public domain.

fetch_redump() {
    local dir="$GA_CACHE/redump" codes code n=0 failed=0
    mkdir -p "$dir"
    codes="$(http "$GA_REDUMP/downloads" | grep -o 'href="/datfile/[A-Za-z0-9_-]*' | cut -d/ -f3 | sort -u)"
    [ -n "$codes" ] || { log "Redump: no DATs listed on $GA_REDUMP/downloads"; return 1; }
    for code in $codes; do
        if http -m 900 -o "$GA_TMP/rd.zip" "$GA_REDUMP/datfile/$code" && [ "$(head -c 2 "$GA_TMP/rd.zip")" = PK ] \
            && unzip -tqq "$GA_TMP/rd.zip"; then
            mv -f "$GA_TMP/rd.zip" "$dir/$code.zip"; n=$((n + 1))
        else
            log "Redump: $code failed, keeping the cached copy"; failed=1
        fi
    done
    log "Redump: $n DATs"
    return "$failed"
}

# ---------------------------------------------------------------- Retool data
# Retool's clone lists and metadata, kept alive by alucryd/oxyromon-metadata
# (BSD-3-Clause), plus its RetroAchievements and MIA lists.

fetch_retool() {
    local dir="$GA_CACHE/retool-data"
    if [ -d "$dir/.git" ]; then
        git -C "$dir" fetch -q --depth 1 origin && git -C "$dir" reset -q --hard FETCH_HEAD || return 1
    else
        git clone -q --depth 1 "$GA_RETOOL_REPO" "$dir" || return 1
    fi
    log "Retool data: $GA_RETOOL_REPO at $(git -C "$dir" rev-parse --short=12 HEAD)"
}

# ---------------------------------------------------------------- Wikidata
# Per platform QID: its games (video games, compilations, expansions) with
# labels, platforms, first date and other databases' IDs; then companies,
# genres and series as QIDs, named in one batch at the end. CC0.

WD_TYPES='wd:Q7889 wd:Q4393107 wd:Q865493'

wd_query() {
    http -m 180 -H 'Accept: application/sparql-results+json' --data-urlencode "query=$1" "$GA_WIKIDATA"
}

wd_games() {   # wd_games <qid> > items JSON array
    # Results go through files: a big platform's JSON is over the limit of a
    # command-line argument.
    local q="$1" a="$GA_TMP/wd.$1.a" b="$GA_TMP/wd.$1.b"
    wd_query "SELECT ?g (SAMPLE(?en) AS ?le) (SAMPLE(?mul) AS ?lm) (SAMPLE(?ja) AS ?lj)
  (GROUP_CONCAT(DISTINCT ?alias; separator=\"\\u001f\") AS ?aliases)
  (GROUP_CONCAT(DISTINCT STRAFTER(STR(?p), \"entity/\"); separator=\" \") AS ?platforms)
  (MIN(?date) AS ?d) (GROUP_CONCAT(DISTINCT ?rd; separator=\" \") AS ?redump)
  (SAMPLE(?igdb) AS ?ig) (SAMPLE(?moby) AS ?mb) (SAMPLE(?ra) AS ?rach) (SAMPLE(?ss) AS ?scr)
WHERE {
  VALUES ?t { $WD_TYPES } ?g wdt:P31 ?t; wdt:P400 wd:$q. ?g wdt:P400 ?p.
  OPTIONAL { ?g rdfs:label ?en FILTER(LANG(?en) = \"en\") }
  OPTIONAL { ?g rdfs:label ?mul FILTER(LANG(?mul) = \"mul\") }
  OPTIONAL { ?g rdfs:label ?ja FILTER(LANG(?ja) = \"ja\") }
  OPTIONAL { ?g skos:altLabel ?alias FILTER(LANG(?alias) IN (\"en\", \"mul\")) }
  OPTIONAL { ?g wdt:P577 ?date } OPTIONAL { ?g wdt:P5290 ?rd } OPTIONAL { ?g wdt:P5794 ?igdb }
  OPTIONAL { ?g wdt:P11688 ?moby } OPTIONAL { ?g wdt:P11393 ?ra } OPTIONAL { ?g wdt:P7756 ?ss }
} GROUP BY ?g" > "$a" || return 1
    wd_query "SELECT ?g ?prop ?v WHERE {
  VALUES ?t { $WD_TYPES } ?g wdt:P31 ?t; wdt:P400 wd:$q.
  { ?g wdt:P178 ?v. BIND(\"developers\" AS ?prop) } UNION { ?g wdt:P123 ?v. BIND(\"publishers\" AS ?prop) } UNION
  { ?g wdt:P136 ?v. BIND(\"genres\" AS ?prop) } UNION { ?g wdt:P179 ?v. BIND(\"series\" AS ?prop) } }" > "$b" || return 1
    jq -n --slurpfile A "$a" --slurpfile B "$b" '$A[0] as $a | $B[0] as $b |
      def v($k): .[$k].value // null;
      def q: if . then split("/")[-1] else null end;
      ($b.results.bindings | map({g: (v("g") | q), p: v("prop"), v: (v("v") | q)}) | group_by(.g)
        | map({key: .[0].g, value: (group_by(.p) | map({key: .[0].p, value: (map(.v) | unique)}) | from_entries)}) | from_entries) as $rel
      | [$a.results.bindings[] | (v("g") | q) as $id | {
          id: $id, label: (v("le") // v("lm") // v("lj")), label_ja: v("lj"),
          aliases: ((v("aliases") // "") | split("\u001f") | map(select(. != "")) | unique),
          platforms: ((v("platforms") // "") | split(" ") | map(select(. != "")) | sort),
          date: (v("d") | if . then .[0:10] else null end),
          redump: ((v("redump") // "") | split(" ") | map(select(. != "")) | sort),
          igdb: v("ig"), mobygames: v("mb"), retroachievements: v("rach"), screenscraper: v("scr"),
          developers: ($rel[$id].developers // []), publishers: ($rel[$id].publishers // []),
          genres: ($rel[$id].genres // []), series: ($rel[$id].series // []) }]'
}

fetch_wikidata() {
    local dir="$GA_CACHE/wikidata" qid pid items failed=0 todo
    mkdir -p "$dir"
    while IFS=$'\t' read -r pid qid; do
        # GAMEATLAS_WIKIDATA_MISSING=1: only platforms not in the cache yet.
        [ -n "${GAMEATLAS_WIKIDATA_MISSING:-}" ] && [ -s "$dir/$qid.json" ] && continue
        if wd_games "$qid" > "$GA_TMP/wd.items" && [ -s "$GA_TMP/wd.items" ]; then
            jq -n --arg q "$qid" --arg d "$(date -u +%F)" --slurpfile i "$GA_TMP/wd.items" '{qid: $q, fetched: $d, items: $i[0]}' > "$dir/$qid.json.tmp" \
                && mv -f "$dir/$qid.json.tmp" "$dir/$qid.json"
            log "  Wikidata $qid ($pid): $(jq length "$GA_TMP/wd.items") games"
        else
            log "  Wikidata $qid ($pid): failed, keeping the cached copy"; failed=1
        fi
    done < <(awk -F'\t' '!/^#/ && NF == 6 { n = split($5, q, " "); for (i = 1; i <= n; i++) if (!seen[q[i]]++) print $1 "\t" q[i] }' "$GA_ROOT/curated/platforms.tsv")
    # Names of the companies, genres and series, 400 QIDs a query.
    [ -f "$dir/labels.json" ] || echo '{}' > "$dir/labels.json"
    todo="$(jq -r -s --slurpfile have "$dir/labels.json" '[.[].items[] | .developers[], .publishers[], .genres[], .series[]]
        | unique - ($have[0] | to_entries | map(select(.value)) | map(.key)) | .[]' "$dir"/Q*.json)"
    if [ -n "$todo" ]; then
        printf '%s\n' "$todo" | split -l 400 - "$GA_TMP/wdl."
        local f out
        for f in "$GA_TMP"/wdl.*; do
            wd_query "SELECT ?v (SAMPLE(?l) AS ?label) WHERE { VALUES ?v { $(sed 's/^/wd:/' "$f" | tr '\n' ' ') }
  ?v rdfs:label ?l FILTER(LANG(?l) IN (\"en\", \"mul\")) } GROUP BY ?v" > "$GA_TMP/wd.labels" || { failed=1; continue; }
            jq --slurpfile R "$GA_TMP/wd.labels" '$R[0] as $r | . + ($r.results.bindings | map({key: (.v.value | split("/")[-1]), value: .label.value}) | from_entries)' \
                "$dir/labels.json" > "$dir/labels.json.tmp" && mv -f "$dir/labels.json.tmp" "$dir/labels.json"
        done
    fi
    return "$failed"
}
