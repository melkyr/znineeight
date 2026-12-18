# EPUB — `std_epub`

| | |
|---|---|
| **Modules** | `std_epub` |
| **Layers** | `L5` — EPUB container/OPF/spine/TOC reader model |
| **Import (by path)** | `const std_epub = @import("std_epub");` |

## Module overview

`std_epub` parses an EPUB archive into a flat arena-owned `EpubBook` and
extracts one requested chapter at a time. It consumes `std_zip` (central
directory list and stored/deflate extraction), `std_xml` (container/OPF/nav/NCX
pull parsing), `std_html` + `std_flow` (chapter document parsing into a
layout-ready `Doc`), and `std_arena`. It performs no filesystem, network, UI, or
persistence work.

`open` reads only `META-INF/container.xml`, the package document, and the TOC
resource (EPUB3 nav or EPUB2 NCX). `extractChapterRaw` materializes exactly one
chapter from the archive (`<= 1 MiB`); `parseChapterDoc` wraps that XHTML into a
`std_flow.Doc` via `std_html.parse`, accepting either a full XHTML document or
a fragment. Empty title/author values are `""`; multiple creators are joined
with `", "`; cover metadata/image handling is out of scope for v1.

All book/chapter/TOC slices are arena-owned and valid until the caller resets
the arena. `EpubLink.href` aliases the target chapter's arena href;
`EpubLink.fragment` aliases the raw input `href` after `#` (no allocation).

## Quick start

```zig
const std = @import("std");
const std_epub = @import("std_epub");
const std_flow = @import("std_flow");

pub fn main() !void {
    var backing: [262144]u8 = undefined;
    var arena = std.arena.init(backing[0..]);

    const archive = &[_]u8{ /* .epub bytes <= 2 MiB */ };
    const book = try std_epub.open(&arena, archive);
    const raw = try std_epub.extractChapterRaw(&arena, archive, book, 0);
    const doc = try std_epub.parseChapterDoc(&arena, raw);
    const lines = try std_flow.layout(doc, 60, &arena);
    std.io.printInt(@intCast(i32, lines.len));
}
```

## API

### `EpubError`

**Purpose** — module error set.

**Signature** — `pub const EpubError = error{ OutOfMemory, BadArchive, MissingContainer, MissingOpf, UnsupportedVersion, BadManifest, BadSpine, TooManyEntries, ArchiveTooLarge, ChapterTooLarge, InvalidLink };`

**Gotchas** — ZIP structural/CRC/deflate corruption maps to `BadArchive`;
`std_zip` `TooLarge` maps to `ArchiveTooLarge` while extracting open-time
resources and `ChapterTooLarge` while extracting a chapter. Missing or
unparseable/rootfile-less `container.xml` -> `MissingContainer`; missing OPF
entry -> `MissingOpf`; malformed OPF/XML or duplicate manifest id/href errors ->
`BadManifest`; missing/unknown spine idref or bad extraction target ->
`BadSpine`; duplicate ZIP entries or invalid entry paths -> `BadArchive`;
entry count/name caps -> `TooManyEntries`. `resolveLink` returns `null` rather
than `InvalidLink`.

### `EpubChapter`

**Purpose** — one manifest item (document order).

**Signature** — `pub const EpubChapter = struct { id: []const u8, href: []const u8, media_type: []const u8 };`

**Gotchas** — `href` is the percent-decoded, normalized archive-root-relative
path resolved relative to the OPF directory (case-sensitive lookup). Manifest
entries are retained in manifest order even when absent from the spine or not
XHTML; `spine_order` holds manifest indices of linear spine items only
(`linear="no"` skipped).

### `EpubToc`

**Purpose** — one TOC entry.

**Signature** — `pub const EpubToc = struct { title: []const u8, href: []const u8, chapter: u32, depth: u16 };`

**Gotchas** — `depth` is 0 for top-level entries; entries nested deeper than
`EPUB_TOC_MAX_DEPTH` (8) are dropped. `chapter` is the position in
`book.spine_order`, or `NO_CHAPTER` (`0xFFFFFFFF`) when the target path does
not map to a linear spine chapter. `href` is the decoded normalized target path
with `#fragment` retained when present. EPUB3 nav (manifest `properties` token
`nav`, first `<nav epub:type="toc">`) wins over EPUB2 NCX (`navMap` navPoint
document order, `navLabel/text` titles, `content src` relative to the NCX
file); NCX is used only when no nav manifest item exists.

### `EpubLink`

**Purpose** — resolved internal link target.

**Signature** — `pub const EpubLink = struct { chapter: u32, href: []const u8, fragment: []const u8 };`

**Gotchas** — no `external` field; apps inspect the raw href for external
schemes. `chapter` is the spine position; `href` is the target chapter href;
`fragment` is the raw input slice after `#`.

### `EpubBook`

**Purpose** — parsed book metadata and arrays.

**Signature** — `pub const EpubBook = struct { title: []const u8, author: []const u8, chapters: []const EpubChapter, spine_order: []const u32, toc: []const EpubToc };`

**Gotchas** — all slices are arena-owned. `title` is the first non-empty
metadata title (trimmed); `author` joins non-empty creators with `", "`.

