# GameAtlas build. Reads the prepared tables, then the releases sorted by
# platform, and prints "path<TAB>sort key<TAB>JSON" lines for data/, plus
# statistics to -v stats=FILE.
#
# Tables (by file name): platforms.tsv clonelists.tsv clonelists_rx.tsv
# metadata.tsv annotations.tsv ra.tsv mia.tsv decisions.tsv wd_items.tsv
# wd_platform.tsv igdb_platforms.tsv igdb_games.tsv, then releases.tsv,
# sorted by platform. LC_ALL=C.

BEGIN {
    FS = "\t"; OFS = "\t"
    SHARD_OVER = 20000
    NRANK = split("decision annotation no-intro-checked no-intro redump-db name", RANK, " ")
    n = split("co ltd inc corp corporation company kk games game entertainment software soft studio studios " \
        "interactive the of and llc gmbh sa ag", _s, " ")
    for (i = 1; i <= n; i++) CSTOP[_s[i]] = 1
}

FNR == 1 { T = FILENAME; sub(/.*\//, "", T); sub(/\.tsv$/, "", T) }

# ---------------------------------------------------------------- tables
T == "platforms" && !/^#/ && NF == 6 {
    PNAME[$1] = $3; PKIND[$1] = $2
    n = split($6, s, "|"); for (i = 1; i <= n; i++) SRCNAME[s[i]] = $1
    next
}
T == "clonelists" {   # stem group term nameType filters
    k = ++NCL; CL_GROUP[k] = $2; CL_FILT[k] = $5
    if ($4 == "full") CLF[$1, $3] = k
    else if ($4 == "regionFree") CLR[$1, tolower($3)] = k
    else if ($4 == "regex") { NCL--; next }   # matched by grep -P: clonelists_rx
    else if (!(($1, tolower($3)) in CLS)) CLS[$1, tolower($3)] = k
    next
}
T == "clonelists_rx" { k = ++NCL; CL_GROUP[k] = $2; CL_FILT[k] = $5; if (!(($1, $3) in CLXM)) CLXM[$1, $3] = k; next }
T == "metadata" { META_L[$1, $2] = $3; META_N[$1, $2] = $4; next }
T == "annotations" { k = ++ANN_N[$1]; ANN_SHA[$1, k] = $2; ANN_L[$1, k] = $3; ANN_SRC[$1, k] = $4; ANN_HZ[$1, k] = $5; next }
T == "ra" { RA[$1, $2] = 1; next }
T == "mia" { MIA[$1, $2] = 1; next }
T == "decisions" {   # a game's decision also names its releases: game ids can shift
    DEC[$1] = $2; DEC_EV[$1] = $3; NDEC++
    n = split($4, s, " "); if (n) DECHAS[$1] = " " $4 " "
    for (i = 1; i <= n; i++) DECREL[substr($1, 1, index($1, ":") - 1), s[i]] = $1
    next
}
T == "wd_items" {   # qid label label_ja aliases(\037) date redump devs(\037) igdb-slug json-members
    WL[$1] = $2; WJ[$1] = $3; WA[$1] = $4; WDATE[$1] = $5; WDEV[$1] = $7; WIG[$1] = $8; WJSON[$1] = $9
    if ($8 != "") IGQ_[$8] = IGQ_[$8] " " $1
    n = split($6, s, " "); for (i = 1; i <= n; i++) RDQ[s[i]] = RDQ[s[i]] " " $1
    next
}
T == "wd_platform" { WP[$1] = WP[$1] " " $2; next }
T == "igdb_platforms" { if ($4 == 1 && !($2 in NEWP)) NEWP[$2] = $3 "\t" $5; next }   # igdb id, pid, name, new, kind, slug
T == "igdb_games" {   # id slug name alternative-names(\037) year pids devs(\037) porting(\037) media json type status parent
    IGS[$1] = $2; IGN[$1] = $3; IGA[$1] = $4; IGY[$1] = $5; IGDEV[$1] = $7; IGPORT[$1] = $8; IGM[$1] = $9; IGJ[$1] = $10; IGT[$1] = $11; IGST[$1] = $12; if ($13 != "") IGPAR[$1] = $13; if ($14 != "") IGANY[$1] = $14; IGBYSLUG[$2] = $1
    n = split($6, s, " "); for (i = 1; i <= n; i++) { IGP[s[i]] = IGP[s[i]] " " $1; IGPLAT[s[i]] = 1 }
    next
}

# ---------------------------------------------------------------- releases
T == "releases" {
    if ($1 != CUR) { if (CUR != "") flush(CUR); CUR = $1; NR_ = 0; delete ID2I }
    add_release()
    next
}

END {
    if (CUR != "") flush(CUR)
    for (ip in IGPLAT) if (!(ip in DONE)) { NR_ = 0; delete ID2I; flush(ip) }   # platforms only IGDB knows
    write_works()
    printf "summary\tdecisions\t%d\n", NDEC > stats
}

# Columns of releases.tsv: pid quals src sys sysver set number name title
# title_local regions regions_1g1r langs langchecked parent categories
# devstatus vers developer publisher year wikidata hashes serial json
function add_release(    r1g1r, hz, v, j, cl, _w, i, id, stem, claims, imp, lang, from, dis, k, n, h, f, sha, c, ann, g, st, ds) {
    i = ++NR_
    id = ($3 == "ni") ? "ni:" slug($4) ":" $7 : "rd:" $7
    ID2I[id] = i; RID[i] = id; RSRC[i] = $3; RSYS[i] = $4; RNAME[i] = $8; RNUM[i] = $7
    parse($8)
    stem = $4 ($3 == "ni" ? " (No-Intro)" : " (Redump)")
    RTITLE[i] = ($9 != "") ? $9 : P_title
    RTLOC[i] = ($10 != "") ? $10 : META_N[stem, $8]
    RREG[i] = ($11 != "") ? $11 : P_regions; gsub(/, /, ",", RREG[i])
    RPARENT[i] = ($15 == "") ? "" : ($3 == "ni" ? "ni:" slug($4) ":" $15 : "rd:" $15)
    RCATS[i] = $16; gsub(/, /, ",", RCATS[i])
    r1g1r = $12; gsub(/, */, ",", r1g1r)
    RDEV[i] = $19; RPUB[i] = $20; RYEAR[i] = $21; RWD[i] = $22

    # Hashes: SHA-1s for annotations, any hash for RetroAchievements and MIA.
    n = split($23, h, ";"); sha = ","; RRA[i] = 0; RMIA[i] = 0
    for (k = 1; k <= n; k++) {
        if (h[k] == "") continue
        split(tolower(h[k]), f, "[ ]")   # empty hashes keep their place
        if (f[1] != "") sha = sha f[1] ","
        if ((f[1] != "" && ($4, f[1]) in RA) || (f[2] != "" && ($4, f[2]) in RA)) RRA[i] = 1
        if (f[4] == "mia" || (f[3] != "" && (stem, f[3]) in MIA)) RMIA[i] = 1
    }

    # Languages: every source's claim, the strongest wins until a decision.
    claims = ""; NCLM = 0; delete CLM_F; delete CLM_V
    if ($3 == "ni" && $13 != "") claim($14 == 1 ? "no-intro-checked" : "no-intro", $13)
    if ($3 == "rd" && META_L[stem, $8] != "") claim("redump-db", META_L[stem, $8])
    if (P_langs != "") claim("name", P_langs)
    hz = ""
    for (k = 1; k <= ANN_N[stem]; k++) if (subset(ANN_SHA[stem, k], sha)) {
        if (ANN_L[stem, k] != "") claim("annotation", ANN_L[stem, k])
        hz = ANN_HZ[stem, k]; break
    }
    c = "languages:" id
    if (c in DEC) { v = DEC[c]; gsub(/[]["[:space:]]/, "", v); claim("decision", v) }
    lang = ""; from = ""
    for (k = 1; k <= NRANK && lang == ""; k++) for (j = 1; j <= NCLM; j++) if (CLM_F[j] == RANK[k]) { lang = CLM_V[j]; from = RANK[k]; break }
    imp = implied_langs(RREG[i])
    if (lang == "" && imp != "") { lang = imp; from = "region" }
    dis = 0
    for (j = 1; j <= NCLM; j++) if (CLM_F[j] != "decision") for (k = j + 1; k <= NCLM; k++)
        if (CLM_F[k] != "decision" && base_langs(CLM_V[j]) != base_langs(CLM_V[k])) dis = 1
    RLANG[i] = lang
    for (j = 1; j <= NCLM; j++) claims = claims (j > 1 ? "," : "") "{\"from\":" jstr(CLM_F[j]) ",\"value\":" jarr(CLM_V[j], ",") \
        (CLM_F[j] == "decision" ? ",\"note\":" jstr(DEC_EV[c]) : "") "}"
    if (imp != "") claims = claims (claims != "" ? "," : "") "{\"from\":\"region\",\"value\":" jarr(imp, ",") "}"
    if (dis) {
        cl = ""; for (j = 1; j <= NCLM; j++) if (CLM_F[j] != "decision") cl = cl (cl != "" ? "," : "") "{\"from\":" jstr(CLM_F[j]) ",\"value\":" jarr(CLM_V[j], ",") "}"
        conflict($1, c, "languages", jstr(id), RNAME[i] ": sources list different languages", cl)
    }

    # Retool's clone list.
    g = ""
    if ((stem, $8) in CLF) g = cl_group(CLF[stem, $8], $8)
    else if ((stem, tolower(P_free)) in CLR) g = cl_group(CLR[stem, tolower(P_free)], $8)
    else if ((stem, short_name($8)) in CLS) g = cl_group(CLS[stem, short_name($8)], $8)
    else if ((stem, $8) in CLXM) g = cl_group(CLXM[stem, $8], $8)
    RGROUP[i] = g

    # Development status: the name's tags and No-Intro's field.
    st = P_status; ds = tolower($17)
    split("beta:beta proto:proto alpha:alpha demo:demo trial:demo sample:demo promo:promo pirate:pirate", _w, " ")
    for (k in _w) { split(_w[k], f, ":"); if (index(ds, f[1]) && index("," st ",", "," f[2] ",") == 0) st = st (st != "" ? "," : "") f[2] }
    if (index("," RCATS[i] ",", ",Preproduction,") && st !~ /beta|proto|alpha/) st = st (st != "" ? "," : "") "preproduction"
    RSTAT[i] = st

    # Add-ons (DLC, updates, themes) belong to a game; title ids tie a
    # console's digital versions, add-ons and discs of one game together.
    RADD[i] = (RNAME[i] ~ /\((DLC|Addon|Add-On( Content)?( Disc)?|Update( Disc| [0-9]+)?|Themes?( Pack)?|Avatar( Item)?|Patch(es)?( [^)]*)?|Content Install Disc|Unlock Key)\)/)
    RTID[i] = title_ids($24, $25)
    RJSON[i] = mem("id", jstr(id)) mem("source", $3 == "ni" ? "\"no-intro\"" : "\"redump\"") mem("set", jstr($6)) \
        mem("system", jstr($4)) mem("distribution", jarr($2, ",")) mem("number", jstr($7)) mem("name", jstr($8)) \
        mem("title", jstr(RTITLE[i])) mem("title_local", jopt(RTLOC[i])) mem("regions", jarr(RREG[i], ",")) \
        mem("regions_1g1r", jarr(r1g1r, ",")) mem("languages", jarr(lang, ",")) mem("languages_from", jopt(from)) \
        mem("claims", claims != "" ? "{\"languages\":[" claims "]}" : "") mem("parent", jopt(RPARENT[i])) \
        mem("categories", jarr(RCATS[i], ",")) mem("status", jarr(st, ",")) \
        mem("version", jopt($18 != "" ? $18 : P_versions)) mem("disc", jopt(P_disc)) mem("serials", jopt($24)) \
        mem("developer", jopt($19)) mem("publisher", jopt($20)) mem("year", jopt($21)) mem("wikidata", jopt($22)) \
        mem("retool_group", jopt(g)) mem("addon", RADD[i] ? "true" : "") mem("retroachievements", RRA[i] ? "true" : "") mem("mia", RMIA[i] ? "true" : "") mem("refresh_rate", jopt(hz)) $25
}

function claim(from, value) { NCLM++; CLM_F[NCLM] = from; CLM_V[NCLM] = value; gsub(/, /, ",", CLM_V[NCLM]) }

function base_langs(v,    n, p, i, out, s) {   # Zh-Hant and Zh agree; order doesn't count
    n = split(v, p, ","); delete _b
    for (i = 1; i <= n; i++) { s = p[i]; sub(/-.*/, "", s); _b[s] = 1 }
    out = ""; n = asorti(_b, p); for (i = 1; i <= n; i++) out = out p[i] ","
    return out
}

function subset(list, have,    n, p, i) {   # every SHA-1 of list in ",a,b,"
    n = split(list, p, ","); if (n == 0) return 0
    for (i = 1; i <= n; i++) if (index(have, "," p[i] ",") == 0) return 0
    return 1
}

# The group, after the title's filters: "R<TAB>USA,Europe<TAB>group" (any of
# the name's regions) or "S<TAB>text<TAB>group" (in the name), "\036" between.
# Like Retool, the last filter that matches wins.
function cl_group(k, name,    g, n, f, i, kv, r, j, m) {
    g = CL_GROUP[k]
    if (CL_FILT[k] == "") return g
    n = split(CL_FILT[k], f, "\036")
    for (i = 1; i <= n; i++) {
        split(f[i], kv, "\035")
        if (kv[1] == "S") { if (index(name, kv[2])) g = kv[3]; continue }
        m = split(kv[2], r, ",")
        for (j = 1; j <= m; j++) if (index("," P_regions ",", "," r[j] ",")) { g = kv[3]; break }
    }
    return g
}

function conflict(pid, id, kind, subject, summary, claims) {
    if (DRY) return
    if (id in SEEN_C) return
    SEEN_C[id] = 1
    print "conflicts/" pid ".jsonl", nat(id), "{\"id\":" jstr(id) ",\"kind\":" jstr(kind) ",\"platform\":" jstr(pid) \
        ",\"subject\":" subject ",\"summary\":" jstr(summary) ",\"claims\":[" claims "],\"status\":" \
        (decided(id) ? "\"decided\"" : "\"open\"") "}"
    CK[kind, decided(id) ? "decided" : "open"]++
    if (!decided(id)) COPEN[pid]++
}

# ---------------------------------------------------------------- games
function lead_of(key,    n, m, i, best, bk, k, r, pos, regs, j) {
    if (KTYPE[key] == "ni" && (KROOT[key] in ID2I) && KOF[ID2I[KROOT[key]]] == key && !RADD[ID2I[KROOT[key]]]) return ID2I[KROOT[key]]
    n = split(KMEM[key], m, " "); best = ""
    for (i = 1; i <= n; i++) {
        r = m[i]; pos = 9; split(RREG[r], regs, ",")
        for (j in regs) if ((regs[j] in REGION_POS) && REGION_POS[regs[j]] < pos) pos = REGION_POS[regs[j]]
        k = (RADD[r] ? 1 : 0) (RSTAT[r] != "" ? 1 : 0) pos nat(RNAME[r])
        if (best == "" || k < bk) { best = r; bk = k }
    }
    return best
}

function flush(pid,    i, key, n, k, rg, keys, home, m, j, hl, here, c, d, target, idx, gid, base, lead, title, s, y, yr, cnt) {
    delete KMEM; delete KTYPE; delete KROOT; delete KOF; delete KN
    for (i = 1; i <= NR_; i++) {
        if (RSRC[i] == "ni") { root = (RPARENT[i] in ID2I) ? RPARENT[i] : RID[i]; key = "ni" SUBSEP RSYS[i] SUBSEP root; KTYPE[key] = "ni"; KROOT[key] = root }
        else { key = "rg" SUBSEP RSYS[i] SUBSEP tolower(RGROUP[i] != "" ? RGROUP[i] : group_name(RNAME[i])); KTYPE[key] = "rg"; KROOT[key] = key }
        kadd(key, i)
    }
    addons_join()

    # Where Retool's clone list and No-Intro's parent/clone disagree: a Retool
    # group whose No-Intro releases sit in more than one No-Intro game. Its
    # home is the game named like the group (else the largest); every release
    # outside it is a conflict of its own.
    delete RGK; delete RGM
    delete RGN; delete RGC; delete RGKEY
    for (i = 1; i <= NR_; i++) if (RSRC[i] == "ni" && RGROUP[i] != "") {
        rg = RSYS[i] "\035" RGROUP[i]
        RGM[rg] = RGM[rg] " " i
        if (!((rg, KOF[i]) in RGC)) RGKEY[rg, ++RGN[rg]] = KOF[i]
        RGC[rg, KOF[i]]++
    }
    delete MOVE
    for (rg in RGN) {
        n = RGN[rg]
        if (n < 2) continue
        split(rg, s, "\035"); home = ""
        for (j = 1; j <= n; j++) { k = RGKEY[rg, j]; if (group_name(RNAME[lead_of(k)]) == group_name(s[2]) && (home == "" || better(rg, k, home))) home = k }
        if (home == "") for (j = 1; j <= n; j++) { k = RGKEY[rg, j]; if (home == "" || better(rg, k, home)) home = k }
        hl = lead_of(home)
        m = split(RGM[rg], idx, " ")
        for (j = 1; j <= m; j++) {
            i = idx[j]; if (KOF[i] == home) continue
            here = lead_of(KOF[i]); c = "grouping:" RID[i]
            conflict(pid, c, "grouping", jstr(RID[i]), RNAME[i] ": No-Intro files it under " quo(RNAME[here]) \
                ", Retool's clone list under " quo(s[2]) " with " quo(RNAME[hl]),
                "{\"from\":\"no-intro\",\"value\":" jstr(RID[here]) ",\"name\":" jstr(RNAME[here]) "}," \
                "{\"from\":\"retool-clonelist\",\"value\":" jstr(RID[hl]) ",\"name\":" jstr(RNAME[hl]) ",\"group\":" jstr(s[2]) "}")
            MOVE[i] = home
        }
    }
    # Decisions: "retool" moves it to the clone list's game, "no-intro" keeps
    # it, a release id joins that release's game, null stands alone.
    for (i = 1; i <= NR_; i++) {
        c = "grouping:" RID[i]; if (!(c in DEC)) continue
        d = DEC[c]; gsub(/^"|"$/, "", d)
        if (d == "no-intro") continue
        kdel(KOF[i], i)
        if (d == "retool" && (i in MOVE)) kadd(MOVE[i], i)
        else if (d in ID2I) kadd(KOF[ID2I[d]], i)
        else { key = "decision" SUBSEP RSYS[i] SUBSEP RID[i]; KTYPE[key] = "decision"; KROOT[key] = RID[i]; kadd(key, i) }
    }

    name_games(pid)
    # Games here that Wikidata or IGDB know as one game are one game: the
    # demo, beta, PSN copy and disc of "Rock Band Unplugged" are one;
    # Resident Evil 4 and its remake (two Wikidata items) stay two.
    link_platform(pid, 1)
    if (same_link_join()) name_games(pid)
    link_platform(pid, 0)

    # Releases: one file, or one per initial on big platforms.
    for (i = 1; i <= NR_; i++) {
        if (NR_ <= SHARD_OVER) path = "releases/" pid ".jsonl"
        else { s1 = substr(RGAME[i], length(pid) + 2, 1); path = "releases/" pid "/" (s1 ~ /[a-z]/ ? s1 : s1 ~ /[0-9]/ ? "0" : "_") ".jsonl" }
        print path, nat(RID[i]), obj(RJSON[i] mem("game", jstr(RGAME[i])))
    }
    printf "platform\t%s\t%d\t%d\t%d\t%d\n", pid, NR_, GAMES[pid], COPEN[pid] + 0, UNDUMPED[pid] + 0 > stats
    DONE[pid] = 1
    TOTAL_R += NR_
}

# A game id not yet taken on the platform: the slug, else slug-2, slug-3...
# ("Gunman Clive" twice must not take "Gunman Clive 2"'s id).
function uniq_gid(pid, base,    n, id) {
    id = pid ":" base
    if (id in USED || id in RES) { n = (base in USEDN) ? USEDN[base] : 1; do id = pid ":" base "-" (++n); while (id in USED || id in RES); USEDN[base] = n }
    USED[id] = 1
    return id
}

function quo(s) { return "'" s "'" }
function kadd(key, i) { KMEM[key] = KMEM[key] " " i; KOF[i] = key; KN[key]++ }
function kdel(key, i) { KMEM[key] = substr(" " KMEM[key] " ", 1); sub(" " i " ", " ", KMEM[key]); gsub(/^ +| +$/, "", KMEM[key]); KN[key]-- }
function better(rg, a, b) { return RGC[rg, a] > RGC[rg, b] || (RGC[rg, a] == RGC[rg, b] && nat(KROOT[a]) < nat(KROOT[b])) }

function game(pid, gid, key, lead, title,    tl0, n, m, k, r, regs, langs, cats, rel, y, yr, wdc, rdi, titles, atitles, ra, tl, dev, pub, js) {
    n = split(KMEM[key], m, " "); delete _set; delete _dev; delete _pub
    rel = ""; regs = ""; langs = ""; cats = ""; yr = 0; wdc = ""; rdi = ""; titles = ""; ra = 0; tl = ""
    delete _ids; for (k = 1; k <= n; k++) _ids[nat(RID[m[k]])] = m[k]
    asorti(_ids, _o)
    for (k = 1; k <= n; k++) {
        r = _ids[_o[k]]; RGAME[r] = gid
        rel = rel (rel != "" ? "," : "") jstr(RID[r])
        regs = uniq_add(regs, RREG[r]); langs = uniq_add(langs, RLANG[r]); cats = uniq_add(cats, RCATS[r])
        y = year_of(RYEAR[r]); if (y && (!yr || y < yr)) yr = y
        if (RWD[r] != "") wdc = uniq_add(wdc, RWD[r])
        if (RSRC[r] == "rd") rdi = rdi " " RNUM[r]
        if (RRA[r]) ra = 1
        if (tl == "" && RTLOC[r] != "" && RSTAT[r] == "") tl = RTLOC[r]
        if (r == lead && RTLOC[r] != "") tl0 = RTLOC[r]
        # An add-on's title names the add-on ("Batman - Arkham Origins - A Cold
        # Cold Heart"), not the game: only when the game has nothing else.
        if (!RADD[r]) titles = uniq_add(titles, RTITLE[r] "\037" RTLOC[r] "\037" RGROUP[r], "\037")
        else atitles = uniq_add(atitles, RTITLE[r] "\037" RTLOC[r] "\037" RGROUP[r], "\037")
        # Developer and publisher: the lead's, else the most common among
        # clean releases (a pirate cart's publisher isn't the game's).
        if (RDEV[r] != "" && RSTAT[r] !~ /pirate/) { _dev[RDEV[r]] += (r == lead) ? 1000 : (RSTAT[r] == "") ? 10 : 1 }
        if (RPUB[r] != "" && RSTAT[r] !~ /pirate/) { _pub[RPUB[r]] += (r == lead) ? 1000 : (RSTAT[r] == "") ? 10 : 1 }
    }
    if (titles == "") titles = title   # add-ons only: the game they name
    dev = most(_dev); pub = most(_pub)
    if (tl0 != "") tl = tl0
    NG++; G_ID[NG] = gid; G_TITLE[NG] = title; G_TITLES[NG] = titles; G_WDC[NG] = wdc; G_RD[NG] = rdi; G_ATITLES[NG] = atitles
    G_YEAR[NG] = yr; G_DEV[NG] = dev; G_LEAD[NG] = lead
    # Discs that carry or accompany other games never join one by its link.
    G_SOLO[NG] = ("," cats ",") ~ /,(Coverdiscs|Covermount|Magazines|Bonus Discs|Multimedia|Video|Audio|Documents|Manuals|Guides),/
    G_JSON[NG] = mem("id", jstr(gid)) mem("platform", jstr(pid)) mem("title", jstr(title)) mem("title_local", jopt(tl)) \
        mem("lead", jstr(RID[lead])) mem("releases", "[" rel "]") mem("regions", jarr(sorted(regs), ",")) \
        mem("languages", jarr(sorted(langs), ",")) mem("categories", jarr(sorted(cats), ",")) \
        mem("year", yr ? "\"" yr "\"" : "") mem("developer", jopt(dev)) mem("publisher", jopt(pub)) \
        mem("wikidata_claims", jarr(sorted(wdc), ",")) mem("retroachievements", ra ? "true" : "") \
        mem("titles", jarr(sorted(titles, "\037"), "\037"))
}

function uniq_add(list, add, sep,    n, p, i) {
    if (sep == "") sep = ","
    n = split(add, p, sep)
    for (i = 1; i <= n; i++) if (p[i] != "" && index(sep list sep, sep p[i] sep) == 0) list = list (list != "" ? sep : "") p[i]
    return list
}

function sorted(list, sep,    n, p, i, out) {
    if (sep == "") sep = ","
    n = split(list, p, sep); asort(p); out = ""
    for (i = 1; i <= n; i++) out = out (i > 1 ? sep : "") p[i]
    return out
}

function most(arr,    k, best, bn) { best = ""; bn = 0; for (k in arr) if (arr[k] > bn || (arr[k] == bn && k < best)) { best = k; bn = arr[k] } return best }

# ---------------------------------------------------------------- works
# Each game is linked to a Wikidata item (No-Intro's claim, Wikidata's
# Redump ID, else a unique title match) and to an IGDB game (the Wikidata
# item's IGDB ID, else a unique title match on the platform). The work is
# the Wikidata item, else the IGDB game, else the game alone. IGDB games
# with no dump on the platform become games without releases.
function link_platform(pid, dry,    wd_dev, ig_dev, w, n, qs, i, k, nt, ts, key, ns, nh, q, c, claims, link, wy, iy, ey, gy, mine, theirs, cl, wa, ig, igl, xi, xport, nih, d, total, path, gid, base, js) {
    DRY = dry
    delete KEYQ; delete KEYI; delete IGUSED
    n = split(WP[pid], qs, " ")
    for (i = 1; i <= n; i++) {
        q = qs[i]
        nt = split(WL[q] "\037" WJ[q] "\037" WA[q], ts, "\037")
        for (k = 1; k <= nt; k++) if (ts[k] != "") { key = match_key(ts[k]); if (index(KEYQ[key] " ", " " q " ") == 0) KEYQ[key] = KEYQ[key] " " q }
    }
    n = split(IGP[pid], qs, " ")
    for (i = 1; i <= n; i++) {
        ig = qs[i]
        nt = split(IGN[ig] "\037" IGA[ig], ts, "\037")
        for (k = 1; k <= nt; k++) if (ts[k] != "") { key = match_key(ts[k]); if (index(KEYI[key] " ", " " ig " ") == 0) KEYI[key] = KEYI[key] " " ig }
    }
    # This platform's IGDB game for each original (its own port entry),
    # when there is exactly one.
    delete ROOTON; n = split(IGP[pid], qs, " ")
    for (i = 1; i <= n; i++) { k = igroot(qs[i]); ROOTON[k] = (k in ROOTON) ? "" : qs[i] }
    NOUT = 0; delete OUT_ID; delete OUT_JS; delete DUMPKEY; delete ALSO
    for (i = 1; i <= NG; i++) {
        # Wikidata
        delete STRONG; ns = 0; claims = ""
        nt = split(G_WDC[i], ts, ","); for (k = 1; k <= nt; k++) if (!(ts[k] in STRONG)) { STRONG[ts[k]] = "no-intro"; ns++ }
        nt = split(G_RD[i], ts, " ")
        for (k = 1; k <= nt; k++) { split(RDQ[ts[k]], wa, " "); for (c in wa) if (wa[c] != "") { if (!(wa[c] in STRONG)) { STRONG[wa[c]] = "wikidata-redump-id"; ns++ } } }
        delete HITS; nh = 0; delete IHITS; nih = 0
        nt = split(G_TITLES[i], ts, "\037")
        for (k = 1; k <= nt; k++) if (ts[k] != "") {
            key = match_key(ts[k])
            split(KEYQ[key], wa, " "); for (c in wa) if (wa[c] != "" && !(wa[c] in HITS)) { HITS[wa[c]] = 1; nh++ }
            split(KEYI[key], wa, " "); for (c in wa) if (wa[c] != "" && !(wa[c] in IHITS)) { IHITS[wa[c]] = 1; nih++ }
        }
        for (q in STRONG) claims = claims (claims != "" ? "," : "") "{\"from\":" jstr(STRONG[q]) ",\"value\":" jstr(q) "}"
        if (nh) { cl = ""; for (q in HITS) cl = cl (cl != "" ? " " : "") q; claims = claims (claims != "" ? "," : "") "{\"from\":\"title-match\",\"value\":" jarr(sorted(cl, " "), " ") "}" }
        c = "link:" G_ID[i]; q = ""; link = ""
        d = gdec("link", i)
        if (d != "") { q = DEC[d]; gsub(/^"|"$/, "", q); if (q == "null") q = ""; link = "decision" }
        else if (ns == 1) { for (q in STRONG) ; link = "id" }
        else if (ns == 0 && nh == 1) { for (q in HITS) ; link = "title" }
        if (ns > 1 || (ns == 1 && nh && !(first_key(STRONG) in HITS)) || (ns == 0 && nh > 1))
            conflict(pid, c, "link", jstr(G_ID[i]), G_TITLE[i] ": sources point at different Wikidata items", claims)

        # IGDB
        c = "igdb:" G_ID[i]; ig = ""; igl = ""
        d = gdec("igdb", i)
        xi = (q != "" && WIG[q] in IGBYSLUG) ? IGBYSLUG[WIG[q]] : ""
        # Wikidata names the original; IGDB keeps the port on this platform
        # as a game of its own: that port.
        if (xi != "" && index(" " IGP[pid] " ", " " xi " ") == 0 && ROOTON[igroot(xi)] != "") { xi = ROOTON[igroot(xi)]; xport = 1 } else xport = 0
        # Or names a remake (or the original) of the game this platform has:
        # the title match on this platform, when IGDB relates the two.
        if (xi != "" && !xport && nih == 1 && index(" " IGP[pid] " ", " " xi " ") == 0) { for (k in IHITS) ; if (related(xi, k)) { xi = k; xport = 2 } }
        # Or names an IGDB game off this platform while IGDB has this game's
        # title on it: that entry (520 reviewed cases went this way, see
        # decisions/igdb.jsonl). Matches by another name stay conflicts.
        if (xi != "" && !xport && nih == 1 && index(" " IGP[pid] " ", " " xi " ") == 0) { for (k in IHITS) ; if (match_key(IGN[k]) == match_key(G_TITLE[i])) { xi = k; xport = 3; if (!dry) NTOP++ } }
        if (d != "") { ig = DEC[d]; gsub(/^"|"$/, "", ig); if (ig == "null") ig = ""; igl = "decision" }
        else if (xi != "") { ig = xi; igl = xport == 1 ? "wikidata-port" : xport == 2 ? "wikidata-related" : xport == 3 ? "title-on-platform" : "wikidata" }
        else if (nih == 1) { for (ig in IHITS) ; igl = "title" }
        if (xi != "" && nih == 1 && !(xi in IHITS) && index(" " IGP[pid] " ", " " xi " ") == 0) {
            for (k in IHITS) ;
            conflict(pid, c, "igdb", jstr(G_ID[i]), G_TITLE[i] ": Wikidata's IGDB game " quo(IGN[xi]) " isn't on this platform; IGDB's title match is " quo(IGN[k]),
                "{\"from\":\"wikidata\",\"value\":" xi ",\"name\":" jstr(IGN[xi]) "},{\"from\":\"title-match\",\"value\":" k ",\"name\":" jstr(IGN[k]) "}")
        }
        if (ig != "") IGUSED[ig] = 1
        if (dry) { GQ[i] = q; GIG[i] = ig; continue }
        gdec("year", i); gdec("developer", i)   # decided by id, else through the game's releases

        # Facts the others state, checked against the release data.
        gy = G_YEAR[i]; wy = (q != "" && q in WL) ? year_of(WDATE[q]) : 0; iy = (ig != "") ? IGY[ig] + 0 : 0
        ey = (wy && iy) ? (wy < iy ? wy : iy) : (wy ? wy : iy)
        if (ey && gy && gy < ey)
            conflict(pid, "year:" G_ID[i], "year", jstr(G_ID[i]), G_TITLE[i] ": released " gy " here, but the earliest release elsewhere is " ey,
                "{\"from\":\"no-intro\",\"value\":\"" gy "\"}" (wy ? ",{\"from\":\"wikidata\",\"value\":" jstr(WDATE[q]) "}" : "") \
                (iy ? ",{\"from\":\"igdb\",\"value\":\"" iy "\"}" : ""))
        # The dump's developer against everyone credited elsewhere: Wikidata's
        # developers, IGDB's developers and porting studios (a port's dump
        # names the porting studio).
        wd_dev = (q != "") ? WDEV[q] : ""; ig_dev = (ig != "") ? IGDEV[ig] (IGPORT[ig] != "" ? "\037" IGPORT[ig] : "") : ""
        theirs = ctoks(wd_dev " " ig_dev)
        if (G_DEV[i] != "" && theirs != "") {
            mine = ctoks(G_DEV[i])
            if (mine != "" && !overlap(mine, theirs))
                conflict(pid, "developer:" G_ID[i], "developer", jstr(G_ID[i]), G_TITLE[i] ": developer " quo(G_DEV[i]) " vs " \
                    (wd_dev != "" ? "Wikidata " quo(listed(wd_dev)) : "") (wd_dev != "" && ig_dev != "" ? " and " : "") (ig_dev != "" ? "IGDB " quo(listed(ig_dev)) : ""),
                    "{\"from\":\"no-intro\",\"value\":" jstr(G_DEV[i]) "}" (wd_dev != "" ? ",{\"from\":\"wikidata\",\"value\":" jarr(wd_dev, "\037") "}" : "") \
                    (ig_dev != "" ? ",{\"from\":\"igdb\",\"value\":" jarr(ig_dev, "\037") "}" : ""))
        }
        # Title matches the linker couldn't choose between: hints for joining works.
        HINT = ""; if (q == "") for (k in HITS) HINT = HINT " " k
        if (ig == "") for (k in IHITS) HINT = HINT " R:" igroot(k)
        w = work_of(q, ig, G_ID[i])
        work_add(w, G_ID[i], pid, ig, G_TITLE[i], G_DEV[i], gy, ey)
        NOUT++; OUT_ID[NOUT] = G_ID[i]
        # Every title, and each side of "Main - Sub" (6+ letters) for names
        # that IGDB shortens ("Chou Fuyuu Yousai - Exed Exes" is "Exed Exes").
        nt = split(G_TITLES[i], ts, "\037")
        for (k = 1; k <= nt; k++) if (ts[k] != "") {
            dk_add(match_key(ts[k]), NOUT)
            if ((c = index(ts[k], " - ")) > 0) { dk_add2(match_key(substr(ts[k], 1, c - 1)), NOUT); dk_add2(match_key(substr(ts[k], c + 3)), NOUT) }
        }
        # Its add-ons by their full names: IGDB's entry for a DLC is dumped here.
        nt = split(G_ATITLES[i], ts, "\037"); for (k = 1; k <= nt; k++) if (ts[k] != "") dk_add(match_key(ts[k]), NOUT)
        OUT_JS[NOUT] = obj(G_JSON[i] mem("wikidata", jopt(q)) mem("link", jopt(link)) mem("igdb", ig) mem("igdb_link", jopt(igl)) mem("media", ig != "" ? IGM[ig] : "") mem("igdb_type", ig != "" ? jopt(IGT[ig]) : "") mem("work", jstr("@W@" w "@")))
    }

    if (dry) return

    # IGDB's games on this platform that no dump matched.
    n = split(IGP[pid], qs, " ")
    for (i = 1; i <= n; i++) {
        ig = qs[i]; if (ig in IGUSED) continue
        # Named like a dumped game here: the same game under another IGDB
        # entry (IGDB keeps ports and regional editions as games of their
        # own), not an undumped one.
        nt = split(IGN[ig] "\037" IGA[ig], ts, "\037"); k = 0
        for (c = 1; c <= nt && !k; c++) if (ts[c] != "" && (match_key(ts[c]) in DUMPKEY)) k = DUMPKEY[match_key(ts[c])]
        if (k) { IGUSED[ig] = 1; ALSO[k] = ALSO[k] (ALSO[k] != "" ? "," : "") ig; NALSO++; continue }
        IGUSED[ig] = 1
        gid = uniq_gid(pid, slug(IGN[ig]))
        q = (split(IGQ_[IGS[ig]], wa, " ") == 1) ? wa[1] : ""
        HINT = ""
        w = work_of(q, ig, gid)
        work_add(w, gid, pid, ig, IGN[ig], substr(IGDEV[ig], 1, index(IGDEV[ig] "\037", "\037") - 1), IGY[ig] + 0, 0)
        # Counted as not yet dumped: real releases. Mods (hacks, fan games)
        # and cancelled games are listed, labelled, but not counted.
        NOUT++; OUT_ID[NOUT] = gid
        if (IGT[ig] == "Mod") NMOD++
        else if (IGST[ig] == "Cancelled") NCANC++
        else { NUNDUMPED++; UNDUMPED[pid]++ }
        OUT_JS[NOUT] = obj(mem("id", jstr(gid)) mem("platform", jstr(pid)) mem("title", jstr(IGN[ig])) ",\"releases\":[]" \
            mem("year", IGY[ig] != "" ? jstr(IGY[ig]) : "") mem("developer", jopt(substr(IGDEV[ig], 1, index(IGDEV[ig] "\037", "\037") - 1))) \
            mem("wikidata", jopt(q)) mem("link", q != "" ? "\"igdb\"" : "") mem("igdb", ig) mem("igdb_link", "\"igdb\"") \
            mem("titles", jarr(IGA[ig], "\037")) mem("media", IGM[ig]) mem("igdb_type", jopt(IGT[ig])) mem("igdb_status", jopt(IGST[ig])) \
            mem("work", jstr("@W@" w "@")) ",\"dumped\":false")
    }
    for (i in ALSO) OUT_JS[i] = substr(OUT_JS[i], 1, length(OUT_JS[i]) - 1) ",\"igdb_also\":[" ALSO[i] "]}"
    for (i = 1; i <= NOUT; i++) {
        path = (NOUT <= SHARD_OVER) ? "games/" pid ".jsonl" : "games/" pid "/" shard(substr(OUT_ID[i], length(pid) + 2, 1)) ".jsonl"
        print path, nat(OUT_ID[i]), OUT_JS[i]
    }
    GAMES[pid] = NOUT
}

function dk_add(key, n) { if (key != "" && !(key in DUMPKEY)) DUMPKEY[key] = n }
function dk_add2(key, n) { if (length(key) >= 6) dk_add(key, n) }

function shard(c) { return c ~ /[a-z]/ ? c : c ~ /[0-9]/ ? "0" : "_" }

function work_of(q, ig, gid,    wa) {
    if (q != "") return q
    if (ig != "") return (split(IGQ_[IGS[ig]], wa, " ") == 1) ? wa[1] : "igdb:" IGS[ig]
    return gid
}

# Works join across platforms. Each game starts in a work of its own key
# (its Wikidata item, else its IGDB game, else the game); then works are
# joined when they share the original IGDB game (a port, edition or
# expanded release counts as its original), and finally by title when
# nothing says they differ: no two Wikidata items, no two original IGDB
# games, and release years within three of each other.
function work_add(w, gid, pid, ig, title, dev, y1, y2,    tk) {
    if (!(w in WORK_G)) { NW++; WN[NW] = w; uf_node(w, w ~ /^Q[0-9]+$/ ? w : "", "") }
    WORK_G[w] = WORK_G[w] (WORK_G[w] != "" ? "," : "") jstr(gid)
    if (index(" " WORK_P[w] " ", " " pid " ") == 0) WORK_P[w] = WORK_P[w] (WORK_P[w] != "" ? " " : "") pid
    if (ig != "" && !(w in WORK_IG)) WORK_IG[w] = ig
    if (!(w in WORK_OWN)) WORK_OWN[w] = mem("title", jstr(title)) mem("developers", jarr(dev, "\037"))
    uf_year(uf_find(w), y1 + 0); uf_year(uf_find(w), y2 + 0)
    tk = uf_find(w); if (index(SP[tk], " " pid " ") == 0) SP[tk] = SP[tk] " " pid " "
    if (ig != "") { tk = "R:" igroot(ig); uf_node(tk, "", igroot(ig)); if (uf_fits(w, tk, 0)) uf_join(w, tk) }
    if (HINT != "") WHINT[w] = WHINT[w] HINT " "
    tk = match_key(title)
    if (tk != "" && index("\034" WTK[w] "\034", "\034" tk "\034") == 0) {
        WTK[w] = WTK[w] (WTK[w] != "" ? "\034" : "") tk
        TKG[tk] = TKG[tk] (TKG[tk] != "" ? "\034" : "") w
    }
}

# The original of an IGDB game: up the version and port parents.
function igroot(ig,    n) { n = 0; while ((ig in IGPAR) && (IGPAR[ig] in IGS) && n++ < 20) ig = IGPAR[ig]; return ig }

function uf_node(x, q, r) { if (!(x in UF)) { UF[x] = x; SQ[x] = q; SR[x] = r; SY[x] = 0; SX[x] = 0 } }
function uf_find(x,    r, n) { r = x; while (UF[r] != r) r = UF[r]; while (UF[x] != r) { n = UF[x]; UF[x] = r; x = n } return r }
function uf_year(r, y) { if (!y) return; if (!SY[r] || y < SY[r]) SY[r] = y; if (y > SX[r]) SX[r] = y }
function uf_linked(r) { return SQ[r] != "" || SR[r] != "" }
# Whether two works may be one: no two Wikidata items, no two original
# IGDB games, and for a title match years that overlap within three and
# no platform in common (a set that keeps two games of one name apart
# knows they differ).
function uf_fits(a, b, years) {
    a = uf_find(a); b = uf_find(b); if (a == b) return 1
    if (SQ[a] != "" && SQ[b] != "" && SQ[a] != SQ[b]) return 0
    if (SR[a] != "" && SR[b] != "" && SR[a] != SR[b]) return 0
    if (years && SY[a] && SY[b] && (SY[b] > SX[a] + 3 || SY[a] > SX[b] + 3)) return 0
    if (years && shares(SP[a], SP[b])) return 0
    return 1
}
function uf_join(a, b) {
    a = uf_find(a); b = uf_find(b); if (a == b) return
    UF[b] = a
    if (SQ[a] == "") SQ[a] = SQ[b]
    if (SR[a] == "") SR[a] = SR[b]
    uf_year(a, SY[b]); uf_year(a, SX[b])
    SP[a] = SP[a] SP[b]
    return 1
}

# Works named alike. Linked works (with a Wikidata item or an IGDB game)
# join another only when it is the one that fits; a work no source knows
# joins the one linked work that fits, else the first unlinked one.
function title_join(list,    n, a, i, j, nr, R, ri, rj, c, cand, best, bd, d, tie, hint, hc) {
    n = split(list, a, "\034"); nr = 0; delete SEEN
    for (i = 1; i <= n; i++) { ri = uf_find(a[i]); if (!(ri in SEEN)) { SEEN[ri] = 1; R[++nr] = ri } }
    if (nr < 2 || nr > 3000) return
    for (i = 1; i <= nr; i++) {
        ri = uf_find(R[i]); if (!uf_linked(ri)) continue
        c = 0; delete CS
        for (j = 1; j <= nr; j++) { rj = uf_find(R[j]); if (rj != ri && !(rj in CS) && uf_linked(rj) && uf_fits(ri, rj, 1)) { CS[rj] = 1; c++; cand = rj } }
        if (c == 1) { uf_join(ri, cand); NTJ++ }
    }
    for (i = 1; i <= nr; i++) {
        ri = uf_find(R[i]); if (uf_linked(ri)) continue
        c = 0; delete CS; best = ""; bd = 9999; tie = 0
        for (j = 1; j <= nr; j++) {
            rj = uf_find(R[j]); if (rj == ri || (rj in CS) || !uf_linked(rj) || !uf_fits(ri, rj, 1)) continue
            CS[rj] = 1; c++; cand = rj
            d = (SY[ri] && SY[rj]) ? (SY[ri] > SY[rj] ? SY[ri] - SY[rj] : SY[rj] - SY[ri]) : 9998
            if (d < bd) { bd = d; best = rj; tie = 0 } else if (d == bd) tie = 1
        }
        if (c == 1) { uf_join(cand, ri); NTJ++; continue }
        if (c > 1) {
            # Several fit: the one the linker's title matches named, else the
            # closest in years.
            hint = " "; for (j = 1; j <= n; j++) if (uf_find(a[j]) == ri) hint = hint WHINT[a[j]] " "
            hc = 0; for (rj in CS) if ((SQ[rj] != "" && index(hint, " " SQ[rj] " ")) || (SR[rj] != "" && index(hint, " R:" SR[rj] " "))) { hc++; cand = rj }
            if (hc == 1) { uf_join(cand, ri); NTJ++ }
            else if (!tie && bd < 9998) { uf_join(best, ri); NTJ++ }
            continue
        }
        for (j = 1; j <= nr; j++) { rj = uf_find(R[j]); if (rj != ri && !uf_linked(rj) && uf_fits(ri, rj, 1)) { uf_join(rj, ri); NTJ++; break } }
    }
}

function first_key(arr,    k) { for (k in arr) return k }
function listed(s) { gsub(/\037/, ", ", s); return s }
function ctoks(s,    n, w, i, out) { s = tolower(s); n = split(s, w, /[^a-z0-9]+/); out = " "; for (i = 1; i <= n; i++) if (length(w[i]) > 1 && !(w[i] in CSTOP)) out = out w[i] " "; return out == " " ? "" : out }
function overlap(a, b,    n, w, i) { n = split(a, w, " "); for (i = 1; i <= n; i++) if (w[i] != "" && index(b, " " w[i] " ")) return 1; return 0 }

# Works, one file per initial of the title; workmap.tsv maps each game's
# first work key to the work it ended in.
function write_works(    w, i, r, f, n, js, ig, t, nl, ni, nm, tk, k, p, np, FID, FG, FP, FIG, FOWN, FN) {
    PROCINFO["sorted_in"] = "@ind_str_asc"
    for (tk in TKG) title_join(TKG[tk])
    delete PROCINFO["sorted_in"]
    for (i = 1; i <= NW; i++) {
        w = WN[i]; r = uf_find(w)
        if (!(r in FID)) FID[r] = SQ[r] != "" ? SQ[r] : SR[r] != "" ? "igdb:" IGS[SR[r]] : w
        f = FID[r]; FN[f]++
        print w "\t" jstr(f) > wmap
        FG[f] = FG[f] (FG[f] != "" ? "," : "") WORK_G[w]
        np = split(WORK_P[w], p, " ")
        for (k = 1; k <= np; k++) if (index(" " FP[f] " ", " " p[k] " ") == 0) FP[f] = FP[f] (FP[f] != "" ? " " : "") p[k]
        if (!(f in FIG)) FIG[f] = SR[r] != "" ? SR[r] : WORK_IG[w]
        if (FIG[f] == "" && WORK_IG[w] != "") FIG[f] = WORK_IG[w]
        if (!(f in FOWN)) FOWN[f] = WORK_OWN[w]
    }
    close(wmap)
    for (f in FG) {
        n++; ig = FIG[f]
        if (FN[f] > 1) nm++
        if (f in WL) { js = mem("id", jstr(f)) mem("wikidata", jstr(f)) WJSON[f]; t = WL[f]; nl++ }
        else if (f ~ /^igdb:/) { js = mem("id", jstr(f)) mem("title", jstr(IGN[ig])) mem("developers", jarr(IGDEV[ig], "\037")); t = IGN[ig] }
        else { js = mem("id", jstr(f)) FOWN[f]; t = f; sub(/^[^:]*:/, "", t) }
        if (ig != "") { js = js mem("igdb_game", IGJ[ig]); ni++ }
        if (t == "") t = f
        print "works/" shard(substr(slug(t), 1, 1)) ".jsonl", nat(f), obj(js mem("platforms", jarr(FP[f], " ")) mem("games", "[" sorted(FG[f]) "]"))
    }
    printf "summary\treleases\t%d\nsummary\tworks\t%d\nsummary\tworks_wikidata\t%d\nsummary\tworks_igdb\t%d\nsummary\tgames_undumped\t%d\n", TOTAL_R, n, nl, ni, NUNDUMPED > stats
    printf "summary\taddons_joined\t%d\nsummary\tgames_joined_by_link\t%d\n", NADDM, NLJ > stats
    printf "summary\tigdb_same_as_dumped\t%d\nsummary\tgames_mods\t%d\nsummary\tgames_cancelled\t%d\n", NALSO, NMOD, NCANC > stats
    printf "summary\tworks_joined\t%d\nsummary\tworks_joined_by_title\t%d\n", nm, NTJ > stats
    printf "summary\tigdb_title_on_platform\t%d\n", NTOP > stats
    for (k in CK) { split(k, p, SUBSEP); printf "conflicts\t%s/%s\t%d\n", p[1], p[2], CK[k] > stats }
    for (np in NEWP) if (np in GAMES) printf "newplatform\t%s\t%s\n", np, NEWP[np] > stats
}

function shares(a, b,    n, p, i) { n = split(a, p, " "); for (i = 1; i <= n; i++) if (p[i] != "" && index(b, " " p[i] " ")) return 1; return 0 }
# Whether IGDB relates two games: one remakes, remasters or ports the other
# (or its original).
function related(a, b,    ra, rb) {
    ra = igroot(a); rb = igroot(b)
    return ra == rb || IGANY[a] == b || IGANY[b] == a || IGANY[ra] == rb || IGANY[rb] == ra || IGANY[a] == rb || IGANY[b] == ra
}

# ---------------------------------------------------------------- add-ons
# Title ids from the serials and No-Intro's game ids: Sony's "CUSA33388"
# (bare, in a content id "EP0102-CUSA33388_00-..." or a serial "CUSA-33388"),
# the 3DS's unique id of a game, its update and its DLC.
function title_ids(serials, js,    out, n, p, i, g, h) {
    out = " "
    n = split(serials, p, /, */)
    for (i = 1; i <= n; i++) if (p[i] ~ /^[A-Z]{4}[- ]?[0-9]{5}$/ && p[i] !~ /(99999|00000)$/) { g = p[i]; gsub(/[- ]/, "", g); out = tid_add(out, g) }
    if (match(js, /"gameid":\[[^]]*\]/)) {
        n = split(substr(js, RSTART + 10, RLENGTH - 11), p, ",")
        for (i = 1; i <= n; i++) {
            g = p[i]; gsub(/"/, "", g)
            if (g ~ /^[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_/) out = tid_add(out, substr(g, 8, 9))
            else if (g ~ /^[A-Z]{4}[0-9]{5}$/) out = tid_add(out, g)
            else if (g ~ /^0004(0000|000[Ee]|008[Cc])[0-9A-Fa-f]{8}$/) out = tid_add(out, "3ds:" tolower(substr(g, 9)))
        }
    }
    gsub(/^ +| +$/, "", out)
    return out
}
function tid_add(list, t) { return index(list, " " t " ") ? list : list t " " }

# Games of one platform that are the same game: releases sharing a title id
# (a PSN game's versions, its DLC, its disc), and add-ons with no title id
# that name a game: "Resident Evil 4 - Separate Ways" is Resident Evil 4's.
function addons_join(    i, k, n, t, j, r, s, m, a, DTR) {
    delete KU; delete KBASE; delete TN; delete TT; delete TK; delete TA; delete TH; delete BT
    for (i = 1; i <= NR_; i++) { k = KOF[i]; if (!(k in KU)) KU[k] = k; if (!RADD[i]) KBASE[k] = 1 }
    # Only No-Intro's ids tie games together, and only releases whose titles
    # agree (one starts with the other): No-Intro copies an id onto the wrong
    # entry at times (its Crash Team Racing carries Red Dead Redemption 2's).
    # A disc joins a digital game by its serial, never another disc (betas
    # and unlicensed discs reuse them).
    for (i = 1; i <= NR_; i++) if (RSRC[i] == "ni") {
        n = split(RTID[i], t, " ")
        s = wkey(ntitle(RTITLE[i]))
        for (j = 1; j <= n; j++) {
            a = 0
            for (m = 1; m <= TN[t[j]]; m++) {
                if (TT[t[j], m] == s) a = 1
                # two add-ons of one game: "Lost Racer - Extra Tracks", "Lost Racer - More Cars"
                if (trel(TT[t[j], m], s) || (RADD[i] && TA[t[j], m] != "" && TA[t[j], m] == tkey(cut(ntitle(RTITLE[i]))))) ku_join(TK[t[j], m], KOF[i])
            }
            if (!a) { m = ++TN[t[j]]; TT[t[j], m] = s; TK[t[j], m] = KOF[i]; TA[t[j], m] = RADD[i] ? tkey(cut(ntitle(RTITLE[i]))) : ""; TH[t[j], m] = RADD[i] ? "" : tkey(head(ntitle(RTITLE[i]))) }
        }
    }
    # An add-on still without its game joins the one game of its id whose title
    # starts the same: "Kidou Senshi Gundam - Ma Kube" and "Kidou Senshi Gundam
    # - Shin Gihren no Yabou".
    for (i = 1; i <= NR_; i++) if (RSRC[i] == "ni" && RADD[i] && !KBASE[ku_find(KOF[i])]) {
        n = split(RTID[i], t, " "); s = tkey(head(ntitle(RTITLE[i]))); a = 0; r = ""
        for (j = 1; j <= n; j++) for (m = 1; m <= TN[t[j]]; m++) if (TH[t[j], m] != "" && TH[t[j], m] == s && ku_find(TK[t[j], m]) != r) { r = ku_find(TK[t[j], m]); a++ }
        if (a == 1) ku_join(r, KOF[i])
    }
    delete DTO; delete DTN   # a disc group whose serials name one digital game
    for (i = 1; i <= NR_; i++) if (RSRC[i] != "ni") {
        n = split(RTID[i], t, " ")
        s = wkey(ntitle(RTITLE[i]))
        for (j = 1; j <= n; j++) for (m = 1; m <= TN[t[j]]; m++) if (trel(TT[t[j], m], s)) {
            r = ku_find(TK[t[j], m]); if (!((KOF[i], r) in DTO)) { DTO[KOF[i], r] = 1; DTN[KOF[i]]++; DTR[KOF[i]] = r }
        }
    }
    for (k in DTN) if (DTN[k] == 1) ku_join(DTR[k], k)
    for (i = 1; i <= NR_; i++) if (!RADD[i]) {
        s = tkey(ntitle(RTITLE[i])); r = ku_find(KOF[i])
        if (!(s in BT)) BT[s] = r; else if (BT[s] != r && ku_find(BT[s]) != r) BT[s] = "\001"
    }
    for (i = 1; i <= NR_; i++) if (RADD[i] && !KBASE[ku_find(KOF[i])]) {
        s = ntitle(RTITLE[i])
        for (; s != ""; s = cut(s)) if ((tkey(s) in BT) && BT[tkey(s)] != "\001") { ku_join(BT[tkey(s)], KOF[i]); break }
    }
    for (i = 1; i <= NR_; i++) { r = ku_find(KOF[i]); if (r != KOF[i]) { kdel(KOF[i], i); kadd(r, i); if (RADD[i]) NADDM++ } }
}
function ku_find(x,    r, n) { r = x; while (KU[r] != r) r = KU[r]; while (KU[x] != r) { n = KU[x]; KU[x] = r; x = n } return r }
function ku_join(a, b) {
    a = ku_find(a); b = ku_find(b); if (a == b) return
    if (KBASE[b] && !KBASE[a]) { KU[a] = b; return }
    KU[b] = a; if (KBASE[b]) KBASE[a] = 1
}
function tkey(s) { s = tolower(s); gsub(/[^a-z0-9]+/, "", s); return s }
# One title is the other plus a subtitle: "Ghost of Tsushima - Director's Cut";
# "Modern Warfare II" isn't "Modern Warfare" with one.
function trel(a, b) { return a != "" && b != "" && (a == b || index(a, b " - ") == 1 || index(b, a " - ") == 1) }
function wkey(s) { s = tolower(s); gsub(/: /, " - ", s); gsub(/ +/, " ", s); gsub(/^ | $/, "", s); return s }
function ntitle(s) { sub(/^zzzUNK - /, "", s); return s }   # No-Intro's unidentified DLC
function head(s,    p, q) { p = index(s, " - "); q = index(s, ": "); if (q && (!p || q < p)) p = q; return p ? substr(s, 1, p - 1) : s }
# An add-on-only game: the title its add-ons share, cut at " - " or ": ".
function addon_title(key,    n, m, i, t, c) {
    n = split(KMEM[key], m, " "); c = RTITLE[m[1]]
    for (i = 2; i <= n; i++) {
        t = RTITLE[m[i]]
        while (c != "" && c != t && index(t, c " - ") != 1 && index(t, c ": ") != 1) c = cut(c)
    }
    return c != "" ? c : RTITLE[m[1]]
}
function cut(s,    p, i) {   # "A - B: C" -> "A - B" -> "A" -> ""
    p = 0; for (i = 1; i < length(s); i++) if (substr(s, i, 3) == " - " || substr(s, i, 2) == ": ") p = i
    return p ? substr(s, 1, p - 1) : ""
}

# Games, named by their lead release; ids made unique in a stable order.
function name_games(pid,    s, n, keys, j, key, gid) {
    delete ORD; delete USED; delete USEDN
    for (key in KMEM) if (KMEM[key] != "") { split(key, s, SUBSEP); ORD[nat(s[3]) SUBSEP key] = key }
    n = asorti(ORD, keys)
    NG = 0; delete G_ID; delete RES; delete TAKEN
    for (j = 1; j <= n; j++) {   # every plain slug is reserved first
        key = ORD[keys[j]]; JL[j] = lead_of(key)
        JT[j] = (KTYPE[key] == "rg" && RGROUP[JL[j]] != "") ? RGROUP[JL[j]] : RTITLE[JL[j]]
        if (RADD[JL[j]]) JT[j] = addon_title(key)   # only add-ons are dumped: the title they share
        JS[j] = slug(JT[j]); RES[pid ":" JS[j]] = 1
    }
    for (j = 1; j <= n; j++) {
        if (!(JS[j] in TAKEN)) { TAKEN[JS[j]] = 1; gid = pid ":" JS[j]; USED[gid] = 1 }
        else gid = uniq_gid(pid, JS[j])
        game(pid, gid, ORD[keys[j]], JL[j], JT[j]); GKEY[NG] = ORD[keys[j]]
    }
}

# Games of this platform linked to one Wikidata item are one game; so are
# games linked to one IGDB game and no Wikidata item (joining the Wikidata
# item's game when IGDB's game belongs to exactly one). Returns the joins.
function same_link_join(    i, n, g, LG, LGR, IQ, IQN, IQ1) {
    n = 0
    for (i = 1; i <= NG; i++) if (GQ[i] != "" && GIG[i] != "" && !G_SOLO[i] && !((GIG[i], GQ[i]) in IQ)) { IQ[GIG[i], GQ[i]] = 1; IQN[GIG[i]]++; IQ1[GIG[i]] = GQ[i] }
    for (i = 1; i <= NG; i++) {
        g = GQ[i] != "" ? "q" GQ[i] : GIG[i] == "" ? "" : IQN[GIG[i]] == 1 ? "q" IQ1[GIG[i]] : IQN[GIG[i]] ? "" : "i" GIG[i]
        if (g == "" || G_SOLO[i]) continue
        # One Wikidata item, two IGDB originals: Wikidata lumps two games.
        if (g in LG) { if (GIG[i] != "" && (g in LGR) && LGR[g] != igroot(GIG[i])) continue; key_merge(LG[g], GKEY[i]); n++ } else LG[g] = GKEY[i]
        if (GIG[i] != "" && !(g in LGR)) LGR[g] = igroot(GIG[i])
    }
    NLJ += n
    return n
}
function key_merge(a, b,    m, k, j) {
    if (a == b) return
    m = split(KMEM[b], k, " ")
    for (j = 1; j <= m; j++) { kdel(b, k[j]); kadd(a, k[j]) }
}

# A game's decision: by its id while that id is still the game the decision
# was made for (one of its releases is here), else by any of its releases.
function gdec(kind, i,    c, n, m, j, ok) {
    c = kind ":" G_ID[i]; DECOK[c] = 1
    if (c in DEC) {
        ok = !(c in DECHAS); n = split(DECHAS[c], m, " ")
        for (j = 1; j <= n && !ok; j++) ok = (m[j] in ID2I) && RGAME[ID2I[m[j]]] == G_ID[i]
        if (ok) return c
    }
    if ((kind, RID[G_LEAD[i]]) in DECREL) return DECREL[kind, RID[G_LEAD[i]]]
    n = split(KMEM[GKEY[i]], m, " ")
    for (j = 1; j <= n; j++) if ((kind, RID[m[j]]) in DECREL) return DECREL[kind, RID[m[j]]]
    DECOK[c] = 0; return ""
}
function decided(id) { return (id in DECOK) ? DECOK[id] : (id in DEC) }
