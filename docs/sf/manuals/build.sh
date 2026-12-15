#!/usr/bin/env bash
#
# build.sh - assemble the Z98 manual static site from pages/ and inc/.
#
# Clears and recreates dist/, splices the shared includes and skeleton around
# every source page, substitutes {{BASE}} ("" for pages/en, "en/" for
# pages/root), sets the per-page current-page marker, regenerates the English
# search index at dist/en/search-data.js, and copies static assets from en/.
# Offline only; paths resolve relative to this script so it works from any
# working directory. Idempotent and byte-deterministic.

set -e

LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

python3 - "$SCRIPT_DIR" <<'PY'
import os
import re
import sys

ROOT = os.path.abspath(sys.argv[1])
PAGES_EN = os.path.join(ROOT, "pages", "en")
PAGES_ROOT = os.path.join(ROOT, "pages", "root")
INC_DIR = os.path.join(ROOT, "inc")
EN_DIR = os.path.join(ROOT, "en")
DIST_DIR = os.path.join(ROOT, "dist")

TITLE_RE = re.compile(r"<title>(.*?)</title>", re.S)
KEYWORDS_RE = re.compile(
    r'<meta\s+name="keywords"\s+content="([^"]*)"', re.I
)
REL_RE = re.compile(
    r'<link\s+rel="(home|up|prev|next)"\s+href="([^"]*)"', re.I
)
H1_RE = re.compile(r"<h1[^>]*>(.*?)</h1>", re.S)
INCLUDE_LINK_RE = re.compile(r'<a href="([^"]+)">([^<]*)</a>')


def read_text(path):
    with open(path, "r", encoding="latin-1") as handle:
        return handle.read()


def write_text(path, text):
    with open(path, "w", encoding="latin-1", newline="\n") as handle:
        handle.write(text)


def parse_source(path):
    raw = read_text(path)
    title = TITLE_RE.search(raw)
    keywords = KEYWORDS_RE.search(raw)
    if title is None:
        raise SystemExit("missing <title> in %s" % path)
    if keywords is None:
        raise SystemExit("missing keywords meta in %s" % path)
    rels = {}
    for match in REL_RE.finditer(raw):
        rels[match.group(1).lower()] = match.group(2)
    for needed in ("home", "up", "prev", "next"):
        if needed not in rels:
            raise SystemExit("missing rel=%s in %s" % (needed, path))
    if "</head>" not in raw:
        raise SystemExit("missing </head> in %s" % path)
    body = raw.split("</head>", 1)[1].strip("\n")
    heading = H1_RE.search(body)
    h1_inner = heading.group(1).strip() if heading else os.path.basename(path)
    return {
        "path": path,
        "title": title.group(1).strip(),
        "keywords": keywords.group(1),
        "rels": rels,
        "body": body,
        "h1": h1_inner,
    }


def js_escape(value):
    out = []
    for ch in value:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "<":
            out.append("\\x3c")
        elif ch == ">":
            out.append("\\x3e")
        elif ch == "&":
            out.append("\\x26")
        elif ch in "\r\n":
            continue
        else:
            out.append(ch)
    return "".join(out)


def mark_current(content, page_relpath, allow_cur=True):
    page_dir = os.path.dirname(page_relpath)
    state = {"marked": not allow_cur}

    def replace(match):
        href = match.group(1)
        label = match.group(2)
        target = os.path.normpath(os.path.join(page_dir, href))
        if target == page_relpath:
            if not state["marked"]:
                state["marked"] = True
                return '<b class="cur">%s</b>' % label
            return "<b>%s</b>" % label
        return match.group(0)

    return INCLUDE_LINK_RE.sub(replace, content)


def process_include(text, base, page_relpath, mark):
    text = text.replace("{{BASE}}", base).strip("\n")
    if mark:
        text = mark_current(text, page_relpath)
    return text


def collect_sources():
    en_names = sorted(
        name for name in os.listdir(PAGES_EN) if name.endswith(".html")
    )
    root_names = sorted(
        name for name in os.listdir(PAGES_ROOT) if name.endswith(".html")
    )
    pages = []
    for name in en_names:
        path = os.path.join(PAGES_EN, name)
        meta = parse_source(path)
        meta["relpath"] = "en/" + name
        meta["name"] = name
        meta["base"] = ""
        meta["kind"] = "en"
        pages.append(meta)
    for name in root_names:
        path = os.path.join(PAGES_ROOT, name)
        meta = parse_source(path)
        meta["relpath"] = name
        meta["name"] = name
        meta["base"] = "en/"
        meta["kind"] = "root"
        pages.append(meta)
    return pages


