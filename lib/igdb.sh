# IGDB (igdb.com, Twitch): every game it knows, with alternative names,
# release dates per platform, companies, genres and franchises. Used under
# the Twitch Developer Services Agreement (non-commercial, attributed).
#
# Credentials: IGDB_CLIENT_ID and IGDB_CLIENT_SECRET from the environment
# (CI secrets), else from ~/.config/gameatlas/igdb.conf (KEY=value lines,
# chmod 600). They are never printed.

GA_IGDB="${GAMEATLAS_IGDB_URL:-https://api.igdb.com/v4}"
GA_TWITCH="${GAMEATLAS_TWITCH_URL:-https://id.twitch.tv/oauth2/token}"

igdb_credentials() {
    local conf="${XDG_CONFIG_HOME:-$HOME/.config}/gameatlas/igdb.conf" k v
    if [ -z "${IGDB_CLIENT_ID:-}" ] || [ -z "${IGDB_CLIENT_SECRET:-}" ]; then
        [ -f "$conf" ] || return 1
        # Read, not sourced: the file is data.
        while IFS='=' read -r k v; do
            v="${v%$'\r'}"; v="${v#\"}"; v="${v%\"}"; v="${v#\'}"; v="${v%\'}"
            case "$k" in
                IGDB_CLIENT_ID) IGDB_CLIENT_ID="$v" ;;
                IGDB_CLIENT_SECRET) IGDB_CLIENT_SECRET="$v" ;;
            esac
        done < "$conf"
    fi
    [ -n "${IGDB_CLIENT_ID:-}" ] && [ -n "${IGDB_CLIENT_SECRET:-}" ]
}

# igdb_token: an app access token. The secret goes in a POST body read from
# a file, so it never shows in a process list.
igdb_token() {
    local body="$GA_TMP/igdb.auth"
    ( umask 077; printf 'client_id=%s&client_secret=%s&grant_type=client_credentials' "$IGDB_CLIENT_ID" "$IGDB_CLIENT_SECRET" > "$body" )
    IGDB_TOKEN="$(http -X POST --data-binary "@$body" "$GA_TWITCH" | jq -r '.access_token // empty')"
    rm -f "$body"
    [ -n "$IGDB_TOKEN" ]
}

# igdb_query <endpoint> <apicalypse body> - headers from a file, for the
# same reason.
igdb_query() {
    local h="$GA_TMP/igdb.headers"
    [ -f "$h" ] || ( umask 077; printf 'Client-ID: %s\nAuthorization: Bearer %s\n' "$IGDB_CLIENT_ID" "$IGDB_TOKEN" > "$h" )
    http -H "@$h" -H 'Accept: application/json' --data-binary "$2" "$GA_IGDB/$1"
}

# igdb_dump <endpoint> <fields> [first last] > JSON lines: every record (with
# an id in first..last), 500 a request, in id order.
igdb_dump() {
    local ep="$1" fields="$2" last="${3:-0}" stop="${4:-}" page n range=""
    while :; do
        [ -n "$stop" ] && range=" & id <= $stop"
        page="$(igdb_query "$ep" "fields $fields; where id > $last$range; sort id asc; limit 500;")" || return 1
        n="$(jq 'length' <<< "$page")"
        [ "$n" -gt 0 ] || break
        jq -c '.[]' <<< "$page"
        last="$(jq '.[-1].id' <<< "$page")"
        [ "$n" -eq 500 ] || break
    done
}

# igdb_dump_parallel <endpoint> <fields> <workers>: the id range split
# between workers, each at 1 request a second (IGDB allows 4 a second).
igdb_dump_parallel() {
    local ep="$1" fields="$2" w="$3" top step i pids=() failed=0
    top="$(igdb_query "$ep" "fields id; sort id desc; limit 1;" | jq '.[0].id // 0')" || return 1
    step=$(((top + w) / w))
    for ((i = 0; i < w; i++)); do
        GA_PAUSE=1 igdb_dump "$ep" "$fields" $((i * step)) $(((i + 1) * step)) > "$GA_TMP/igdb.$ep.$i" & pids+=($!)
    done
    for i in "${pids[@]}"; do wait "$i" || failed=1; done
    [ "$failed" -eq 0 ] || return 1
    for ((i = 0; i < w; i++)); do cat "$GA_TMP/igdb.$ep.$i"; done
}

fetch_igdb() {
    local dir="$GA_CACHE/igdb" ep
    igdb_credentials || { log "IGDB: no credentials (IGDB_CLIENT_ID/IGDB_CLIENT_SECRET, or ~/.config/gameatlas/igdb.conf): skipped"; return 0; }
    igdb_token || { log "IGDB: Twitch refused the credentials"; return 1; }
    mkdir -p "$dir"
    local GA_PAUSE="${GA_IGDB_PAUSE:-0.3}"   # IGDB allows 4 requests a second
    declare -A FIELDS=(
        [release_date_regions]="region"
        [platforms]="name,abbreviation,alternative_name,slug,platform_family,platform_type,generation"
        [companies]="name"
        [genres]="name"
        [franchises]="name"
        [collections]="name"
        [game_types]="type"
        [game_statuses]="status"
        [games]="name,slug,url,first_release_date,game_type,game_status,parent_game,version_parent,version_title,platforms,genres,franchises,collections,alternative_names.name,alternative_names.comment,release_dates.date,release_dates.platform,release_dates.release_region,involved_companies.company,involved_companies.developer,involved_companies.publisher,involved_companies.porting,cover.image_id,screenshots.image_id,artworks.image_id,videos.video_id,videos.name"
    )
    for ep in platforms companies genres franchises collections game_types game_statuses release_date_regions games; do
        if if [ "$ep" = games ]; then igdb_dump_parallel games "${FIELDS[games]}" 4; else igdb_dump "$ep" "${FIELDS[$ep]}"; fi > "$dir/$ep.jsonl.tmp"; then
            mv -f "$dir/$ep.jsonl.tmp" "$dir/$ep.jsonl"
            log "  IGDB $ep: $(wc -l < "$dir/$ep.jsonl")"
        else
            rm -f "$dir/$ep.jsonl.tmp"
            log "  IGDB $ep: failed, keeping the cached copy"; return 1
        fi
    done
    date -u +%F > "$dir/fetched"
}
