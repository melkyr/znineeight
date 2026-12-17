# P5M5 Wire-Up + UI Architecture Design

**Date:** 2026-12-17
**Status:** Approved design direction (approach 1: layered single plan, stdlib freeze before apps; revised after independent plan review)
**Specs:** `examples/P5M5.txt`, `examples/P5M5UI.txt`
**Plan:** `docs/superpowers/plans/2026-12-17-p5m5-wireup-plan.md`

## 1. Intent

Deliver the P5M5 enabler chain and P5M5UI interactive apps in one phased implementation: shared stdlib modules and their tests first, one seed freeze, then `z98dav`, `z98feed`, and `z98epub`.

Constraint envelope: P2/300, 64 MB, no threads, arena-first allocation, streaming where documents can grow, fixed bounds, `-fsafe` default.

## 2. Goals and non-goals

### Goals
- Reuse existing modules and extend only real gaps.
- Add pure, replayable protocol libraries: `std_xml`, `std_flow`, `std_html`, `std_dav`, `std_ws`, `std_rss`, `std_epub`.
- Extend `std_ui` with `progress`, `table`, `tree`, and `pager`.
- Build interactive apps: `z98dav` (CLI + dual-pane commander), `z98feed` (`--refresh` service + list/preview reader), `z98epub` (`--import` + library/reader).
- Add fixtures, app tiers, external conformance/fuzz hooks, docs, seed rotation, kit entries.

### Non-goals / deferred
- DAV auto-sync, LOCK/UNLOCK, PROPPATCH, `Depth: infinity`.
- XPath, DTD parsing, custom/external entities, XML DOM.
- WebSocket `permessage-deflate`, server app, MQTT-over-WS app.
- EPUB CSS cascade, inline images, annotations beyond bookmarks, proportional fonts.
- Feed full-text extraction (QR-to-phone substitute).
- `std_zstd` (already exists), CBOR, Opus, WebP.
- New Win32 surface; optional `CryptGenRandom` is not required.

## 3. Current-reality reuse decisions

| P5M5 item | Current tree | Decision |
| :--- | :--- | :--- |
| `std_b64` | `sf/src/std_base64.zig` arena `encode`/`decode`, canonical padding/invalid rejection, fixtures | **Reuse**; no `std_b64` duplicate. |
| `std_sha1` | SHA-1 in `sf/src/std_crypto.zig` (`Sha1`, `sha1Init/Update/Final`, fixture) | **Reuse**; no `std_sha1` duplicate. `std_ws` only handshake; add warning + grep/test check no TLS call sites. |
| `std_http` extensions | Arbitrary methods/headers, streaming request/response, continue, redirect replay, 1 MiB stream buffer (`STREAM_BUF_BYTES`) | **Extend**: Basic auth value, success predicate incl. 207, arbitrary-method redirect, 417 retry, 32 KB transport buffer; exact APIs below. |
| HTTP date parser | **Missing**; `std_time` has calendar/ISO formatting only | **Add** RFC 1123 HTTP-date and RFC 3339/ISO-8601 parsers in `std_time`; use for DAV/RSS/Atom. |
| `std_file64` audit | Win9x high-word `GetFileSize`/`SetFilePointer` and NT `Ex` paths already in `emit_support.zig`; seek64 fixture exists | **Audit/verify only**; source change requires STOP/operator approval. |
| `std_zip`/`std_deflate` | Existing, fixtures; `std_zip` requires whole archive slice | **Reuse** for EPUB import/extraction; runtime reader uses extracted chapter files. |
| `std_ui` | Contracts, layout, dirty diff, widgets, modal/input, token grid, scroll; keys limited to arrows/Home/End/Delete etc. | **Extend** with four widgets + shared key constants/replay mapping; keep existing behavior/backend. |
| App-common | `tls_http`, `cred`, `plain_http`, `mock_http`, `ui_gfx` (clipboard), `ui_replay`, `ui_settings`, `qr_bmp`, `app_boot`, `cli`, `std_resident` (`showQrWindow`/`pollQrWindow`, timer/spawn) | **Reuse**; no duplicates. |
| Existing apps | `z98print`, `z98up`, `z98zip`, etc. | Leave untouched. |

New modules: `sf/src/std_xml.zig`, `std_flow.zig`, `std_html.zig`, `std_dav.zig`, `std_ws.zig`, `std_rss.zig`, `std_epub.zig`.
New examples: `examples/z98/z98dav/`, `z98feed/`, `z98epub/`.

