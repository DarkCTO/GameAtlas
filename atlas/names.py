"""Reading No-Intro and Redump style names.

The region list, implied languages and disc renames follow Retool's
internal-config.json (BSD-3-Clause, Copyright (c) unexpectedpanda); see NOTICE.
"""

import re

# Region -> language a release from there implies when its name carries no
# language tag. Empty: the region implies none.
REGIONS = {
    "USA": "En", "World": "En", "Canada": "En", "Europe": "En", "UK": "En",
    "Australia": "En", "New Zealand": "En", "Singapore": "En", "Ireland": "En",
    "Japan": "Ja", "Asia": "", "Thailand": "", "Spain": "Es", "Mexico": "Es-MX",
    "Argentina": "Es", "Peru": "Es", "Latin America": "Es-XL", "Brazil": "Pt-BR",
    "Portugal": "Pt", "France": "Fr", "Belgium": "Fr", "Netherlands": "Nl",
    "Germany": "De", "Austria": "De", "Italy": "It", "Switzerland": "",
    "Hong Kong": "Zh-Hant", "China": "Zh-Hans", "Taiwan": "Zh-Hant", "Korea": "Ko",
    "Russia": "Ru", "Ukraine": "", "Estonia": "Et", "Poland": "Pl", "Latvia": "Lv",
    "Lithuania": "Lt", "Denmark": "Da", "Norway": "No", "Sweden": "Sv",
    "Scandinavia": "", "Finland": "Fi", "Iceland": "Is", "Hungary": "Hu",
    "Czech": "Cs", "Greece": "El", "Macedonia": "Mk", "India": "En",
    "South Africa": "", "Israel": "He", "Slovakia": "Sk", "Turkey": "Tr",
    "Croatia": "Hr", "Slovenia": "Sl", "United Arab Emirates": "Ar",
    "Bulgaria": "Bg", "Romania": "Ro", "Albania": "Sq", "Serbia": "Sr",
    "Indonesia": "Id", "Unknown": "",
}

# ISO 639-1, as DAT names write them. "Yi" is left out: in these names it is
# the Chinese numeral (Disc 1), never Yiddish.
ISO_639_1 = set("""
Aa Ab Af Ak Am An Ar As Av Ay Az Ba Be Bg Bh Bi Bm Bn Bo Br Bs Ca Ce Ch Co Cr Cs
Cu Cv Cy Da De Dv Dz Ee El En Eo Es Et Eu Fa Ff Fi Fj Fo Fr Fy Ga Gd Gl Gn Gu Gv
Ha He Hi Ho Hr Ht Hu Hy Hz Ia Id Ie Ig Ii Ik Io Is It Iu Ja Jv Ka Kg Ki Kj Kk Kl
Km Kn Ko Kr Ks Ku Kv Kw Ky La Lb Lg Li Ln Lo Lt Lu Lv Mg Mh Mi Mk Ml Mn Mr Ms Mt
My Na Nb Nd Ne Ng Nl Nn No Nr Nv Ny Oc Oj Om Or Os Pa Pi Pl Ps Pt Qu Rm Rn Ro Ru
Rw Sa Sc Sd Se Sg Si Sk Sl Sm Sn So Sq Sr Ss St Su Sv Sw Ta Te Tg Th Ti Tk Tl Tn
To Tr Ts Tt Tw Ty Ug Uk Ur Uz Ve Vi Vo Wa Wo Xh Yo Za Zh Zu
""".split())
LANG_CODE = re.compile(r"^([A-Z][a-z])(?:-[A-Z][A-Za-z]+)?$")


def is_lang(code):
    m = LANG_CODE.match(code)
    return bool(m) and m.group(1) in ISO_639_1

# Applied in order, as Retool does, to bring disc names to "(Disc N)".
DISC_RENAME = [
    ("(Disc 0", "(Disc "), ("(Disco ", "(Disc "), ("(Disk ", "(Disc "),
    ("(Dysk ", "(Disc "), ("(CD ", "(Disc "), ("(Disque ", "(Disc "),
    ("(Lato ", "(Disc "), ("(Seite ", "(Disc "), ("(Teil ", "(Disc "),
    ("(Disc )", "(Disc 0)"), ("(Disc A)", "(Disc 1)"), ("(Disc B)", "(Disc 2)"),
    ("(Disc C)", "(Disc 3)"), ("(Disc D)", "(Disc 4)"), ("(Disc E)", "(Disc 5)"),
    ("(Disc F)", "(Disc 6)"), ("(Disc G)", "(Disc 7)"), ("(Disc H)", "(Disc 8)"),
    ("(Side A)", "(Disc 1)"), ("(Side B)", "(Disc 2)"),
    ("(Disc Uno)", "(Disc 1)"), ("(Disc Due)", "(Disc 2)"),
    ("(Disc One)", "(Disc 1)"), ("(Disc Two)", "(Disc 2)"),
]

