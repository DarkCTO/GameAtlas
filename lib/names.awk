# Reading No-Intro and Redump style names. Region list, implied languages
# and disc renames follow Retool's internal-config.json (BSD-3-Clause,
# Copyright (c) unexpectedpanda); see NOTICE. Runs with LC_ALL=C: text is
# bytes, UTF-8 passes through untouched.

BEGIN {
    n = split("USA=En|World=En|Canada=En|Europe=En|UK=En|Australia=En|New Zealand=En|Singapore=En|Ireland=En|" \
        "Japan=Ja|Asia=|Thailand=|Spain=Es|Mexico=Es-MX|Argentina=Es|Peru=Es|Latin America=Es-XL|Brazil=Pt-BR|" \
        "Portugal=Pt|France=Fr|Belgium=Fr|Netherlands=Nl|Germany=De|Austria=De|Italy=It|Switzerland=|" \
        "Hong Kong=Zh-Hant|China=Zh-Hans|Taiwan=Zh-Hant|Korea=Ko|Russia=Ru|Ukraine=|Estonia=Et|Poland=Pl|Latvia=Lv|" \
        "Lithuania=Lt|Denmark=Da|Norway=No|Sweden=Sv|Scandinavia=|Finland=Fi|Iceland=Is|Hungary=Hu|Czech=Cs|" \
        "Greece=El|Macedonia=Mk|India=En|South Africa=|Israel=He|Slovakia=Sk|Turkey=Tr|Croatia=Hr|Slovenia=Sl|" \
        "United Arab Emirates=Ar|Bulgaria=Bg|Romania=Ro|Albania=Sq|Serbia=Sr|Indonesia=Id|Unknown=", _r, "|")
    for (i = 1; i <= n; i++) { split(_r[i], _kv, "="); REGION[_kv[1]] = _kv[2] }
    # ISO 639-1 as DAT names write them. "Yi" is left out: in these names it
    # is the Chinese numeral (Disc 1), never Yiddish.
    n = split("Aa Ab Af Ak Am An Ar As Av Ay Az Ba Be Bg Bh Bi Bm Bn Bo Br Bs Ca Ce Ch Co Cr Cs Cu Cv Cy Da De Dv Dz " \
        "Ee El En Eo Es Et Eu Fa Ff Fi Fj Fo Fr Fy Ga Gd Gl Gn Gu Gv Ha He Hi Ho Hr Ht Hu Hy Hz Ia Id Ie Ig Ii Ik Io " \
        "Is It Iu Ja Jv Ka Kg Ki Kj Kk Kl Km Kn Ko Kr Ks Ku Kv Kw Ky La Lb Lg Li Ln Lo Lt Lu Lv Mg Mh Mi Mk Ml Mn Mr " \
        "Ms Mt My Na Nb Nd Ne Ng Nl Nn No Nr Nv Ny Oc Oj Om Or Os Pa Pi Pl Ps Pt Qu Rm Rn Ro Ru Rw Sa Sc Sd Se Sg Si " \
        "Sk Sl Sm Sn So Sq Sr Ss St Su Sv Sw Ta Te Tg Th Ti Tk Tl Tn To Tr Ts Tt Tw Ty Ug Uk Ur Uz Ve Vi Vo Wa Wo Xh " \
        "Yo Za Zh Zu", _l, " ")
    for (i = 1; i <= n; i++) ISO[_l[i]] = 1
    NDISC = split("(Disc 0|(Disc |(Disco |(Disc |(Disk |(Disc |(Dysk |(Disc |(CD |(Disc |(Disque |(Disc |" \
        "(Lato |(Disc |(Seite |(Disc |(Teil |(Disc |(Disc )|(Disc 0)|(Disc A)|(Disc 1)|(Disc B)|(Disc 2)|" \
        "(Disc C)|(Disc 3)|(Disc D)|(Disc 4)|(Disc E)|(Disc 5)|(Disc F)|(Disc 6)|(Disc G)|(Disc 7)|" \
        "(Disc H)|(Disc 8)|(Side A)|(Disc 1)|(Side B)|(Disc 2)|(Disc Uno)|(Disc 1)|(Disc Due)|(Disc 2)|" \
        "(Disc One)|(Disc 1)|(Disc Two)|(Disc 2)", DISC, "|")
    ORDER = "USA World Europe UK Canada Australia Japan"
    n = split(ORDER, _o, " "); for (i = 1; i <= n; i++) REGION_POS[_o[i]] = i
    # Accented Latin letters -> ASCII, for match keys and slugs.
    n = split("à a á a â a ã a ä a å a æ ae ç c è e é e ê e ë e ì i í i î i ï i ñ n ò o ó o ô o õ o ö o ø o ù u ú u û u ü u ý y ÿ y " \
        "À a Á a Â a Ã a Ä a Å a Æ ae Ç c È e É e Ê e Ë e Ì i Í i Î i Ï i Ñ n Ò o Ó o Ô o Õ o Ö o Ø o Ù u Ú u Û u Ü u Ý y " \
        "ß ss œ oe Œ oe ł l Ł l ā a ē e ī i ō o ū u Ā a Ē e Ī i Ō o Ū u ş s Ş s ğ g Ğ g ı i İ i č c Č c š s Š s ž z Ž z " \
        "ř r Ř r ě e Ě e ň n Ň n ő o Ő o ű u Ű u ’ ' ‘ ' “ \" ” \" – - — - ～ ~ ： :", _a, " ")
    NACC = 0; for (i = 1; i < n; i += 2) { ACC_FROM[++NACC] = _a[i]; ACC_TO[NACC] = _a[i + 1] }
}

