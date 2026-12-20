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

import html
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
    "topnav.html",
    "seed.html",
)
CODE_FIXED_LABELS = frozenset((
    "COMMAND", "OUTPUT", "RESULT", "SIGNATURE", "GRAMMAR",
))
CODE_LANGUAGE_LABELS = frozenset(("Z98", "C89", "C++98"))
CODE_TABLE_RE = re.compile(
    r'<table class="code" width="100%" border="0" cellpadding="0" cellspacing="0">\n'
    r'<tr><td class="code-hd" bgcolor="#c0c0c0">([^<]*)</td></tr>\n'
    r'<tr><td class="code-bd(?: (cmd|out|res))?" bgcolor="([^"]+)"><pre>\n?'
    r'(.*?)</pre></td></tr></table>',
    re.S,
)
TOP_NAV_RE = re.compile(
    r'<p class="navbtns">\n'
    r'Previous: <a href="[^"]+">.*?</a> \| '
    r'<a href="[^"]*toc\.html">Contents</a> \| '
    r'Next: <a href="[^"]+">.*?</a>\n'
    r'</p>'
)
BOTTOM_NAV_RE = re.compile(
    r'<p class="navbtns">\n'
    r'<a href="[^"]+"><img src="[^"]*gfx/btn-prev\.gif" '
    r'width="88" height="24" border="0" alt="Previous" name="btn-prev" '
    r'id="btn-prev" onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
    r'&nbsp;&nbsp;\n'
    r'<a href="[^"]*toc\.html"><img src="[^"]*gfx/btn-index\.gif" '
    r'width="88" height="24" border="0" alt="Contents" name="btn-index" '
    r'id="btn-index" onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
    r'&nbsp;&nbsp;\n'
    r'<a href="[^"]+"><img src="[^"]*gfx/btn-next\.gif" '
    r'width="88" height="24" border="0" alt="Next" name="btn-next" '
    r'id="btn-next" onmouseover="swap\(this\)" onmouseout="swap\(this\)"></a>\n'
    r'</p>\n'
    r'<p>Previous: <a href="[^"]+">.*?</a> \| '
    r'<a href="[^"]*toc\.html">Contents</a> \| '
    r'Next: <a href="[^"]+">.*?</a></p>',
    re.DOTALL,
)
CAP_RE = re.compile(r'<p class="cap">(.*?)</p>', re.S)
CAPTION_RE = re.compile(r'Figure\s+(\d+)\.(\d+)\.(\d+)')
IMG_TAG_RE = re.compile(r'<img\b[^>]*>', re.IGNORECASE)
TAG_RE = re.compile(r'<[^>]+>')
SEED_REQUIRED = (
    "THIS PAGE DOCUMENTS",
    "zig1_5_clean",
    "0e78817e97d520355ea13406a38c5637",
    "release/seed/zig1-seed.tgz",
    "repro/mi_matrix",
)
CALLOUT_CLASSES = frozenset(("note", "warn", "stop", "divergence", "planned"))
OLD_CALLOUT_CLASSES = frozenset(("tip", "caution", "honest"))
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
DOC_JS_FUNCTIONS = ("swap", "tocToggle", "doSearch", "preload")
DOC_JS_IDENTIFIERS = (
    'getElementById("toc")',
    'all["q"]',
    'all["results"]',
)
DOC_JS_FUNCTION_RE = re.compile(r"\bfunction\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*\(")
DOC_JS_FORBIDDEN = (
    ("document.write", r"document\s*\.\s*write\b"),
    ("browser sniffing", r"\bnavigator\b|\buserAgent\b|\bappVersion\b"),
    (
        "external call",
        r"https?://|\bfetch\s*\(|XMLHttpRequest|"
        r"window\s*\.\s*open\b|\blocation\s*\.",
    ),
)
SEARCH_DECORATIVE_IMAGES = ("gfx/spacer.gif", "gfx/bullet.gif")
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
SEARCH_FIELD_PATTERN = r"(?:\\\\|\\\"|\\x[0-9a-fA-F]{2}|[^\"\\])*"
SEARCH_ENTRY_RE = re.compile(
    r'\{file:"(' + SEARCH_FIELD_PATTERN + r')",title:"(' + SEARCH_FIELD_PATTERN + r')",'
    r'keywords:"(' + SEARCH_FIELD_PATTERN + r')",'
    r'heading:"(' + SEARCH_FIELD_PATTERN + r')"\}'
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
            if cls in OLD_CALLOUT_CLASSES:
                return "line %d: old callout class %r" % (line, cls)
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


SOURCE_OUTPUT_RE = re.compile(
    r"^(?:error\[|warning\[|error:|warning:|memory limit|zig1 - |"
    r"[^\s]+:\d+:\d+:\s*(?:error|warning)\b|bash |sh |timeout |"
    r"mkdir |cd |ls |cat |md5sum |file |gcc |objdump |nm |wc |"
    r"diff |echo |find |grep |sed |awk |\./|zig1 |&gt;|"
    r"Building for |Hello from |\[seed\]|C:\\|wcc386\b|wlink\b|"
    r"\$CC\b|FIXED_POINT_MD5=|Breakpoint\b|undefined reference|"
    r"collect2:|#0\s|FWD:n=|INT:new|DC:k|== |track-memory:|"
    r"frame=|cap=|perm=|used |caught:)"
)
SOURCE_DIAG_RE = re.compile(
    r"^(?:\S+:\d+:\d+:\s*(?:error|warning)|error:|warning:|"
    r"(?:error|warning)\[\d+\]\s*:|"
    r"undefined reference|collect2:|Breakpoint\b|"
    r"#0\s|FWD:n=|INT:new|DC:k|"
    r"Building for |Hello from |\[seed\]|== |track-memory:|"
    r"frame=|cap=|perm=|used |caught:)"
)
SOURCE_CMD_RE = re.compile(
    r"^(?:C:\\|\$CC\b|wcc386\b|wlink\b|FIXED_POINT_MD5=)"
)
SOURCE_KV_RE = re.compile(r"^[A-Za-z_]\w*=\S+(?:\s+[A-Za-z_]\w*=\S+)*$")
SOURCE_MEASURE_RE = re.compile(
    r"(?:^|\s)(?:value|max|min)=[+-]?\d|"
    r"@(?:sizeOf|bitSizeOf|alignOf|offsetOf)=[+-]?\d"
)
C_CPP_RE = re.compile(
    r"(?m)^\s*(?:#\s*(?:include|define|if|ifdef|ifndef|elif|else|endif|pragma)\b|"
    r"typedef\b|template\s*<|class\s+\w+\s*\{|"
    r"(?:static\s+)?(?:int|void|char|unsigned|long|double|float|HRESULT|ULONG|DWORD|BOOL)\b[^=\n]*\()"
)
PYTHON_RE = re.compile(r"(?m)^\s*def\s+\w+\s*\(")
Z98_RE = re.compile(
    r"(?m)^\s*(?:const\s+\w+\s*(?::|=)|var\s+\w+\s*[:=]|fn\s+\w+\s*\(|"
    r"pub\s+(?:const|var|fn|extern)\b|export\s+fn\b|test\b|"
    r"extern\s+\"|@import\b|@cInclude\b|"
    r"@(?:sizeOf|ptrCast|intCast|asyncSuspend|ptrFromInt|intToPtr|bitSizeOf|alignOf)\b)"
)
CXX_RE = re.compile(r"(?m)^\s*(?:template\s*<|class\s+\w+|virtual\b|public\s*:)")


def source_content_problem(label, content):
    ext = os.path.splitext(label)[1].lower()
    if label in ("Z98", "C89", "C++98"):
        if label == "Z98":
            if C_CPP_RE.search(content) or PYTHON_RE.search(content) or "::=" in content:
                return "Z98 language label carries non-Z98 source"
        elif label == "C89":
            if Z98_RE.search(content) or PYTHON_RE.search(content) or CXX_RE.search(content) or "::=" in content:
                return "C89 language label carries non-C89 source"
        else:
            if Z98_RE.search(content) or PYTHON_RE.search(content) or "::=" in content:
                return "C++98 language label carries non-C++98 source"
        return None
    if ext in (".z98", ".zig"):
        if C_CPP_RE.search(content) or PYTHON_RE.search(content) or "::=" in content:
            return "source-labeled block holds wrong-language source"
    elif ext in (".c", ".h", ".cpp", ".hpp", ".cc", ".hh"):
        if Z98_RE.search(content) or PYTHON_RE.search(content) or "::=" in content:
            return "C/header-labeled block holds wrong-language source"
    elif ext == ".py":
        if C_CPP_RE.search(content) or Z98_RE.search(content) or "::=" in content:
            return "Python-labeled block holds wrong-language source"
    elif ext in (".sh", ".bat"):
        if C_CPP_RE.search(content) or Z98_RE.search(content) or PYTHON_RE.search(content) or "::=" in content:
            return "script-labeled block holds wrong-language source"
    elif ext == ".s":
        if C_CPP_RE.search(content) or Z98_RE.search(content) or PYTHON_RE.search(content):
            return "assembly-labeled block holds wrong-language source"
    return None


def source_output_problem(label, content):
    ext = os.path.splitext(label)[1].lower()
    shell = ext in (".sh", ".bat")
    for line in content.splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        if SOURCE_DIAG_RE.match(line) or "undefined reference to" in line:
            return "source-labeled block holds command or output text"
        if SOURCE_MEASURE_RE.search(line):
            return "source-labeled block holds command or output text"
        if not shell:
            if SOURCE_CMD_RE.match(line) or SOURCE_OUTPUT_RE.match(line):
                return "source-labeled block holds command or output text"
            if SOURCE_KV_RE.match(stripped):
                return "source-labeled block holds command or output text"
        if re.match(r"^\d+(?:\s*[-+*/]\s*\d+)+\s*=\s*-?\d+$", stripped):
            return "source-labeled block holds command or output text"
        if re.match(r"^[0-9-]", stripped) and not re.match(r"^\d+\.\s", stripped) and "=>" not in stripped and not re.match(r"^\d+(?:\.\.\.?)\d+", stripped):
            return "source-labeled block holds command or output text"
    return None


def code_problem(raw):
    for match in re.finditer(r'<pre[^>]*>', raw):
        prefix = raw[max(0, match.start() - 120):match.start()]
        if not re.search(
            r'<td class="code-bd(?: (?:cmd|out|res))?" '
            r'bgcolor="#(?:f0f0f0|ffffff)">$',
            prefix,
        ):
            return "bare <pre> outside label-bar code table"
    matches = list(CODE_TABLE_RE.finditer(raw))
    if raw.count('<table class="code"') != len(matches):
        return "malformed label-bar code table"
    if raw.count('</pre>') != len(matches):
        return "malformed label-bar code table close"
    if raw.count('</pre></td></tr></table>') != len(matches):
        return "malformed label-bar code table close"
    for match in matches:
        label, cls, bg, content = match.groups()
        label = label.strip()
        content = html.unescape(content)
        if not label or label.upper() == "CODE":
            return "code table label must not be empty or CODE"
        lines = [line for line in content.splitlines() if line.strip()]
        if label == "COMMAND":
            if cls != "cmd" or bg != "#f0f0f0":
                return "COMMAND block must use class cmd and bgcolor #f0f0f0"
            win_prompt = re.compile(r"^[A-Za-z]:\\.*(?:>|&gt;)")
            if not lines or not (
                lines[0].startswith("$ ") or win_prompt.match(lines[0])
            ):
                return "COMMAND block missing $ or Windows prompt"
            content_lines = content.splitlines()
            for idx, line in enumerate(content_lines):
                if not line.strip():
                    continue
                if line.startswith("$ ") or win_prompt.match(line):
                    continue
                prev = content_lines[idx - 1] if idx else ""
                if prev.rstrip().endswith("\\"):
                    continue
                return "COMMAND block contains non-prompt output line"
        elif label == "OUTPUT":
            if cls != "out" or bg != "#ffffff":
                return "OUTPUT block must use class out and bgcolor #ffffff"
            if any(
                line.startswith("$ ") or line.strip() == "$"
                for line in content.splitlines()
            ):
                return "OUTPUT block carries a $ prompt"
        elif label == "RESULT":
            if cls != "res" or bg != "#f0f0f0":
                return "RESULT block must use class res and bgcolor #f0f0f0"
            if any(
                line.startswith("$ ") or line.strip() == "$"
                for line in content.splitlines()
            ):
                return "RESULT block carries a $ prompt"
        elif label in ("SIGNATURE", "GRAMMAR"):
            if cls is not None or bg != "#f0f0f0":
                return "%s block must use plain code-bd bgcolor #f0f0f0" % label
            if label == "GRAMMAR":
                if (
                    C_CPP_RE.search(content)
                    or Z98_RE.search(content)
                    or PYTHON_RE.search(content)
                    or (
                        "::=" not in content
                        and not re.search(r"[\[\]{}|]|'", content)
                    )
                ):
                    return "GRAMMAR block must hold grammar productions"
        elif label in CODE_LANGUAGE_LABELS:
            if cls is not None or bg != "#f0f0f0":
                return "source listing must use plain code-bd bgcolor #f0f0f0"
            if not lines:
                return "empty source listing"
            problem = source_content_problem(label, content)
            if problem is not None:
                return problem
            problem = source_output_problem(label, content)
            if problem is not None:
                return problem
        else:
            if cls is not None or bg != "#f0f0f0":
                return "source listing must use plain code-bd bgcolor #f0f0f0"
            if " / " in label:
                return "combined source label %r must be split" % label
            if "/" not in label and not re.search(
                r"\.(?:z98|zig|sh|bat|c|h|cpp|hpp|cc|hh|txt|s|py)$",
                label,
                re.IGNORECASE,
            ):
                return "source listing label %r must be a file path" % label
            if not lines:
                return "empty source listing"
            problem = source_content_problem(label, content)
            if problem is not None:
                return problem
            problem = source_output_problem(label, content)
            if problem is not None:
                return problem
    return None


def reference_problem(raw):
    tables = re.findall(
        r'<table class="data"[^>]*>.*?</table>', raw, re.DOTALL
    )
    for chunk in tables:
        if '<tr class="hd">' not in chunk:
            return "data table missing <tr class=\"hd\"> header row"
        if "<th" not in chunk:
            return "data table header row has no <th>"
        if re.search(r"<th[^>]*\bbgcolor\s*=", chunk, re.IGNORECASE):
            return "data table <th> still carries bgcolor"
        if len(re.findall(r'class="alt"', chunk)) != chunk.count(
            '<tr class="alt">'
        ):
            return "class=\"alt\" must appear only on <tr>"
        body_rows = []
        for attrs in re.findall(r"<tr\b([^>]*)>", chunk, re.IGNORECASE):
            classes = re.findall(r'class="([^"]*)"', attrs)
            class_text = " ".join(classes).split()
            if "hd" in class_text:
                continue
            body_rows.append("alt" in class_text)
        if not body_rows:
            return "data table has no data rows"
        for idx, is_alt in enumerate(body_rows):
            if is_alt != (idx % 2 == 1):
                return (
                    "data table rows must alternate plain/alt starting plain"
                )
    if len(re.findall(r'class="alt"', raw)) != raw.count('<tr class="alt">'):
        return "class=\"alt\" must appear only on <tr>"
    for chunk in re.findall(
        r'<dl class="ref">.*?</dl>', raw, re.DOTALL
    ):
        if "<dt" not in chunk or "<dd" not in chunk:
            return "dl.ref must carry <dt> and <dd>"
    return None


def figure_problem(raw, page_name, start_tags):
    ids = set()
    for tag, attrs, line in start_tags:
        value = attrs.get("id")
        if value is not None:
            if not value.strip():
                return "line %d: empty id attribute" % line
            if value in ids:
                return "line %d: duplicate id %r" % (line, value)
            ids.add(value)
    for tag, attrs, line in start_tags:
        if tag != "img":
            continue
        if not (attrs.get("width") or "").strip():
            return "line %d: <img> missing width" % line
        if not (attrs.get("height") or "").strip():
            return "line %d: <img> missing height" % line
        if "alt" not in attrs:
            return "line %d: <img> missing alt" % line
        src = (attrs.get("src") or "").strip()
        alt = attrs.get("alt") or ""
        name = attrs.get("name")
        ident = attrs.get("id")
        if "gfx/btn-" in src:
            if not name or not ident:
                return "line %d: functional nav button needs name and id" % line
            if name != ident or not re.match(r"^btn-[a-z0-9-]+$", ident):
                return "line %d: nav button name/id %r/%r invalid" % (
                    line, name, ident
                )
            if not alt.strip():
                return "line %d: functional nav button needs alt text" % line
            if (
                (attrs.get("onmouseover") or "") != "swap(this)"
                or (attrs.get("onmouseout") or "") != "swap(this)"
            ):
                return "line %d: rollover nav button needs swap(this) handlers" % line
        elif name is not None or ident is not None:
            if not name or not ident or name != ident:
                return "line %d: image name/id pair invalid" % line
        decorative = any(
            src.endswith(path) for path in SEARCH_DECORATIVE_IMAGES
        )
        if decorative and alt != "":
            return "line %d: decorative image alt must be empty" % line
        if not decorative and not alt.strip():
            return "line %d: functional image needs nonempty alt text" % line
        if src.endswith("gfx/spacer.gif") and alt != "":
            return "line %d: decorative spacer alt must be empty" % line
        if "gfx/icon-" in src and not alt.strip():
            return "line %d: illustrative icon needs alt text" % line
    base = os.path.basename(page_name)
    vol_page = re.match(r"vol(\d+)-(\d+)-", base)
    caption_numbers = []
    for cap in CAP_RE.finditer(raw):
        text = TAG_RE.sub("", cap.group(1))
        match = CAPTION_RE.search(text)
        if match is None:
            return "figure caption missing Figure <volume>.<page>.<n>"
        if vol_page is not None:
            if int(match.group(1)) != int(vol_page.group(1)) or int(
                match.group(2)
            ) != int(vol_page.group(2)):
                return "figure caption %s does not match page" % match.group(0)
        number = int(match.group(3))
        if number != len(caption_numbers) + 1:
            return "figure caption %s has non-contiguous sequence" % match.group(0)
        caption_numbers.append(number)
    for match in re.finditer(
        r'<table class="[^"]*\bplaceholder\b[^"]*"[^>]*>.*?</table>',
        raw,
        re.DOTALL,
    ):
        chunk = match.group(0)
        if 'class="fig placeholder"' not in chunk[:160]:
            return "placeholder table must also carry class fig"
        if '<p class="cap">' not in chunk:
            return "placeholder table missing figure caption"
    return None


def style_guide_problem(raw):
    for cls in sorted(CALLOUT_CLASSES):
        if "<b>%s</b>" % cls not in raw:
            return "style guide callout prose missing %s" % cls
        if '<table class="%s"' % cls not in raw:
            return "style guide callout example missing class %s" % cls
    for old in ("Tip.", "Caution.", "Honest note."):
        if "<b>%s</b>" % old in raw:
            return "style guide callout example still uses label %s" % old
    if "#e8e0e0" in raw.lower():
        return "style guide still carries old callout colour #e8e0e0"
    return None


def doc_js_problem(text, byte_size):
    if byte_size > DOC_JS_MAX_BYTES:
        return "exceeds %d-byte cap (actual %d bytes)" % (
            DOC_JS_MAX_BYTES,
            byte_size,
        )
    names = DOC_JS_FUNCTION_RE.findall(text)
    if len(names) != len(DOC_JS_FUNCTIONS) or sorted(names) != sorted(
        DOC_JS_FUNCTIONS
    ):
        return "must define exactly the four functions %s (found %s)" % (
            ", ".join(DOC_JS_FUNCTIONS),
            ", ".join(names) or "none",
        )
    for ident in DOC_JS_IDENTIFIERS:
        if ident not in text:
            return "missing identifier string %s" % ident
    for label, pattern in DOC_JS_FORBIDDEN:
        if re.search(pattern, text, re.IGNORECASE):
            return "forbidden %s construct" % label
    if "z98SearchData" not in text:
        return "doSearch must use z98SearchData"
    for match in re.finditer(
        r'getElementById\s*\(\s*["\']([^"\']*)["\']', text
    ):
        if match.group(1) != match.group(1).strip():
            return "identifier string has trailing whitespace %r" % match.group(1)
    for match in re.finditer(r'\[\s*["\']([^"\']*)["\']\s*\]', text):
        if match.group(1) != match.group(1).strip():
            return "identifier string has trailing whitespace %r" % match.group(1)
    return None


def onload_problem(start_tags):
    bodies = [attrs for tag, attrs, _line in start_tags if tag == "body"]
    if len(bodies) != 1:
        return "expected exactly one <body> element"
    if bodies[0].get("onload") != "preload()":
        return 'missing onload="preload()" on <body>'
    return None


def search_data_problem(raw, en_names):
    for ch in ("<", ">", "&"):
        if ch in raw:
            return "unescaped %r in generated search data" % ch
    entries = SEARCH_ENTRY_RE.findall(raw)
    if len(entries) != len(en_names):
        return "expected %d entries, found %d" % (len(en_names), len(entries))
    files = [entry[0] for entry in entries]
    if files != list(en_names):
        return "entry filenames/order do not match pages/en"
    for entry in entries:
        for value in entry:
            stripped = SEARCH_ESCAPE_RE.sub("", value)
            if "\\" in stripped or '"' in stripped:
                return "invalid escape sequence in %r" % value
            if any(ch in value for ch in ("<", ">", "&")):
                return "raw markup character in %r" % value
    return None


def print_css_problem(css):
    problem = css_token_problem(css)
    if problem is not None:
        return problem
    cleaned = re.sub(r"/\*.*?\*/", "", css, flags=re.DOTALL)
    hidden = set()
    visible = set()
    for match in re.finditer(r"([^{}]+)\{([^{}]*)\}", cleaned):
        selectors = [
            sel.strip() for sel in match.group(1).split(",") if sel.strip()
        ]
        decls = match.group(2)
        hides = bool(
            re.search(
                r"display\s*:\s*none|visibility\s*:\s*hidden",
                decls,
                re.IGNORECASE,
            )
        )
        for sel in selectors:
            low = sel.lower()
            if hides:
                hidden.add(low)
            for token in (".crumb", ".seed"):
                if re.search(
                    r"(?<![a-z0-9_-])" + re.escape(token) + r"(?![a-z0-9_-])",
                    low,
                ):
                    visible.add(token)
                    if hides:
                        return "print stylesheet must not hide %s" % token
    for required in (".sidebar", ".langbar", ".navbtns"):
        if required not in hidden:
            return "print stylesheet must hide %s" % required
    for required in (".crumb", ".seed"):
        if required not in visible:
            return "print stylesheet must retain %s provenance" % required
    return None


def jsoff_problem(name, raw, start_tags):
    for tag, attrs, line in start_tags:
        if attrs.get("id") == "toc":
            if "hidden" in attrs:
                return "line %d: toc must not be hidden by default" % line
            style = attrs.get("style") or ""
            if re.search(
                r"display\s*:\s*none|visibility\s*:\s*hidden",
                style,
                re.IGNORECASE,
            ):
                return "line %d: toc must not be inline-hidden by default" % line
    body_start = raw.find('<td width="170"')
    body_end = raw.find('<td width="590"')
    if body_start < 0 or body_end <= body_start:
        return "cannot locate sidebar cell for JS-off nav check"
    sidebar = raw[body_start:body_end]
    for required in (
        "index.html",
        "toc.html",
        "readme.html",
        "search.html",
        "vol1-00-title.html",
    ):
        if name == "en/" + required:
            if '<b class="cur">' not in sidebar:
                return "static sidebar nav missing current marker without JS"
        elif required not in sidebar:
            return "static sidebar nav missing %s link without JS" % required
    if name == "en/search.html":
        noscript = re.search(
            r"<noscript>(.*?)</noscript>", raw, re.IGNORECASE | re.DOTALL
        )
        if noscript is None:
            return "search.html missing <noscript> A-Z fallback"
        fallback = noscript.group(1)
        if (
            "A&ndash;Z fallback" not in fallback
            and "A-Z fallback" not in fallback
        ):
            return "search.html noscript fallback missing A-Z label"
        letters = re.findall(r">([A-Z])</a>", fallback, re.IGNORECASE)
        if sorted(set(letter.upper() for letter in letters)) != list(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        ):
            return "search.html noscript fallback missing A-Z links"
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
    good_cmd = (
        '<table class="code" width="100%" border="0" cellpadding="0" cellspacing="0">\n'
        '<tr><td class="code-hd" bgcolor="#c0c0c0">COMMAND</td></tr>\n'
        '<tr><td class="code-bd cmd" bgcolor="#f0f0f0"><pre>\n'
        "$ echo hi\n</pre></td></tr></table>"
    )
    good_out = (
        '<table class="code" width="100%" border="0" cellpadding="0" cellspacing="0">\n'
        '<tr><td class="code-hd" bgcolor="#c0c0c0">OUTPUT</td></tr>\n'
        '<tr><td class="code-bd out" bgcolor="#ffffff"><pre>\n'
        "hi\n</pre></td></tr></table>"
    )
    good_src = (
        '<table class="code" width="100%" border="0" cellpadding="0" cellspacing="0">\n'
        '<tr><td class="code-hd" bgcolor="#c0c0c0">docs/sf/manuals/src/vol1/hello.z98</td></tr>\n'
        '<tr><td class="code-bd" bgcolor="#f0f0f0"><pre>\n'
        "const x = 1;\n</pre></td></tr></table>"
    )
    if code_problem(good_cmd) is not None:
        fail("check.py self-test", "valid COMMAND code table rejected")
    if code_problem(good_out) is not None:
        fail("check.py self-test", "valid OUTPUT code table rejected")
    if code_problem(good_src) is not None:
        fail("check.py self-test", "valid source code table rejected")
    if code_problem("<pre>\n$ echo hi\n</pre>") is None:
        fail("check.py self-test", "bare pre not detected")
    if code_problem(good_cmd.replace("COMMAND", "CODE")) is None:
        fail("check.py self-test", "CODE label not rejected")
    if code_problem(good_cmd.replace("$ echo hi", "echo hi")) is None:
        fail("check.py self-test", "COMMAND missing prompt not detected")
    if code_problem(good_cmd.replace("$ echo hi", "$ echo hi\noutput")) is None:
        fail("check.py self-test", "mixed COMMAND/output block not detected")
    if code_problem(
        good_src.replace("const x = 1;", "error[20]: bad diagnostic")
    ) is None:
        fail("check.py self-test", "source-labeled output not detected")
    for bad_text, label in (
        ("C:\\Z98&gt; cd win", "Windows prompt"),
        ("wcc386 /dZIG_WIN32 hello.c", "wcc386 command"),
        ("warning: implicit declaration", "compiler warning"),
        ("c89lib.c:(.text+0x35): undefined reference to `z98_tax'",
         "linker diagnostic"),
        ("FIXED_POINT_MD5=abc \\", "shell assignment command"),
        ("2 + 3 * 4 = 14", "program output"),
        ("usize=4 isize=4", "key-value program output"),
        ("var np: *i32 = vp;\nerror[3000]: cannot discard", "mixed diagnostic"),
        ("const x = 1;\n42", "mid-block numeric output"),
        ("const x = 1;\ncap=32", "mid-block key=value output"),
        ("const x = 1;\nu1  value=1 @sizeOf=1 @bitSizeOf=1",
         "mid-block measurement output"),
        ("const x = 1;\nwarning[3038]: memory leak", "mid-block diagnostic"),
        ("typedef int E;", "C source under .z98 label"),
        ("def f(x):\n    return x", "Python source under .z98 label"),
    ):
        if code_problem(
            good_src.replace("const x = 1;", bad_text)
        ) is None:
            fail(
                "check.py self-test",
                "source-labeled %s not detected" % label,
            )
    def src_block(label, content):
        return (
            '<table class="code" width="100%" border="0" cellpadding="0" cellspacing="0">\n'
            '<tr><td class="code-hd" bgcolor="#c0c0c0">' + label + "</td></tr>\n"
            '<tr><td class="code-bd" bgcolor="#f0f0f0"><pre>\n'
            + content + "\n</pre></td></tr></table>"
        )
    extra_bad = (
        (src_block("c_add.c", "const E = error{ Foo, Bar };"),
         "Z98 source under .c label"),
        (src_block("c_add.c", "int x = 1;\nerror[20]: bad diagnostic"),
         "diagnostic under .c label"),
        (src_block("c_add.h", "fn f() void {}"),
         "Z98 source under .h label"),
        (src_block("tally.py", "fn f() void {}"),
         "Z98 source under .py label"),
        (src_block("build_target.sh", "#!/bin/sh\nerror[20]: bad diagnostic"),
         "diagnostic under .sh label"),
        (src_block("build_owc.bat", "warning[3000]: bad"),
         "diagnostic under .bat label"),
        (src_block("c_add.h / c_add.c", "int x;"),
         "combined source label"),
        (src_block("Z98", "typedef int E;"),
         "C source under Z98 language label"),
        (src_block("C89", "const x = 1;"),
         "Z98 source under C89 language label"),
        (src_block("C89", "template <typename T>\nclass S {};"),
         "C++ source under C89 language label"),
        (src_block("C++98", "fn f() void {}"),
         "Z98 source under C++98 language label"),
        (src_block("GRAMMAR", "const x = 1;"),
         "non-grammar under GRAMMAR label"),
    )
    for bad_block, label in extra_bad:
        if code_problem(bad_block) is None:
            fail("check.py self-test", "%s not detected" % label)
    good_extra = (
        src_block("build_target.sh", "#!/bin/sh\nCC=gcc\n$CC $CFLAGS -c x.c"),
        src_block("Z98", "const x = 1;"),
        src_block("C89", "int f(void) { return 1; }"),
        src_block("C++98", "template <typename T>\nclass S {};"),
        src_block("GRAMMAR", "x ::= y"),
    )
    for good_block in good_extra:
        if code_problem(good_block) is not None:
            fail("check.py self-test", "valid language/source block rejected")
    win_cmd = good_cmd.replace("$ echo hi", "C:\\Z98&gt; cd win")
    if code_problem(win_cmd) is not None:
        fail("check.py self-test", "valid Windows-prompt COMMAND rejected")
    if code_problem(good_out.replace("hi", "$")) is None:
        fail("check.py self-test", "bare $ prompt in OUTPUT not detected")
    if code_problem(good_out.replace("hi", "$ echo hi")) is None:
        fail("check.py self-test", "OUTPUT prompt not detected")
    if code_problem(good_out.replace("code-bd out", "code-bd cmd")) is None:
        fail("check.py self-test", "OUTPUT class mismatch not detected")
    good_data = (
        '<table class="data" width="100%" border="1" cellpadding="4" cellspacing="0">\n'
        '<tr class="hd">\n<th align="left">A</th>\n</tr>\n'
        '<tr>\n<td>1</td>\n</tr>\n'
        '<tr class="alt">\n<td>2</td>\n</tr>\n</table>'
    )
    if reference_problem(good_data) is not None:
        fail("check.py self-test", "valid data table rejected")
    if reference_problem(
        '<table class="data"><tr><td>x</td></tr></table>'
    ) is None:
        fail("check.py self-test", "data table missing header not detected")
    if reference_problem(
        good_data.replace('align="left">A', 'align="left" bgcolor="#e8e0e0">A')
    ) is None:
        fail("check.py self-test", "data th bgcolor not detected")
    if reference_problem(
        good_data.replace('<tr class="alt">', "<tr>")
    ) is None:
        fail("check.py self-test", "data table missing alt row not detected")
    if reference_problem(
        good_data.replace("<tr>\n<td>1</td>", '<tr class="alt">\n<td>1</td>')
    ) is None:
        fail("check.py self-test", "data table bad first-row parity not detected")
    if reference_problem(
        good_data.replace("</table>", '<tr>\n<td>3</td>\n</tr></table>')
    ) is not None:
        fail("check.py self-test", "valid odd-row data table rejected")
    if reference_problem(
        good_data.replace("</table>", '<tr class="alt">\n<td>3</td>\n</tr></table>')
    ) is None:
        fail("check.py self-test", "data table bad third-row parity not detected")
    if reference_problem(
        '<dl class="ref"><dt>x</dt></dl>'
    ) is None:
        fail("check.py self-test", "dl.ref missing dd not detected")
    if reference_problem(
        '<dl class="ref"><dt>x</dt><dd>y</dd></dl>'
    ) is not None:
        fail("check.py self-test", "valid dl.ref rejected")
    good_img_tags = [
        ("img", {
            "src": "gfx/btn-prev.gif", "width": "88", "height": "24",
            "alt": "Previous", "name": "btn-prev", "id": "btn-prev",
            "onmouseover": "swap(this)", "onmouseout": "swap(this)",
        }, 1),
        ("img", {
            "src": "gfx/spacer.gif", "width": "1", "height": "1", "alt": "",
        }, 2),
    ]
    good_cap = '<p class="cap"><b>Figure 1.2.1</b> &mdash; Cap.</p>'
    if figure_problem(good_cap, "vol1-02-what-is-z98.html", good_img_tags) is not None:
        fail("check.py self-test", "valid figure/button markup rejected")
    bad_nav = [("img", {
        "src": "gfx/btn-prev.gif", "width": "88", "height": "24",
        "alt": "Previous",
    }, 1)]
    if figure_problem("", "vol1-02-what-is-z98.html", bad_nav) is None:
        fail("check.py self-test", "nav button missing name/id not detected")
    bad_swap = [("img", {
        "src": "gfx/btn-prev.gif", "width": "88", "height": "24",
        "alt": "Previous", "name": "btn-prev", "id": "btn-prev",
    }, 1)]
    if figure_problem("", "vol1-02-what-is-z98.html", bad_swap) is None:
        fail("check.py self-test", "nav button missing swap handlers not detected")
    bad_empty_alt = [("img", {
        "src": "gfx/icon-note.gif", "width": "16", "height": "16", "alt": "",
    }, 1)]
    if figure_problem("", "vol1-02-what-is-z98.html", bad_empty_alt) is None:
        fail("check.py self-test", "functional image empty alt not detected")
    bad_decor_alt = [("img", {
        "src": "gfx/spacer.gif", "width": "1", "height": "1", "alt": "spacer",
    }, 1)]
    if figure_problem("", "vol1-02-what-is-z98.html", bad_decor_alt) is None:
        fail("check.py self-test", "decorative image nonempty alt not detected")
    bad_img = [("img", {"src": "gfx/icon-note.gif", "width": "16",
                        "height": "16"}, 1)]
    if figure_problem("", "vol1-02-what-is-z98.html", bad_img) is None:
        fail("check.py self-test", "img missing alt not detected")
    bad_img2 = [("img", {"src": "gfx/icon-note.gif", "height": "16",
                         "alt": "Note"}, 1)]
    if figure_problem("", "vol1-02-what-is-z98.html", bad_img2) is None:
        fail("check.py self-test", "img missing width not detected")
    dup_ids = [
        ("img", {"src": "gfx/icon-note.gif", "width": "16", "height": "16",
                 "alt": "Note", "id": "x"}, 1),
        ("img", {"src": "gfx/icon-note.gif", "width": "16", "height": "16",
                 "alt": "Note", "id": "x"}, 2),
    ]
    if figure_problem("", "vol1-02-what-is-z98.html", dup_ids) is None:
        fail("check.py self-test", "duplicate id not detected")
    if figure_problem(
        '<p class="cap"><b>Figure 9.9.1</b> &mdash; Cap.</p>',
        "vol1-02-what-is-z98.html", [],
    ) is None:
        fail("check.py self-test", "wrong figure caption page not detected")
    if figure_problem(
        '<p class="cap"><b>Figure 1.2.1</b> &mdash; A.</p>'
        '<p class="cap"><b>Figure 1.2.3</b> &mdash; B.</p>',
        "vol1-02-what-is-z98.html", [],
    ) is None:
        fail("check.py self-test", "non-contiguous figure captions not detected")
    if figure_problem(
        '<table class="placeholder"><tr><td>x</td></tr></table>',
        "vol1-02-what-is-z98.html", [],
    ) is None:
        fail("check.py self-test", "placeholder missing fig/caption not detected")
    good_style = (
        "<b>note</b> <b>warn</b> <b>stop</b> <b>divergence</b> <b>planned</b>"
        ' <table class="note" <table class="warn" <table class="stop"'
        ' <table class="divergence" <table class="planned"'
        " <b>Note.</b> <b>Warn.</b> <b>Stop.</b> <b>Divergence.</b>"
        " <b>Planned.</b>"
    )
    if style_guide_problem(good_style) is not None:
        fail("check.py self-test", "valid style-guide callout prose rejected")
    if style_guide_problem(
        good_style + " #e8e0e0"
    ) is None:
        fail("check.py self-test", "old style-guide callout colour not detected")
    if style_guide_problem(
        "<b>note</b> <b>warn</b>"
    ) is None:
        fail("check.py self-test", "missing style-guide callout class not detected")
    if style_guide_problem(
        good_style.replace("<b>Planned.</b>", "<b>Tip.</b>")
    ) is None:
        fail("check.py self-test", "old callout label not detected")
    good_js = (
        "function swap(imgId) {}\n"
        "function tocToggle() {\n"
        'var t = null; if (document.getElementById) { t = document.getElementById("toc"); }\n'
        'else if (document.all) { t = document.all["toc"]; }\n'
        "}\n"
        "function doSearch() {\n"
        "var box = null, out = null;\n"
        'if (document.all) { box = document.all["q"]; out = document.all["results"]; }\n'
        'if (typeof z98SearchData == "undefined") { return false; }\n'
        "}\n"
        "function preload() {}\n"
    )
    if doc_js_problem(good_js, 100) is not None:
        fail("check.py self-test", "valid doc.js contract rejected")
    if doc_js_problem(good_js, DOC_JS_MAX_BYTES + 1) is None:
        fail("check.py self-test", "doc.js size cap not detected")
    if doc_js_problem(good_js + "function extra() {}\n", 100) is None:
        fail("check.py self-test", "extra doc.js function not detected")
    if doc_js_problem(good_js.replace('"toc"', '"toc "'), 100) is None:
        fail("check.py self-test", "toc identifier trailing whitespace not detected")
    if doc_js_problem(good_js.replace('all["q"]', 'all["q "]'), 100) is None:
        fail("check.py self-test", "q identifier trailing whitespace not detected")
    if doc_js_problem(
        good_js.replace('all["results"]', 'all["results "]'), 100
    ) is None:
        fail("check.py self-test", "results identifier trailing whitespace not detected")
    if doc_js_problem(good_js + "document.write('x');\n", 100) is None:
        fail("check.py self-test", "document.write in doc.js not detected")
    if doc_js_problem(good_js + "navigator.userAgent;\n", 100) is None:
        fail("check.py self-test", "browser sniffing in doc.js not detected")
    if doc_js_problem(good_js + "fetch('x');\n", 100) is None:
        fail("check.py self-test", "external call in doc.js not detected")
    if doc_js_problem(good_js.replace("z98SearchData", "otherData"), 100) is None:
        fail("check.py self-test", "missing z98SearchData reference not detected")
    good_body = [("body", {"onload": "preload()"}, 1)]
    if onload_problem(good_body) is not None:
        fail("check.py self-test", "valid body onload rejected")
    if onload_problem([("body", {}, 1)]) is None:
        fail("check.py self-test", "missing body onload not detected")
    if onload_problem([("body", {"onload": "preload() "}, 1)]) is None:
        fail("check.py self-test", "malformed body onload not detected")
    good_search = (
        'var z98SearchData = [{file:"a.html",title:"A \\x3c B",'
        'keywords:"k \\x26 q",heading:"H \\"x\\" \\\\"}];\n'
    )
    if search_data_problem(good_search, ["a.html"]) is not None:
        fail("check.py self-test", "valid escaped search data rejected")
    if search_data_problem(
        good_search.replace("\\x3c", "<"), ["a.html"]
    ) is None:
        fail("check.py self-test", "raw < in search data not detected")
    if search_data_problem(
        good_search.replace("\\x26", "&"), ["a.html"]
    ) is None:
        fail("check.py self-test", "raw & in search data not detected")
    if search_data_problem(
        good_search.replace("\\x3c", "\\q"), ["a.html"]
    ) is None:
        fail("check.py self-test", "invalid escape in search data not detected")
    if search_data_problem(good_search, ["b.html"]) is None:
        fail("check.py self-test", "search data filename/order mismatch not detected")
    good_print = (
        ".sidebar,.langbar,.navbtns{display:none}\n"
        ".crumb,.seed{color:#000}\n"
        ".seed{background:#fff}\n"
    )
    if print_css_problem(good_print) is not None:
        fail("check.py self-test", "valid print provenance rules rejected")
    if print_css_problem(
        ".sidebar,.langbar{display:none}.crumb,.seed{color:#000}"
    ) is None:
        fail("check.py self-test", "missing print hide rule not detected")
    if print_css_problem(good_print + ".crumb{display:none}\n") is None:
        fail("check.py self-test", "hidden print breadcrumb not detected")
    if print_css_problem(
        ".sidebar,.langbar,.navbtns{display:none}"
        "h1,.crumb,.seed{display:none}"
    ) is None:
        fail("check.py self-test", "group-hidden print provenance not detected")
    if print_css_problem(good_print + ".seed{overflow:auto}\n") is None:
        fail("check.py self-test", "forbidden print token not detected")
    if print_css_problem(
        ".sidebar,.langbar,.navbtns{display:none}.crumb{color:#000}"
    ) is None:
        fail("check.py self-test", "missing print seed provenance not detected")
    good_jsoff_raw = (
        '<td width="170"><a href="index.html">i</a>'
        '<a href="toc.html">t</a><a href="readme.html">r</a>'
        '<a href="search.html">s</a>'
        '<a href="vol1-00-title.html">v</a>'
        '<b class="cur">cur</b></td><td width="590"></td>'
    )
    good_jsoff_tags = [("table", {"id": "toc"}, 1)]
    if jsoff_problem("en/index.html", good_jsoff_raw, good_jsoff_tags) is not None:
        fail("check.py self-test", "valid JS-off structure rejected")
    if jsoff_problem(
        "en/index.html", good_jsoff_raw,
        [("table", {"id": "toc", "style": "display:none"}, 1)],
    ) is None:
        fail("check.py self-test", "inline-hidden toc not detected")
    if jsoff_problem(
        "en/index.html", good_jsoff_raw,
        [("table", {"id": "toc", "hidden": None}, 1)],
    ) is None:
        fail("check.py self-test", "hidden-attribute toc not detected")
    if jsoff_problem(
        "en/index.html", '<td width="170"></td><td width="590"></td>', []
    ) is None:
        fail("check.py self-test", "static nav missing links not detected")
    fallback_links = "".join(
        '<a href="toc.html">%s</a>' % chr(65 + i) for i in range(26)
    )
    good_fallback = (
        '<p><b>A&ndash;Z fallback.</b></p>' + fallback_links
    )
    if jsoff_problem(
        "en/search.html",
        good_jsoff_raw + "<noscript>" + good_fallback + "</noscript>",
        [],
    ) is not None:
        fail("check.py self-test", "valid search A-Z fallback rejected")
    if jsoff_problem("en/search.html", good_jsoff_raw, []) is None:
        fail("check.py self-test", "missing search noscript fallback not detected")
    if jsoff_problem(
        "en/search.html",
        good_jsoff_raw + "<noscript>" + good_fallback.replace(
            '<a href="toc.html">M</a>', ""
        ) + "</noscript>",
        [],
    ) is None:
        fail("check.py self-test", "incomplete search A-Z fallback not detected")
    good_nocss = (
        "<html><head></head><body>"
        "<center><table width=\"760\" border=\"0\" cellpadding=\"0\" "
        "cellspacing=\"0\">"
        "<tr><td colspan=\"2\" class=\"langbar\">lang</td></tr>"
        "<tr><td width=\"170\" class=\"sidebar\">"
        "<img src=\"gfx/spacer.gif\" width=\"170\" height=\"1\" alt=\"\">"
        "<a href=\"toc.html\">Contents</a></td>"
        "<td width=\"590\" class=\"body\">"
        "<img src=\"gfx/spacer.gif\" width=\"590\" height=\"1\" alt=\"\">"
        "<h1>T</h1>"
        "<table class=\"code\" width=\"100%\" border=\"0\" cellpadding=\"0\" "
        "cellspacing=\"0\">"
        "<tr><td class=\"code-hd\" bgcolor=\"#c0c0c0\">COMMAND</td></tr>"
        "<tr><td class=\"code-bd cmd\" bgcolor=\"#f0f0f0\">"
        "<pre>$ echo hi</pre></td></tr></table>"
        "</td></tr><tr><td colspan=\"2\" class=\"navbtns\">"
        "<p>Previous: <a href=\"a.html\">A</a> | "
        "<a href=\"toc.html\">Contents</a> | "
        "Next: <a href=\"b.html\">B</a></p></td></tr>"
        "</table></center></body></html>"
    )
    if nocss_problem("en/index.html", good_nocss) is not None:
        fail("check.py self-test", "valid CSS-off structure rejected")
    if nocss_problem(
        "en/index.html",
        good_nocss.replace("width=\"170\"", "width=\"160\""),
    ) is None:
        fail("check.py self-test", "CSS-off frame width fault not detected")
    if nocss_problem(
        "en/index.html",
        good_nocss.replace('bgcolor="#f0f0f0"', ""),
    ) is None:
        fail("check.py self-test", "CSS-off code surface fault not detected")
    if nocss_problem(
        "en/index.html",
        good_nocss.replace("<center>", "").replace("</center>", ""),
    ) is None:
        fail("check.py self-test", "CSS-off center fault not detected")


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
        problem = code_problem(raw)
        if problem is not None:
            fail(label, problem)
        problem = reference_problem(raw)
        if problem is not None:
            fail(label, problem)
        problem = figure_problem(raw, label, parser.start_tags)
        if problem is not None:
            fail(label, problem)
        if label.endswith("vol4-24-html-style.html"):
            problem = style_guide_problem(raw)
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
        'name="btn-prev"',
        'id="btn-prev"',
        'name="btn-index"',
        'id="btn-index"',
        'name="btn-next"',
        'id="btn-next"',
        "Previous:",
        "Contents",
        "Next:",
    ):
        if required not in foot_raw:
            fail("inc/foot.html", "footer include missing %s" % required)
    top_raw = read_latin1(os.path.join(INC_DIR, "topnav.html"))
    for required in (
        "{{PREV}}",
        "{{NEXT}}",
        "{{PREV_LABEL}}",
        "{{NEXT_LABEL}}",
        "{{BASE}}toc.html",
        "Previous:",
        "Contents",
        "Next:",
    ):
        if required not in top_raw:
            fail("inc/topnav.html", "top nav include missing %s" % required)
    if "<img" in top_raw:
        fail("inc/topnav.html", "top compact nav must not contain images")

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
    dist_en = [item for item in actual if item.startswith("en/")]
    dist_root = [item for item in actual if "/" not in item]
    if (
        len(dist_en) != EXPECTED_EN_PAGES
        or len(dist_root) != EXPECTED_ROOT_PAGES
    ):
        fail(
            "dist",
            "expected %d en + %d root pages, found %d en + %d root"
            % (
                EXPECTED_EN_PAGES,
                EXPECTED_ROOT_PAGES,
                len(dist_en),
                len(dist_root),
            ),
        )

    search_data = os.path.join(DIST_DIR, "en", "search-data.js")
    if not os.path.exists(search_data):
        fail("dist/en/search-data.js", "missing generated search data")
    raw = read_latin1(search_data)
    problem = search_data_problem(raw, en_names)
    if problem is not None:
        fail("dist/en/search-data.js", problem)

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
    problem = doc_js_problem(read_latin1(path), size)
    if problem is not None:
        fail(DOC_JS, problem)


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
        '<body bgcolor="#ffffff" text="#000000" link="#000080" '
        'vlink="#800080" alink="#800080" onload="preload()">\n',
        '<center>\n<table width="760" border="0" cellpadding="0" cellspacing="0">\n',
        '<td colspan="2" class="langbar" bgcolor="#c0c0c0" align="right">',
        '<td width="170" valign="top" class="sidebar" bgcolor="#c0c0c0">\n',
        '<p><b>Z98 Manual</b></p>\n',
        '<td colspan="2" class="navbtns" bgcolor="#c0c0c0">\n',
    )
    for path, raw, page in parsed:
        name = distrel(path)
        base = "en/" if "/" not in name else ""
        for snippet in common:
            if snippet not in raw:
                fail(name, "shared skeleton/chrome differs from expected frame")
        for stale in ("bgcolor=\"#fffff0\"", "bgcolor=\"#c8c0a0\"", '<font size="1">'):
            if stale in raw:
                fail(name, "stale skeleton markup %r" % stale)
        problem = onload_problem(page.start_tags)
        if problem is not None:
            fail(name, problem)
        if lang_text not in raw:
            fail(name, "language bar differs from inc/lang.html")
        if not BOTTOM_NAV_RE.search(raw):
            fail(name, "shared footer navbtns markup differs from inc/foot.html")
        if not TOP_NAV_RE.search(raw):
            fail(name, "shared top compact nav differs from inc/topnav.html")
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


