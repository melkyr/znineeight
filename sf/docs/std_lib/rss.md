> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# RSS/Atom — `std_rss`

| | |
|---|---|
| **Modules** | `std_rss` |
| **Layers** | `L5` — streaming RSS 2.0/Atom feed parser into flat arena models |
| **Import (by path)** | `const std_rss = @import("std_rss");` |

## Module overview

`std_rss` is a pure, pull-driven feed parser built on `std_xml`,
`std_time.parseRfc1123HttpDate`/`parseRfc3339`, and `std_arena`. It has no
network, filesystem, UI, or layout code: callers supply feed bytes and receive
flat arena-owned `Feed`/`FeedItem` values. Supported roots are RSS 2.0 (local
name `rss`, matched prefix-invariantly) and Atom (local name `feed` in
`http://www.w3.org/2005/Atom`, prefix-invariantly); any other root is
`UnsupportedRoot`.

The parser is incremental and fixed-size except for the caller arena.
`init` makes one arena allocation for the fixed 512-entry item array
(24,576 bytes). Fields are materialized into the arena during `feed`;
`finish` seals `meta.items = items[0..count]` and sets `meta.format` by
explicit kind comparison (`1 -> rss2`, `2 -> atom`) with no allocation or
conversion pass. No XML tree is retained.

Error handling is one named set, `RssError`, and is sticky-terminal: the first
failure is stored and returned unchanged by later `feed`/`finish` calls
(consuming nothing); `feed` after a successful `finish` returns `Malformed`;
`finish` after success is idempotent unless an intervening invalid `feed`
occurred. Returned slices are arena-owned and valid until the caller resets
the arena.

**Description/markup boundary:** `std_rss` never strips tags or builds layout.
RSS `description` / channel metadata and Atom `summary` / `content` text are
XML-entity-decoded once and retained as decoded text/markup; Atom
`content type="xhtml"` is canonical re-serialized markup. Apps pass
`FeedItem.description` to `std_html.parse` and then `std_flow`. Retained
markup uses local names only (prefixes dropped), emits no `xmlns`/`xmlns:*`,
drops namespace-qualified attributes, keeps unprefixed attributes double-quoted
in source order, decodes entities once (re-escaping text/attribute values for
markup), preserves whitespace/nesting, and is semantically equivalent rather
than byte-identical (lossy namespace metadata normalization). Atom `content`
takes precedence over `summary` regardless of order.

## Quick start

```zig
const std = @import("std");
const std_html = @import("std_html");
const std_flow = @import("std_flow");
const std_rss = @import("std_rss");

pub fn main() !void {
    var backing: [131072]u8 = undefined;
    var arena = std.arena.init(backing[0..]);

    const feed = try std_rss.parse(&arena, "<rss version=\"2.0\"><channel><title>T</title><item><title>I</title><description>&lt;p&gt;Hi&lt;/p&gt;</description></item></channel></rss>");
    const doc = try std_html.parse(&arena, feed.items[0].description);
    const lines = try std_flow.layout(doc, 60, &arena);
    std.io.printInt(@intCast(i32, lines.len));
}
```

## API

### `FeedFormat`

**Purpose** — feed dialect tag.

**Signature** — `pub const FeedFormat = enum(u8) { rss2, atom };`

**Gotchas** — set by `finish` from the internal root kind (`rss` -> `rss2`,
Atom-namespace `feed` -> `atom`); never cast from the internal byte.

### `FeedItem`

**Purpose** — one feed item/entry in flat form.

**Signature** — `pub const FeedItem = struct { title: []const u8, link: []const u8, guid: []const u8, description: []const u8, published_raw: []const u8, published_unix: i64 };`

**Gotchas** — defaults are `""` for string fields, `""` for `published_raw`,
and `-1` for `published_unix`. RSS `guid` maps to `guid`; Atom `id` maps to
`guid`. RSS `pubDate` is parsed with RFC 1123 HTTP-date; Atom `updated` is
parsed with RFC 3339. The raw date text is always preserved; a malformed or
out-of-range date only makes `published_unix == -1` (not a feed error).

### `Feed`

**Purpose** — parsed feed metadata and sealed item slice.

**Signature** — `pub const Feed = struct { title: []const u8, link: []const u8, description: []const u8, format: FeedFormat, items: []const FeedItem };`

**Gotchas** — `items` aliases the parser's fixed 512-entry arena array; `finish`
seals it to `items[0..count]`. Atom feed `subtitle` maps to `description`.

### `RssError`

**Purpose** — module error set.

**Signature** — `pub const RssError = error{ OutOfMemory, Malformed, BadUtf8, TooManyItems, FieldTooLong, UnsupportedRoot };`

**Gotchas** — XML mapping: `BadUtf8` -> `BadUtf8`; `Malformed` and
`UnsupportedEncoding` -> `Malformed`; XML caps map into feed caps
(`NameTooLong`/`TextTooLong` -> `FieldTooLong`; `TooDeep`/`TooManyAttrs`/
`TooManyNs` -> `TooManyItems`). Truncated XML at `finish` -> `Malformed`;
empty/whitespace-only input with no root -> `UnsupportedRoot`.

