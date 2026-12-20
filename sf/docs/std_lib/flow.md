> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Flow — `std_flow`

| | |
|---|---|
| **Modules** | `std_flow` |
| **Layers** | `L5` — reader layout, pagination, and Unicode codepoint offsets |
| **Import (by path)** | `const std_flow = @import("std_flow");` |

## Module overview

`std_flow` owns the shared reader/link model types (`Link`, `Doc`, `Style`,
`Span`, `BlockKind`, `Block`, `Run`, `Line`, `PageRange`) and turns a `Doc`
into deterministic wrapped lines and row-bounded page ranges. It consumes only
`std_arena`; it has no UI/app dependency, no global state, and never touches
the network or filesystem. `std_html` builds a `Doc`; `std_ui`/apps render the
resulting lines.

Layout output and all synthetic prefixes, ordinal strings, link markers,
indent spaces, rule dashes, and image placeholders are arena-owned and remain
valid until the caller resets that arena. Span text runs alias the original
`Doc` span text except for those arena-copied synthetic pieces. Layout is
deterministic for the same `Doc` and measure.

Position is always a Unicode codepoint offset in the rendered logical stream,
never a byte offset or page number. Re-layout, resize, measure change, and
pagination restore a saved offset with `offsetLine`/`lineOffset`; page turns
never re-layout.

## Quick start

```zig
const std = @import("std");
const std_flow = @import("std_flow");

pub fn main() !void {
    var backing: [65536]u8 = undefined;
    var arena = std.arena.init(backing[0..]);

    var spans = [_]std_flow.Span{
        std_flow.Span{ .text = "hello world", .style = .normal, .link_idx = std_flow.NO_LINK },
    };
    var blocks = [_]std_flow.Block{
        std_flow.Block{ .kind = .para, .spans = spans[0..], .indent = 0, .ordinal = 0 },
    };
    var empty_links = [_]std_flow.Link{};
    var doc = std_flow.Doc{ .blocks = blocks[0..], .links = empty_links[0..] };

    const lines = try std_flow.layout(doc, 60, &arena);
    const pages = try std_flow.paginate(lines, 24, &arena);
    const line = std_flow.offsetLine(lines, 6);
    const off = std_flow.lineOffset(lines, line);
    std.io.printInt(@intCast(i32, pages[0].end_offset - pages[0].start_offset));
    std.io.printInt(@intCast(i32, off));
}
```

## API

### `FlowError`

**Purpose** — module error set.

**Signature** — `pub const FlowError = error{ OutOfMemory, TooManyBlocks, TooManyLines, TextTooLong };`

**Gotchas** — `TooManyBlocks` for more than 4096 blocks; `TooManyLines` for more
than 16384 lines (layout and paginate); `TextTooLong` for total logical span
text over 262144 bytes; `OutOfMemory` when arena allocation fails. Caps are
checked before layout/pagination output allocation.

### `Link`

**Purpose** — one document link target and its base-1 marker number.

**Signature** — `pub const Link = struct { href: []const u8, ordinal: u16 };`

**Gotchas** — `ordinal` is used verbatim for `[n] ` when nonzero; zero falls
back to the link's document-order index + 1.

### `Style`

**Purpose** — inline style of a span/run.

**Signature** — `pub const Style = enum(u8) { normal, strong, emph, code, link };`

**Gotchas** — style precedence is owned by `std_html`; layout preserves span
styles in runs. UI token mapping (by line heading level / run style):
`normal -> T_TEXT`, `strong -> T_ATTENTION`, `emph -> T_ACC3`,
`code -> T_TEXT on T_ALT`, `link -> T_LINK` with the `[n]` marker.

### `Span`

**Purpose** — styled inline text inside a block.

**Signature** — `pub const Span = struct { text: []const u8, style: Style, link_idx: u16 };`

**Gotchas** — `link_idx == 0xFFFF` (`NO_LINK`) means no link; otherwise it is
an index into `Doc.links`. UTF-8 text is treated as codepoints for wrapping
and offsets.

### `BlockKind`

**Purpose** — block-level reader element.

**Signature** — `pub const BlockKind = enum(u8) { para, h1, h2, h3, h4, h5, h6, li, quote, pre, rule, image, pagebreak };`

**Gotchas** — `h1`–`h6` map to `Line.flags` bits 0–2 (1..6); `pagebreak` is a
zero-row page boundary; `rule` and `image` produce one rendered row.

### `Block`

**Purpose** — one layout block.

**Signature** — `pub const Block = struct { kind: BlockKind, spans: []const Span, indent: u8, ordinal: u16 };`

**Gotchas** — `indent` is measured in 2-space units. `li` with `ordinal == 0`
renders `* `; otherwise `"N. "`. Headings ignore indent; quote adds one unit;
list continuation adds one unit (hanging indent); nested list depth is numbered
via `indent`. Layout renders ordinals into runs (part of the offset domain).

### `Doc`