def nocss_problem(name, stripped):
    parser = PageParser()
    try:
        parser.feed(stripped)
        parser.close()
    except Exception as exc:
        return "does not parse without stylesheets: %s" % exc
    if not (parser.has_html and parser.has_head and parser.has_body):
        return "missing html/head/body without stylesheets"
    if parser.h1_count < 1:
        return "missing <h1> without stylesheets"
    if not FOOTER_RE.search(stripped):
        return "missing prev/contents/next footer without stylesheets"
    if not CONTENTS_LINK_RE.search(stripped):
        return "missing Contents link without stylesheets"
    start_tags = parser.start_tags
    has_center = any(tag == "center" for tag, _attrs, _line in start_tags)
    has_frame = any(
        tag == "table"
        and all((attrs.get(key) or "") == val for key, val in FRAME_TABLE_OK)
        for tag, attrs, _line in start_tags
    )
    if not has_center or not has_frame:
        return "CSS-off frame missing center/760 table attributes"
    classes = set()
    spacer_widths = set()
    for tag, attrs, _line in start_tags:
        if tag == "td":
            classes.update((attrs.get("class") or "").split())
        if tag == "img" and (attrs.get("src") or "").endswith("gfx/spacer.gif"):
            spacer_widths.add(attrs.get("width"))
    for needed in ("langbar", "sidebar", "body", "navbtns"):
        if needed not in classes:
            return "CSS-off frame missing %s cell" % needed
    if not {"170", "590"}.issubset(spacer_widths):
        return "CSS-off frame missing 170/590 spacer attributes"
    code_tables = stripped.count('<table class="code"')
    if code_tables:
        hd_count = stripped.count(
            '<td class="code-hd" bgcolor="#c0c0c0">'
        )
        bd_count = len(
            re.findall(
                r'<td class="code-bd(?: (?:cmd|out|res))?" '
                r'bgcolor="#(?:f0f0f0|ffffff)">',
                stripped,
            )
        )
        if hd_count != code_tables or bd_count != code_tables:
            return "CSS-off code surfaces missing label-bar/bgcolor structure"
    markers = (
        '<td colspan="2" class="langbar"',
        '<td width="170"',
        '<td width="590"',
        '<td colspan="2" class="navbtns"',
    )
    positions = []
    for marker in markers:
        pos = stripped.find(marker)
        if pos < 0:
            return "CSS-off reading order missing %r" % marker
        positions.append(pos)
    if positions != sorted(positions):
        return "CSS-off reading order of langbar/sidebar/body/navbtns broken"
    h1_pos = stripped.find("<h1")
    footer_pos = stripped.find("<p>Previous:")
    if not (positions[2] < h1_pos < positions[3]):
        return "CSS-off reading order places heading outside body"
    if footer_pos < h1_pos:
        return "CSS-off reading order places footer before heading"
    return None