### Public constants

**Signature** — `pub const EPUB_ARCHIVE_MAX: usize = 2 * 1024 * 1024; pub const EPUB_CHAPTER_MAX: usize = 1024 * 1024; pub const EPUB_MAX_ENTRIES: usize = 2048; pub const EPUB_MAX_NAME: usize = 256; pub const EPUB_TOC_MAX_DEPTH: u16 = 8; pub const NO_CHAPTER: u32 = 0xFFFFFFFF;`

**Gotchas** — archive size, entry count/name, and duplicate/path checks run at
`open`; chapter size is enforced by `extractChapterRaw`. Caps are checked
before allocation.

### `open`

**Purpose** — parse container, OPF, metadata, manifest, spine, and TOC.

**Signature** — `pub fn open(arena: *std_arena.Arena, archive_bytes: []const u8) EpubError!EpubBook`

**Gotchas** — container selects the first rootfile whose media-type is
`application/oebps-package+xml` (multiple matches -> first); its `full-path` is
normalized relative to the archive container root. OPF `version` must be
`2.0` or `3.0` (else `UnsupportedVersion`). Manifest `href` is relative to the
OPF directory, percent-decoded, and case-sensitive; archive paths must be
relative with no leading `/`, no backslash, no drive, no `..` after decode,
collapsing `//` and allowing `./`. Duplicate manifest ids are `BadManifest`.
Spine `itemref` missing/unknown idref is `BadSpine`. ZIP entries are validated
with the same path rules; duplicate normalized entries are `BadArchive`.

### `extractChapterRaw`

**Purpose** — extract one chapter's decoded bytes into the caller arena.

**Signature** — `pub fn extractChapterRaw(arena: *std_arena.Arena, archive_bytes: []const u8, book: EpubBook, spine_index: u32) EpubError![]u8`

**Gotchas** — `spine_index` indexes `book.spine_order`, not the manifest.
Chapter media-type must be `application/xhtml+xml` (else `BadSpine`); size over
`EPUB_CHAPTER_MAX` returns `ChapterTooLarge` before allocation. Only the
selected chapter is materialized.

### `parseChapterDoc`

**Purpose** — parse chapter XHTML/fragment into a layout-ready `std_flow.Doc`.

**Signature** — `pub fn parseChapterDoc(arena: *std_arena.Arena, chapter_bytes: []const u8) HtmlError!std_flow.Doc`

**Gotchas** — wraps `std_html.parse`; `HtmlError` is `std_html.HtmlError`.
Full XHTML documents and fragments are accepted; images, tables, and
MathML/SVG/ruby follow `std_html` placeholder/table semantics; invalid UTF-8
maps to `Malformed`.

### `resolveLink`

**Purpose** — resolve an internal chapter href/fragment.

**Signature** — `pub fn resolveLink(book: EpubBook, from_chapter: u32, href: []const u8) ?EpubLink`

**Gotchas** — `from_chapter` indexes `book.spine_order`. Fragment-only hrefs
(`#frag`) resolve to the same chapter. Relative paths resolve against the
source chapter's directory, percent-decode, and honor `../` without escaping
the archive root. External schemes, protocol-relative hrefs, absolute/drive/
backslash/decoded traversal paths, malformed percent escapes, missing targets,
and targets outside the linear spine return `null`. No arena parameter means
`fragment` aliases the caller's raw `href` suffix and path percent-decoding is
used only for matching; callers detect external schemes from the raw href.

## Conformance, fuzz, and perf gates (S10 freeze)

- **CI mandatory fixtures:** pinned `repro/mi_matrix/stdlib_epub_*_xmod/` dirs
  (spine/toc/links/limits/chapter) with deterministic locally authored ZIP
  generation; no external suite vendored.
- **Fuzz/perf entry points:** `scripts/stdlib/p5m5_fuzz.sh epub` (10000 seeds
  under `-fsafe`: random bytes, PK prefix junk, and valid-archive mutations)
  and `scripts/stdlib/p5m5_perf.sh apps` (EPUB-shaped workload included in the
  apps peak < 3 MiB metric; A7 measures the built app).
- **Supplemental:** `repro/p5m5/epub/README.md` and `repro/p5m5/fuzz/epub/`.

## Fixtures

- `repro/mi_matrix/stdlib_epub_spine_xmod` — manifest/spine order, metadata,
  container first rootfile, deflate extraction, chapter doc placeholders.
- `repro/mi_matrix/stdlib_epub_toc_xmod` — EPUB3 nav depth/order/precedence and
  EPUB2 NCX fallback.
- `repro/mi_matrix/stdlib_epub_links_xmod` — `resolveLink` internal/external/
  invalid/fragment/traversal cases.
- `repro/mi_matrix/stdlib_epub_limits_xmod` — malformed/missing container/OPF,
  caps, duplicate/traversal entries, extraction error mapping, deterministic
  fuzz.
- `repro/mi_matrix/stdlib_epub_chapter_xmod` — full/fragment chapter docs,
  placeholders, invalid UTF-8, one-chapter memory.

All fixture archives are deterministically generated in-fixture by
`repro/mi_matrix/stdlib_epub_zipgen.zig` (locally authored; no vendored suite).