### Public cap constants

**Signature** — `pub const MAX_ITEMS: usize = 512; pub const MAX_TITLE: u32 = 1024; pub const MAX_LINK: u32 = 1024; pub const MAX_DESC: u32 = 8192; pub const MAX_FIELD: u32 = 8192; pub const ATOM_NS: []const u8 = "http://www.w3.org/2005/Atom";`

**Gotchas** — item cap trips on the 513th item/entry start; field caps trip as
soon as the stored bytes exceed the limit and fail the whole feed (never skip
the field/item); title/link cap 1024 bytes, description/summary/guid/date
fields cap 8192 bytes. Caps are checked before arena allocation.

### `FeedParser`

**Purpose** — streaming parser state (fixed struct; exact fixed field set).

**Signature** — `pub const FeedParser = struct { arena: *std.arena.Arena, xml: std_xml.Parser, items: []FeedItem, count: u32, cur: FeedItem, meta: Feed, scratch: [8192]u8, slen: u32, state: u8, kind: u8, depth: u16, err: ?RssError, finished: bool };`

**Gotchas** — `items` is allocated once at `init` as a 512-entry arena slice;
`@sizeOf(FeedItem) == 48` on the 32-bit layout so the allocation is 24,576
bytes. Internal `state`/`depth` bytes are packed parser bookkeeping and not
part of the public contract.

### `init`

**Purpose** — initializes a parser and allocates its 512-item array.

**When to use** — when feeding bytes in multiple chunks or inspecting parser
state before sealing; `parse` is the one-shot wrapper.

**Signature** — `pub fn init(arena: *std.arena.Arena) RssError!FeedParser`

**Parameters**
- `arena` — backing arena; must stay alive while the returned `Feed` slices
  are used. Alignment padding (to the 8-byte layout alignment) is applied
  before the one 24,576-byte item allocation.

**Returns** — initialized `FeedParser` with defaults and no items.

**Errors** — `OutOfMemory` when the arena cannot hold the item array.

**Example**
```zig
var p = try std_rss.init(&arena);
```

**Gotchas** — one arena allocation for the item array; no XML tree allocation.

### `feed`

**Purpose** — incrementally consumes feed bytes and materializes metadata/items.

**When to use** — streaming network/HTTP chunks.

**Signature** — `pub fn feed(p: *FeedParser, bytes: []const u8) RssError!void`

**Parameters**
- `p` — parser returned by `init`.
- `bytes` — next XML chunk; may split tags, entities, text, and attribute
  values arbitrarily; an empty chunk is a no-op.

**Returns** — nothing; fields and completed items are materialized into the
arena during the call.

**Errors** — sticky stored error (same error returned again without consuming
input); `Malformed` when called after a successful `finish`; `OutOfMemory`;
`Malformed`; `BadUtf8`; `TooManyItems` (513th item/entry); `FieldTooLong`;
`UnsupportedRoot`.

**Example**
```zig
try std_rss.feed(&p, chunk);
```

**Gotchas** — malformed XML, bad UTF-8, unsupported encoding, caps, and an
unsupported root are terminal; do not call `feed` again expecting recovery.

### `finish`

**Purpose** — signals EOF, drains XML completion events, and seals the feed.

**When to use** — after the final chunk.

**Signature** — `pub fn finish(p: *FeedParser) RssError!Feed`

**Parameters**
- `p` — parser after its final `feed`.

**Returns** — sealed `Feed` with `format` set and `items = items[0..count]`.
No allocation occurs. Calling `finish` again after success is idempotent.

**Errors** — stored sticky error (same error again); `Malformed` for truncated
XML or `feed` after finish; `UnsupportedRoot` for empty/no-root input or an
unsupported root; XML cap mapping applies.

**Example**
```zig
const feed = try std_rss.finish(&p);
```

**Gotchas** — `finish` never allocates or performs a conversion pass; fields
were materialized during `feed`.

### `parse`

**Purpose** — one-shot feed parse.

**When to use** — when the whole feed is already in memory.

**Signature** — `pub fn parse(arena: *std.arena.Arena, bytes: []const u8) RssError!Feed`

**Parameters**
- `arena` — arena for the item array and all materialized field copies.
- `bytes` — complete RSS/Atom XML bytes.

**Returns** — same as `init` + `feed` + `finish`.

**Errors** — same `RssError` set as `init`/`feed`/`finish` (inherits sticky and
empty/truncated behavior).

**Example**
```zig
const feed = try std_rss.parse(&arena, xml_bytes);
```

**Gotchas** — arena slices remain valid until `arena.reset()`; apps copy
retained item data if they reuse the arena for later work.

## Field and link rules

