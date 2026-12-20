> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# XML — `std_xml`

| | |
|---|---|
| **Modules** | `std_xml` |
| **Layers** | `L5` — resumable pull XML parser and shared entity/UTF-8 helpers |
| **Import (by path)** | `const std_xml = @import("std_xml");` |

## Module overview

`std_xml` is a resumable, allocation-free pull parser for XML 1.0 with
namespaces. It has no DOM and never allocates during parsing: all parser state
lives in a fixed-size `Parser` value (`@sizeOf(Parser) <= 16384` bytes) built
from fixed pools (2 KiB namespace string pool, 512-byte token/entity carry,
8 KiB name/attr-value/text scratch, 32x8 namespace scope stack, fixed element
and attribute arrays). Callers drive it with `feed()`/`finish()` and receive one
event at a time. `decodeEntities` is the one arena-allocation helper, shared
with `std_html`.

Ownership and lifetime: `parserInit()` returns a value the caller owns. `feed()`
retains the caller's chunk slice and cursor without copying the whole chunk;
the caller must keep that chunk immutable and alive until `feed()` returns
`need_more` or `finish()` returns `eof`/`malformed`. `Node` and `Attr` slices
returned with an event are valid only until the next `feed()`/`finish()`/
`attrs()` call; raw text/plain attribute values may alias the caller chunk,
while materialized values and resolved text live in parser scratch.
`decodeEntities()` returns an arena-owned slice.

Errors are one named set, `XmlError`; after the first malformed/protocol error
the parser is sticky-terminal: every later `feed()`/`finish()` returns
`malformed` immediately without consuming input, and `errorCode()` keeps
reporting the original cause. The parser itself never returns `EventKind.none`;
`none` is only the initial `out.kind` byte before the first call.

## Quick start

```zig
const std = @import("std");
const std_xml = @import("std_xml");

pub fn main() !void {
    var p = std_xml.parserInit(.utf8);
    var node: std_xml.Node = undefined;
    node.kind = 0;

    var src: []const u8 = "<r a='1'>hello</r>";
    var ev = std_xml.feed(&p, src, &node);
    while (true) {
        if (ev == .malformed) break;
        if (ev == .eof) break;
        if (ev == .need_more) {
            ev = std_xml.finish(&p, &node);
            continue;
        }
        if (ev == .text) std.io.write(node.text);
        ev = std_xml.feed(&p, "", &node);
    }
    if (ev == .malformed) {
        const e = std_xml.errorCode(&p);
        if (e == error.BadUtf8) std.io.write("bad utf8\n");
    }
}
```

## API

### `Encoding`

**Purpose** — selects the initial input encoding.

**Signature** — `pub const Encoding = enum(u8) { utf8, latin1 };`

**Gotchas** — accepted XML declaration encodings are exactly `UTF-8` and
`ISO-8859-1` (case-insensitive); `US-ASCII`, `UTF8`, `LATIN1` and all other
spellings are `UnsupportedEncoding`. A UTF-8 BOM is stripped and forces UTF-8;
UTF-16/UTF-32 BOMs are `UnsupportedEncoding`; a declaration conflicting with a
UTF-8 BOM is `Malformed`. A declaration overrides the initial encoding. Input
normalized to UTF-8 output (Latin-1 bytes `0x80..0xFF` become their UTF-8
encodings). XML declaration pseudo-attributes require whitespace separation,
and `version` must be `1.` followed by one or more ASCII digits (`1.0`, `1.1`,
`1.10`, ...); missing whitespace or malformed versions are `Malformed`.

### `EventKind`

**Purpose** — identifies the event returned by `feed()`/`finish()`.

**Signature** — `pub const EventKind = enum(u8) { none, need_more, start_elem, end_elem, text, cdata, comment, pi, eof, malformed };`

**Gotchas** — `feed()` never returns `none`; `need_more` means the retained
chunk is exhausted (supply the next non-empty chunk, or call `feed(p, "", out)`
again while draining). A self-closing element emits a single `start_elem` with
`self_close=true` and no matching `end_elem`. DOCTYPE produces no event;
comments and PIs are emitted as `comment`/`pi` events. `finish()` returns pending
events one at a time and then `eof`; after `eof` no further events occur.

