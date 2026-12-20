> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# HTML — `std_html`

| | |
|---|---|
| **Modules** | `std_html` |
| **Layers** | `L5` — tolerant HTML/XHTML subset parser into `std_flow.Doc` |
| **Import (by path)** | `const std_html = @import("std_html");` |

## Module overview

`std_html` is a tolerant, deterministic, arena-only reader parser for a
document-oriented HTML/XHTML subset. It consumes `std_flow` model types
(`Doc`, `Block`, `Span`, `Style`, `Link`, `BlockKind`) and `std_xml`'s shared
`validateUtf8`/`decodeEntities` helpers, and produces a `std_flow.Doc` ready
for `std_flow.layout`/`paginate`. It is not a browser: there is no CSS cascade,
box model, DOM, scripting, or layout engine.

Parsing is two-pass. The first pass validates UTF-8 and walks the source in
document order checking every cap before any output allocation; the second pass
allocates `Block`/`Span`/`Link` arrays and arena-copies all span text and link
hrefs, then fills them deterministically. Returned slices are arena-owned and
valid until the caller resets the arena. The parser has no global mutable
state, performs no I/O, and never touches threads or the network.

Errors are one named set, `HtmlError`. Malformed markup is tolerated: stray
end tags, unclosed tags (auto-closed at EOF), comments/PIs, bare `<`/`&`,
unknown entities, and malformed fragments never fail. Invalid UTF-8 maps to
`Malformed`; exceeding a cap returns the matching cap error. Empty input
returns an empty `Doc` (zero blocks, zero links) with no error.

## Quick start

```zig
const std = @import("std");
const std_flow = @import("std_flow");
const std_html = @import("std_html");

pub fn main() !void {
    var backing: [65536]u8 = undefined;
    var arena = std.arena.init(backing[0..]);

    const doc = try std_html.parse(&arena, "<h1>Title</h1><p>Read <a href=\"http://x/\">this</a>.</p>");
    const lines = try std_flow.layout(doc, 60, &arena);
    const pages = try std_flow.paginate(lines, 24, &arena);
    std.io.printInt(@intCast(i32, pages[0].end_line));
}
```

## API

### `HtmlError`

**Purpose** — module error set.

**Signature** — `pub const HtmlError = error{ OutOfMemory, Malformed, TooManyBlocks, TooManyInlines, TooManyLinks, TextTooLong };`

**Gotchas** — invalid UTF-8 maps to `Malformed` (there is no `BadUtf8` member
and no `HrefTooLong` member). Decoded raw href over 1024 bytes maps to
`TextTooLong` before base resolution; the resolved href is also bounded by 1024.
`TooManyInlines` fires on the 257th inline span in one block. `std_xml`
`BadUtf8` maps to `Malformed`; XML cap errors map to the matching HTML cap.

### Public cap constants

**Signature** — `pub const MAX_BLOCKS: usize = 4096; pub const MAX_INLINES: usize = 256; pub const MAX_LINKS: usize = 256; pub const MAX_HREF: usize = 1024; pub const MAX_SPAN_BYTES: usize = 8192; pub const MAX_TEXT_BYTES: usize = 262144;`

**Gotchas** — module-level constants checked before allocation in document
order; when several would trip, the first reached wins. Table caps 256 rows and
64 cells per row are internal caps that report `TextTooLong`.

### `parse`

**Purpose** — parses an HTML/XHTML fragment or document into a `std_flow.Doc`.

**When to use** — RSS/Atom description rendering, EPUB chapter parsing, and any
reader text that should flow through `std_flow` layout.

**Signature** — `pub fn parse(arena: *std_arena.Arena, src: []const u8) HtmlError!std_flow.Doc`

**Parameters**
- `arena` — allocation source for the returned `Doc` arrays plus all span text
  and link href copies. The arena must remain alive while the `Doc` is used.
- `src` — UTF-8 HTML/XHTML bytes; may be a fragment (no wrapping `<html>` or
  `<body>` required).

**Returns** — arena-owned `std_flow.Doc`. Empty input returns zero blocks and
zero links. Unclosed tags are auto-closed at EOF.

**Errors** — `OutOfMemory`; `Malformed` when `src` is invalid UTF-8;
`TooManyBlocks` (>4096 blocks); `TooManyInlines` (>256 spans in one block);
`TooManyLinks` (>256 links); `TextTooLong` (span >8192 bytes, total text
>262144 bytes, decoded raw href >1024 bytes before base resolution (or
resolved href >1024), table >256 rows or >64 cells in a row, or internal
base/attribute overflow). Caps are checked before output allocation.

**Example**
```zig
const doc = try std_html.parse(&arena, "<p>Hello <b>world</b></p>");
```

**Gotchas** — output text is arena-copied (not aliased to `src`). Cap order is
document order; for example text overflow in an early block precedes a later
block-count overflow.

## Element policy

- **Paragraphs/blocks:** `p`, `div` delimit paragraph blocks; `br` ends the
  current normal block (a following block continues; leading/trailing breaks do
  not emit empty blocks). `hr` emits a `rule` block. `img` emits an `image`
  block whose spans carry the decoded `alt` text; empty/missing `alt` yields an
  empty-span `image` block (`std_flow` renders `[image]` or `[image: alt]`).