Preserve existing uncommitted P5/kit edits and untracked docs. P5M5 work must not stage/revert them; overlapping dirty files require Pre0 operator-resolution (baseline commit/clean worktree/patch-level staging).

## 4. Architecture and layering

```
apps        z98dav · z98feed · z98epub
              │ common UI/TLS/cred/mock/resident helpers
reader      std_ui (progress/table/tree/pager; key constants)
text        std_flow ← std_html ← std_xml
protocols   std_dav · std_ws · std_rss · std_epub
utility     std_http ext · std_time dates · std_base64 · std_crypto SHA-1 · std_zip · std_deflate
```

Rules:
1. Protocol modules never touch a socket; use injected `std_http.TransportFactory`/callbacks/bytes; replayable tests.
2. Apps never parse wire format; receive flat models/events and own policy/UI/persistence.
3. L5 modules imported by path; `sf/src/std.zig` unchanged.
4. Flat structs with explicit tags; no tagged-union payload stores, generics, threads.
5. `std_flow` owns shared reader/link model types; `std_html` depends on `std_flow` (no cycle).

## 5. Shared contracts

### 5.1 W0 HTTP additions and dates (`std_http`, `std_time`)
Existing APIs/fixtures remain compatible. Add:
- `pub fn basicAuthValue(arena: *std.arena.Arena, user: []const u8, password: []const u8) HttpError![]u8` → `"Basic "` + `std_base64.encode(arena, user + ":" + password)`.
- `pub fn isSuccessStatus(status: u16) bool` → true for 200–299 (includes 207).
- `pub fn httpRequestOver(arena, t:*HttpTransport, method, url, headers, body_len, content_type, accept, body:*RequestSource, sink:*ResponseSink, out_head:*Response) !void` for arbitrary methods/streaming body/response; empty-body helper uses a zero-length source.
- Extend/add redirect-capable arbitrary-method helper over `TransportFactory` + `ReplaySource`: follow 301/302/303/307/308 under `RedirectPolicy`; preserve method/body on 301/302/307/308, switch to GET/no body on 303; preserve 308 Range/resume semantics; cap hops; deny HTTPS downgrade/sensitive header leaks.
- `pub fn httpRequestBodyContinueRetryOver(arena, factory:*TransportFactory, method, url, headers, body_len, content_type, accept, timeout_ms:u32, wait:*const ContinueWait, body:*ReplaySource, policy:RedirectPolicy, sink:*ResponseSink, out_head:*Response) !void`: first attempt sends `Expect: 100-continue`; on 417 before body, reset replay source and resend once without `Expect`; otherwise return 417 to caller; enforce policy/timeouts.
- Replace the 1 MiB streaming response buffer with a fixed **32 KB** transport buffer; preserve existing streaming APIs/fixtures; STOP on unexpected existing movement.
- `std_time`: `pub fn parseRfc1123HttpDate(src: []const u8) ?i64` (Unix seconds UTC; DAV `getlastmodified`, RSS `pubDate`) and `pub fn parseRfc3339(src: []const u8) ?i64` (Atom/RSS updated timestamps); malformed/out-of-range returns null; no locale/timezone heap.

### 5.2 `std_xml`
Public contract:
- `Encoding = enum(u8){ utf8, latin1 }`
- `EventKind = enum(u8){ none, need_more, start_elem, end_elem, text, cdata, comment, pi, eof, malformed }`
- `Node = struct { kind:u8, local:[]const u8, prefix:[]const u8, ns:[]const u8, text:[]const u8, attr_count:u16, depth:u16, self_close:bool }`
- `Attr = struct { local:[]const u8, ns:[]const u8, value:[]const u8, resolved:bool }`
- `Parser`; `pub fn parserInit(encoding: Encoding) Parser`; `pub fn feed(p:*Parser, chunk:[]const u8, out:*Node) EventKind`; `pub fn finish(p:*Parser, out:*Node) EventKind`; `pub fn attrs(p:*const Parser) []const Attr`; `pub fn errorCode(p:*const Parser) XmlError`.
- Shared helpers for `std_html`: `pub fn decodeEntities(arena:*std_arena.Arena, src:[]const u8) XmlError![]u8`; `pub fn validateUtf8(src:[]const u8) bool`.