def build_include(name, base, page_relpath, mark=True):
    path = os.path.join(INC_DIR, name)
    return process_include(read_text(path), base, page_relpath, mark)


def build_search_data(en_pages):
    entries = []
    for meta in en_pages:
        entries.append(
            '{file:"%s",title:"%s",keywords:"%s",heading:"%s"}'
            % (
                js_escape(meta["name"]),
                js_escape(meta["title"]),
                js_escape(meta["keywords"]),
                js_escape(meta["h1"]),
            )
        )
    return "var z98SearchData = [" + ",".join(entries) + "];\n"


VOLUME_BREADCRUMBS = {
    "vol1": ("Volume I &mdash; Getting Started", "vol1-00-title.html"),
    "vol2": ("Volume II &mdash; Learning Z98", "vol2-00-title.html"),
    "vol3": ("Volume III &mdash; Working in the Era", "vol3-00-title.html"),
    "vol4": ("Volume IV &mdash; Reference", "vol4-00-title.html"),
    "vol5": ("Volume V &mdash; HOWTO", "vol5-00-index.html"),
}


def build_breadcrumb(meta, base):
    rels = meta["rels"]
    title = meta["title"]
    prefix = "Z98 Manual: "
    page_label = title[len(prefix):] if title.startswith(prefix) else title
    parts = ['<a href="%s">Manual</a>' % rels["home"]]
    volume = VOLUME_BREADCRUMBS.get(meta["name"][:4])
    if meta["kind"] == "en" and volume is not None:
        vol_label, vol_target = volume
        if meta["name"] == vol_target:
            parts.append(vol_label)
        else:
            parts.append(
                '<a href="%s%s">%s</a>' % (base, vol_target, vol_label)
            )
            parts.append(page_label)
    elif meta["kind"] == "root" and meta["name"] == "index.html":
        parts.append("Language selector")
    else:
        parts.append(page_label)
    return (
        '<table class="crumb" width="100%%" cellpadding="0" cellspacing="0" '
        'border="0">\n<tr>\n<td>\n%s\n</td>\n</tr>\n</table>\n'
        % " &rsaquo; ".join(parts)
    )


def render_page(meta, pages_by_rel, lang_inc, nav_inc, foot_inc, top_inc, seed_inc):
    base = meta["base"]
    relpath = meta["relpath"]
    page_dir = os.path.dirname(relpath)
    rels = meta["rels"]

    nav_vol = ""
    vol_match = re.match(r"^(vol[1-5])-", meta["name"])
    if meta["kind"] == "en" and vol_match:
        nav_vol = build_include(
            "nav-v%s.html" % vol_match.group(1)[-1], base, relpath, mark=True
        )

    nav = process_include(nav_inc, base, relpath, mark=False)
    nav = mark_current(nav, relpath, allow_cur='class="cur"' not in nav_vol)
    foot = process_include(foot_inc, base, relpath, mark=False)
    top_nav = process_include(top_inc, base, relpath, mark=False)

    prev_href = rels.get("prev", "")
    next_href = rels.get("next", "")
    prev_target = os.path.normpath(os.path.join(page_dir, prev_href))
    next_target = os.path.normpath(os.path.join(page_dir, next_href))
    prev_label = pages_by_rel.get(prev_target, {}).get("h1", prev_href)
    next_label = pages_by_rel.get(next_target, {}).get("h1", next_href)
    foot = (
        foot.replace("{{PREV_LABEL}}", prev_label)
        .replace("{{NEXT_LABEL}}", next_label)
        .replace("{{PREV}}", prev_href)
        .replace("{{NEXT}}", next_href)
    )
    top_nav = (
        top_nav.replace("{{PREV_LABEL}}", prev_label)
        .replace("{{NEXT_LABEL}}", next_label)
        .replace("{{PREV}}", prev_href)
        .replace("{{NEXT}}", next_href)
    )

    search_script = ""
    if relpath == "en/search.html":
        search_script = (
            '<script type="text/javascript" src="%ssearch-data.js"></script>\n'
            % base
        )

    out = []
    out.append(
        '<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.0 Transitional//EN"\n'
        '  "http://www.w3.org/TR/REC-html40/loose.dtd">\n'
    )
    out.append('<html lang="en">\n')
    out.append("<head>\n")
    out.append("<title>%s</title>\n" % meta["title"])
    out.append(
        '<meta http-equiv="Content-Type" '
        'content="text/html; charset=iso-8859-1">\n'
    )
    out.append('<meta name="generator" content="z98doc 0.1">\n')
    out.append('<meta name="keywords" content="%s">\n' % meta["keywords"])
    out.append(
        '<link rel="stylesheet" type="text/css" href="%sz98.css">\n' % base
    )
    out.append(
        '<link rel="stylesheet" type="text/css" href="%sz98-print.css" '
        'media="print">\n' % base
    )
    out.append('<link rel="home" href="%s">\n' % rels["home"])
    out.append('<link rel="up" href="%s">\n' % rels["up"])
    out.append('<link rel="prev" href="%s">\n' % rels["prev"])
    out.append('<link rel="next" href="%s">\n' % rels["next"])
    out.append("</head>\n")
    out.append(
        '<body bgcolor="#fffff0" text="#000000" link="#000080" '
        'vlink="#800080" alink="#800080" onload="preload()">\n'
    )
    out.append("<center>\n")
    out.append(
        '<table width="760" border="0" cellpadding="0" cellspacing="0">\n'
    )
    out.append("<tr>\n")
    out.append(
        '<td colspan="2" class="langbar" bgcolor="#c8c0a0" align="right">'
        "%s</td>\n" % lang_inc.strip("\n")
    )
    out.append("</tr>\n")
    out.append("<tr>\n")
    out.append(
        '<td width="170" valign="top" class="sidebar" bgcolor="#c8c0a0">\n'
    )
    out.append(
        '<img src="%sgfx/spacer.gif" width="170" height="1" alt=""><br>\n'
        % base
    )
    out.append('<font size="1">\n')
    out.append(nav + "\n")
    if nav_vol:
        out.append(nav_vol + "\n")
    out.append("</font>\n")
    out.append("</td>\n")
    out.append('<td width="590" valign="top" class="body">\n')
    out.append(
        '<img src="%sgfx/spacer.gif" width="590" height="1" alt=""><br>\n'
        % base
    )
    out.append(build_breadcrumb(meta, base))
    out.append(top_nav + "\n")
    out.append(seed_inc.strip("\n") + "\n")
    out.append(meta["body"] + "\n")
    out.append("</td>\n")
    out.append("</tr>\n")
    out.append("<tr>\n")
    out.append(
        '<td colspan="2" class="navbtns" bgcolor="#c8c0a0">\n'
        "%s\n</td>\n" % foot
    )
    out.append("</tr>\n")
    out.append("</table>\n")
    out.append("</center>\n")
    if search_script:
        out.append(search_script)
    out.append(
        '<script type="text/javascript" src="%sdoc.js"></script>\n' % base
    )
    out.append("</body>\n")
    out.append("</html>\n")
    return "".join(out)