**Purpose** — owner-visible document passed to layout.

**Signature** — `pub const Doc = struct { blocks: []const Block, links: []const Link };`

**Gotchas** — slices remain borrowed; layout never mutates `Doc`.

### `Run`

**Purpose** — one styled rendered line segment.

**Signature** — `pub const Run = struct { text: []const u8, style: Style, link_idx: u16 };`

**Gotchas** — `link_idx == 0xFFFF` is absent. Span text runs alias `Doc` span
text; prefixes, markers, indents, rule dashes, and placeholders are arena
copies.

### `Line`

**Purpose** — one rendered line with deterministic block/flag metadata.

**Signature** — `pub const Line = struct { runs: []const Run, block: u32, flags: u8 };`

**Gotchas** — `flags` bits: bits 0–2 heading level (`0` none, `1..6` h1–h6);
bit 3 `first_of_block`; bit 4 `pre`; bit 5 `synthetic` blank paragraph
separator (one pager row, no offsets); bit 6 `pagebreak` (zero rendered rows);
bit 7 `FLAG_LOGICAL_WRAP_SPACE` (`0x80`, public reserved bit set when a collapsed
soft-wrap space belongs to this line's logical offset span).
Normal blocks collapse space/tab runs to one space, collapse tabs to spaces,
hard-break long words at measure, trim trailing spaces, and emit one empty
synthetic line between adjacent content blocks. `pre` keeps internal newlines
and tabs and does not wrap (pager clips overflow). `rule` is one line of `-`
repeated to the measure; `image` is `[image: <alt>]` or `[image]`.
Synthetic separators own no offsets and are never returned by `offsetLine`.
`pagebreak` lines carry bit 6; consecutive pagebreaks collapse and pagebreaks
at document start/end are ignored by layout.

### `PageRange`

**Purpose** — one page boundary and its offset span.

**Signature** — `pub const PageRange = struct { start_line: u32, end_line: u32, start_offset: u32, end_offset: u32 };`

**Gotchas** — `start_line` inclusive, `end_line` exclusive. `start_offset` /
`end_offset` are codepoint offsets (end exclusive) of the first/last
non-synthetic line on the page. An empty document yields one page
`[0,0)` with offsets `[0,0)`.

### Public flag/sentinel constants

**Signature** — `pub const NO_LINK: u16 = 0xFFFF; pub const MAX_BLOCKS: usize = 4096; pub const MAX_LINES: usize = 16384; pub const MAX_TEXT_BYTES: usize = 262144; pub const FLAG_HEADING_MASK: u8 = 0x07; pub const FLAG_FIRST: u8 = 0x08; pub const FLAG_PRE: u8 = 0x10; pub const FLAG_SYNTHETIC: u8 = 0x20; pub const FLAG_PAGEBREAK: u8 = 0x40; pub const FLAG_LOGICAL_WRAP_SPACE: u8 = 0x80;`

**Gotchas** — flag values are the binding `Line.flags` bit assignments; bit 7
is the public reserved `FLAG_LOGICAL_WRAP_SPACE` ownership marker used by the
offset helpers on soft-wrapped lines.

### `layout`

**Purpose** — wraps and lays out a `Doc` at a column measure.

**When to use** — once per chapter/measure; page turns only change the page
index, not the layout.

**Signature** — `pub fn layout(doc: Doc, width: u16, arena: *std_arena.Arena) FlowError![]Line`

**Parameters**
- `doc` — borrowed document blocks/links.
- `width` — measure in columns/codepoints (`0` is treated as `1` for wrapping);
  all codepoints count as one column in the fixed-pitch reader model.
- `arena` — allocation source for `[]Line`, all `[]Run` storage, and
  prefix/marker/placeholder/rule/indent copies.

**Returns** — arena-owned `[]Line`; empty `Doc` returns zero lines.

**Errors** — `TooManyBlocks`, `TextTooLong`, `TooManyLines` (checked before
output allocation), `OutOfMemory`.

**Gotchas** — link markers `[n] ` are inserted at the start of each link span
(document-order numbering across the whole `Doc`); marker text participates in
wrapping and offsets. Hanging list continuation lines use `indent + 1`;
quote adds one indent unit. S3.8 heading token mapping is
`h1 -> T_SELECT`, `h2 -> T_ACC3`, `h3 -> T_ACC4`, `h4/h5/h6 -> T_TEXT + strong`.
Output is deterministic for the same `Doc` + measure.

**Example**
```zig
const lines = try std_flow.layout(doc, 76, &arena);
```

### `paginate`

**Purpose** — splits laid-out lines into row-bounded pages.

**Signature** — `pub fn paginate(lines: []const Line, rows: u16, arena: *std_arena.Arena) FlowError![]PageRange`

**Parameters**
- `lines` — output of `layout` (or any compatible `Line` slice).
- `rows` — pager row capacity; `0` is treated as `1`.
- `arena` — allocation source for the returned `[]PageRange`.

**Returns** — arena-owned `[]PageRange`. Empty document returns one
`[0,0)` page with `[0,0)` offsets.

**Errors** — `TooManyLines` when `lines.len > 16384` (checked before
allocation), `OutOfMemory`.

**Gotchas** — each non-pagebreak line (including a synthetic separator)
consumes one row. A pagebreak line closes the page before it
(`end_line = pagebreak index`) and the next page starts at `index + 1`;
consecutive pagebreaks collapse; pagebreaks at document start/end are ignored.
Orphan-heading rule: a heading line must not be the last line of a page unless
it is the last line of the document; if it would end a page with no following
line, the heading moves to the next page. Multi-line headings stay together and
require at least one following body line on the same page when one exists.

**Example**
```zig
const pages = try std_flow.paginate(lines, 24, &arena);
```

### `offsetLine`

**Purpose** — maps a codepoint offset in the rendered logical stream to a line
index.

**Signature** — `pub fn offsetLine(lines: []const Line, char_offset: u32) u32`

**Parameters**
- `lines` — laid-out lines.
- `char_offset` — Unicode codepoint offset (not bytes, not page).

**Returns** — line index containing the offset. Synthetic lines are never
returned; an offset at a block boundary newline belongs to the preceding
block's last line (including an empty line's own terminating newline). An
offset at or past stream end returns the last content line. Empty `lines`
returns `0`. Pure and total (no allocation/errors).