STATUS_TAGS = [
    ("beta", re.compile(r"^Beta(?: \d+.*)?$")),
    ("proto", re.compile(r"^(?:Proto|Prototype|Possible Proto|Putative Proto)(?: \d+)?$")),
    ("alpha", re.compile(r"^(?:Pre-)?Alpha(?: .*)?$")),
    ("demo", re.compile(r"^(?:Demo|Auto Demo|Kiosk Demo|Trial|Taikenban|Sample|Preview)(?: .*)?$")),
    ("promo", re.compile(r"^Promo$")),
    ("pirate", re.compile(r"^Pirate$")),
    ("unlicensed", re.compile(r"^Unl$")),
    ("aftermarket", re.compile(r"^Aftermarket$")),
    ("bios", re.compile(r"^BIOS$")),
    ("program", re.compile(r"^Program$")),
]

VERSION_TAG = re.compile(r"^(?:Rev [0-9A-Z.]+|v[0-9][0-9A-Za-z.\-]*|Version [0-9][0-9A-Za-z.]*|Build [0-9.]+)$")
VERSION_IN_TITLE = re.compile(r"\s+(?:v|Version\s+)\d+(?:\.\d+)*[a-z]?$", re.IGNORECASE)
TAG = re.compile(r"\s*(\([^()]*\)|\[[^\[\]]*\])")


def tags_of(name):
    return [m.group(1) for m in TAG.finditer(name)]


def base_title(name):
    """The name up to its first tag."""
    cut = re.search(r"\s*[(\[]", name)
    return (name[: cut.start()] if cut else name).strip()


def parse(name):
    """Split a DAT name into the facts its tags state."""
    out = {"title": base_title(name), "regions": [], "languages": [], "status": [],
           "versions": [], "disc": None, "other": []}
    for raw in tags_of(name):
        inner = raw[1:-1].strip()
        parts = [p.strip() for p in inner.split(",")]
        if raw.startswith("(") and not out["regions"] and parts and all(p in REGIONS for p in parts):
            out["regions"] = parts
        elif raw.startswith("(") and not out["languages"] and parts and all(is_lang(p) for p in parts):
            out["languages"] = parts
        elif re.match(r"^(?:Disc|Disk|CD|Side) [0-9A-Z]+", inner):
            out["disc"] = inner
        elif VERSION_TAG.match(inner):
            out["versions"].append(inner)
        else:
            for kind, pat in STATUS_TAGS:
                if pat.match(inner):
                    out["status"].append(kind)
                    break
            else:
                out["other"].append(inner)
    return out


def implied_languages(regions):
    """What the regions imply, when all of them imply the same language."""
    langs = {REGIONS.get(r, "") for r in regions}
    if len(langs) == 1 and "" not in langs:
        return sorted(langs)
    return []


def group_name(name):
    """Retool's default group: the name before its first "(", lowercase, versions removed."""
    title = name.split(" (", 1)[0].strip()
    title = VERSION_IN_TITLE.sub("", title)
    return title.lower()


def normalize_discs(name):
    for old, new in DISC_RENAME:
        name = name.replace(old, new)
    return name


def short_name(name):
    """Retool's short name, close enough for clone list search terms:
    the group name plus a normalized "(Disc N)" when the name has one."""
    name = normalize_discs(name)
    disc = re.search(r"\(Disc \d+\)", name)
    out = group_name(name)
    if disc:
        out += " " + disc.group(0).lower()
    return out


def region_free_name(name):
    """The full name with its region and language tags removed."""
    keep = []
    first = True
    for raw in tags_of(name):
        inner = raw[1:-1]
        parts = [p.strip() for p in inner.split(",")]
        if raw.startswith("(") and (all(p in REGIONS for p in parts) or all(is_lang(p) for p in parts)):
            continue
        keep.append(raw)
        first = False
    return " ".join([base_title(name)] + keep)


def match_key(text):
    """A loose key for matching titles across sources: case, punctuation,
    articles moved to the end ("Legend of Zelda, The") and accents don't count."""
    import unicodedata
    t = unicodedata.normalize("NFKD", text)
    t = "".join(c for c in t if not unicodedata.combining(c)).lower()
    t = t.replace("&", " and ")
    m = re.match(r"^(.*), (the|a|an|le|la|les|der|die|das|el|il)\b(.*)$", t)
    if m:
        t = f"{m.group(2)} {m.group(1)}{m.group(3)}"
    t = re.sub(r"\b(the|a|an)\b", " ", t)
    roman = {"ii": "2", "iii": "3", "iv": "4", "vi": "6", "vii": "7", "viii": "8", "ix": "9"}
    t = " ".join(roman.get(w, w) for w in re.split(r"[\s\-:]+", t))
    return re.sub(r"[^0-9a-z\u0080-￿]+", "", t)
