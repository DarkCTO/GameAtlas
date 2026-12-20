# JSON and XML helpers shared by the awk programs.

function jstr(s) {   # a JSON string literal
    gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s)
    gsub(/\n/, "\\n", s); gsub(/\r/, "\\r", s); gsub(/\t/, "\\t", s)
    gsub(/[\001-\037]/, "", s)
    return "\"" s "\""
}

function jopt(s) { return s == "" ? "null" : jstr(s) }

function jarr(list, sep,    n, a, i, out) {   # "a,b" -> ["a","b"]
    if (list == "") return "[]"
    n = split(list, a, sep); out = ""
    for (i = 1; i <= n; i++) out = out (i > 1 ? "," : "") jstr(a[i])
    return "[" out "]"
}

function xmldec(s,    out, m, code) {
    if (index(s, "&") == 0) return s
    out = ""
    while (match(s, /&(#[0-9]+|#x[0-9A-Fa-f]+|amp|lt|gt|quot|apos);/, m)) {
        out = out substr(s, 1, RSTART - 1)
        if (m[1] == "amp") out = out "&"
        else if (m[1] == "lt") out = out "<"
        else if (m[1] == "gt") out = out ">"
        else if (m[1] == "quot") out = out "\""
        else if (m[1] == "apos") out = out "'"
        else {
            code = substr(m[1], 2, 1) == "x" ? strtonum("0x" substr(m[1], 3)) : substr(m[1], 2) + 0
            out = out (code == 9 || code == 10 || code == 13 ? " " : utf8(code))
        }
        s = substr(s, RSTART + RLENGTH)
    }
    return out s
}

function attrs(line, A,    m, end) {   # every name="value" of a tag into A
    delete A
    while (match(line, /([A-Za-z_0-9]+)="([^"]*)"/, m)) {
        end = RSTART + RLENGTH   # xmldec runs match() too, which resets RSTART
        A[m[1]] = xmldec(m[2])
        line = substr(line, end)
    }
}

function flat(s) { gsub(/[\t\n\r]/, " ", s); return s }   # for TSV fields

function utf8(c) {   # a code point as UTF-8 bytes (the awk programs run with LC_ALL=C)
    if (c < 128) return sprintf("%c", c)
    if (c < 2048) return sprintf("%c%c", 192 + int(c / 64), 128 + c % 64)
    if (c < 65536) return sprintf("%c%c%c", 224 + int(c / 4096), 128 + int(c / 64) % 64, 128 + c % 64)
    return sprintf("%c%c%c%c", 240 + int(c / 262144), 128 + int(c / 4096) % 64, 128 + int(c / 64) % 64, 128 + c % 64)
}

# mem(key, json value): ",\"key\":value", or "" for an empty value, so
# records carry only what a source said.
function mem(k, v) {
    if (v == "" || v == "null" || v == "false" || v == "\"\"" || v == "[]" || v == "{}") return ""
    return ",\"" k "\":" v
}

function obj(members) { return "{" substr(members, 2) "}" }   # members start with ","
