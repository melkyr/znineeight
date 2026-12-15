#!/usr/bin/env python3
"""Mechanical validator for the Z98 manual static site.

Python 3 standard library only; no network. Exits nonzero on the first
failure and names the offending file.

Validates the built dist/ pages (113 en + 3 root = 116) and the source/template
rules under pages/ and inc/. Checks, in order:

  1. source/template tree syntax: 113 pages/en + 3 pages/root pages, metadata
     headers and rel links, no chrome or forbidden tags, shared includes,
     spacer.gif, old flat sources removed, and allowed template tokens;
  2. the 116-page source/dist bijection and generated search-data.js escaping;
  3. every local href/src in dist/ resolves to an existing file;
  4. every dist page carries rel=home/up/prev/next;
  5. the language bar links only to shipped language roots;
  6. lang="en" and the ISO-8859-1 charset meta are present;
  7. the forbidden list (HTML5 tags, <div>, PNG/SVG/web fonts, http(s):// in
     href/src, inline <style>, <script src> other than doc.js and search-data.js
     on search.html), and the 2048-byte cap on doc.js;
  8. the fixed 760/170/590 two-column frame with gfx/spacer.gif and both BASE
     URL prefixes;
  9. current-page markers in the sidebar match the output filename;
 10. CSS and source/template CSS-like content carry no forbidden tokens
     (@page, page-break*, overflow, max-width, display other than none,
     including display:block), with negative self-tests;
 11. the figure-placeholder 1:1 match with dist/todo-figures-list.html;
 12. the no-CSS baseline (heading and prev/contents/next footer survive with
     the stylesheet links stripped).
"""

import os
import re
import sys
from collections import Counter
from html.parser import HTMLParser

ROOT = os.path.dirname(os.path.abspath(__file__))
DIST_DIR = os.path.abspath(os.path.join(ROOT, "dist"))
PAGES_EN = os.path.join(ROOT, "pages", "en")
PAGES_ROOT = os.path.join(ROOT, "pages", "root")
INC_DIR = os.path.join(ROOT, "inc")
EN_DIR = os.path.join(ROOT, "en")

EXPECTED_EN_PAGES = 113
EXPECTED_ROOT_PAGES = 3
EXPECTED_TOTAL_PAGES = 116
ROOT_PAGE_NAMES = ("index.html", "readme.html", "todo-figures-list.html")
INCLUDES = (
    "lang.html",
    "nav.html",
    "nav-v1.html",
    "nav-v2.html",
    "nav-v3.html",
    "nav-v4.html",
    "nav-v5.html",
    "foot.html",
    "seed.html",
)
SEED_REQUIRED = (
    "THIS PAGE DOCUMENTS",
    "zig1_5_clean",
    "0e78817e97d520355ea13406a38c5637",
    "release/seed/zig1-seed.tgz",
    "repro/mi_matrix",
)
CALLOUT_CLASSES = frozenset(("note", "warn", "stop", "divergence", "planned"))
OLD_CALLOUT_BGCOLORS = frozenset((
    "#ffffc8", "#e0f0e0", "#ffe8c8", "#ffd8d8", "#e8e0e0",
))
ALLOWED_TOKENS = frozenset((
    "BASE",
    "PREV",
    "NEXT",
    "PREV_LABEL",
    "NEXT_LABEL",
))
TOKEN_RE = re.compile(r"\{\{([A-Z_]+)\}\}")

FIGURE_LIST = "todo-figures-list.html"
FIGURE_SCAN_EXCLUDE = frozenset(("en/vol4-24-html-style.html",))
CSS_FILES = ("en/z98.css", "en/z98-print.css")
DOC_JS = "en/doc.js"
DOC_JS_MAX_BYTES = 2048
SHIPPED_LANGS = frozenset(("en",))
SPACER_GIF = "en/gfx/spacer.gif"

HTML5_TAGS = frozenset((
    "section", "article", "nav", "header", "footer", "main", "figure",
))
FORBIDDEN_ASSET_EXT = (".png", ".svg", ".woff", ".woff2", ".ttf", ".otf", ".eot")
CSS_FORBIDDEN = (
    ("page-break", r"page-break"),
    ("@page", r"@page\b"),
    ("overflow", r"\boverflow\b"),
    ("max-width", r"\bmax-width\b"),
    ("position:", r"position\s*:"),
    ("flex", r"\bflex\b"),
    ("grid", r"\bgrid\b"),
    ("@media", r"@media"),
    ("@font-face", r"@font-face"),
    (":nth", r":nth"),
    (":hover", r":hover"),
    ("rgb(", r"rgba?\("),
    ("@import", r"@import"),
)
DISPLAY_RE = re.compile(r"\bdisplay\s*:\s*([^;}\n]*)", re.IGNORECASE)
FRAME_TABLE_OK = (
    ("width", "760"),
    ("border", "0"),
    ("cellpadding", "0"),
    ("cellspacing", "0"),
)
SEARCH_ENTRY_RE = re.compile(
    r'\{file:"([^"]+)",title:"((?:\\\\|\\"|\\x[0-9a-fA-F]{2}|[^"\\])*)",'
    r'keywords:"((?:\\\\|\\"|\\x[0-9a-fA-F]{2}|[^"\\])*)",'
    r'heading:"((?:\\\\|\\"|\\x[0-9a-fA-F]{2}|[^"\\])*)"\}'
)
SEARCH_ESCAPE_RE = re.compile(r"\\(?:[\\\"]|x[0-9a-fA-F]{2})")