### `Node`

**Purpose** — flat event payload; `Node.kind` is the returned `EventKind` byte.

**Signature** — `pub const Node = struct { kind: u8, local: []const u8, prefix: []const u8, ns: []const u8, text: []const u8, attr_count: u16, depth: u16, self_close: bool };`

**Gotchas** — `depth` is the element depth (root = 0). `start_elem` sets
`local`/`prefix`/`ns` and `attr_count`; `end_elem` sets the matched name/ns;
`text`/`cdata`/`comment`/`pi` use `text` (`pi` also sets `local` to the target).
Slices are valid only until the next parser call.

### `Attr`

**Purpose** — one non-namespace attribute of a `start_elem` event.

**Signature** — `pub const Attr = struct { local: []const u8, ns: []const u8, value: []const u8, resolved: bool };`

**Gotchas** — `xmlns`/`xmlns:prefix` declaration attributes are consumed into
the namespace stack and are not returned by `attrs()`. Unprefixed attributes
never inherit the default namespace (`ns == ""`). `resolved=true` when the value
was materialized into parser scratch (entity/character-reference present,
attribute whitespace normalization, Latin-1 transcoding, or token carry across
chunks); otherwise the value aliases the input chunk and `resolved=false`.

### `XmlError`

**Purpose** — module error set.

**Signature** — `pub const XmlError = error{ OutOfMemory, Malformed, BadUtf8, TooDeep, TooManyAttrs, NameTooLong, TooManyNs, TextTooLong, UnsupportedEncoding };`

**Gotchas** — syntax/namespace errors, unknown/missing entities, bad numeric
references, mismatched/unexpected end tags, unclosed constructs at EOF, bad XML
declaration/BOM mapping -> `Malformed`; invalid UTF-8 bytes (overlong, surrogate,
> U+10FFFF, truncated) -> `BadUtf8`; caps keep their distinct names.

### `parserInit`

**Purpose** — constructs a fresh parser.

**Signature** — `pub fn parserInit(encoding: Encoding) Parser`

**Returns** — a `Parser` value ready for `feed()`.

**Errors** — none.

**Gotchas** — no allocation; total fixed storage is checked `<= 16384` bytes.

### `feed`

**Purpose** — consumes from `chunk` and returns at most one event.

**Signature** — `pub fn feed(p: *Parser, chunk: []const u8, out: *Node) EventKind`

**Parameters**
- `p` — parser state.
- `chunk` — next caller input bytes (empty slice drains retained bytes).
- `out` — receives the event payload.

**Returns** — event kind: one of `start_elem`, `end_elem`, `text`, `cdata`,
`comment`, `pi`, `need_more`, `malformed`, or `eof`.

**Errors** — none as an error union; errors are reported as `malformed` events
with the cause available from `errorCode(p)` and are sticky-terminal.

**Gotchas** — the caller must keep `chunk` alive and unmodified until
`need_more`/`finish` terminal. Call `feed(p, "", out)` after each event to drain
retained bytes.

### `finish`

**Purpose** — signals EOF, drains pending events/carry, and validates closure.

**Signature** — `pub fn finish(p: *Parser, out: *Node) EventKind`

**Returns** — pending events one at a time, then `eof`; unclosed
element/comment/CDATA/PI/attribute/entity/tag at EOF returns `malformed` with
`Malformed` (truncated UTF-8 gives `BadUtf8`).

**Errors** — reported via `malformed` event + `errorCode()`.

**Gotchas** — call repeatedly until `eof`/`malformed`; after `eof` further calls
return `eof`; after `malformed` calls return `malformed`.

### `attrs`

**Purpose** — returns the attribute list for the most recent `start_elem`.

**Signature** — `pub fn attrs(p: *const Parser) []const Attr`

**Returns** — slice of `Attr` values, valid until the next parser call.

**Errors** — none.

### `errorCode`

**Purpose** — returns the sticky `XmlError` cause after `malformed`.

**Signature** — `pub fn errorCode(p: *const Parser) XmlError`

**Errors** — none (returns the last/initial cause).

### `decodeEntities`