**Feed/drain contract:** `feed` processes at most one event. The parser retains the current caller chunk slice and cursor without copying the whole chunk; caller must keep it immutable/alive until `feed` returns `need_more` or `finish` returns `eof`/`malformed`. After an event, caller calls `feed(p, "", out)` to drain remaining retained bytes; when retained bytes are exhausted it returns `need_more`. Caller then supplies the next non-empty chunk to `feed`. `finish(p, out)` signals EOF and drains any pending event/carry; after `eof`, no further events. Partial tokens spanning chunks are copied into fixed parser carry/scratch; carry overflow maps to the token's limit error. `Node`/`Attr` slices are valid only until the next `feed`/`finish`/`attrs` call; raw text slices may alias caller chunk, entity/char-ref materializations alias internal scratch (`resolved=true`), and long raw text is emitted in bounded chunks (no re-scan).

Resumable states: `TEXT, TAG_OPEN, NAME, ATTR_NAME, ATTR_EQ, ATTR_VAL, COMMENT, CDATA, PI, DOCTYPE, ENTITY, CHARREF`. Progress is preserved across `need_more`; each byte consumed once.

Limits: depth 64 (`TooDeep`); attrs 64 (`TooManyAttrs`); name length 256 (`NameTooLong`); namespace URIs ≤1024 bytes (`NameTooLong`), declarations 8/scope + 32 scope depth (`TooManyNs`/`TooDeep`); attribute value/resolved text scratch 8 KB (`TextTooLong`); parser total fixed storage ≤16 KB (`@sizeOf(Parser) <= 16384` compile/test check) using fixed pools: namespace bindings as `u16` prefix/URI slots into 2 KB ns pool, 512-byte carry/token pool, 8 KB scratch/attr-value pool, fixed attrs/state. UTF-8 validation rejects overlong/surrogate/>U+10FFFF; encodings UTF-8/ISO-8859-1; BOM stripped; XML declaration encoding parsed, unsupported -> `UnsupportedEncoding`; output normalized UTF-8 (Latin-1 transcoded in bounded scratch windows).

Security: only predefined entities (`lt gt amp quot apos`) and valid numeric refs; skip DOCTYPE/internal subset without parsing declarations; never register custom entities or resolve external entities; skip comments/PIs (optional comment/PI event for diagnostics); DTD/XXE/billion-laughs impossible by construction.

Namespaces: resolve by URI, not prefix; unprefixed attributes never inherit default namespace; `xmlns=""` undeclares default; innermost wins; fixed 32×8 scope stack.

Attribute normalization: all attributes are CDATA; literal `#x20/#xD/#xA/#x9` → one space; character references materialize the character and are not normalized again; do not collapse runs/trim.

`Node.kind` is the `EventKind` byte for the returned event; `start_elem` exposes attrs; `errorCode(p)` returns typed cause after `malformed`.

### 5.3 `std_flow`
Owns shared reader/link model types (no import cycle):
- `Link = struct { href:[]const u8, ordinal:u16 }`
- `Style = enum(u8){ normal, strong, emph, code, link }`
- `Span = struct { text:[]const u8, style:Style, link_idx:u16 }`
- `BlockKind = enum(u8){ para, h1, h2, h3, h4, h5, h6, li, quote, pre, rule, image, pagebreak }`
- `Block = struct { kind:BlockKind, spans:[]const Span, indent:u8, ordinal:u16 }`
- `Doc = struct { blocks:[]const Block, links:[]const Link }`
- `Run = struct { text:[]const u8, style:Style, link_idx:u16 }`
- `Line = struct { runs:[]const Run, block:u32, first_of_block:bool }`
- `PageRange = struct { start_line:u32, end_line:u32, start_offset:u32, end_offset:u32 }`
- `pub fn layout(doc: Doc, width:u16, arena:*std_arena.Arena) FlowError![]Line`
- `pub fn paginate(lines:[]const Line, rows:u16, arena:*std_arena.Arena) FlowError![]PageRange`
- `pub fn offsetLine(lines:[]const Line, char_offset:u32) u32` and `pub fn lineOffset(lines:[]const Line, line_index:u32) u32`; offsets are Unicode code point offsets in the concatenated block text (UTF-8 decoded; continuation bytes count as part of one character). `layout` stores deterministic block/line mapping; helpers scan runs by codepoint.