FIGURE_RE = re.compile(
    r"Figure\s+([A-Za-z0-9][A-Za-z0-9._-]*)\s*"
    r"(?:&mdash;|\u2014|--|\u2013)\s*Win9x screenshot pending",
    re.IGNORECASE,
)
LANG_ROOT_RE = re.compile(r"^(?:\.\./|/)*([a-z]{2}(?:-[a-z]{2})?)/")
SCHEME_RE = re.compile(r"^[a-z][a-z0-9+.-]*:", re.IGNORECASE)
LINK_TAG_RE = re.compile(r"<link\b[^>]*>", re.IGNORECASE)
REL_STYLESHEET_RE = re.compile(r"""rel\s*=\s*["']?stylesheet""", re.IGNORECASE)
FOOTER_RE = re.compile(r"<p>\s*Previous:.*?Next:", re.IGNORECASE | re.DOTALL)
CONTENTS_LINK_RE = re.compile(r"<a\b[^>]*>\s*Contents\s*</a>", re.IGNORECASE)
TITLE_RE = re.compile(r"<title>(.*?)</title>", re.S)
KEYWORDS_RE = re.compile(
    r'<meta\s+name="keywords"\s+content="([^"]*)"', re.IGNORECASE
)
REL_RE = re.compile(
    r'<link\s+rel="(home|up|prev|next)"\s+href="([^"]*)"', re.IGNORECASE
)
H1_RE = re.compile(r"<h1[^>]*>(.*?)</h1>", re.S)
SIDEBAR_LINK_RE = re.compile(r'<a href="([^"]+)">([^<]*)</a>')
CURRENT_MARK_RE = re.compile(r'<b class="cur">([^<]*)</b>')
INCLUDE_TOKEN_LINK_RE = re.compile(
    r'<a href="([^"]+)">([^<]*)</a>'
)


class CheckError(Exception):
    pass


def fail(path, message):
    raise CheckError("%s: %s" % (path, message))


def relpath(path):
    return os.path.relpath(path, ROOT).replace(os.sep, "/")


def distrel(path):
    return os.path.relpath(path, DIST_DIR).replace(os.sep, "/")


def read_latin1(path):
    with open(path, "r", encoding="latin-1") as handle:
        return handle.read()


class PageParser(HTMLParser):
    def __init__(self):
        HTMLParser.__init__(self, convert_charrefs=True)
        self.start_tags = []
        self.links = []
        self.tables = []
        self.text = []
        self.has_html = False
        self.has_head = False
        self.has_body = False
        self.h1_count = 0
        self.style_count = 0
        self._pre_depth = 0
        self._table_stack = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        line = self.getpos()[0]
        if tag == "pre":
            self._pre_depth += 1
            return
        if self._pre_depth > 0:
            return
        self.start_tags.append((tag, attrs, line))
        for name, value in attrs.items():
            if name in ("href", "src") and value is not None:
                self.links.append((name, value, line))
        if tag == "html":
            self.has_html = True
        elif tag == "head":
            self.has_head = True
        elif tag == "body":
            self.has_body = True
        elif tag == "h1":
            self.h1_count += 1
        elif tag == "style":
            self.style_count += 1
        if tag == "table":
            self._table_stack.append([attrs, line, []])

    def handle_endtag(self, tag):
        if tag == "pre":
            if self._pre_depth > 0:
                self._pre_depth -= 1
            return
        if self._pre_depth > 0:
            return
        if tag == "table" and self._table_stack:
            attrs, line, text = self._table_stack.pop()
            self.tables.append((attrs, line, "".join(text)))

    def handle_data(self, data):
        if self._pre_depth > 0:
            return
        self.text.append(data)
        for frame in self._table_stack:
            frame[2].append(data)


class RowParser(HTMLParser):
    def __init__(self):
        HTMLParser.__init__(self, convert_charrefs=True)
        self.rows = []
        self._row = None
        self._cell = None
        self._tbody_depth = 0

    def handle_starttag(self, tag, attrs):
        if tag == "tbody":
            self._tbody_depth += 1
        elif tag == "tr" and self._tbody_depth > 0:
            self._row = []
        elif tag in ("td", "th") and self._row is not None:
            self._cell = []

    def handle_endtag(self, tag):
        if tag == "tbody":
            if self._tbody_depth > 0:
                self._tbody_depth -= 1
        elif tag in ("td", "th") and self._cell is not None:
            if self._row is not None:
                self._row.append((tag, "".join(self._cell).strip()))
            self._cell = None
        elif tag == "tr" and self._row is not None:
            if any(kind == "td" for kind, _ in self._row):
                self.rows.append([text for _, text in self._row])
            self._row = None

    def handle_data(self, data):
        if self._cell is not None:
            self._cell.append(data)


def parse_document(path):
    raw = read_latin1(path)
    parser = PageParser()
    try:
        parser.feed(raw)
        parser.close()
    except Exception as exc:
        fail(relpath(path), "does not parse: %s" % exc)
    return raw, parser


def css_token_problem(text):
    for label, pattern in CSS_FORBIDDEN:
        if re.search(pattern, text, re.IGNORECASE):
            return "forbidden CSS/template token %r" % label
    for match in DISPLAY_RE.finditer(text):
        value = match.group(1).strip().lower()
        if value != "none":
            return "forbidden CSS/template token display:%s (only none allowed)" % (
                value or "<empty>"
            )
    return None


def check_css_tokens(label, text):
    problem = css_token_problem(text)
    if problem is not None:
        fail(label, problem)


def heading_id_problem(start_tags, links):
    seen = set()
    ids = set()
    for tag, attrs, line in start_tags:
        val = attrs.get("id")
        if val is not None and val.strip():
            ids.add(val)
        if tag in ("h2", "h3"):
            if not val or not val.strip():
                return "line %d: <%s> missing non-empty id" % (line, tag)
            if val in seen:
                return "line %d: duplicate heading id %r" % (line, val)
            seen.add(val)
    for attr, value, line in links:
        if attr != "href":
            continue
        target = value.strip()
        if not target.startswith("#"):
            continue
        frag = target[1:]
        if not frag:
            return "line %d: empty in-page link %r" % (line, value)
        if frag not in ids:
            return "line %d: in-page link %r does not resolve" % (line, value)
    return None


def callout_problem(start_tags):
    for tag, attrs, line in start_tags:
        classes = (attrs.get("class") or "").split()
        for cls in classes:
            if cls in CALLOUT_CLASSES and tag != "table":
                return (
                    "line %d: callout class %r must be on a table, found <%s>"
                    % (line, cls, tag)
                )
        if tag == "table":
            bg = (attrs.get("bgcolor") or "").strip().lower()
            if bg in OLD_CALLOUT_BGCOLORS:
                return (
                    "line %d: old callout table bgcolor %r" % (line, bg)
                )
    return None


def seed_problem(text):
    for required in SEED_REQUIRED:
        if required not in text:
            return "seed banner missing required value %r" % required
    if "class=\"seed\"" not in text or "<table" not in text:
        return "seed banner must be a table carrying class=\"seed\""
    return None