- **Headings:** `h1`–`h6` map to `BlockKind.h1`–`.h6`.
- **Lists:** `ul`/`ol`/`li`. `li` has `indent` = number of enclosing lists
  (top-level list items indent 1; nested items indent 2; an `li` outside any
  list is depth 0). `ul` items have `ordinal = 0`; `ol` items number from 1 or
  the `<ol start="N">` value and increment. `li` is omitted-closed by a new
  `li` at the same list level.
- **Quotes:** `blockquote` emits a `quote` block (nested quotes increase
  `indent`; `std_flow` adds one muted indent unit).
- **Pre/code:** `pre` emits a `BlockKind.pre` block preserving whitespace and
  newlines; exactly one leading and one trailing newline are trimmed; `<br>`
  inside `pre` becomes a newline. `code` applies `Style.code` inline; inline
  code wraps normally.
- **Inline styles:** `b`/`strong` -> strong; `i`/`em` -> emph. Style
  precedence is `link > code > strong > emph > normal`. Nesting splits spans at
  element boundaries; a link inside strong keeps `Style.link` and the strong
  flag is dropped.
- **Links:** `a` with a non-empty `href` appends a `Doc.links` entry in document
  order with `ordinal` base 1 and emits `Style.link` spans carrying `link_idx`.
  Empty/missing `href` renders plain text with no link entry. `std_flow` inserts
  `[n] ` markers at link span starts. Hrefs resolve against `xml:base` (stacked
  across elements) or the document base (`<base href>`); fragments are retained.
- **Tables:** linearized as `BlockKind.pre` rows: each row is one pre block and
  cells are joined with `" | "`; `td`/`th` are omitted-closed by `td`/`th`/`tr`
  and `tr` by `tr`. Nested tables are flattened recursively into the enclosing
  row block, with each nested row introduced by a newline. Limitation: this is a
  fixed linearization, not column alignment or spanning-table layout.
- **Dropped:** `script` and `style` raw text (including tag-like content until
  the matching end tag), `head` content, comments, and processing instructions.
  Void tags: `area base br col embed hr img input link meta param source track
  wbr`.
- **display:none:** inline `style` is ignored except for a declaration
  `display : none` (case-insensitive, whitespace around the colon optional).
  Hidden state is inherited via the element stack and nested hidden content is
  dropped. Hidden state is computed before `base` and unsupported-tag handling:
  hidden/`display:none` `<base>` and hidden MathML/SVG/ruby elements neither
  change the document base nor emit placeholders.
- **Placeholders:** MathML, SVG, and ruby elements are dropped with inline text
  `"[unsupported: math]"`, `"[unsupported: svg]"`, or
  `"[unsupported: ruby]"` (lower-case tag).
- **Tolerance:** tag and attribute names are case-insensitive; attribute values
  may be unquoted; duplicate attributes keep the first occurrence; omitted
  closes are honored for `p` (any block start), `h1`–`h6` (heading or block),
  `li`, `tr`, and `td`/`th`.

## Entities and UTF-8

Input must be valid UTF-8 (strict RFC 3629); invalid bytes return `Malformed`.
Text and attribute values decode the five XML predefined entities
(`amp lt gt quot apos`), numeric character references (`&#...;`/`&#x...;`
validated through `std_xml.decodeEntities`), and a fixed 30-entry HTML named
table: `nbsp copy reg trade hellip mdash ndash lsquo rsquo ldquo rdquo bull
deg plusmn laquo raquo times divide euro pound yen cent sect para middot sup2
sup3 frac12 frac14 frac34`. Unknown entities, missing semicolons, and invalid
numeric references are preserved literally (for example `&bogus;` stays
`&bogus;`). The HTML entity table is module-level const in `std_html`; XML
named-entity handling stays in `std_xml`.

## Limits

- Blocks: 4096 (`TooManyBlocks` at 4097th block start).
- Inline spans per block: 256 (`TooManyInlines` on 257th span flush).
- Links: 256 (`TooManyLinks` on 257th link).
- Href: 1024 bytes after entity decode on the raw value before base resolution
  (`TextTooLong`); the resolved href must also fit 1024 bytes.
- Span text: 8192 bytes per span (`TextTooLong`).
- Total doc text: 262144 bytes across all span text (`TextTooLong`).
- Tables: 256 rows per table and 64 cells per row (`TextTooLong`).
- Caps are checked in document order before output allocation; output arrays and
  text copies are allocated only after the counting pass succeeds.

## Conformance, fuzz, and perf gates (S10 freeze)

- **CI mandatory fixtures:** pinned `repro/mi_matrix/stdlib_html_*_xmod/`
  dirs (elements/table/tolerance/caps/flow) with locally authored README
  provenance; no external suite vendored.
- **Fuzz coverage:** `std_html` malformed/tolerant paths are exercised under
  `-fsafe` by the XML/RSS/EPUB fuzz drivers (`scripts/stdlib/p5m5_fuzz.sh
  xml|rss|epub`) and the pinned `stdlib_html_tolerance_xmod` /
  `stdlib_html_caps_xmod` fixtures.
- **Supplemental:** `repro/p5m5/html/README.md`. Perf is covered through
  `scripts/stdlib/p5m5_perf.sh flow|apps` (layout and app workloads).

## See also

- `std_html` — this module (`sf/src/std_html.zig`).
- [`flow.md`](flow.md) — `std_flow.Doc` layout, pagination, and offsets.
- [`xml.md`](xml.md) — shared `validateUtf8`/`decodeEntities` helpers.
- [`ui.md`](ui.md) — pager widget consuming `std_flow` lines/pages.