Wrapping: width-aware word wrap (60/76/100 goldens), hanging list indents, quote indent, pre no-wrap, rule/image/pagebreak, headings h1–h6 (h1–h3 large/token accent, h4–h6 strong/heading token mapping documented), **no orphaned heading at page bottom** (paginate moves a heading plus its first following line to next page when possible). No re-layout on page turn. Token mapping in pager/UI: normal→`T_TEXT`, strong→`T_ATTENTION`, emph→`T_ACC3`, code→`T_TEXT`/`T_ALT`, link→`T_LINK` + `[n]`.

### 5.4 `std_html`
- Consumes `std_flow` types and `std_xml.decodeEntities`/`validateUtf8`; imports `std_flow` (no cycle; `Link` lives in `std_flow`).
- API: `pub fn parse(arena:*std_arena.Arena, src:[]const u8) HtmlError!std_flow.Doc`.
- HTML fragment tolerance (void tags, omitted closes) for RSS descriptions; XHTML/EPUB chapters via same subset.
- Elements: p/div/br block/break; h1–h6 heading; ul/ol/li indent/ordinal; blockquote; pre/code no-wrap/code; b/strong, i/em; a href numbered link into `Doc.links`; img alt placeholder; table linearized/fixed-column preformat; drop script/style/head; ignore CSS except `display:none`; MathML/SVG/ruby placeholder drop documented.
- Caps: max blocks 4096, inlines/span text 8 KB, links 256, link href 1024; explicit `HtmlError` (OutOfMemory/Malformed/TooManyBlocks/TooManyInlines/TooManyLinks/TextTooLong).

### 5.5 `std_ui` additions and keys
- Add `WidgetKind` variants `progress`, `table`, `tree`, `pager`; fixed models via existing `Widget.app`/`items`/flags; no backend primitive changes:
  - `ProgressModel { value:u32, total:u32, indeterminate:bool }`.
  - `TableColumn { title:[]const u8, width:u16, align:u8 }`; `TableModel { columns:[]const TableColumn, source:*const ItemSource, sort_col:i16, sort_desc:bool }`.
  - `TreeSource { ctx:*void, row_count_fn, render_row_fn, depth_fn, has_children_fn, expanded_fn, toggle_fn }`; `TreeModel { source:*const TreeSource, selected:u32 }`.
  - `PagerModel { lines:[]const std_flow.Line, top_line:u32, rows:u16, mode:u8, measure:u16, selected_run:u16 }`; pager owns view/selection state; `std_flow` owns layout/pagination and offset helpers; repagination on measure/resize is coordinated by app through pager with char-offset restore.
- Add shared key constants and replay mapping: `KEY_PGUP`, `KEY_PGDN`, `KEY_INSERT`, `KEY_F1`–`KEY_F10` (plus existing), and extend `examples/z98/common/ui_replay.zig`/`ui_gfx` normalization for them. Existing widgets/layout/focus/modal/dirty diff/scroll/`UiBackend` unchanged.
- Cross-app UI conventions implemented in app/common helpers: F1 keymap modal focus-trap, Ctrl+T all-cells-dirty theme cycle, row 38/39 status/hints, Esc hierarchy, inverted focus, inline attention errors, destructive modal count/warning, progress+rate+cancel.

### 5.6 `std_dav`
Pure protocol with injected `std_http.TransportFactory`:
- `DavError = error{ OutOfMemory, HttpFailed, BadResponse, RedirectDenied, TooManyEntries, EntryTooLarge, InvalidPath, Conflict }`.
- `Entry = struct { href:[]const u8, name:[]const u8, is_dir:bool, size:u64, modified:[]const u8, etag:[]const u8 }`; slices are valid only during `emit_fn` callback unless copied to caller arena by app.
- `EntrySink = struct { ctx:*void, emit_fn: fn(*void, *const Entry) DavError!void }`.
- `Client = struct { arena:*std.arena.Arena, factory:*std_http.TransportFactory, base_url:[]const u8, auth_value:[]const u8 }`; `clientInit(arena, factory, base_url, auth_value) Client`.
- Operations: `propfindDepth1(c, path, sink)`, `getToSink(c, path, headers, sink, out_head)`, `putFromSource(c, path, source, len, content_type, etag, out)`, `mkcol(c, path)`, `delete(c, path, if_match)`, `move(c, from, to, overwrite)`, `copy(c, from, to, overwrite)` (all return `DavError!void` or result per signature).
- Multistatus state machine over `std_xml`; entries streamed; propstat 404 retained; absent collection size 0; 207 success; absolute/encoded href normalization; percent-decode display name, re-encode request paths/Destination; collection trailing slash; redirect cap 5; ignore/deny HTTPS downgrade; ETag/If-Match/412 conflict; 401 returns auth-required error.
- Security boundary: `Entry.name`/display name is **not** a filesystem path; `href` is never written directly. App local-write boundary sanitizes basename via `std_path83.sanitizeFilename` (uppercase 8.3/truncation) and allocates unique destination via `std_path83.reserveUnique` when collisions occur. Fixtures cover `%20`, UTF-8 href, `../`, absolute URL, collisions, `Destination`/`Overwrite`, 401/412.
- Ownership: protocol module does not write files; app copies retained data and sanitizes before writes.