def external_mark_problem(raw):
    anchors = re.findall(
        r'<a\b[^>]*\bclass="[^"]*\bext\b[^"]*"[^>]*>.*?</a>',
        raw,
        re.IGNORECASE | re.DOTALL,
    )
    valid = re.findall(
        r'<a\b[^>]*\bclass="[^"]*\bext\b[^"]*"[^>]*>.*?</a>\s*'
        r'<span class="extmark">\[off-disc\]</span>',
        raw,
        re.IGNORECASE | re.DOTALL,
    )
    if len(anchors) != len(valid):
        return "external link class=\"ext\" missing extmark [off-disc] span"
    return None


def steps_problem(raw):
    step_heads = list(re.finditer(r"<h2[^>]*>Steps</h2>", raw))
    tables = list(re.finditer(
        r'<table\b[^>]*class="[^"]*\bsteps\b[^"]*"[^>]*>', raw
    ))
    if not step_heads:
        if tables:
            return "steps jump table on page without a Steps heading"
        return None
    if len(step_heads) != 1:
        return "expected exactly one Steps heading"
    if len(tables) != 1:
        return "expected exactly one steps jump table"
    head = step_heads[0]
    table = tables[0]
    if table.start() > head.start():
        return "steps jump table must appear before the Steps heading"
    idea = re.search(r"<h2[^>]*>The idea</h2>", raw)
    if idea is not None and table.start() < idea.end():
        return "steps jump table must appear after The idea section"
    next_head = re.search(r"<h2\b", raw[head.end():])
    region_end = head.end() + next_head.start() if next_head else len(raw)
    region = raw[head.end():region_end]
    region_ids = set(re.findall(r'\bid="([^"]+)"', region))
    table_end = raw.find("</table>", table.start())
    if table_end < 0:
        return "unterminated steps jump table"
    chunk = raw[table.start():table_end]
    links = re.findall(r'href="#([^"]*)"', chunk)
    if not links:
        return "steps jump table has no jump links"
    for frag in links:
        if not frag or frag not in region_ids:
            return "steps jump link #%s does not resolve to a step id" % frag
    return None


def run_negative_self_tests():
    bad_cases = {
        "@page": "@page { margin: 1cm; }",
        "overflow": "p { overflow: hidden; }",
        "max-width": "p { max-width: 600px; }",
        "page-break": "p { page-break-after: avoid; }",
        "display:block": "p { display:block; }",
        "display: block": "p { display: block; }",
        "display:inline": "p { display: inline; }",
    }
    for name, text in bad_cases.items():
        if css_token_problem(text) is None:
            fail("check.py self-test", "negative token test %r not detected" % name)
    allowed = "p { display: none; }\npre { font-family: monospace; }"
    if css_token_problem(allowed) is not None:
        fail("check.py self-test", "display: none rejected by token scanner")
    if heading_id_problem([("h2", {}, 1)], []) is None:
        fail("check.py self-test", "heading missing id not detected")
    if heading_id_problem(
        [("h2", {"id": "x"}, 1), ("h3", {"id": "x"}, 2)], []
    ) is None:
        fail("check.py self-test", "duplicate heading id not detected")
    if heading_id_problem(
        [("h2", {"id": "x"}, 1)], [("href", "#y", 1)]
    ) is None:
        fail("check.py self-test", "unresolved in-page link not detected")
    if heading_id_problem(
        [("h2", {"id": "x"}, 1)], [("href", "#x", 1)]
    ) is not None:
        fail("check.py self-test", "valid heading id/link rejected")
    if callout_problem([("div", {"class": "note"}, 1)]) is None:
        fail("check.py self-test", "non-table callout not detected")
    if callout_problem([("table", {"class": "note"}, 1)]) is not None:
        fail("check.py self-test", "table callout rejected")
    if callout_problem(
        [("table", {"bgcolor": "#ffffc8"}, 1)]
    ) is None:
        fail("check.py self-test", "old callout table colour not detected")
    if seed_problem("zig1_5_clean") is None:
        fail("check.py self-test", "incomplete seed data not detected")
    if seed_problem(
        '<table class="seed">THIS PAGE DOCUMENTS '
        "zig1_5_clean 0e78817e97d520355ea13406a38c5637 "
        "release/seed/zig1-seed.tgz repro/mi_matrix</table>"
    ) is not None:
        fail("check.py self-test", "valid seed data rejected")
    if external_mark_problem(
        '<a class="ext" href="x.html">x</a>'
    ) is None:
        fail("check.py self-test", "unmarked external link not detected")
    if external_mark_problem(
        '<a class="ext" href="x.html">x</a> '
        '<span class="extmark">[off-disc]</span>'
    ) is not None:
        fail("check.py self-test", "marked external link rejected")
    if steps_problem(
        '<table class="steps"><tr><td><a href="#s1">x</a></td></tr></table>'
        "<h2>Steps</h2><ol><li id=\"s1\">x</li></ol>"
    ) is not None:
        fail("check.py self-test", "valid steps apparatus rejected")
    if steps_problem(
        '<table class="steps"><tr><td><a href="#s2">x</a></td></tr></table>'
        "<h2>Steps</h2><ol><li id=\"s1\">x</li></ol>"
    ) is None:
        fail("check.py self-test", "bad steps link not detected")


def list_html_names(directory):
    if not os.path.isdir(directory):
        return []
    return sorted(
        name for name in os.listdir(directory) if name.endswith(".html")
    )


def parse_source_meta(path):
    raw = read_latin1(path)
    if not raw.startswith(
        '<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.0 Transitional//EN"'
    ):
        fail(relpath(path), "source must keep the HTML 4.0 Transitional doctype")
    if 'charset=iso-8859-1' not in raw:
        fail(relpath(path), "source must keep the ISO-8859-1 charset meta")
    if not re.search(r'<html\s+lang="en">', raw, re.IGNORECASE):
        fail(relpath(path), 'source must keep lang="en"')
    title = TITLE_RE.search(raw)
    keywords = KEYWORDS_RE.search(raw)
    if title is None or not title.group(1).strip():
        fail(relpath(path), "source missing <title>")
    if keywords is None:
        fail(relpath(path), "source missing keywords meta")
    rels = {}
    for match in REL_RE.finditer(raw):
        rels[match.group(1).lower()] = match.group(2)
    for needed in ("home", "up", "prev", "next"):
        if not rels.get(needed):
            fail(relpath(path), "source missing nonempty rel=%s" % needed)
    if "</head>" not in raw:
        fail(relpath(path), "source missing </head>")
    body = raw.split("</head>", 1)[1].strip("\n")
    if H1_RE.search(body) is None:
        fail(relpath(path), "source body missing <h1>")
    return raw, title.group(1).strip(), keywords.group(1), rels, body