def check_nocss(parsed):
    for path, raw, _page in parsed:
        name = distrel(path)
        stripped = strip_stylesheets(raw)
        problem = nocss_problem(name, stripped)
        if problem is not None:
            fail(name, problem)


def check_jsoff(parsed):
    for path, raw, page in parsed:
        name = distrel(path)
        problem = jsoff_problem(name, raw, page.start_tags)
        if problem is not None:
            fail(name, problem)


def check_apparatus(parsed):
    seed_inc = read_latin1(
        os.path.join(INC_DIR, "seed.html")
    ).strip("\n")
    problem = seed_problem(seed_inc)
    if problem is not None:
        fail("inc/seed.html", problem)
    print_css = read_latin1(os.path.join(ROOT, "en", "z98-print.css"))
    problem = print_css_problem(print_css)
    if problem is not None:
        fail("en/z98-print.css", problem)
    seen = {
        "data_table": False,
        "dl_ref": False,
        "signature": False,
        "result": False,
        "caption": False,
        "alt": False,
        "nav_button": False,
    }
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
        problem = code_problem(raw)
        if problem is not None:
            fail(name, problem)
        problem = reference_problem(raw)
        if problem is not None:
            fail(name, problem)
        problem = figure_problem(raw, name, page.start_tags)
        if problem is not None:
            fail(name, problem)
        if name.endswith("vol4-24-html-style.html"):
            problem = style_guide_problem(raw)
            if problem is not None:
                fail(name, problem)
        if '<table class="data"' in raw:
            seen["data_table"] = True
        if '<dl class="ref">' in raw:
            seen["dl_ref"] = True
        if '>SIGNATURE</td>' in raw:
            seen["signature"] = True
        if '>RESULT</td>' in raw:
            seen["result"] = True
        if CAP_RE.search(raw) is not None:
            seen["caption"] = True
        if '<tr class="alt">' in raw:
            seen["alt"] = True
        if 'name="btn-prev"' in raw:
            seen["nav_button"] = True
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
        top_matches = list(TOP_NAV_RE.finditer(raw))
        if len(top_matches) != 1:
            fail(
                name,
                "expected one compact top text nav row, found %d"
                % len(top_matches),
            )
        top_match = top_matches[0]
        if "<img" in top_match.group(0):
            fail(name, "compact top nav must not contain button images")
        top_start = top_match.start()
        top_end = top_match.end()
        bottom_matches = list(BOTTOM_NAV_RE.finditer(raw))
        if len(bottom_matches) != 1:
            fail(
                name,
                "expected one bottom button nav row, found %d"
                % len(bottom_matches),
            )
        bottom_start = bottom_matches[0].start()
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
    for key, present in sorted(seen.items()):
        if not present:
            fail("manual", "missing required presentation structure %r" % key)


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
    check_jsoff(parsed)
    print(
        "check.py: OK - %d dist pages (113 en + 3 root), source/template rules, "
        "bijection, links, rel, lang, forbidden tokens, frame, apparatus, "
        "current markers, search data, figures, no-CSS/JS-off/images-off "
        "robustness, print provenance, JS contract, negative self-tests"
        % len(pages)
    )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except CheckError as exc:
        sys.stderr.write("check.py: FAIL: %s\n" % exc)
        sys.exit(1)