### 5.7 `std_ws`
Pure RFC 6455 client-side protocol with `std_base64`, `std_crypto` SHA-1 (header: `// SHA-1: WebSocket handshake only (RFC 6455 §4.1). Never use in TLS or signatures.`), `std_utf8`:
- `pub fn acceptValue(arena:*std_arena.Arena, key_b64:[]const u8) WsError![]u8`; `pub fn verifyAccept(key_b64:[]const u8, accept:[]const u8) bool`.
- `FrameHeader = struct { fin:bool, rsv:u8, opcode:u8, masked:bool, payload_len:u64 }`.
- `FrameSink = struct { ctx:*void, payload_fn: fn(*void, func, data:[]const u8) WsError!void, control_fn: fn(*void, opcode:u8, payload:[]const u8) WsError!void, end_frame_fn: fn(*void)*... }` (exact fixed callback set frozen in S7 tests; streaming payload, no full-message allocation).
- `pub fn encodeClientFrame(out:[]u8, opcode:u8, fin:bool, payload:[]const u8, mask:[4]u8, filled:*usize) WsError!void`; `pub fn maskPayload(payload:[]u8, mask:[4]u8) void` align-safe u32 stride; `WsParser`/`parseInit(client_side)/feed(p, bytes, sink)` with incremental header/frame/UTF-8 validation across chunks/fragment boundaries.
- Rules: client MASK required; verify FIN/RSV/opcode; lengths 0/126/127; control ≤125 and unfragmented; interleaved control allowed; ping→pong identical payload helper; close handshake; text UTF-8 validated incrementally across fragments; 1 MB message cap; reject RSV1/permessage-deflate; fresh caller-supplied mask per frame.
- Tests replay split headers/frames at every offset, wrong accept, malformed/control/UTF-8/cap, masking perf/memory; recorded Autobahn vectors + operator live hook.

### 5.8 `std_rss`
- Reuses `std_xml` + `std_time.parseRfc1123HttpDate`/`parseRfc3339`; flat arena results: `FeedFormat = enum(u8){ rss2, atom }`; `FeedItem { title, link, guid, description, published_raw:[]const u8, published_unix:i64 }`; `Feed { title, link, description, format, items:[]FeedItem }`.
- `FeedItem.description` retains decoded text/markup (escaped HTML or Atom xhtml); **rendering boundary:** `std_rss` does not build layout; `z98feed` passes description to `std_html`/`std_flow`. XHTML content is stored as markup string in description.
- RSS 2.0 `rss/channel/item`; Atom `feed/entry`, link rel selection (`alternate` first, else first href), id, updated, summary/content; caps: max 512 items, field 8 KB, link 1 KB, description 8 KB, titles 1 KB; malformed/limit -> `RssError`; no XML tree retained.
- Fixtures RSS/Atom/malformed/limits/dates/markup boundary; 100-item parse ≤60 ms budget.

### 5.9 `std_epub`
- Reuses `std_zip`/`std_deflate` for import-time entry extraction; flat arena types:
  - `EpubError = error{ OutOfMemory, BadArchive, MissingContainer, MissingOpf, UnsupportedVersion, BadManifest, BadSpine, TooManyEntries, ArchiveTooLarge, ChapterTooLarge, InvalidLink }`.
  - `EpubChapter { id:[]const u8, href:[]const u8, media_type:[]const u8 }`.
  - `EpubToc { title:[]const u8, href:[]const u8, chapter:u32, depth:u16 }`.
  - `EpubLink { chapter:u32, href:[]const u8, fragment:[]const u8 }`.
  - `EpubBook { title:[]const u8, author:[]const u8, chapters:[]const EpubChapter, spine_order:[]const u32, toc:[]const EpubToc }`.