def check_sources():
    en_names = list_html_names(PAGES_EN)
    root_names = list_html_names(PAGES_ROOT)
    if len(en_names) != EXPECTED_EN_PAGES:
        fail(
            "pages/en",
            "expected %d source pages, found %d"
            % (EXPECTED_EN_PAGES, len(en_names)),
        )
    if tuple(root_names) != tuple(sorted(ROOT_PAGE_NAMES)):
        fail(
            "pages/root",
            "expected root pages %s, found %s"
            % (", ".join(sorted(ROOT_PAGE_NAMES)), ", ".join(root_names)),
        )
    for old in ("index.html", "readme.html", "todo-figures-list.html"):
        if os.path.exists(os.path.join(ROOT, old)):
            fail(old, "old root HTML source still present")
    for old in list_html_names(EN_DIR):
        fail("en/" + old, "old flat en/ HTML source still present")
    if os.path.exists(os.path.join(EN_DIR, "search-data.js")):
        fail("en/search-data.js", "old tracked search-data.js still present")

    sources = []
    for name in en_names:
        sources.append((os.path.join(PAGES_EN, name), "en/" + name))
    for name in root_names:
        sources.append((os.path.join(PAGES_ROOT, name), name))

    for path, label in sources:
        raw, _title, _keywords, _rels, body = parse_source_meta(path)
        if TOKEN_RE.search(raw):
            fail(label, "unresolved template token in source page")
        parser = PageParser()
        try:
            parser.feed(raw)
            parser.close()
        except Exception as exc:
            fail(label, "does not parse: %s" % exc)
        if not (parser.has_html and parser.has_head):
            fail(label, "source missing html/head metadata")
        if parser.has_body:
            fail(label, "source page must hold the body only (found <body>)")
        for tag, attrs, line in parser.start_tags:
            if tag in HTML5_TAGS:
                fail(label, "line %d: forbidden HTML5 tag <%s>" % (line, tag))
            if tag == "div":
                fail(label, "line %d: forbidden <div>" % line)
            if tag == "style":
                fail(label, "line %d: forbidden inline <style>" % line)
            if tag == "script":
                fail(label, "line %d: source page must not carry <script>" % line)
            classes = (attrs.get("class") or "").split()
            for chrome in ("langbar", "sidebar", "navbtns"):
                if chrome in classes:
                    fail(
                        label,
                        "line %d: source page must not carry shared chrome class %r"
                        % (line, chrome),
                    )
            if attrs.get("style") is not None:
                check_css_tokens(label + " style attribute", attrs["style"])
        if "</body>" in body or "</html>" in body:
            fail(label, "source body carries document closing tags")
        problem = heading_id_problem(parser.start_tags, parser.links)
        if problem is not None:
            fail(label, problem)
        problem = callout_problem(parser.start_tags)
        if problem is not None:
            fail(label, problem)
        problem = external_mark_problem(raw)
        if problem is not None:
            fail(label, problem)
        problem = steps_problem(raw)
        if problem is not None:
            fail(label, problem)

    for inc_name in INCLUDES:
        path = os.path.join(INC_DIR, inc_name)
        if not os.path.exists(path):
            fail("inc/" + inc_name, "missing shared include")
        raw = read_latin1(path)
        for match in TOKEN_RE.finditer(raw):
            if match.group(1) not in ALLOWED_TOKENS:
                fail(
                    "inc/" + inc_name,
                    "unknown template token %r" % match.group(0),
                )
        parser = PageParser()
        try:
            parser.feed(raw)
            parser.close()
        except Exception as exc:
            fail("inc/" + inc_name, "does not parse: %s" % exc)
        for tag, attrs, line in parser.start_tags:
            if tag in HTML5_TAGS or tag == "div":
                fail("inc/" + inc_name, "line %d: forbidden <%s>" % (line, tag))
            if tag == "style":
                fail("inc/" + inc_name, "line %d: forbidden <style>" % line)
            if tag == "script":
                fail("inc/" + inc_name, "line %d: forbidden <script>" % line)
            if attrs.get("style") is not None:
                check_css_tokens(
                    "inc/" + inc_name + " style attribute", attrs["style"]
                )

    seed_raw = read_latin1(os.path.join(INC_DIR, "seed.html"))
    problem = seed_problem(seed_raw)
    if problem is not None:
        fail("inc/seed.html", problem)

    lang_raw = read_latin1(os.path.join(INC_DIR, "lang.html"))
    if "English" not in lang_raw or "Espa&ntilde;ol" not in lang_raw:
        fail("inc/lang.html", "language bar include missing shipped/unshipped text")
    nav_raw = read_latin1(os.path.join(INC_DIR, "nav.html"))
    for required in (
        "{{BASE}}index.html",
        "{{BASE}}toc.html",
        "{{BASE}}readme.html",
        "{{BASE}}search.html",
        "{{BASE}}vol1-00-title.html",
    ):
        if required not in nav_raw:
            fail("inc/nav.html", "base nav include missing %s" % required)
    for volume in range(1, 6):
        inc_name = "nav-v%d.html" % volume
        raw = read_latin1(os.path.join(INC_DIR, inc_name))
        if 'id="toc"' not in raw or ("{{BASE}}vol%d-" % volume) not in raw:
            fail("inc/" + inc_name, "per-volume nav include missing TOC links")
    foot_raw = read_latin1(os.path.join(INC_DIR, "foot.html"))
    for required in (
        "{{PREV}}",
        "{{NEXT}}",
        "{{PREV_LABEL}}",
        "{{NEXT_LABEL}}",
        "{{BASE}}gfx/btn-prev.gif",
        "{{BASE}}gfx/btn-index.gif",
        "{{BASE}}gfx/btn-next.gif",
        "{{BASE}}toc.html",
        "Previous:",
        "Contents",
        "Next:",
    ):
        if required not in foot_raw:
            fail("inc/foot.html", "footer include missing %s" % required)

    spacer = os.path.join(ROOT, SPACER_GIF)
    if not os.path.exists(spacer):
        fail(SPACER_GIF, "missing spacer.gif")
    with open(spacer, "rb") as handle:
        data = handle.read(10)
    if len(data) < 10 or data[:3] != b"GIF":
        fail(SPACER_GIF, "not a GIF file")
    width = data[6] | (data[7] << 8)
    height = data[8] | (data[9] << 8)
    if width != 1 or height != 1:
        fail(SPACER_GIF, "spacer.gif must be 1x1 (found %dx%d)" % (width, height))


