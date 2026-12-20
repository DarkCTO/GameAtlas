# DAT -> one TSV line per release. -v fmt=ni (No-Intro DB export) or rd
# (Redump DAT); -v set=, -v sys=, -v version= for No-Intro.
#
# Columns: src sys version set number name title title_local regions
# regions_1g1r languages langchecked parent categories devstatus vers
# developer publisher year wikidata hashes serial json
# (hashes: "sha1 md5 crc32;" per file; json: the other facts as JSON members)

BEGIN { FS = "\n"; OFS = "\t" }

function detail(js, key,    m, re) {   # a string member of No-Intro's details JSON
    re = "\"" key "\"[ ]*:[ ]*\"(([^\"\\\\]|\\\\.)*)\""
    if (match(js, re, m)) { s = m[1]; gsub(/\\"/, "\"", s); gsub(/\\\\/, "\\", s); return s }
    return ""
}

function emit_ni(    i, files, hashes, id, js) {
    files = ""; hashes = ""
    for (i = 1; i <= nf; i++) {
        id = fid[i]
        files = files (i > 1 ? "," : "") obj(mem("id", jstr(id)) F[id])
        hashes = hashes FH[id] ";"
    }
    js = mem("special", jopt(flat(A_special))) mem("additional", jopt(flat(G["additional"]))) \
        mem("licensed", G["licensed"] == "" ? "" : G["licensed"] + 0) \
        mem("aftermarket", G["aftermarket"] == "1" ? "true" : "") \
        mem("physical", G["physical"] == "" ? "" : G["physical"] + 0) \
        mem("complete", G["complete"] == "" ? "" : G["complete"] + 0) \
        mem("bios", G["bios"] == "1" ? "true" : "") mem("adult", G["adult"] == "1" ? "true" : "") \
        mem("names", jopt(flat(G["names"]))) mem("note", jopt(G["sticky_note"])) \
        mem("genre", jopt(detail(DJ, "genre"))) \
        mem("gameid", jarr(G["gameid1"] (G["gameid2"] != "" ? "," G["gameid2"] : ""), ",")) \
        mem("dumps", "[" dumps "]") mem("files", "[" files "]")
    print "ni", sys, version, set, G["number"], flat(gname), flat(G["name"]), flat(G["name_alt"]), \
        G["region"], G["regions_1g1r"], G["languages"], (G["langchecked"] == "yes" ? 1 : 0), \
        (G["clone"] == "P" ? "" : G["clone"]), G["categories"], flat(G["devstatus"]), \
        flat(G["version1"] (G["version2"] != "" ? " " G["version2"] : "")), \
        flat(detail(DJ, "Developer")), flat(detail(DJ, "Publisher") != "" ? detail(DJ, "Publisher") : detail(DJ, "publisher")), \
        flat(detail(DJ, "Year") != "" ? detail(DJ, "Year") : detail(DJ, "Release Date") != "" ? detail(DJ, "Release Date") : detail(DJ, "Release date") != "" ? detail(DJ, "Release date") : detail(DJ, "year")), \
        detail(DJ, "Wikidata ID"), hashes, "", js
}