- API: `open(arena, archive_bytes) EpubError!EpubBook`; `extractChapterRaw(arena, archive_bytes, book, spine_index) EpubError![]u8`; `parseChapterDoc(arena, chapter_bytes) !std_flow.Doc` (via `std_html`); `resolveLink(book, from_chapter, href) ?EpubLink`.
- Limits: `EPUB_ARCHIVE_MAX = 2 MiB` (whole archive during import/tests), `EPUB_CHAPTER_MAX = 1 MiB`, entry count ≤2048, entry name ≤256; reject absolute/`..`/drive/`\\` entry names and invalid href paths; spine order authoritative; EPUB3 `nav` first then EPUB2 NCX; metadata title/author; images placeholder; MathML/tables documented.
- **App runtime contract:** `z98epub --import` uses `std_epub` + `std_zip` during import to write metadata and extracted chapter XHTML files into the library directory; reader opens metadata + **one chapter file at a time ≤1 MB** (archive need not remain resident). `parseChapterDoc` wraps chapter XHTML into `std_flow.Doc`; progress/bookmarks are character offsets in concatenated spine text.
- Tests generated EPUB archives: spine vs manifest order, nav/NCX, links/fragments, traversal entries/links, malformed/missing OPF, caps, memory.

## 6. App contracts

All three interactive; CLI/service faces as below. Cross-app conventions from P5M5UI §6 implemented via shared app-common UI helpers; tests include F1 keymap/focus trap, Ctrl+T dirty-all, Esc hierarchy, empty/error states, destructive modals, long-task progress/cancel.

### 6.1 `z98dav`
- CLI: `z98dav ls|get|put|rm|mkdir|move ...`; flags `--url`, `--cred`, env creds per existing `cred.zig`; Base URL/remote path rules. TLS uses `common/tls_http` TOFU/pin policy; plain HTTP via `plain_http`; credentials stored through `cred.zig`, never printed/logged. Exit codes: 0 success, 1 local/transfer failure, 2 bad args/path, 3 auth/transport/HTTP status, 4 partial/rejected. Document exact usage/README.
- Commander: 100×40 dual-pane layout, keys/modals per P5M5UI §3; virtual queue; **execution model:** serialized queue (one active blocking transfer, remaining queued) to honor no-threads/blocking HTTP; cooperative cancel by returning error from `RequestSource`/`ResponseSink` callbacks and bounded timeouts at next callback; quit-with-active confirms and aborts safely. UI displays active/queued counts honestly; throughput from rolling window; failed transfers stay with reason/retry. Budget: remote listing ≤64 KB resident; transfer buffers 2×64 KB; app peak <1 MB for 1000-entry listing; measured.

### 6.2 `z98feed`
- Service/CLI: `--refresh` fetches feeds into local store; resident hourly task via `std_resident` timer/spawn spawning `--refresh` (process-per-run); reader opens store instantly, refreshes background. Store `feeds.ini` schema + per-feed cache CRC/rollback using existing `std_state`/ini conventions; global resident cache budget **≤512 KB** (active feed + compact summaries; global byte-budget eviction oldest-read/oldest entries, per-feed max 200); unread/mark-read persisted; secret redaction.
- Reader: 100×40 layout/keys per P5M5UI §4; QR article URL via `std_resident.showQrWindow`/`pollQrWindow` + `common/qr_bmp`; Ctrl+C URL via `common/ui_gfx` clipboard; preview via `std_html`/`std_flow`; measured preview ≤20 ms; cache ≤512 KB.

### 6.3 `z98epub`
- CLI: `--import <book.epub>`; library directory beside executable/state (document exact path/format in README; metadata+extracted chapters+progress/bookmarks CRC/rollback). Duplicate policy: replacing same content hash is no-op/update metadata; different content same title gets unique library ID; remove deletes library record+files; progress/bookmarks keyed by content hash/book ID.
- Library/reader UI per P5M5UI §5; TOC tree, bookmarks, search, measure `[`/`]` repaginate char offset, links 1..9, image placeholders; one chapter resident ≤1 MB; page turn ≤5 ms after layout; app peak <3 MB.

## 7. Testing, gates, docs