def iter_dist_html_pages():
    pages = []
    if not os.path.isdir(DIST_DIR):
        fail("dist", "missing generated dist/ directory; run build.sh")
    for dirpath, dirnames, filenames in os.walk(DIST_DIR):
        dirnames.sort()
        for name in sorted(filenames):
            if name.endswith(".html"):
                pages.append(os.path.join(dirpath, name))
    pages.sort()
    return pages


def check_bijection_and_assets():
    en_names = list_html_names(PAGES_EN)
    root_names = list_html_names(PAGES_ROOT)
    expected = {"en/" + name for name in en_names} | set(root_names)
    actual = set()
    for path in iter_dist_html_pages():
        actual.add(distrel(path))
    if len(expected) != EXPECTED_TOTAL_PAGES:
        fail(
            "pages",
            "expected %d source pages, found %d"
            % (EXPECTED_TOTAL_PAGES, len(expected)),
        )
    missing = sorted(expected - actual)
    extra = sorted(actual - expected)
    if missing or extra:
        problems = []
        if missing:
            problems.append("missing dist pages: " + ", ".join(missing))
        if extra:
            problems.append("extra dist pages: " + ", ".join(extra))
        raise CheckError("116-page bijection: " + "; ".join(problems))

    search_data = os.path.join(DIST_DIR, "en", "search-data.js")
    if not os.path.exists(search_data):
        fail("dist/en/search-data.js", "missing generated search data")
    raw = read_latin1(search_data)
    for ch in ("<", ">", "&"):
        if ch in raw:
            fail(
                "dist/en/search-data.js",
                "unescaped %r in generated search data" % ch,
            )
    entries = SEARCH_ENTRY_RE.findall(raw)
    if len(entries) != EXPECTED_EN_PAGES:
        fail(
            "dist/en/search-data.js",
            "expected %d entries, found %d"
            % (EXPECTED_EN_PAGES, len(entries)),
        )
    files = [entry[0] for entry in entries]
    if files != en_names:
        fail("dist/en/search-data.js", "entry filenames/order do not match pages/en")
    for entry in entries:
        for value in entry[1:]:
            stripped = SEARCH_ESCAPE_RE.sub("", value)
            if "\\" in stripped or '"' in stripped:
                fail(
                    "dist/en/search-data.js",
                    "invalid escape sequence in %r" % value,
                )
            if any(ch in value for ch in ("<", ">", "&")):
                fail(
                    "dist/en/search-data.js",
                    "raw markup character in %r" % value,
                )

    for asset in (
        "en/doc.js",
        "en/z98.css",
        "en/z98-print.css",
        "en/gfx/spacer.gif",
    ):
        src = os.path.join(ROOT, asset)
        dst = os.path.join(DIST_DIR, asset)
        if not os.path.exists(dst):
            fail("dist/" + asset, "missing copied static asset")
        with open(src, "rb") as src_handle:
            src_data = src_handle.read()
        with open(dst, "rb") as dst_handle:
            dst_data = dst_handle.read()
        if src_data != dst_data:
            fail("dist/" + asset, "copied asset differs from source")


def parse_pages(paths):
    parsed = []
    for path in paths:
        raw, page = parse_document(path)
        parsed.append((path, raw, page))
    return parsed


def check_links(parsed):
    for path, _raw, page in parsed:
        name = distrel(path)
        for attr, value, line in page.links:
            target = value.strip()
            if not target or target.startswith("#"):
                continue
            if target.lower().startswith("mailto:"):
                continue
            if SCHEME_RE.match(target):
                continue
            local = target.split("#", 1)[0].split("?", 1)[0]
            if not local:
                continue
            resolved = os.path.normpath(os.path.join(os.path.dirname(path), local))
            if not os.path.exists(resolved):
                fail(name, "line %d: %s=%r does not resolve" % (line, attr, value))


def check_rel(parsed):
    for path, _raw, page in parsed:
        name = distrel(path)
        rels = set()
        for tag, attrs, _line in page.start_tags:
            if tag == "link" and attrs.get("rel"):
                rels.add(attrs["rel"].strip().lower())
        for needed in ("home", "up", "prev", "next"):
            if needed not in rels:
                fail(name, 'missing <link rel="%s">' % needed)


def check_langbar(parsed):
    for path, _raw, page in parsed:
        name = distrel(path)
        for _attr, value, line in page.links:
            target = value.strip().split("#", 1)[0].split("?", 1)[0]
            match = LANG_ROOT_RE.match(target)
            if match and match.group(1) not in SHIPPED_LANGS:
                fail(
                    name,
                    "line %d: language bar links to unshipped language %r"
                    % (line, match.group(1)),
                )


def check_lang_charset(parsed):
    for path, _raw, page in parsed:
        name = distrel(path)
        html_tag = None
        for tag, attrs, _line in page.start_tags:
            if tag == "html":
                html_tag = attrs
                break
        if html_tag is None:
            fail(name, "missing <html> element")
        if (html_tag.get("lang") or "").strip().lower() != "en":
            fail(name, 'missing lang="en" on <html>')
        charset_ok = False
        for tag, attrs, _line in page.start_tags:
            if tag != "meta":
                continue
            equiv = (attrs.get("http-equiv") or "").strip().lower()
            content = (attrs.get("content") or "").lower()
            if equiv == "content-type" and "charset=iso-8859-1" in content:
                charset_ok = True
                break
        if not charset_ok:
            fail(name, "missing ISO-8859-1 charset <meta>")