def copy_assets():
    copied = 0
    dist_en = os.path.join(DIST_DIR, "en")
    os.makedirs(dist_en, exist_ok=True)
    for dirpath, dirnames, filenames in os.walk(EN_DIR):
        dirnames.sort()
        rel = os.path.relpath(dirpath, EN_DIR)
        target_dir = dist_en if rel == "." else os.path.join(dist_en, rel)
        os.makedirs(target_dir, exist_ok=True)
        for name in sorted(filenames):
            if name.endswith(".html") or name == "search-data.js":
                continue
            src = os.path.join(dirpath, name)
            dst = os.path.join(target_dir, name)
            with open(src, "rb") as src_handle:
                data = src_handle.read()
            with open(dst, "wb") as dst_handle:
                dst_handle.write(data)
            copied += 1
    return copied


def main():
    pages = collect_sources()
    pages_by_rel = {meta["relpath"]: meta for meta in pages}
    en_pages = [meta for meta in pages if meta["kind"] == "en"]

    lang_inc = read_text(os.path.join(INC_DIR, "lang.html"))
    nav_inc = read_text(os.path.join(INC_DIR, "nav.html"))
    foot_inc = read_text(os.path.join(INC_DIR, "foot.html"))
    top_inc = read_text(os.path.join(INC_DIR, "topnav.html"))
    seed_inc = read_text(os.path.join(INC_DIR, "seed.html"))

    if os.path.isdir(DIST_DIR):
        import shutil

        shutil.rmtree(DIST_DIR)
    os.makedirs(os.path.join(DIST_DIR, "en"))

    for meta in pages:
        rendered = render_page(
            meta, pages_by_rel, lang_inc, nav_inc, foot_inc, top_inc, seed_inc
        )
        out_path = os.path.join(DIST_DIR, meta["relpath"])
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        write_text(out_path, rendered)

    write_text(
        os.path.join(DIST_DIR, "en", "search-data.js"),
        build_search_data(en_pages),
    )
    copied = copy_assets()
    print(
        "build.sh: indexed %d pages, emitted %d pages, copied %d files to %s"
        % (len(en_pages), len(pages), copied, DIST_DIR)
    )


if __name__ == "__main__":
    main()
PY