function is_lang(code,    b) {
    if (code !~ /^[A-Z][a-z](-[A-Z][A-Za-z]+)?$/) return 0
    return (substr(code, 1, 2) in ISO)
}

function all_in(list, kind,    n, p, i) {   # kind: "region" or "lang"
    n = split(list, p, ","); if (n == 0) return 0
    for (i = 1; i <= n; i++) {
        gsub(/^ +| +$/, "", p[i])
        if (kind == "region" ? !(p[i] in REGION) : !is_lang(p[i])) return 0
    }
    return 1
}

# parse(name): sets P_title P_regions P_langs P_versions P_disc P_status P_free
function parse(name,    rest, tag, inner, s, m, kind) {
    P_title = name; sub(/[ ]*[(\[].*$/, "", P_title); sub(/[ ]+$/, "", P_title)
    P_regions = P_langs = P_versions = P_disc = P_status = ""; P_free = P_title
    rest = name
    while (match(rest, /\([^()]*\)|\[[^][]*\]/)) {
        tag = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
        inner = substr(tag, 2, length(tag) - 2); s = inner; gsub(/, /, ",", s)
        if (substr(tag, 1, 1) == "(" && P_regions == "" && all_in(s, "region")) { P_regions = s; continue }
        if (substr(tag, 1, 1) == "(" && P_langs == "" && all_in(s, "lang")) { P_langs = s; continue }
        P_free = P_free " " tag
        if (inner ~ /^(Disc|Disk|CD|Side) [0-9A-Z]+/) { P_disc = inner; continue }
        if (inner ~ /^(Rev [0-9A-Z.]+|v[0-9][0-9A-Za-z.-]*|Version [0-9][0-9A-Za-z.]*|Build [0-9.]+)$/) {
            P_versions = P_versions (P_versions != "" ? " " : "") inner; continue
        }
        kind = ""
        if (inner ~ /^Beta( [0-9].*)?$/) kind = "beta"
        else if (inner ~ /^(Proto|Prototype|Possible Proto|Putative Proto)( [0-9]+)?$/) kind = "proto"
        else if (inner ~ /^(Pre-)?Alpha( .*)?$/) kind = "alpha"
        else if (inner ~ /^(Demo|Auto Demo|Kiosk Demo|Trial|Taikenban|Sample|Preview)( .*)?$/) kind = "demo"
        else if (inner == "Promo") kind = "promo"
        else if (inner == "Pirate") kind = "pirate"
        else if (inner == "Unl") kind = "unlicensed"
        else if (inner == "Aftermarket") kind = "aftermarket"
        else if (inner == "BIOS") kind = "bios"
        else if (inner == "Program") kind = "program"
        if (kind != "" && index("," P_status ",", "," kind ",") == 0) P_status = P_status (P_status != "" ? "," : "") kind
    }
}

function implied_langs(regions,    n, p, i, l, first) {   # what all the regions imply, if the same
    n = split(regions, p, ","); if (n == 0) return ""
    first = REGION[p[1]]
    for (i = 1; i <= n; i++) if (REGION[p[i]] != first) return ""
    return first
}

function group_name(name,    t) {   # Retool's default group
    t = name; sub(/ \(.*$/, "", t); gsub(/^ +| +$/, "", t)
    sub(/[ ]+([vV]|[Vv]ersion[ ]+)[0-9]+(\.[0-9]+)*[a-z]?$/, "", t)
    return tolower(t)
}

function short_name(name,    i, d, m) {   # Retool's short name: group + "(disc N)"
    for (i = 1; i < NDISC; i += 2) while ((d = index(name, DISC[i])) > 0) name = substr(name, 1, d - 1) DISC[i + 1] substr(name, d + length(DISC[i]))
    if (match(name, /\(Disc [0-9]+\)/)) return group_name(name) " " tolower(substr(name, RSTART, RLENGTH))
    return group_name(name)
}

function unaccent(t,    i, d) {
    if (t !~ /[\200-\377]/) return t
    for (i = 1; i <= NACC; i++) while ((d = index(t, ACC_FROM[i])) > 0) t = substr(t, 1, d - 1) ACC_TO[i] substr(t, d + length(ACC_FROM[i]))
    return t
}

function match_key(t,    m, n, w, i, out) {   # loose title key: case, punctuation, articles, accents
    t = tolower(unaccent(t)); gsub(/&/, " and ", t)
    if (match(t, /^(.*), (the|a|an|le|la|les|der|die|das|el|il)([^a-z].*)?$/, m)) t = m[2] " " m[1] m[3]
    n = split(t, w, /[ \t:-]+/); out = ""
    for (i = 1; i <= n; i++) {
        if (w[i] == "the" || w[i] == "a" || w[i] == "an") continue
        if (w[i] == "ii") w[i] = 2; else if (w[i] == "iii") w[i] = 3; else if (w[i] == "iv") w[i] = 4
        else if (w[i] == "vi") w[i] = 6; else if (w[i] == "vii") w[i] = 7; else if (w[i] == "viii") w[i] = 8
        else if (w[i] == "ix") w[i] = 9
        out = out w[i]
    }
    gsub(/[^0-9a-z\200-\377]/, "", out)
    return out
}

function slug(t,    s, i, h) {   # ASCII, lowercase, dashes; hex for titles with no ASCII letters
    s = tolower(unaccent(t)); gsub(/[^a-z0-9]+/, "-", s); gsub(/^-+|-+$/, "", s)
    if (s != "") return s
    h = "u"; for (i = 1; i <= length(t) && length(h) < 25; i++) h = h sprintf("%02x", BYTE[substr(t, i, 1)])
    return h
}

BEGIN { for (i = 0; i < 256; i++) BYTE[sprintf("%c", i)] = i }

function nat(s,    out, m) {   # a sort key that orders numbers by value
    out = ""
    while (match(s, /[0-9]+/)) { out = out substr(s, 1, RSTART - 1) sprintf("%012d", substr(s, RSTART, RLENGTH) + 0); s = substr(s, RSTART + RLENGTH) }
    return out s
}

function year_of(v,    m) { return match(v, /(^|[^0-9])(19[5-9][0-9]|20[0-4][0-9])([^0-9]|$)/, m) ? m[2] + 0 : 0 }