def check_forbidden(parsed):
    for path, _raw, page in parsed:
        name = distrel(path)
        for tag, attrs, line in page.start_tags:
            if tag in HTML5_TAGS:
                fail(name, "line %d: forbidden HTML5 tag <%s>" % (line, tag))
            if tag == "div":
                fail(name, "line %d: forbidden <div>" % line)
            if tag == "style":
                fail(name, "line %d: forbidden inline <style>" % line)
            if tag == "script":
                src = attrs.get("src")
                if src is None:
                    continue
                base = os.path.basename(src)
                allowed = base == "doc.js"
                if not allowed and name == "en/search.html" and base == "search-data.js":
                    allowed = True
                if not allowed:
                    fail(name, "line %d: forbidden <script src=%r>" % (line, src))
        for attr, value, line in page.links:
            low = value.strip().lower()
            if low.startswith("http://") or low.startswith("https://"):
                fail(name, "line %d: external %s=%r" % (line, attr, value))
            bare = low.split("#", 1)[0].split("?", 1)[0]
            for ext in FORBIDDEN_ASSET_EXT:
                if bare.endswith(ext):
                    fail(name, "line %d: forbidden asset %s=%r" % (line, attr, value))
        if TOKEN_RE.search(_raw):
            fail(name, "unresolved template token in generated page")


def check_js_size():
    path = os.path.join(ROOT, DOC_JS)
    if not os.path.exists(path):
        fail(DOC_JS, "missing behaviour script")
    size = os.path.getsize(path)
    if size > DOC_JS_MAX_BYTES:
        fail(DOC_JS, "exceeds %d-byte cap (actual %d bytes)" % (DOC_JS_MAX_BYTES, size))


def check_css_and_templates():
    for name in CSS_FILES:
        path = os.path.join(ROOT, name)
        if not os.path.exists(path):
            fail(name, "missing stylesheet")
        check_css_tokens(name, read_latin1(path))
    template_files = [os.path.join(INC_DIR, name) for name in INCLUDES]
    if os.path.isdir(PAGES_EN):
        template_files += [
            os.path.join(PAGES_EN, name) for name in list_html_names(PAGES_EN)
        ]
    if os.path.isdir(PAGES_ROOT):
        template_files += [
            os.path.join(PAGES_ROOT, name) for name in list_html_names(PAGES_ROOT)
        ]
    for path in template_files:
        raw = read_latin1(path)
        for match in re.finditer(
            r"<style\b[^>]*>(.*?)</style>", raw, re.IGNORECASE | re.DOTALL
        ):
            check_css_tokens(relpath(path) + " <style>", match.group(1))
        for match in re.finditer(
            r"""style\s*=\s*("([^"]*)"|'([^']*)')""", raw, re.IGNORECASE
        ):
            value = match.group(2) if match.group(2) is not None else match.group(3)
            check_css_tokens(relpath(path) + " style attribute", value)
    build_path = os.path.join(ROOT, "build.sh")
    if os.path.exists(build_path):
        raw = read_latin1(build_path)
        for match in re.finditer(
            r"""style\s*=\s*("([^"]*)"|'([^']*)')""", raw, re.IGNORECASE
        ):
            value = match.group(2) if match.group(2) is not None else match.group(3)
            check_css_tokens("build.sh style attribute", value)


def check_frame(parsed):
    for path, _raw, page in parsed:
        name = distrel(path)
        is_root = "/" not in name
        base = "en/" if is_root else ""
        has_center = False
        has_frame = False
        has_langbar = False
        has_sidebar = False
        has_body = False
        has_navbtns = False
        spacer170 = False
        spacer590 = False
        for tag, attrs, line in page.start_tags:
            if tag == "center":
                has_center = True
            if tag == "table":
                if all((attrs.get(key) or "") == val for key, val in FRAME_TABLE_OK):
                    has_frame = True
            if tag == "td":
                classes = (attrs.get("class") or "").split()
                width = attrs.get("width") or ""
                if "langbar" in classes:
                    has_langbar = True
                if "sidebar" in classes:
                    if width != "170" or (attrs.get("valign") or "") != "top":
                        fail(name, "line %d: sidebar cell must be 170/valign=top" % line)
                    has_sidebar = True
                if "body" in classes:
                    if width != "590" or (attrs.get("valign") or "") != "top":
                        fail(name, "line %d: body cell must be 590/valign=top" % line)
                    has_body = True
                if "navbtns" in classes:
                    has_navbtns = True
                if width == "160":
                    fail(name, "line %d: old 160px frame cell found" % line)
            if tag == "img":
                src = (attrs.get("src") or "").strip()
                width = attrs.get("width") or ""
                height = attrs.get("height") or ""
                if src == base + "gfx/spacer.gif":
                    if width == "170" and height == "1":
                        spacer170 = True
                    if width == "590" and height == "1":
                        spacer590 = True
                if src.endswith("gfx/spacer.gif") and src != base + "gfx/spacer.gif":
                    fail(name, "line %d: spacer.gif has wrong BASE prefix %r" % (line, src))
        if not has_center:
            fail(name, "missing <center> around fixed table frame")
        if not has_frame:
            fail(
                name,
                'missing fixed frame table width="760" border="0" '
                'cellpadding="0" cellspacing="0"',
            )
        if not has_langbar:
            fail(name, "missing langbar frame cell")
        if not has_sidebar:
            fail(name, "missing 170px sidebar frame cell")
        if not has_body:
            fail(name, "missing 590px body frame cell")
        if not has_navbtns:
            fail(name, "missing navbtns frame cell")
        if not (spacer170 and spacer590):
            fail(
                name,
                "missing 170/590 spacer.gif images with BASE prefix %r" % base,
            )
        for tag, attrs, line in page.start_tags:
            if tag != "link":
                continue
            rel = (attrs.get("rel") or "").strip().lower()
            href = attrs.get("href") or ""
            if rel == "stylesheet":
                if href not in (base + "z98.css", base + "z98-print.css"):
                    fail(name, "line %d: stylesheet href %r has wrong BASE" % (line, href))
        for tag, attrs, line in page.start_tags:
            if tag == "script":
                src = attrs.get("src") or ""
                if src not in (base + "doc.js", base + "search-data.js"):
                    fail(name, "line %d: script src %r has wrong BASE" % (line, src))


def include_current_candidate(inc_name, page_relpath, base):
    path = os.path.join(INC_DIR, inc_name)
    if not os.path.exists(path):
        return None
    raw = read_latin1(path).replace("{{BASE}}", base)
    page_dir = os.path.dirname(page_relpath)
    for match in INCLUDE_TOKEN_LINK_RE.finditer(raw):
        href = match.group(1)
        label = match.group(2)
        target = os.path.normpath(os.path.join(page_dir, href))
        if target == page_relpath:
            return label
    return None