**Purpose** — decodes XML predefined entities and numeric character references
in an already UTF-8 string.

**Signature** — `pub fn decodeEntities(arena: *std_arena.Arena, src: []const u8) XmlError![]u8`

**Parameters**
- `arena` — allocation source for the returned copy. A validation/count pass
  runs first; allocation is exactly the decoded output length (never more than
  `TEXT_CHUNK = 8192`), and `TextTooLong` is returned before any allocation.
- `src` — input text; literal bytes are validated as strict UTF-8.

**Returns** — arena slice with `lt gt amp quot apos` and valid numeric refs
decoded; literal bytes copied unchanged.

**Errors** — `BadUtf8` for invalid literal UTF-8; `Malformed` for unknown/missing
`;`, bad/zero/surrogate/control/> U+10FFFF/overflowing numeric refs;
`TextTooLong` when output exceeds 8192 bytes; `OutOfMemory` on arena exhaustion.

**Gotchas** — only the five XML predefined entities; HTML named entities belong
to `std_html`.

### `validateUtf8`

**Purpose** — strict RFC 3629 UTF-8 validation over the whole string.

**Signature** — `pub fn validateUtf8(src: []const u8) bool`

**Returns** — `true` for empty or strictly valid UTF-8; rejects overlong forms,
UTF-16 surrogates, code points above U+10FFFF, lone continuations, invalid lead
bytes, and truncated tails.

**Errors** — none.

## Limits

- Element depth 64: root depth 0; opening at depth 64 (`TooDeep`).
- Attributes 64 per element (`TooManyAttrs`), counting namespace declarations.
- QName length 256 bytes as scanned (`NameTooLong`).
- Namespace URI length 1024 bytes (`NameTooLong`); 8 declarations per scope
  (`TooManyNs`) and 32 namespace scopes (`TooDeep`) in a 2 KiB namespace pool.
- Raw text events each `<= 8192` bytes, split only at code point boundaries;
  consecutive text events concatenate. Attribute values, resolved text,
  comment/CDATA/PI content are limited by the 8 KiB scratch pool
  (`TextTooLong`).

## Security and namespaces

Only the predefined five entities and validated numeric references resolve.
DOCTYPE internal subsets are skipped without parsing declarations; external and
custom entities are never registered or resolved, so XXE and billion-laughs are
impossible by construction. Comments and PIs are emitted; DOCTYPE emits no
event.

Namespaces resolve by URI, not prefix: `xmlns`/`xmlns:prefix` are consumed into
the scope stack; the `xml` prefix is predefined to
`http://www.w3.org/XML/1998/namespace` (redeclaring it to a different URI is
`Malformed`); `xmlns=""` undeclares the default; innermost binding wins;
unprefixed attributes never inherit the default namespace.

Attribute values are CDATA: literal `#x20/#x9/#xA/#xD` each normalize to one
space (no collapse/trim), while character references materialize the referenced
character and are not normalized again.

## Conformance, fuzz, and perf gates (S10 freeze)

- **CI mandatory fixtures:** the pinned locally authored
  `repro/mi_matrix/stdlib_xml_*_xmod/` set (parser, carry-split, attrs, ns,
  security, encoding, limits, fuzz, perf) with README/PROVENANCE notes. No
  W3C/xmltest suite files are vendored.
- **Supplemental corpus:** `repro/p5m5/xml/README.md` (provenance) and
  `repro/p5m5/fuzz/xml/` (10000-seed deterministic driver + local seeds).
- **Commands:** `scripts/stdlib/p5m5_fuzz.sh xml` (10000 seeds under `-fsafe`);
  `scripts/stdlib/p5m5_perf.sh xml` (>= 3 MB/s throughput); operator external
  xmltest hook `scripts/stdlib/run_external_conformance.sh xmltest` with
  `Z98_XMLTEST_DIR` (missing corpus prints `SKIP xmltest: corpus not present`
  and exits 0; present failing exits 1; CI treats SKIP as report-only, the
  operator gate requires the corpus present and passing).

## See also

- `std_xml` — this module (`sf/src/std_xml.zig`).
- [`http.md`](http.md) — HTTP transport/DAV/RSS consumers.