fmt == "ni" && /^[ \t]*<game / { attrs($0, T); gname = T["name"]; delete G; delete F; delete FH; delete seen; nf = 0; dumps = ""; DJ = ""; A_special = ""; skip = 0; next }
fmt == "ni" && /^[ \t]*<release>/ { skip = !/<\/release>/; next }   # scene release records: left out
fmt == "ni" && /^[ \t]*<\/release>/ { skip = 0; next }
fmt == "ni" && skip { next }
fmt == "ni" && /^[ \t]*<archive / {
    attrs($0, G); DJ = G["details"]
    A_special = G["special1"] (G["special2"] != "" ? " " G["special2"] : "")
    next
}
fmt == "ni" && /^[ \t]*<source>/ { D = ""; S = ""; dfiles = ""; next }
fmt == "ni" && /^[ \t]*<details / {
    attrs($0, X)   # dumper names and links are personal: not kept
    D = mem("section", jopt(X["section"])) mem("dumped", jopt(X["d_date"])) mem("released", jopt(X["r_date"])) \
        mem("region", jopt(X["region"])) mem("origin", jopt(X["origin"])) mem("project", jopt(X["project"])) \
        mem("tool", jopt(flat(X["tool"]))) mem("format", jopt(X["originalformat"]))
    next
}
fmt == "ni" && /^[ \t]*<serials/ {
    attrs($0, X); S = ""
    n = asorti(X, K)
    for (i = 1; i <= n; i++) S = S (S != "" ? "," : "") jstr(K[i]) ":" jstr(flat(X[K[i]]))
    next
}
fmt == "ni" && /^[ \t]*<file / {
    attrs($0, X); id = X["id"]
    if (!(id in seen)) {
        seen[id] = 1; fid[++nf] = id
        F[id] = mem("ext", jopt(X["extension"])) mem("size", X["size"] == "" ? "" : X["size"] + 0) \
            mem("crc32", jopt(X["crc32"])) mem("md5", jopt(X["md5"])) mem("sha1", jopt(X["sha1"])) \
            mem("sha256", jopt(X["sha256"])) mem("format", jopt(X["format"])) mem("header", jopt(X["header"])) \
            mem("serial", jopt(flat(X["serial"]))) mem("bad", X["bad"] == "1" ? "true" : "") \
            mem("mia", X["mia"] == "1" ? "true" : "")
        FH[id] = X["sha1"] " " X["md5"] " " X["crc32"] (X["mia"] == "1" ? " mia" : "")
    }
    dfiles = dfiles (dfiles != "" ? "," : "") jstr(id)
    next
}
fmt == "ni" && /^[ \t]*<\/source>/ { dumps = dumps (dumps != "" ? "," : "") obj(D mem("serials", "{" S "}") mem("files", "[" dfiles "]")); next }
fmt == "ni" && /^[ \t]*<\/game>/ { emit_ni(); next }

# ---------------------------------------------------------------- Redump
fmt == "rd" && /<header>/ { inhead = 1 }
fmt == "rd" && inhead && /<name>/ { s = $0; sub(/.*<name>/, "", s); sub(/<\/name>.*/, "", s); sys = xmldec(s) }
fmt == "rd" && inhead && /<version>/ { s = $0; sub(/.*<version>/, "", s); sub(/<\/version>.*/, "", s); version = xmldec(s) }
fmt == "rd" && /<\/header>/ { inhead = 0 }
fmt == "rd" && /^[ \t]*<game / { attrs($0, G); cats = ""; serial = ""; gver = ""; files = ""; hashes = ""; next }
fmt == "rd" && /<category>/ { s = $0; sub(/.*<category>/, "", s); sub(/<\/category>.*/, "", s); cats = cats (cats != "" ? "," : "") xmldec(s); next }
fmt == "rd" && /<serial>/ { s = $0; sub(/.*<serial>/, "", s); sub(/<\/serial>.*/, "", s); serial = xmldec(s); next }
fmt == "rd" && !inhead && /<version>/ { s = $0; sub(/.*<version>/, "", s); sub(/<\/version>.*/, "", s); gver = xmldec(s); next }
fmt == "rd" && /^[ \t]*<rom / {
    attrs($0, X)
    files = files (files != "" ? "," : "") obj(mem("name", jstr(X["name"])) mem("size", X["size"] + 0) \
        mem("crc32", jopt(X["crc"])) mem("md5", jopt(X["md5"])) mem("sha1", jopt(X["sha1"])) mem("sha256", jopt(X["sha256"])))
    hashes = hashes X["sha1"] " " X["md5"] " " X["crc"] ";"
    next
}
fmt == "rd" && /^[ \t]*<\/game>/ {
    print "rd", sys, version, "Redump", G["id"], flat(G["name"]), "", "", "", "", "", 0, G["cloneof"], cats, "", \
        flat(gver), "", "", "", "", hashes, flat(serial), mem("files", "[" files "]")
    next
}