def check_chrome(parsed):
    lang_text = read_latin1(os.path.join(INC_DIR, "lang.html")).strip("\n")
    common = (
        '<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.0 Transitional//EN"\n'
        '  "http://www.w3.org/TR/REC-html40/loose.dtd">\n',
        '<meta http-equiv="Content-Type" content="text/html; charset=iso-8859-1">\n',
        '<meta name="generator" content="z98doc 0.1">\n',
        '<body bgcolor="#fffff0" text="#000000" link="#000080" '
        'vlink="#800080" alink="#800080" onload="preload()">\n',
        '<center>\n<table width="760" border="0" cellpadding="0" cellspacing="0">\n',
        '<font size="1">\n<p><b>Z98 Manual</b></p>\n',
    )
    footer_re = re.compile(
        r'<p class="navbtns">\n<a href="[^"]+"><img src="[^"]*gfx/btn-prev\.gif" '
        r'width="88" height="24" border="0" alt="Previous" '
        r'onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
        r'&nbsp;&nbsp;\n<a href="[^"]*toc\.html"><img '
        r'src="[^"]*gfx/btn-index\.gif" width="88" height="24" border="0" '
        r'alt="Contents" onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
        r'&nbsp;&nbsp;\n<a href="[^"]+"><img src="[^"]*gfx/btn-next\.gif" '
        r'width="88" height="24" border="0" alt="Next" '
        r'onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
        r"</p>\n"
        r'<p>Previous: <a href="[^"]+">.*?</a> \| '
        r'<a href="[^"]*toc\.html">Contents</a> \| '
        r'Next: <a href="[^"]+">.*?</a></p>'
    )
    for path, raw, _page in parsed:
        name = distrel(path)
        base = "en/" if "/" not in name else ""
        for snippet in common:
            if snippet not in raw:
                fail(name, "shared skeleton/chrome differs from expected frame")
        if lang_text not in raw:
            fail(name, "language bar differs from inc/lang.html")
        if not footer_re.search(raw):
            fail(name, "shared footer navbtns markup differs from inc/foot.html")
        ending = (
            '<script type="text/javascript" src="%sdoc.js"></script>\n'
            "</body>\n</html>\n" % base
        )
        if not raw.endswith(ending):
            fail(name, "page does not end with shared doc.js/body/html chrome")


def check_current_markers(parsed):
    for path, raw, page in parsed:
        name = distrel(path)
        is_root = "/" not in name
        base = "en/" if is_root else ""
        start = raw.find('<td width="170"')
        end = raw.find('<td width="590"')
        if start < 0 or end < 0 or end <= start:
            fail(name, "cannot locate sidebar cell for current marker check")
        sidebar = raw[start:end]
        markers = CURRENT_MARK_RE.findall(sidebar)
        page_dir = os.path.dirname(name)
        for href, _label in SIDEBAR_LINK_RE.findall(sidebar):
            target = os.path.normpath(os.path.join(page_dir, href))
            if target == name:
                fail(name, "sidebar still links to the current page %r" % href)
        if is_root:
            if markers:
                fail(name, "root page must not carry an English-manual current marker")
            continue
        filename = os.path.basename(name)
        candidates = []
        volume_match = re.match(r"^(vol[1-5])-", filename)
        if volume_match:
            label = include_current_candidate(
                "nav-v%s.html" % volume_match.group(1)[-1], name, base
            )
            if label is not None:
                candidates.append(label)
        label = include_current_candidate("nav.html", name, base)
        if label is not None:
            candidates.append(label)
        if not candidates:
            fail(name, "current page does not appear in sidebar nav includes")
        if len(markers) != 1:
            fail(
                name,
                "expected exactly one current-page marker, found %d" % len(markers),
            )
        if markers[0] not in candidates:
            fail(
                name,
                "current-page marker label %r does not match nav label %r"
                % (markers[0], candidates[0]),
            )
        if len(CURRENT_MARK_RE.findall(raw)) != 1:
            fail(name, "current-page marker outside sidebar")


def figure_key(value):
    match = re.search(r"([0-9]+)", value)
    if match:
        return match.group(1)
    return re.sub(r"[^a-z0-9]+", "", value.lower())


def read_todo_rows():
    path = os.path.join(DIST_DIR, FIGURE_LIST)
    if not os.path.exists(path):
        fail("dist/" + FIGURE_LIST, "missing figure list")
    with open(path, "r", encoding="latin-1") as handle:
        raw = handle.read()
    parser = RowParser()
    parser.feed(raw)
    parser.close()
    return parser.rows


def check_figures(parsed):
    placeholders = []
    for path, _raw, page in parsed:
        name = distrel(path)
        if name in FIGURE_SCAN_EXCLUDE:
            continue
        for attrs, line, text in page.tables:
            classes = (attrs.get("class") or "").split()
            if "placeholder" not in classes:
                continue
            match = FIGURE_RE.search(text)
            if match:
                placeholders.append((name, figure_key(match.group(1)), line))

    rows = read_todo_rows()
    row_keys = []
    for row in rows:
        if len(row) < 2:
            fail("dist/" + FIGURE_LIST, "figure row has fewer than two columns")
        row_keys.append(figure_key(row[1]))

    page_counts = Counter(key for _name, key, _line in placeholders)
    row_counts = Counter(row_keys)
    problems = []
    for key, count in sorted((page_counts - row_counts).items()):
        pages = sorted({name for name, k, _l in placeholders if k == key})
        problems.append(
            "placeholder Figure %s on %s has no matching row (x%d)"
            % (key, ", ".join(pages), count)
        )
    for key, count in sorted((row_counts - page_counts).items()):
        problems.append(
            "%s row Figure %s has no matching placeholder (x%d)"
            % (FIGURE_LIST, key, count)
        )
    if problems:
        raise CheckError("figure 1:1 check: " + "; ".join(problems))


def strip_stylesheets(raw):
    def replace(match):
        tag = match.group(0)
        if REL_STYLESHEET_RE.search(tag):
            return ""
        return tag

    return LINK_TAG_RE.sub(replace, raw)


