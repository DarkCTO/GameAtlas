# The page's game files, in one pass. Input: releases.tsv ("id<TAB>compact
# JSON"), works.tsv ("id<TAB>title"), then games.tsv twice (platform id
# title year releases flag release-ids game-JSON work): the first pass
# counts each platform's games. Output: "path<TAB>sort key<TAB>JSON" lines,
# written as JSON arrays by the caller:
#   p/<platform>.json, or p/<platform>/<initial>.json over SPLIT games
#       (<two initials> over SPLIT2; p/<platform>.json then says {"split": 1 or 2}):
#       the games with their releases
#   w/<hash>.json: works as [id, title, year, [game ids]], filed by a hash
#       of the id (see whash, and the page's copy of it)
#   s/<two letters>.json: search entries, one per work: [title, work id,
#       year, releases, flag, "platform platform", other titles], filed
#       under the first two letters of every word of every title, so a
#       search loads one small file.
BEGIN {
    FS = OFS = "\t"; SPLIT = 3000; SPLIT2 = 50000; WBUCKETS = 2048
    n = split("the of and an in to for on de la le les der die das no wo ni", w, " "); for (i = 1; i <= n; i++) STOP[w[i]] = 1
    for (i = 0; i < 256; i++) ORD[sprintf("%c", i)] = i
}
FILENAME ~ /releases\.tsv$/ { R[$1] = substr($0, length($1) + 2); next }
FILENAME ~ /works\.tsv$/ { WT[$1] = $2; next }
FILENAME ~ /games\.tsv$/ && FNR == 1 { pass++ }
pass == 1 { CNT[$1]++; next }
{
    pid = $1; id = $2; title = $3; suffix = substr(id, length(pid) + 2); wk = $9
    # Big platforms: one file per initial, or per two letters over SPLIT2.
    if (CNT[pid] > SPLIT2) { SPLITP[pid] = 2; path = "p/" pid "/" shard(substr(suffix, 1, 1)) shard(substr(suffix, 2, 1)) ".json" }
    else if (CNT[pid] > SPLIT) { SPLITP[pid] = 1; path = "p/" pid "/" shard(substr(suffix, 1, 1)) ".json" }
    else path = "p/" pid ".json"
    rel = ""; n = split($7, ids, " ")
    for (i = 1; i <= n; i++) if (ids[i] in R) rel = rel (rel != "" ? "," : "") R[ids[i]]
    print path, tolower(title), substr($8, 1, length($8) - 1) ",\"rel\":[" rel "]}"
    if (wk == "") wk = id
    if (!(wk in WG)) { NW++; WORDER[NW] = wk; WF[wk] = $6 }
    WG[wk] = WG[wk] (WG[wk] != "" ? "," : "") jstr(id)
    if (index(" " WP[wk] " ", " " pid " ") == 0) WP[wk] = WP[wk] (WP[wk] != "" ? " " : "") pid
    WN[wk] += $5
    if ($4 + 0 && (!WY[wk] || $4 + 0 < WY[wk])) WY[wk] = $4 + 0
    if ($6 == "") WF[wk] = ""   # dumped somewhere
    if (index("\037" WTS[wk] "\037", "\037" title "\037") == 0) WTS[wk] = WTS[wk] (WTS[wk] != "" ? "\037" : "") title
}
END {
    for (p in SPLITP) print "p/" p ".json", "-", "{\"split\":" SPLITP[p] "}" > "/dev/stderr"
    for (k = 1; k <= NW; k++) {
        wk = WORDER[k]
        nt = split(WTS[wk], ts, "\037")
        title = (wk in WT && WT[wk] != "") ? WT[wk] : ts[1]; key = tolower(title)
        print "w/" whash(wk) ".json", wk, "[" jstr(wk) "," jstr(title) "," (WY[wk] + 0) ",[" WG[wk] "]]"
        others = ""; for (i = 1; i <= nt; i++) if (ts[i] != title) others = others (others != "" ? " / " : "") ts[i]
        entry = "[" jstr(title) "," jstr(wk) "," (WY[wk] + 0) "," (WN[wk] + 0) "," jstr(WF[wk]) "," jstr(WP[wk]) "," jstr(others) "]"
        delete seen
        for (j = 0; j <= nt; j++) {
            t = tolower(unaccent(j ? ts[j] : title)); gsub(/&/, " and ", t)
            m = split(t, ws, /[^a-z0-9\200-\377]+/)
            for (i = 1; i <= m; i++) {
                if (length(ws[i]) < 2 || (ws[i] in STOP)) continue
                b = (ws[i] ~ /^[a-z0-9][a-z0-9]/) ? substr(ws[i], 1, 2) : "__"
                if (!(b in seen)) { seen[b] = 1; print "s/" b ".json", key, entry }
            }
        }
    }
}
function shard(c) { return c ~ /[a-z]/ ? c : c ~ /[0-9]/ ? "0" : "_" }
# The page computes the same: h = (h * 31 + byte) % 2048 over the id's UTF-8.
function whash(s,    h, i, n) { h = 0; n = length(s); for (i = 1; i <= n; i++) h = (h * 31 + ORD[substr(s, i, 1)]) % WBUCKETS; return sprintf("%03x", h) }