- **Stdlib fixtures:** new `repro/mi_matrix/stdlib_<module>_*_xmod` dirs; update `scripts/stdlib/expected_dirs.txt`; crosscheck refs where applicable. Add safe-mode runner `scripts/stdlib/run_fixtures_fast_safe.sh` (or equivalent) so new security fixtures run under both `-ffast` and `-fsafe`; `run_fixtures.sh` stays compatible.
- **Conformance:** vendor/curate deterministic selected W3C/xmltest/namespace cases and recorded WS frame/Autobahn replay vectors under fixtures (CI mandatory); add `scripts/stdlib/run_external_conformance.sh` operator hooks for full xmltest/Autobahn/litmus with explicit available/skipped reporting; no silent skip.
- **Fuzz/security:** malformed/randomized corpus task under `-fsafe` for XML/DAV/WS/RSS/EPUB; safe traps are detector; no crash/OOB; memory caps asserted.
- **Budgets:** measured gates: XML ≥3 MB/s, state ≤16 KB; flow 50 KB ≤200 KB and ≤60 ms; DAV 1000 entries ≤300 ms/listing ≤64 KB; WS masking ≥30 MB/s; RSS 100 items ≤60 ms; app peaks z98dav <1 MB listing, z98feed cache ≤512 KB, z98epub chapter ≤1 MB, all apps <3 MB, idle 0%.
- **App tiers:** recorded mock/replay tests, CLI/state/UI token-grid goldens, no live network in CI; no-CRT cross-build/import gate/Wine smoke per existing patterns.
- **Full gates:** stdlib existing 478 + new + crosscheck; compiler gates (`gate_lower_depth.sh` 8 pins, `gate_compiler_defects.sh`, `gate_warn_clean.sh`, `check_emit_support.sh`), corpus/frozen compare, `git diff --check`; no silent rebaseline.
- **Seed:** all stdlib S1–S9 frozen first; rotate one seed **v182** (`archive_seed.sh --update-changelog --win9x-zip`); verify script closure verdict (`hop1==hop2` or moving-point `hop2==hop3`, as script reports) and archive/zip md5s; document deliberate deviation from P5M5's “after W0+W1” (single stdlib freeze chosen for this plan). Apps must not edit stdlib post-freeze. Kit expands 17→20 apps deliberately and updates counts/labels v182.
- **Docs:** module `sf/docs/std_lib/*.md`; app READMEs/WIN98; `docs/sf/QUICK_REF.md`/kit docs at freeze/closeout. Preserve dirty baseline; Pre0 records overlap and operator resolution for files A7/kit would touch.

## 8. Budgets summary

| Component | Budget |
| :--- | ---: |
| XML parser fixed state + ns + scratch | ≤16 KB |
| HTTP transport streaming buffer | ≤32 KB |
| `std_flow` chapter ~50 KB | ≤200 KB, ≤60 ms layout/repaginate |
| DAV listing resident / transfer buffers | ≤64 KB / 2×64 KB |
| DAV 1000-entry listing | ≤300 ms, app peak <1 MB |
| WS frame/reassembly | ≤64 KB + streamed 1 MB cap; ≥30 MB/s mask |
| RSS 100 items | ≤60 ms; feed cache ≤512 KB |
| EPUB chapter / open book | ≤1 MB; archive max 2 MiB import; app peak <3 MB |
| EPUB page turn | ≤5 ms after layout |
| Idle | 0% |

## 9. Review focus / risk controls

1. Resume exactness at every split byte for XML/WS/DAV/EPUB; no re-scan O(n²); memory fixed.
2. Security: XXE/expansion/depth, traversal/href/EPUB paths, credential redaction, safe-mode fuzz.
3. Streaming/memory budgets measured, including HTTP 32 KB buffer and EPUB import/library split.
4. HTTP/date/namespace/attribute normalization edges; 207/417/redirect/re-encode.
5. Reader char-offset restore, pager selection, orphan headings, UI keys/F1/Ctrl+T; existing stdlib/app compatibility.
6. Dirty-file overlap resolved in Pre0 before implementation; no silent seed/fixture/gate rebaseline.

## 10. Approval and execution

Approach 1 selected: one plan, Phase S stdlib+tests first, seed freeze v182, Phase A apps + kit closeout. No stdlib edits after freeze without operator-authorized amendment. Plan review findings incorporated in this revision.