**Gotchas** — offsets are over the rendered logical stream: per block
rendered prefix + span texts with link markers + image placeholder + exactly
one trailing `\n` (pre keeps internal newlines). Blank synthetic separators own
no offsets. Multi-byte UTF-8 counts as one codepoint.

**Example**
```zig
const line = std_flow.offsetLine(lines, saved_offset);
```

### `lineOffset`

**Purpose** — returns the codepoint offset at the start of a line index.

**Signature** — `pub fn lineOffset(lines: []const Line, line_index: u32) u32`

**Parameters**
- `lines` — laid-out lines.
- `line_index` — zero-based line index.

**Returns** — codepoint offset of the line start. For a synthetic line this is
the start offset of the next non-synthetic line (stream end if none). An
out-of-range index clamps to the total stream length. Pure and total.

**Gotchas** — a line's owned range includes its trailing block `\n` (and pre
internal newline on non-final pre lines); offsets at a block boundary newline
are owned by the preceding block. Soft-wrapped whitespace remains in the
logical offset stream.

**Example**
```zig
const off = std_flow.lineOffset(lines, target_line);
```

## Limits

- Blocks: 4096 (`TooManyBlocks` at 4097, checked before allocation).
- Lines: 16384 (`TooManyLines` at 16385 for both layout and paginate, checked
  before allocation).
- Total logical text: 262144 bytes (`TextTooLong` at 262145 span-text bytes,
  checked before allocation).
- 50 KB chapter layout/repaginate budget: <= 60 ms and <= 200 KB resident arena
  high-water (pinned by `stdlib_flow_perf_xmod` and `stdlib_flow_limits_xmod`).

## Offsets, wrapping, and pagination

- Normal blocks collapse space/tab runs to one space, map tab to space,
  hard-break long words at measure, trim trailing spaces, and insert one empty
  synthetic line between adjacent content blocks. Synthetic lines consume one
  pager row and no offsets.
- Pre blocks never collapse or wrap; internal newlines create layout lines and
  count as codepoint offsets.
- Full-width rule/image/placeholder/synthetic text is arena-copied; ordinary
  span text aliases the input `Doc` (valid until the layout arena resets).
- Offset stability across resize/measure/page relies on codepoint offsets in
  the rendered logical stream and deterministic line metadata; the pager
  restores a saved offset with `offsetLine` after re-layout or pagination.

## Conformance, fuzz, and perf gates (S10 freeze)

- **CI mandatory fixtures:** pinned `repro/mi_matrix/stdlib_flow_*_xmod/` dirs
  (wrap/offset/paginate/limits/perf) with locally authored README provenance;
  no external suite vendored.
- **Perf entry point:** `scripts/stdlib/p5m5_perf.sh flow` reports
  `flow_layout_ms` (<= 60 ms) and `flow_resident_bytes` (<= 204800 bytes)
  via `std.time.highRes()/highResFreq()` and arena+GPA high-water.
- **Supplemental:** `repro/p5m5/flow/README.md` and
  `repro/p5m5/perf/flow/`. Malformed input coverage flows through the
  XML/HTML/RSS/EPUB `-fsafe` fuzz modules; external suites do not apply.

## See also

- `std_flow` — this module (`sf/src/std_flow.zig`).
- [`html.md`](html.md) — builds `std_flow.Doc` from the HTML/XHTML subset.
- [`ui.md`](ui.md) — pager widget consumes `std_flow.Line`/`PageRange` and
  offset helpers.
- [`text.md`](text.md) — `std_utf8` codepoint helpers used at UI boundaries.
