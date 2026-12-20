# GameAtlas shared helpers: paths, logging, HTTP. Sourced by gameatlas.

GA_ROOT="${GA_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
GA_UA="GameAtlas/0.1 (+https://github.com/DarkCTO/GameAtlas)"
GA_CACHE="${GAMEATLAS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gameatlas}"
GA_DATA="${GAMEATLAS_DATA:-$GA_ROOT/data}"
GA_DECISIONS="${GAMEATLAS_DECISIONS:-$GA_ROOT/decisions}"
GA_RETOOL_REPO="${GAMEATLAS_RETOOL_REPO:-https://github.com/alucryd/oxyromon-metadata.git}"
GA_NOINTRO="${GAMEATLAS_NOINTRO_URL:-https://datomatic.no-intro.org/index.php}"
GA_REDUMP="${GAMEATLAS_REDUMP_URL:-https://redump.info}"
GA_WIKIDATA="${GAMEATLAS_WIKIDATA_URL:-https://query.wikidata.org/sparql}"

log() { printf '%s\n' "$*" >&2; }
die() { log "gameatlas: $*"; exit 1; }

need() {
    local t missing=()
    for t in "$@"; do command -v "$t" > /dev/null || missing+=("$t"); done
    [ ${#missing[@]} -eq 0 ] || die "needs ${missing[*]}"
    awk --version 2> /dev/null | grep -q 'GNU Awk' || die "needs GNU awk (gawk) as awk"
}

# http <curl args...> - curl with our user agent, retries and a pause between
# requests, so no site sees a burst from us.
GA_PAUSE="${GA_PAUSE:-1}"
http() {
    sleep "$GA_PAUSE"
    curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors -A "$GA_UA" "$@"
}

# The working directory for one run, removed on exit.
ga_tmp() {
    GA_TMP="$(mktemp -d "${TMPDIR:-/tmp}/gameatlas.XXXXXX")" || die "no temp dir"
    if [ -n "${GAMEATLAS_KEEP:-}" ]; then log "keeping $GA_TMP"; else trap 'rm -rf "$GA_TMP"' EXIT; fi
}