def check_nocss(parsed):
    for path, raw, _page in parsed:
        name = distrel(path)
        stripped = strip_stylesheets(raw)
        parser = PageParser()
        try:
            parser.feed(stripped)
            parser.close()
        except Exception as exc:
            fail(name, "does not parse without stylesheets: %s" % exc)
        if not (parser.has_html and parser.has_head and parser.has_body):
            fail(name, "missing html/head/body without stylesheets")
        if parser.h1_count < 1:
            fail(name, "missing <h1> without stylesheets")
        if not FOOTER_RE.search(stripped):
            fail(name, "missing prev/contents/next footer without stylesheets")
        if not CONTENTS_LINK_RE.search(stripped):
            fail(name, "missing Contents link without stylesheets")


def check_apparatus(parsed):
    seed_inc = read_latin1(
        os.path.join(INC_DIR, "seed.html")
    ).strip("\n")
    problem = seed_problem(seed_inc)
    if problem is not None:
        fail("inc/seed.html", problem)
    print_css = read_latin1(os.path.join(ROOT, "en", "z98-print.css"))
    if ".seed" not in print_css or ".crumb" not in print_css:
        fail("en/z98-print.css", "print stylesheet must retain breadcrumb/seed")
    if re.search(
        r"\.(?:seed|crumb)\s*\{[^}]*display\s*:\s*none",
        print_css,
        re.IGNORECASE | re.DOTALL,
    ):
        fail("en/z98-print.css", "breadcrumb/seed must not be hidden in print")
    nav_re = re.compile(
        r'<p class="navbtns">\n'
        r'<a href="[^"]+"><img src="[^"]*gfx/btn-prev\.gif" '
        r'width="88" height="24" border="0" alt="Previous" '
        r'onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
        r"&nbsp;&nbsp;\n"
        r'<a href="[^"]*toc\.html"><img src="[^"]*gfx/btn-index\.gif" '
        r'width="88" height="24" border="0" alt="Contents" '
        r'onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
        r"&nbsp;&nbsp;\n"
        r'<a href="[^"]+"><img src="[^"]*gfx/btn-next\.gif" '
        r'width="88" height="24" border="0" alt="Next" '
        r'onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
        r"</p>\n"
        r'<p>Previous: <a href="[^"]+">.*?</a> \| '
        r'<a href="[^"]*toc\.html">Contents</a> \| '
        r'Next: <a href="[^"]+">.*?</a></p>',
        re.DOTALL,
    )
    for path, raw, page in parsed:
        name = distrel(path)
        problem = heading_id_problem(page.start_tags, page.links)
        if problem is not None:
            fail(name, problem)
        problem = callout_problem(page.start_tags)
        if problem is not None:
            fail(name, problem)
        problem = external_mark_problem(raw)
        if problem is not None:
            fail(name, problem)
        problem = steps_problem(raw)
        if problem is not None:
            fail(name, problem)
        if seed_inc not in raw:
            fail(name, "seed banner differs from inc/seed.html or is missing")
        body_start = raw.find('<td width="590"')
        body_end = raw.find('<td colspan="2" class="navbtns"')
        if body_start < 0 or body_end <= body_start:
            fail(name, "cannot locate body cell for apparatus checks")
        body = raw[body_start:body_end]
        crumb_idx = body.find('<table class="crumb"')
        if crumb_idx < 0:
            fail(name, 'missing breadcrumb table class="crumb"')
        h1_idx = body.find("<h1")
        if h1_idx < 0 or crumb_idx > h1_idx:
            fail(name, "breadcrumb must appear above <h1> in body cell")
        crumb_end = body.find("</table>", crumb_idx)
        if crumb_end < 0:
            fail(name, "unterminated breadcrumb table")
        crumb_end += len("</table>")
        crumb_abs = body_start + crumb_idx
        crumb_end_abs = body_start + crumb_end
        h1_abs = body_start + h1_idx
        crumb_chunk = raw[crumb_abs:crumb_end_abs]
        if ">Manual</a>" not in crumb_chunk or "&rsaquo;" not in crumb_chunk:
            fail(name, "breadcrumb missing Manual/&rsaquo; structure")
        matches = list(nav_re.finditer(raw))
        if len(matches) != 2:
            fail(
                name,
                "expected two identical top/bottom nav rows, found %d"
                % len(matches),
            )
        if matches[0].group(0) != matches[1].group(0):
            fail(name, "top and bottom nav rows differ")
        top_start = matches[0].start()
        top_end = matches[0].end()
        bottom_start = matches[1].start()
        if not (body_start <= top_start < body_end):
            fail(name, "top nav row is not inside body cell")
        if top_start < crumb_end_abs or top_end > h1_abs:
            fail(name, "top nav row must be directly under breadcrumb above <h1>")
        if raw[crumb_end_abs:top_start].strip():
            fail(name, "top nav row is not directly under breadcrumb")
        if bottom_start < body_end:
            fail(name, "bottom nav row is not in footer navbtns cell")
        seed_idx = raw.find(seed_inc, body_start)
        if seed_idx < 0 or seed_idx >= h1_abs or seed_idx < top_end:
            fail(name, "seed banner must sit between top nav and <h1>")


def main():
    run_negative_self_tests()
    check_sources()
    check_bijection_and_assets()
    pages = iter_dist_html_pages()
    if len(pages) != EXPECTED_TOTAL_PAGES:
        fail(
            "dist",
            "expected %d generated HTML pages, found %d"
            % (EXPECTED_TOTAL_PAGES, len(pages)),
        )
    parsed = parse_pages(pages)
    check_links(parsed)
    check_rel(parsed)
    check_langbar(parsed)
    check_lang_charset(parsed)
    check_forbidden(parsed)
    check_js_size()
    check_css_and_templates()
    check_frame(parsed)
    check_chrome(parsed)
    check_apparatus(parsed)
    check_current_markers(parsed)
    check_figures(parsed)
    check_nocss(parsed)
    print(
        "check.py: OK - %d dist pages (113 en + 3 root), source/template rules, "
        "bijection, links, rel, lang, forbidden tokens, frame, apparatus, "
        "current markers, search data, figures, no-CSS baseline, "
        "negative self-tests"
        % len(pages)
    )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except CheckError as exc:
        sys.stderr.write("check.py: FAIL: %s\n" % exc)
        sys.exit(1)