- **RSS 2.0:** `rss/channel` supplies feed `title`/`link`/`description`;
  `rss/channel/item` supplies item `title`/`link`/`guid`/`description`/
  `pubDate`. `pubDate` parses with `std_time.parseRfc1123HttpDate`.
- **Atom:** `feed` supplies `title`/`link`/`subtitle` (description);
  `feed/entry` supplies `title`/`link`/`id` (guid)/`updated`/`summary`/
  `content`. `updated` parses with `std_time.parseRfc3339`.
- **Atom link selection:** attributes are unprefixed (`href`, `rel`, `type`).
  `rel` and media type comparisons are case-insensitive; missing/empty `rel`
  defaults to `alternate`. Selection priority is first `rel="alternate"` with
  `type="text/html"` (optionally with parameters), else first `alternate`,
  else first link with non-empty `href`. Equal-tier first wins. Any `href`
  longer than 1024 bytes fails the feed even if it would not be selected.
- **Defaults:** missing/empty fields use `""`; `published_unix == -1` when no
  valid date is present.
- **Comments/PIs** are skipped; DOCTYPE is skipped by `std_xml` (no custom or
  external entities).

## Limits and memory

- Items: 512 per feed (`TooManyItems` on the 513th item/entry start).
- Title/link: 1024 bytes stored (`FieldTooLong` at 1025). This covers RSS
  `<title>`/`<link>` text and Atom link `href`/title.
- Description/summary/guid/date fields: 8192 bytes stored (`FieldTooLong` at
  8193); canonical markup escaping counts toward the stored cap. An oversized
  field errors the whole feed, never skipped; a late Atom summary after
  `content` is still cap-checked even though it cannot replace `content`.
- Parser state is fixed (`xml.Parser` + 8 KiB capture scratch + fields); item
  storage is the single 24,576-byte init allocation. No XML tree is retained.
  Completed field copies reuse/overwrite their existing arena buffer when it
  fits (or extend the last allocation), and discarded Atom summaries are never
  copied; cap-check/error policy is unchanged (late summaries still fail the
  whole feed when oversized).
- Perf gate: 100-item parse <=60 ms via `std.time.highRes()/highResFreq()` and
  resident arena usage <=64 KiB for the fixture feed.

## Fixtures and provenance

Primary fixtures live under `repro/mi_matrix/stdlib_rss_*_xmod/` (pinned in
`scripts/stdlib/expected_dirs.txt`), all with locally authored README
provenance:

- `stdlib_rss_rss_xmod` — RSS 2.0 channel/item fields, escaped HTML and CDATA
  markup, defaults, self-closing item, comments/PIs, prefixed root, empty
  channel.
- `stdlib_rss_atom_xmod` — Atom feed/entry fields, link rel selection,
  summary/content precedence (including late/empty content), prefixed root,
  defaults, empty feed.
- `stdlib_rss_markup_xmod` — RSS escaped/nested markup and Atom xhtml
  canonical re-serialization (local names, xmlns/prefix/ns-attr dropping,
  attrs order/quotes, entities decoded once, whitespace/nesting) plus
  `std_html` rendering boundary.
- `stdlib_rss_dates_xmod` — RSS RFC 1123 and Atom RFC 3339 dates, raw
  preservation, malformed/out-of-range -> -1.
- `stdlib_rss_limits_xmod` — unsupported roots, empty/truncated/malformed/
  BadUtf8/encoding mapping, XML cap mapping, field caps, whole-feed failure,
  512/513 item caps, sticky/feed-after-finish/idempotent finish, parse
  inheritance, OOM, one-allocation init.
- `stdlib_rss_stream_xmod` — 1/2/3/7/64-byte chunk feeding, incremental
  materialization during feed, allocation-free finish seal, parser size,
  feed-after-finish.
- `stdlib_rss_perf_xmod` — 100-item parse <=60 ms and resident arena <=64 KiB.

## Conformance, fuzz, and perf gates (S10 freeze)

- **CI mandatory fixtures:** pinned `repro/mi_matrix/stdlib_rss_*_xmod/` dirs
  (rss/atom/markup/dates/limits/stream/perf) with locally authored README
  provenance; no external suite vendored.
- **Fuzz/perf entry points:** `scripts/stdlib/p5m5_fuzz.sh rss` (10000 seeds
  under `-fsafe`) and `scripts/stdlib/p5m5_perf.sh rss` (`rss_parse_ms`
  <= 60 ms; `rss_resident_bytes` <= 65536 bytes).
- **Supplemental:** `repro/p5m5/rss/README.md` and `repro/p5m5/fuzz/rss/`.

## See also

- [`xml.md`](xml.md) — resumable XML parser, entities, UTF-8/encoding rules.
- [`html.md`](html.md) — tolerant HTML/XHTML-to-`std_flow.Doc` boundary.
- [`flow.md`](flow.md) — layout/pagination for rendered descriptions.
- [`os_time.md`](os_time.md) — RFC 1123 / RFC 3339 date parser behavior.
