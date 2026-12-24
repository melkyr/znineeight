# P5M5 Wire-Up + UI Implementation Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: all P5M5 wire-up/UI and PE1/FPE/A-series follow-up tasks completed and reviewed; seed v183 frozen; no open work remains.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the P5M5 enabler chain and P5M5UI apps in one staged effort: shared stdlib modules and tests first, one seed freeze, then `z98dav`, `z98feed`, and `z98epub`.

**Architecture:** One plan with **Phase P** (Pre0), **Phase S** (stdlib + tests + seed v182 freeze), and **Phase A** (apps + kit closeout). Reuse existing `std_base64`, `std_crypto` SHA-1, `std_http`, `std_zip`/`std_deflate`, Win9x seek64, `std_ui`, and app-common helpers. Add missing `std_xml`, `std_flow`, `std_html`, `std_dav`, `std_ws`, `std_rss`, `std_epub`, `std_time` date parsers, and four `std_ui` widgets. Protocols are pure/replayable; apps own policy/UI/persistence.

**Tech Stack:** Z98 (`sf/src/std_*.zig`, `-fsafe` default, C89 emitter), stdlib fixtures (`repro/mi_matrix/stdlib_*_xmod`), app tiers `examples/z98/*/tests/`, recorded mock HTTP/replay, no-CRT Win9x cross-build/import gates.

**Spec:** `docs/superpowers/specs/2026-12-17-p5m5-wireup-design.md` (reads `examples/P5M5.txt`, `examples/P5M5UI.txt`)

## Global Constraints

- P2/300: 64 MB, no threads, arena-first, streaming, fixed caps, `-fsafe` default; flat tagged structs only; no generics/tagged-union payload stores.
- Reuse existing modules; no duplicate `std_b64`/`std_sha1`; L5 modules imported by path; no new Win32 surface (`CryptGenRandom` not required).
- Keep existing `std_http`/stdlib APIs and fixtures compatible; `std_file64` audit verify-only unless STOP/operator approval.
- XML: no DTD declarations/custom/external entities; URI namespaces; unprefixed attrs no namespace; CDATA normalization; exact `feed`/carry/limits contract from spec §5.2.
- DAV: injected transport; streaming; 207 success; display name vs href vs local 8.3 filename separate; sanitize local writes via `std_path83.sanitizeFilename`/`reserveUnique`; request paths/Destination percent-encoded/re-encoded; credentials never logged; redirect cap 5.
- WS: verify accept; client MASK; control/RSV/fragment/UTF-8 rules; 1 MB cap; reject permessage-deflate; align-safe u32 mask stride.
- Reader: Unicode codepoint offset in concatenated text, never page number; no re-layout on turn; chapter/library budgets.
- Preserve existing uncommitted P5/kit edits and untracked docs. Pre0 records exact overlap and requires operator resolution (baseline commit, clean worktree, or patch-level staging) before any overlapping file is edited/staged.
- Use `fastedit` after immediate read for source edits (`docs/sf/AGENTS.md` X.7). Every task: RED test first where applicable, run checks, `git diff --check`, stage only task files, commit task files.
- No silent gate/fixture/seed rebaseline. Unexpected movers, pins, shapes, fixture counts, or post-freeze stdlib edits = **STOP-present**.

## Review Focus

1. Split-delimiter/carry inputs at every byte for XML tokens, WS headers/frames, DAV multistatus, EPUB entries; no O(n²) rescan.
2. Malicious inputs: XXE/expansion/depth, bad UTF-8/overlong/surrogate, DAV `../` href, EPUB path traversal, wrong WS accept/RSV/fragment/control, malformed feed; `-fsafe` fuzz.
3. Streaming/memory budgets: HTTP 32 KB buffer, XML ≤16 KB, DAV listing ≤64 KB, WS ≤64 KB + 1 MB streamed cap, feed cache ≤512 KB, EPUB runtime one chapter ≤1 MB (import cap 2 MiB), app peaks.
4. HTTP/date/namespace/normalization edges: 207, propstat 404, 417 retry, redirects/303 method switch, absolute/encoded href, literal tab vs `&#x9;`, prefix vs URI.
5. Reader/UI: char-offset restore resize/measure/page/bookmark/TOC; pager selection/orphan headings; shared key constants/F1 focus trap/Ctrl+T dirty-all; existing stdlib/app compatibility.
6. Dirty-file overlap resolved in Pre0; one seed freeze before app work.

---

## Phase P — Preflight

### Task Pre0: Preflight baseline and delta lock

**Files:**
- Create: `.superpowers/sdd/2026-12-17-p5m5-wireup/I0-report.md` (report/ledger only; no product edits)
- Read: `examples/P5M5.txt`, `examples/P5M5UI.txt`, spec, current stdlib/UI/app-common/kit files.

**Interfaces:**
- Consumes: baseline HEAD `99a24f5b` (branch `zig1_start`), working-tree dirty inventory.
- Produces: I0 report with verified reuse/delta table, exact dirty-hunk overlap map for every future touched file (especially `prepare_p5_all_kit.sh`, `lin_bin/README.md`, `lin_bin/cookbook.md`, `docs/sf/QUICK_REF.md`), external suite availability, fixture/gate baseline, and STOP list.

- [ ] **Step 1:** Record HEAD, `git status --short`, untracked plan docs, and all uncommitted P5/client/kit edits; do not modify/revert them.
- [ ] **Step 2:** Verify reuse facts: `std_base64`, `std_crypto` SHA-1 usages, `std_http` APIs and 1 MiB `STREAM_BUF_BYTES`, missing HTTP/RFC1123/RFC3339 date parser, `std_zip`/`std_deflate` whole-archive limits, seek64 paths, `std_ui` keys/widgets/limits, `std_resident` QR/timer/spawn, `ui_gfx` clipboard, `ui_replay` key map, `std_zstd` present, stale `sf/docs/std_lib/http.md` claims.
- [ ] **Step 3:** Resolve dirty overlap explicitly: for every file future tasks edit/stage, record existing hunks and choose an operator-approved method (separate baseline commit, clean worktree/branch, or patch-level staging). If no resolution, STOP before S1. Also record exact new module signatures, fixture dirs, gate commands, external suite env vars, and safety STOP conditions.
- [ ] **Step 4:** Write I0 report; no source changes; no commit unless report/ledger convention requires.

---

## Phase S — Stdlib + tests (freeze before app work)

### Task S1: W0 HTTP gaps, date parsers, safe runner, file64 audit

**Files:**
- Modify: `sf/src/std_http.zig`, `sf/src/std_time.zig`
- Create: `scripts/stdlib/run_fixtures_fast_safe.sh` (or equivalent safe-mode wrapper preserving `run_fixtures.sh`); fixtures `repro/mi_matrix/stdlib_http_*_xmod/`, `stdlib_time_date_*_xmod/`; update `scripts/stdlib/expected_dirs.txt`, `sf/docs/std_lib/http.md` (stale docs too), `time.md` if present.
- Audit only: `sf/src/std_file.zig`, `sf/src/std_file_pal.zig`, `sf/src/emit_support.zig` seek64 code.

**Interfaces:**
- Consumes: existing `std_http` streaming/transport/redirect/replay/continue APIs; `std_base64`; `std_time` calendar/ISO helpers.
- Produces: `basicAuthValue(arena,user,password) HttpError![]u8`; `isSuccessStatus(status:u16) bool`; `httpRequestOver(... method/headers/body/sink ...)`; arbitrary-method redirect-capable helper over factory + `ReplaySource` (301/302/303/307/308, preserve method/body except 303→GET/no body, 308 Range resume, redirect cap/downgrade denial); `httpRequestBodyContinueRetryOver(... timeout_ms, wait, ReplaySource, policy, sink, out_head)` with 417 retry-once/no-Expect; fixed 32 KB transport streaming buffer replacing 1 MiB; `parseRfc1123HttpDate(src) ?i64` and `parseRfc3339(src) ?i64` in `std_time`.

- [ ] **Step 1:** Add safe-mode runner/wrapper; verify it runs selected fixtures in both `-ffast` and `-fsafe` without breaking existing `run_fixtures.sh`.
- [ ] **Step 2:** Write RED fixtures for Basic auth exact value/redaction, 207 success, arbitrary methods/streaming buffer ≤32 KB, redirect/303/hop/downgrade/sensitive-header policy, 417 retry no-Expect/no duplicate body, RFC1123 DAV/RSS dates + RFC3339 Atom/ISO dates and malformed bounds.
- [ ] **Step 3:** Implement helpers/date parsers; refactor `std_http` streaming buffer to fixed 32 KB while preserving existing APIs/fixtures; keep existing redirect/resume behavior compatible.
- [ ] **Step 4:** Audit file64 paths and record evidence; no code change unless confirmed defect (STOP-present).
- [ ] **Step 5:** Run new + existing HTTP/time fixtures fast/safe, safe runner, applicable crosscheck/gates, `git diff --check`.
- [ ] **Step 6:** Commit: `feat(http): add auth, status, redirect/417 helpers and date parsers`.

### Task S2: `std_xml` resumable pull parser

**Files:**
- Create: `sf/src/std_xml.zig`; fixtures `repro/mi_matrix/stdlib_xml_*_xmod/` (carry, security, ns, attrs, limits, encoding, selected W3C/xmltest/namespace cases); docs `sf/docs/std_lib/xml.md`; update `scripts/stdlib/expected_dirs.txt`, `sf/docs/std_lib/http.md`? no.

**Interfaces:**
- Consumes: `std_arena` only (plus no higher layers); spec §5.2 exact contract.
- Produces: `Encoding`, `EventKind`, flat `Node`/`Attr`, `Parser`, `parserInit`, `feed`, `finish`, `attrs`, `errorCode`, `decodeEntities`, `validateUtf8`; fixed storage `@sizeOf(Parser) <= 16384` with exact pools/caps from spec §5.2.

- [ ] **Step 1:** Write RED fixtures for exact feed/drain/finish contract: one event per call, retained chunk lifetime, empty-chunk drain, `need_more` on exhaustion, `finish` EOF/malformed; carry splits at every offset for every multi-byte delimiter/token; `Node`/`Attr` lifetime; attrs list.
- [ ] **Step 2:** Implement state machine, fixed pools/stack, carry/scratch, UTF-8/Latin-1 transcoding/BOM/XML decl, limits/errors; ensure no full-chunk copy and monotonic scan progress. Implement shared entity/UTF8 helpers.
- [ ] **Step 3:** Add security/namespace/normalization/limit fixtures: XXE/billion-laughs/depth; URI prefix invariance; unprefixed attr; literal tab vs `&#x9;`; overlong/surrogate/out-of-range; selected W3C/xmltest/namespace cases (record provenance/PROVENANCE.md); `@sizeOf(Parser)` and memory/throughput ≥3 MB/s tests.
- [ ] **Step 4:** Add malformed/randomized fuzz fixture run under `-fsafe`; run all new/existing stdlib fixtures fast/safe, warning-clean, gates; commit: `feat(std): add resumable std_xml pull parser`.

### Task S3: `std_flow` layout and pagination

**Files:**
- Create: `sf/src/std_flow.zig`; fixtures `stdlib_flow_*_xmod/`; docs `sf/docs/std_lib/flow.md`; update expected_dirs.

**Interfaces:**
- Consumes: `std_arena`; spec §5.3 types. `std_flow` owns `Link`, `Doc`, `Style`, `Span`, `BlockKind` (h1–h6), `Block`, `Run`, `Line`, `PageRange`.
- Produces: `layout(doc,width,arena) FlowError![]Line`; `paginate(lines,rows,arena) FlowError![]PageRange`; `offsetLine(lines,char_offset) u32` and `lineOffset(lines,line_index) u32` using Unicode codepoint offsets; orphan-heading rule.

- [ ] **Step 1:** Write RED fixtures for 60/76/100 wrapping, hanging lists, quote, pre no-wrap, rules/images/pagebreaks, h1–h6 mapping, codepoint offset mapping (UTF-8 multi-byte), offset restore on resize/measure/page, pagination boundaries and orphan-heading movement.
- [ ] **Step 2:** Implement layout/pagination/offset helpers and deterministic line metadata; no UI/app dependency.
- [ ] **Step 3:** Add perf/budget fixture: 50 KB chapter layout/repaginate ≤60 ms and memory ≤200 KB; run fast/safe + warning-clean; commit: `feat(std): add std_flow reader layout`.

### Task S4: `std_html` subset parser

**Files:**
- Create: `sf/src/std_html.zig`; fixtures `stdlib_html_*_xmod/`; docs `sf/docs/std_lib/html.md`; update expected_dirs.

**Interfaces:**
- Consumes: `std_flow` types + `std_xml.decodeEntities`/`validateUtf8`; `std_arena`.
- Produces: `parse(arena,src) HtmlError!std_flow.Doc`; spec §5.4 element policy; caps blocks 4096, spans/text 8 KB, links 256, href 1024; MathML/SVG/ruby/table documented behavior.

- [ ] **Step 1:** Write RED fixtures for nesting, p/div/br, h1–h6, lists/ordinals, blockquote, pre/code, inline styles, links numbered, img alt, table linearization, script/style/head dropped, display:none, entities/UTF-8, malformed fragments, MathML/SVG/ruby placeholders, caps.
- [ ] **Step 2:** Implement subset parser into `std_flow.Doc`; enforce caps; deterministic arena-only output.
- [ ] **Step 3:** Run HTML/flow integration + fast/safe + warning-clean; commit: `feat(std): add std_html reader subset`.

### Task S5: `std_ui` widgets and key constants

**Files:**
- Modify: `sf/src/std_ui.zig`; create new fixtures `repro/mi_matrix/stdlib_ui_progress_xmod/`, `stdlib_ui_table_xmod/`, `stdlib_ui_tree_xmod/`, `stdlib_ui_pager_xmod/` (do not alter existing `stdlib_ui_xmod` entry); update expected_dirs, `sf/docs/std_lib/ui.md`; modify `examples/z98/common/ui_replay.zig`/`ui_gfx.zig` for shared key mapping.
- Fixtures/tests include cross-app conventions: F1 keymap focus trap, Ctrl+T dirty-all, Esc hierarchy, inline attention errors, destructive modal count/warning, long-task progress/cancel.

**Interfaces:**
- Consumes: existing `Widget`, `WidgetState`, `ItemSource`, `UiBackend`, layout/dirty diff/input; `std_flow` for pager.
- Produces: new `WidgetKind`s `progress/table/tree/pager`; fixed `ProgressModel`, `TableColumn`, `TableModel`, `TreeSource`/`TreeModel`, `PagerModel` (with `selected_run`); shared `KEY_PGUP/KEY_PGDN/KEY_INSERT/KEY_F1..F10` + replay mapping; pager owns view/selection, `std_flow` owns layout/offset.

- [ ] **Step 1:** Add RED token-grid/event-replay fixtures for four widgets, selection/offset restore, pager page boundaries/orphan heading, table sort/headers, tree expand/collapse, progress determinate/indeterminate, key constants/mapping, F1/Ctrl+T conventions.
- [ ] **Step 2:** Implement models/render/input and key mapping; keep existing widgets/limits/backend/old fixture unchanged.
- [ ] **Step 3:** Run old + new UI fixtures fast/safe; warning-clean; commit: `feat(ui): add progress, table, tree, pager and key constants`.

### Task S6: `std_dav` protocol library

**Files:**
- Create: `sf/src/std_dav.zig`; fixtures `stdlib_dav_*_xmod/`; docs `sf/docs/std_lib/dav.md`; update expected_dirs.

**Interfaces:**
- Consumes: `std_xml`, `std_http` (`TransportFactory`, `ResponseSink`, `RequestSource`, `Header`, `Response`, `RedirectPolicy`), `std_path83`, `std_arena`; spec §5.6 exact types/signatures (`Entry`, `EntrySink`, `Client`, `propfindDepth1`, `getToSink`, `putFromSource`, `mkcol`, `delete`, `move`, `copy`, `DavError`).
- Produces: streaming multistatus state machine, request path/Destination percent-encoding, display/re-encoding separation, ETag/If-Match/401/412 handling, redirect cap; protocol never writes local files.

- [ ] **Step 1:** Write RED recorded-transport fixtures: URI prefix variants, 207, propstat 404, absolute/%20/UTF-8 href, missing collection size, redirect cap/downgrade, traversal `../`, `Destination`/`Overwrite` formatting, sanitized local destination via `std_path83.sanitizeFilename`+`reserveUnique` collision, ETag/401/412, streaming 1000 entries.
- [ ] **Step 2:** Implement protocol operations and multistatus parser with transient slice ownership documented; no socket/DNS/TLS/file writes.
- [ ] **Step 3:** Add perf/memory fixture: 1000-entry listing ≤300 ms, resident listing ≤64 KB; run fast/safe + warning-clean; commit: `feat(std): add std_dav protocol`.

### Task S7: `std_ws` WebSocket library

**Files:**
- Create: `sf/src/std_ws.zig`; fixtures `stdlib_ws_*_xmod/`; recorded Autobahn-derived frame vectors with provenance; docs `sf/docs/std_lib/ws.md`; update expected_dirs.

**Interfaces:**
- Consumes: `std_base64`, `std_crypto` SHA-1, `std_utf8`, `std_arena`; spec §5.7 types/signatures (`acceptValue`, `verifyAccept`, `FrameHeader`, `FrameSink`, `encodeClientFrame`, `maskPayload`, `WsParser`/`parseInit`/`feed`).
- Produces: handshake key/accept helpers; streaming frame parser/encoder; incremental UTF-8 validation across chunk/fragment boundaries; control/ping/close helpers; header warning + grep/test no TLS SHA-1 call sites.

- [ ] **Step 1:** Write RED fixture matrix: every split offset in handshake headers/frames; wrong accept; RSV/invalid opcode; lengths 126/127; client mask requirement; control >125/fragmented/interleaved; ping/pong identical; close; text UTF-8 split across fragments; 1 MB cap; fresh mask key per frame; recorded Autobahn replay cases.
- [ ] **Step 2:** Implement parser/encoder/handshake/control/UTF-8 helpers with fixed buffer and streaming sink; add no-TLS-SHA1 grep/test; ensure no unaligned u32 access.
- [ ] **Step 3:** Add masking ≥30 MB/s / memory ≤64 KB benchmark; run fast/safe/fuzz; commit: `feat(std): add std_ws RFC 6455 client`.

### Task S8: `std_rss` feed parser

**Files:**
- Create: `sf/src/std_rss.zig`; fixtures `stdlib_rss_*_xmod/`; docs `sf/docs/std_lib/rss.md`; update expected_dirs.

**Interfaces:**
- Consumes: `std_xml`, `std_time.parseRfc1123HttpDate`/`parseRfc3339`, `std_arena`; spec §5.8 `FeedFormat`, `FeedItem`, `Feed`, `RssError`; description markup boundary pinned (std_rss retains decoded markup; app calls std_html/std_flow).
- Produces: RSS 2.0/Atom streaming parse into flat arena structures; link rel selection; caps 512 items/8 KB field/1 KB title+link; malformed/limit errors.

- [ ] **Step 1:** Write RED fixtures RSS/Atom fields, descriptions escaped HTML/markup, link rel, xhtml content, published dates (RFC1123/RFC3339), malformed/limits, item cap, no XML tree retention.
- [ ] **Step 2:** Implement streaming state machine to flat models; enforce caps/dates; document HTML boundary.
- [ ] **Step 3:** Add 100-item parse ≤60 ms perf/memory fixture; run fast/safe/warning-clean; commit: `feat(std): add std_rss RSS/Atom parser`.

### Task S9: `std_epub` reader model

**Files:**
- Create: `sf/src/std_epub.zig`; fixtures `stdlib_epub_*_xmod/` with deterministic generated archives; docs `sf/docs/std_lib/epub.md`; update expected_dirs.

**Interfaces:**
- Consumes: `std_zip.list`/`extract`, `std_xml`, `std_html`, `std_flow`, `std_arena`; spec §5.9 types/errors/API (`EpubBook`, `EpubChapter`, `EpubToc`, `EpubLink`, `EpubError`, `open`, `extractChapterRaw`, `parseChapterDoc`, `resolveLink`).
- Produces: container/OPF/spine/TOC parsing; archive cap 2 MiB, chapter cap 1 MiB, entry limits, traversal rejection; import-time extraction model (reader loads one extracted chapter file).

- [ ] **Step 1:** Write RED fixtures generating EPUBs: spine vs manifest order, EPUB3 nav, EPUB2 NCX fallback, internal links/fragments, metadata, image placeholder, tables/MathML behavior, malformed/missing OPF, archive/chapter/entry caps, path traversal entries/links.
- [ ] **Step 2:** Implement archive parse/extract/chapter doc/link resolution; enforce caps/traversal; test one-chapter memory and chapter doc via std_html/flow.
- [ ] **Step 3:** Run fast/safe/fuzz, zip/deflate fixtures unchanged, warning-clean; commit: `feat(std): add std_epub reader model`.

### Task S10: Stdlib freeze, gates, conformance/fuzz, seed v182

**Files:**
- Modify: `scripts/stdlib/expected_dirs.txt`, crosscheck refs as required; create `scripts/stdlib/run_external_conformance.sh` (xmltest/Autobahn/litmus operator hooks with explicit available/skipped reporting); `sf/docs/std_lib/*`, `docs/sf/QUICK_REF.md`, release seed files/changelog; report/ledger.
- Add fuzz corpus/harness coverage under `-fsafe` for XML/DAV/WS/RSS/EPUB (may be scripts used in S2/S6–S9).

**Interfaces:**
- Consumes: all S1–S9 modules/fixtures/gates; seed build scripts.
- Produces: frozen stdlib surface + seed **v182**; mandatory CI fixture/conformance evidence; external operator hooks; full verification.

- [ ] **Step 1:** Update expected dirs/crosscheck; run `verify_stdlib.sh` (existing 478 + all new + crosscheck + Win32 bindings), explicit fast/safe runs including security/fuzz fixtures; fix only owned modules.
- [ ] **Step 2:** Ensure selected W3C/xmltest/namespace/Autobahn fixture provenance and fuzz coverage exist; implement external conformance script with explicit skip reasons; document CI vs operator split.
- [ ] **Step 3:** Build from committed seed; verify script closure verdict (`hop1==hop2` unchanged or moving-point `hop2==hop3` as printed), record fixed point; run compiler gates (`gate_compiler_defects.sh`, `gate_lower_depth.sh` 8 pins, `gate_warn_clean.sh`, `check_emit_support.sh`), corpus/frozen compare, memory/perf budget gates, `git diff --check`; STOP on unexpected movement.
- [ ] **Step 4:** Commit stdlib; rotate seed **v182** with `archive_seed.sh <zig1> <gen_dir> release/seed/zig1-seed.tgz --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip`; verify archive/zip md5s, CHANGELOG, gcc-only rebuild and closure verdict, QUICK_REF labels. Document deliberate deviation from P5M5 “seed after W0+W1”: all stdlib frozen once per operator approach 1. Freeze: no stdlib edits after this task without amendment.
- [ ] **Step 5:** Commit seed/docs: `chore(seed): rotate seed v182 for P5M5 stdlib`.

---

## Phase A — Apps against frozen v182 stdlib

### Task A0: `z9gem` live Gemini request send fix

**Files:**
- Modify: `examples/z98/z98gem/transport.zig`, `examples/z98/z98gem/tests/gem_replay.zig`, `examples/z98/z98gem/tests/tier_gem.sh`, `examples/z98/z98gem/README.md`, `examples/z98/z98gem/WIN98.md`; report/ledger.

**Interfaces:**
- Consumes: committed seed v182; existing `tls_io` write/read pumps, `tls_conn.waitIo`/`IO_TIMEOUT_MS`, TOFU/pin/expiry flow, replay hooks. Produces: exact `<url>\r\n` Gemini request sent after TLS handshake and pin checks, before response read; replay-visible request assertion; no stdlib/TLS policy/IRC changes.

- [ ] **Step 1:** Write RED replay test capturing outbound request bytes: assert exact `<url>\r\n` for initial fetch, link navigation, and redirect target; assert no request sent before TOFU acceptance, on TOFU refusal, or during expiry continuation; retain true truncated-header fixture behavior when response header is absent.
- [ ] **Step 2:** Implement bounded nonblocking write-all of the request over established TLS using existing `tls_io.tlsIoWritePump` + `tls_conn.waitIo`; on write failure close connection and set existing `g_error = "connect"`; send only after pin/expiry validation and before `readResponse()`. Extend replay hook/output (`GEM_REQ`) so tier asserts request bytes; no TLS/protocol policy changes, no IRC changes.
- [ ] **Step 3:** Update README/WIN98; run `tier_gem.sh`, warning-clean, app strict-C89/no-CRT gates as applicable, `git diff --check`; commit: `fix(z98gem): send Gemini request before reading response`.

### Task A1: `z98dav` CLI and protocol client

**Files:**
- Create: `examples/z98/z98dav/main.zig`, `cli.zig`, `dav_client.zig`, `README.md`, `tests/tier_dav.sh`, `tests/dav_test.zig` + fixtures; reuse `common/tls_http.zig`, `cred.zig`, `plain_http.zig`, `mock_http.zig`, `cli.zig`, `app_boot.zig`.

**Interfaces:**
- Consumes: `std_dav`, S1 `std_http` helpers, `std_time` dates, `common/tls_http`/`plain_http`/`cred`, `std_path83`.
- Produces: `z98dav ls|get|put|rm|mkdir|move` with pinned usage/flags (`--url`, `--cred`, documented env/credential file names), TOFU/plain TLS policy, streaming upload/download, `std_path83` local destination sanitization with unique names, documented exit codes (0 success, 1 local/transfer failure, 2 bad args/path, 3 auth/transport/HTTP status, 4 partial/rejected), recorded tier.

- [ ] **Step 1:** Write RED recorded tests for CLI args/exit codes, Basic auth/credential redaction, directory URL redirect, listing/GET/PUT/mkdir/delete/move, streaming, traversal/percent-encoded href, collision/8.3 local names, 401/412, missing creds.
- [ ] **Step 2:** Implement CLI on frozen `std_dav`; app never parses wire; enforce unique sanitized local writes and secret redaction.
- [ ] **Step 3:** Run recorded tier, measure `z98dav` peak <1 MB for 1000-entry listing/listing ≤64 KB; no-CRT cross-build/import gate; commit: `feat(z98dav): add CLI and WebDAV client`.

### Task A0b: `z9gem` real-site Gemini navigation verification

**Files:**
- Create `examples/z98/z98gem/tests/gem_live.zig` and `examples/z98/z98gem/tests/tier_gem_live.sh`; update `examples/z98/z98gem/README.md`, `examples/z98/z98gem/WIN98.md`; report/ledger. No stdlib/seed/IRC changes.

**Interfaces:**
- Consumes: frozen seed v182, production `transport.zig`/`render.zig`/`ui.zig` with real live hooks/network, real TOFU/known_hosts flow. Produces: mandatory live evidence proving real Gemini request/navigation/response rendering against `gemini://geminiprotocol.net/` and `gemini://sdf.org/` and one real discovered link; no synthetic replay substitution.

- [ ] **Step 1:** Build a production-faithful live probe/harness using real network/TLS and fresh temp dir with clean `known_hosts.ini`; drive the real TOFU new-cert accept path, exact request send, response read, and at least one real link navigation on a fetched page. Emit deterministic report fields (url/code/meta/bytes/lines/links/error/pin/truncated) and fail on any error or missing body/render.
- [ ] **Step 2:** Run mandatory live checks for `gemini://geminiprotocol.net/` and `gemini://sdf.org/` (plus one discovered link). Require no `header-truncated`, error `none`, valid 2x/redirect-resolved response, body bytes >0, rendered lines/links >0, request sent through production path, pin accepted/persisted. Preserve logs. If network/DNS/TLS/site unavailable or navigation fails, STOP-present with exact diagnosis; no speculative production fix.
- [ ] **Step 3:** Update README/WIN98 live status; run warning-clean, strict-C89, no-CRT/import gates for new harness, `git diff --check`; commit: `test(z98gem): verify live Gemini navigation`.

### Task A2: `z98dav` dual-pane commander

**Files:**
- Create/extend: `examples/z98/z98dav/app.zig`, `ui.zig`, `queue.zig`, `tests/commander_test.zig`, `tests/tier_dav.sh`; reuse `common/ui_gfx.zig`, `ui_replay.zig`, `ui_settings.zig`.

**Interfaces:**
- Consumes: A1 client, `std_ui` widgets/keys, common UI helpers, P5M5UI §3 layout/keys/modals.
- Produces: 100×40 commander, virtual queue, Connect/Conflict/Delete/Quit modals, token-grid/replay fixtures; serialized transfer queue execution model (one active blocking transfer, others queued; cooperative cancel via RequestSource/ResponseSink error + timeouts; quit-with-active confirms and aborts safely; UI active/queued counts honest), rolling throughput, retry/failure retention.

- [ ] **Step 1:** Write RED token-grid/replay tests: layout rows/headers/status/hints; keys Tab/F5–F10/F2/Ins/Ctrl+A/Enter/Ctrl+L/R/Q; F1 keymap, Ctrl+T dirty-all, Esc hierarchy, destructive modals; queue progress/cancel/retry/conflict apply-all; empty/error states.
- [ ] **Step 2:** Implement commander state machine/layout/modals/queue with serialized transfer semantics and cancellation; ensure failed transfers stay with reason/retry.
- [ ] **Step 3:** Test conflict overwrite/skip/rename/apply-all, traversal, active-transfer quit, queue/cancel; token-grid goldens fast/safe; memory/app peak <3 MB; no-CRT/import; commit: `feat(z98dav): add dual-pane commander`.

### Task A3: `z98feed` store and refresh service

**Files:**
- Create: `examples/z98/z98feed/main.zig`, `store.zig`, `refresh.zig`, `README.md`, `tests/tier_feed.sh`, `tests/feed_test.zig` + fixtures; reuse `common/tls_http.zig`, `cred.zig`, `mock_http.zig`, `common/ini.zig`, `std_resident` timer/spawn, `std_qr`/`qr_bmp`, `ui_gfx` clipboard.

**Interfaces:**
- Consumes: `std_rss`, S1 `std_http`/dates, `common/mock_http`, `std_state`/CRC rollback, `std_resident` spawn/timer, `std_qr`/`qr_bmp`.
- Produces: `feeds.ini` schema + per-feed caches documented in README (`id`, URL, title, unread, item ids; cache schema/CRC/rollback); `--refresh`; hourly resident task spawning `--refresh`; global resident cache byte budget **≤512 KB** with global oldest-read eviction and per-feed ≤200 cap; unread persistence; redaction.

- [ ] **Step 1:** Write RED tests for feed add/remove, refresh recorded RSS/Atom, `--refresh` exit codes/service spawn, item cap/global 512 KB eviction including multi-feed/oversized fields, unread persistence, CRC/rollback, malformed/network failure retention, secret redaction.
- [ ] **Step 2:** Implement store/refresh/resident service; reader opens store instantly without network; refresh via process-per-run; no UI/wire parsing in service.
- [ ] **Step 3:** Run recorded tier, memory ≤512 KB measurement, no-CRT/import gate where supported; commit: `feat(z98feed): add feed store and refresh service`.

### Task A4: `z98feed` list and preview reader UI

**Files:**
- Extend: `examples/z98/z98feed/app.zig`, `ui.zig`, `tests/reader_test.zig`, `tests/tier_feed.sh`.

**Interfaces:**
- Consumes: A3 store, `std_rss` models, `std_html`/`std_flow`, `std_ui` table/pager/progress/tree/keys, `std_resident.showQrWindow`/`pollQrWindow`, `common/qr_bmp`, `common/ui_gfx` clipboard, common UI helpers.
- Produces: P5M5UI §4 100×40 reader UI: tabs, item table, article pager, unread/search/refresh/add-remove/QR/copy URL; token-grid/replay fixtures.

- [ ] **Step 1:** Write RED token-grid/event tests for tabs/table/preview, HTML/XHTML description rendering, unread n/p/mark-read, search titles, add/remove modal, Ctrl+R progress, QR window call (mock resident), Ctrl+C clipboard (mock UI), F1/Ctrl+T/Esc/empty/error states.
- [ ] **Step 2:** Implement reader state machine/render; pager uses `std_flow`; preview ≤20 ms measured; cache ≤512 KB resident.
- [ ] **Step 3:** Run token-grid goldens fast/safe, recorded tier, no-CRT/import gate, memory/perf checks; commit: `feat(z98feed): add interactive reader UI`.

### Task PE1: P5M5 introduced-library quality audit

**Files:**
- Read-only audit scope (no tracked edits, no commits):
  - Stdlib: `sf/src/std_xml.zig`, `sf/src/std_flow.zig`, `sf/src/std_html.zig`, `sf/src/std_ui.zig`, `sf/src/std_ui_keys.zig`, `sf/src/std_dav.zig`, `sf/src/std_ws.zig`, `sf/src/std_rss.zig`, `sf/src/std_epub.zig`.
  - S1 additive APIs: `sf/src/std_http.zig`, `sf/src/std_time.zig`.
  - Shared common libs added/extended in P5M5: `examples/z98/common/ui_app.zig`, `store_big.zig`, `plain_http.zig`, `tls_http.zig`, `cred.zig` additions.
  - App core libs: `examples/z98/z98dav/{dav_client,queue}.zig`, `examples/z98/z98feed/{store,refresh}.zig`, `examples/z98/z98epub/{library,book}.zig`.
  - Exclude UI paint/orchestration (`app.zig`, `ui.zig`, `main.zig`) except ownership/integration touchpoints; inspect existing dependencies such as `std_zip` read-only only when implicated.
- Write only `.superpowers/sdd/2026-12-17-p5m5-wireup-plan/task-PE1-report.md` and ledger summary; temporary probes only under ignored workspace.

**Interfaces:**
- Consumes: all P5M5 library contracts, existing fixtures/docs, D4/perf/fuzz/tier scripts, A5 blocked Finding 2 evidence.
- Produces: per-module coverage matrix and findings `PE1-NNN` with severity (`Critical/Important/Minor/Opportunity`), category, `file:line`, concrete evidence, contract/seed impact, minimal fix, and regression test/benchmark; no fixes or refactors.

- [ ] **Step 1:** Audit memory ownership/lifetime/peak accounting (arena+GPA high-water, GC5 cap-before-allocation, OOM/rollback/leaks/BSS/buffer reuse), explicitly analyzing `std_epub.open` metadata memory and A5 workspace budgets.
- [ ] **Step 2:** Audit performance (complexity, duplicate passes/copies, hot-loop allocations, whole-file buffering, scan/paint loops) using existing perf/fuzz/tier baselines plus static worst-case analysis.
- [ ] **Step 3:** Audit correctness/antipatterns (error mapping/swallowed errors/overflow/traps, parser/state/callback bounds, dead code, duplication, magic constants, unsafe casts, docs/fixture/golden mismatches); record all findings with evidence and recommended minimal fix.
- [ ] **Step 4:** Independent reviewer verifies scope coverage and finding evidence; operator triages report and authorizes FPE1 scope (if any). No commits; report/ledger only.

### Task FPE1: Stdlib non-EPUB PE1 fixes

**Files:**
- Modify: `sf/src/std_xml.zig`, `std_flow.zig`, `std_html.zig`, `std_ws.zig`, `std_rss.zig`, `std_http.zig`, `std_dav.zig`, `std_ui.zig`, associated docs/tests/fixtures; no seed rotation in this task (stdlib freeze stays open until FPE2).
- Report/ledger in SDD workspace; commit authorized task files only.

**Interfaces:**
- Consumes: PE1 findings `003, 004, 006, 007, 008, 009, 010, 011, 012, 013, 014, 025, 026, 027, 028(stdlib)`.
- Produces: minimal fixes + regression tests/docs; no opportunistic refactors; new findings ledger-only; contract/seed/budget conflicts STOP-present.

- **Operator rulings**: PE1-006 amend S3 contract/docs to reserve documented public bit7 `FLAG_LOGICAL_WRAP_SPACE` (update S3 ruling/flags docs/fixtures/tests; do not hide bit7). PE1-007 enforce decoded raw href `> 1024 -> TextTooLong` before base resolution (update html docs/tests). PE1-011 preserve existing RSS cap/error policy while avoiding overwritten/discarded field allocations. PE1-026 `uiAdd` returns false on invalid flags; `uiInit` panics `@panic("std_ui: widget flags invalid")` consistently on invalid flags. PE1-027 document request path args are decoded logical paths while `Entry.href` preserves server encoding; add round-trip test, no semantic API change. PE1-028 stdlib: remove unused import/`TableColumn`, replace magic guard literals with named constants/documented derivations.

- [ ] **Step 1:** Add RED regression tests/fixtures for each selected finding; implement minimal fixes/docs; no unrelated cleanup.
- [ ] **Step 2:** Run affected stdlib fixtures fast/safe plus stdlib gates/fuzz/perf; `git diff --check`; independent review + fix loop.
- [ ] **Step 3:** Commit: `fix(std): address PE1 stdlib audit findings`.

### Task FPE2: `std_epub` memory/complexity fixes + seed v183 freeze

**Files:**
- Modify: `sf/src/std_epub.zig`, its fixtures/docs/tests, and seed rotation files after all stdlib edits: `scripts/seed/archive_seed.sh` invocation outputs `release/seed/CHANGELOG.md`, `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`, `docs/sf/QUICK_REF.md`, A7 seed labels.
- Report/ledger in SDD workspace; commit authorized task files only.

**Interfaces:**
- Consumes: PE1 findings `001, 002, 028(std_epub)`; FPE1 complete.
- Produces: bounded/reusable epub open scratch and validated-listing reuse; additive API allowed while preserving existing `open`/`extractChapterRaw` compatibility where feasible; worst-case valid EPUB regression fixture + extraction benchmark. No cap/budget changes without STOP.

- [ ] **Step 1:** Add RED worst-case valid EPUB fixture and repeated-extraction benchmark; fix PE1-001 so container/OPF/nav extraction buffers are transient/reused and retained metadata is bounded; fix PE1-002 to validate/list archive once per open/extraction path and avoid O(chapters×entries²) work; handle PE1-028 `std_epub` guard constant.
- [ ] **Step 2:** Run full stdlib fixtures fast/safe, gates, fuzz, perf, conformance hooks; rotate seed **v183** exactly once via existing `archive_seed.sh` flow, update CHANGELOG/QUICK_REF/A7 labels to `seed v183 (P5M5 post-audit stdlib batch)`, verify fixed point; never overwrite v182 in place.
- [ ] **Step 3:** `git diff --check`; independent review + fix loop; commit: `fix(std): bound epub memory and rotate seed v183`.

### Task FPE3: Shared common + app core + perf gate PE1 fixes

**Files:**
- Modify: `examples/z98/common/{tls_http,plain_http,ui_app}.zig`, `examples/z98/z98dav/{dav_client,queue}.zig` if needed, `z98feed/{store,refresh}.zig`, `z98epub/{library,book}.zig`, `repro/p5m5/perf/apps/main.zig`, affected app tests/docs/fixtures. No `sf/src` edits (STOP-present if required so seed-freeze order stays intact).
- Report/ledger in SDD workspace; commit authorized task files only.

**Interfaces:**
- Consumes: PE1 findings `015, 016, 017, 018, 019, 020, 021, 022, 023, 024, 028(common/app)`; FPE2 seed v183 and new/updated `std_epub` APIs.
- Produces: bounded TLS connection lifetime; honest app perf gate; rollback-safe feed store; bounded z98epub library memory/error handling and adoption of FPE2 scratch/cache APIs; timeout recheck; secret wipes; dead-code cleanup.

- **Operator ruling PE1-017**: recheck deadline immediately after `net.resolve` in `plain_http`/`tls_http`; document blocking OS DNS resolution as outside the 30 s hard budget; no async DNS redesign.
- [ ] **Step 1:** Add RED tests/benchmarks for selected findings; implement minimal fixes; PE1-015 replace synthetic app perf workloads with production-sized metrics/cap-sized fixtures; PE1-020/021/022 fix library list/search memory, transactional remove, record-cap ordering/bounded open_cap, and adopt FPE2 APIs; PE1-016/017/018/019/023/024/028 app/common fixes. No opportunistic changes.
- [ ] **Step 2:** Run affected app tiers fast/safe, all app memory/perf checks, no-CRT/import gates, `git diff --check`; no seed change; independent review + fix loop.
- [ ] **Step 3:** Commit: `fix(z98): address PE1 core and perf audit findings`. A5 remains blocked until this task review is clean.

### Task A5: `z98epub` import and library store (blocked until PE1/FPE1–FPE3 gate clears)

**Files:**
- Create: `examples/z98/z98epub/main.zig`, `library.zig`, `book.zig`, `README.md`, `tests/tier_epub.sh`, `tests/epub_test.zig` + deterministic EPUB fixtures.

**Interfaces:**
- Consumes: frozen `std_epub`, `std_zip`, `std_state`/CRC rollback, `common/app_boot`/`cli`.
- Produces: `--import <book.epub>`; library directory documented (beside executable/state): metadata, extracted chapter files, progress/bookmarks with CRC/rollback; duplicate policy pinned (same content hash no-op/metadata update; different content same title unique library ID; remove deletes record/files); archive import cap 2 MiB, chapter cap 1 MiB, runtime one chapter only.

- [ ] **Step 1:** Write RED tests for valid import (extracts metadata/chapters), duplicate/remove policy, corrupt/missing container/OPF errors, library progress/bookmark CRC/rollback, traversal rejection, caps, library path schema.
- [ ] **Step 2:** Implement import/library store via `std_epub` extraction; app does not parse ZIP/OPF/XML directly; reader later loads one chapter file.
- [ ] **Step 3:** Run recorded tier, memory/import cap checks, no-CRT/import gate; commit: `feat(z98epub): add EPUB import and library store`.

### Task A6: `z98epub` library and paginated reader UI

**Files:**
- Extend: `examples/z98/z98epub/app.zig`, `ui.zig`, `tests/reader_ui_test.zig`, `tests/tier_epub.sh`.

**Interfaces:**
- Consumes: A5 library/book, `std_epub.parseChapterDoc`, `std_html`/`std_flow`, `std_ui` table/tree/pager/progress/keys, common UI helpers.
- Produces: library view + reader view per P5M5UI §5; TOC tree EPUB3/EPUB2, bookmarks, search, measure `[`/`]` repagination preserving codepoint offset, links 1..9, image placeholders; PagerModel selection/offset ownership pinned; token-grid/replay goldens.

- [ ] **Step 1:** Write RED layout/event tests: library columns/search/import/remove, reader header/body/pager/progress, TOC tree nav/NCX, bookmarks, measure repagination/offset restore, links/fragments, image placeholders, F1/Ctrl+T/Esc/empty/error.
- [ ] **Step 2:** Implement library/reader UI; layout chapter once + paginate once; page turn index-only/dirty diff ≤5 ms; one chapter ≤1 MB; peak <3 MB; preserve codepoint offset on resize/measure.
- [ ] **Step 3:** Run token-grid goldens, offset stability/perf/memory, recorded tier, no-CRT/import gate; commit: `feat(z98epub): add library and paginated reader UI`.

### Task A7: Kit, docs, full verification, final review

**Files:**
- Modify: `scripts/win32_cross/prepare_p5_all_kit.sh`, app wrappers/manifests, `lin_bin/README.md`, `lin_bin/cookbook.md`, `docs/sf/QUICK_REF.md`, app READMEs/WIN98 docs; report/ledger.
- **Dirty baseline rule:** Pre0 overlap resolution must be applied first (separate baseline commit or clean worktree/patch-level staging); if unresolved, STOP before editing overlapping files.

**Interfaces:**
- Consumes: frozen seed v182 + A1–A6 apps; existing kit/import/Wine/gate scripts.
- Produces: final **20-app** kit (no exception; operator amendment required to differ), deliberately updated wrappers/prebuilt/C-H counts verified from generator, v182 labels/default path, full verification evidence, final review.

- [ ] **Step 1:** Add three apps to kit generator/manifests; update expected counts from actual generator output (17→20 apps; wrappers/prebuilt/C-H re-derived, not guessed); update labels/default compiler path to v182 fixed point.
- [ ] **Step 2:** Run full verification: `verify_stdlib.sh` all fixtures; all compiler gates (`gate_lower_depth.sh` 8 pins, `gate_compiler_defects.sh`, `gate_warn_clean.sh`, `check_emit_support.sh`); corpus/frozen compare; all app tiers; memory/perf budget checks; no-CRT import gate; kit manifest/counts; Wine smoke where available; `git diff --check`; STOP on unexpected movement.
- [ ] **Step 3:** Update docs/QUICK_REF/kit README/cookbook with v182 labels, new apps, CLI/store paths, external conformance hooks, documented limits; preserve pre-existing dirty files per Pre0 resolution.
- [ ] **Step 4:** Final whole-branch review against spec; fix only in-scope findings; commit task files; report A7.

### Task SF1: Safe-mode fixture hygiene (final, targeted)

**Files:**
- Modify: `repro/mi_matrix/stdlib_bool_size_align_xmod/main.zig`; `repro/mi_matrix/stdlib_layout_align8_xmod/main.zig`; `repro/mi_matrix/stdlib_intcast_widen_sign_runtime_xmod/main.zig`.
- Add `repro/mi_matrix/stdlib_intcast_widen_sign_runtime_xmod/expected.safe.txt` (empty) and `expected.safe.rc` (`133`).
- Modify `scripts/stdlib/run_fixtures.sh` and `scripts/stdlib/run_fixtures_fast_safe.sh` for generic optional safe golden override (`expected.safe.txt`/`expected.safe.rc`) selected only in safe pass; fast mode and fixtures without safe files unchanged.
- Report/ledger in SDD workspace; commit authorized task files only.

**Interfaces:**
- Consumes: current seed v183 compiler; three fixtures and safe-runner mechanism only. No compiler source edits, no seed rotation, no full compiler/corpus/fuzz rerun, no fixture-name special-case branch.
- Produces: safe-clean pointer arithmetic in `bool_size_align`/`layout_align8` (compute offsets/strides in `usize` before narrowing; exact stdout unchanged); documented intentional `-fsafe` trap contract + safe golden for `intcast_widen_sign_runtime`; generic mode-specific safe golden support.

- [ ] **Step 1:** Sanitize `@ptrToInt`/`@intCast(i32, ...)` difference checks in `bool_size_align`/`layout_align8` main.zig to pointer-width unsigned arithmetic; preserve expected stdout/rc. Document `intcast_widen_sign_runtime` intentional safe trap (empty stdout, rc 133, panic message) and add safe golden files. Add optional safe golden override support in run_fixtures scripts (no fixture-name special cases).
- [ ] **Step 2:** Run targeted `run_fixtures_fast_safe.sh` on only these three fixture dirs with current seed compiler; verify fast/safe expectations and unchanged fast output. `git diff --check`. Do not run full compiler/corpus/fuzz/discovery sweep.
- [ ] **Step 3:** Independent review; commit: `fix(std): sanitize safe-mode fixture expectations`.

### Task SF2: Final legacy fixture catch-hygiene (after SF1, targeted)

**Files:**
- Modify: `examples/z98/common/tests/ui_event_test.zig`, `examples/z98/z98wall/tests/cache_test.zig`, `examples/z98/z98wall/tests/fetch_test.zig` only.
- Report/ledger in SDD workspace; commit authorized task files only.

**Interfaces:**
- Consumes: current seed v183 compiler; D34/F9 commit `f609df42` (2026-12-16, ancestor of P5M5 baseline `d0fb77a4`) which introduced the two catch diagnostics; no compiler source/seed edits; targeted only, no full compiler/corpus/stdlib rerun.
- Produces: fixtures conforming to D34 Option B and strict catch fallback typing while preserving intended behavior/messages/exit codes; root-cause provenance + targeted tier evidence in report.

- [ ] **Step 1:** Record root-cause provenance proving P5M5 did not touch the compiler diagnostics or these fixture files (D34 commit ancestry/P5M5 stdlib-only diff/fixture last-touch history; optional baseline-vs-current targeted compile evidence). Fix only catch fallbacks: `ui_event_test.zig:593-596` use direct D34-allowed terminator (`@exit(1)`/`@panic`) instead of wrapper `std.os.exit(1)`; `cache_test.zig:325,391` fix incompatible `[]const u8` fallback vs `readAll []u8`; `fetch_test.zig:439,498` fix const string fallback to mutable `[]u8` or aligned direct terminator. Preserve test semantics/output/exit behavior.
- [ ] **Step 2:** Run targeted tiers only: `tier_ui_gfx.sh`, `tier_wall_collection.sh`, `tier_wall_fetch.sh` with seed v183; `git diff --check`. Do not run full compiler/gates/corpus/stdlib.
- [ ] **Step 3:** Independent review; commit: `fix(z98): repair D34-invalid catch fallbacks in test fixtures`.

**Execution recommendation:** Subagent-driven development — fresh implementer + independent reviewer per task; stdlib interfaces shared and app UI depends on frozen contracts; run SF1 after A7, then SF2, as final targeted tasks.

---

## Operator Rulings and Amendments (Binding; supersedes conflicting earlier text)

All operator rulings through Round 5 (R1–R20, Q1–Q23) are consolidated here. Where this section conflicts with earlier plan or `docs/superpowers/specs/2026-12-17-p5m5-wireup-design.md` text, this section wins. No pending contract questions remain.

### Global conventions (GC)

- GC1: Error sets are named, per-module, PascalCase. Cross-module calls use `try` only when the callee set is a name-subset of the caller set (Z98 rule). Common names: `OutOfMemory`, `Malformed`, `BadUtf8`.
- GC2: Parsers are sticky-terminal: after the first malformed/protocol error the object rejects further input with the same error; no recovery.
- GC3: Parser-returned slices alias the caller chunk and are valid only until the next `feed()`/`parse()` call unless marked `resolved` or docs say arena-owned. Apps copy retained data.
- GC4: Callbacks are plain synchronous `fn` fields with a `*void` ctx first arg; no `?fn`, no suspending fn addresses; callback error unions must be name-subsets of the hosting module error set.
- GC5: Caps are module-level `const`, checked before allocation; when several caps would trip, first reached in document order wins.
- GC6: Offsets are Unicode codepoint offsets over the S3.2 domain; UI never invents its own offset domain.
- GC7: Fixed-capacity structures; no allocation in scan loops; arena for layout outputs; GPA only for >1 MB buffers; no multi-MB `undefined` BSS.
- GC8: All key chords are Ctrl or bare F-keys; `mods` has no Alt bit.
- GC9: Token-grid goldens use std_ui's own Cell buffer (semantic fg/bg tokens), never `gfxDumpGrid`.
- GC10: Every fixture directory carries `README.md` provenance: locally authored / operator-supplied / vendored+license. No vendored suite without explicit license line.

### Cross-cutting decisions

- **G1/G2 provenance**: XML/namespace and WS replay corpora are locally authored with honest provenance; optional operator dirs `Z98_XMLTEST_DIR` and `Z98_AUTOBAHN_DIR`. Do not vendor unlicensed suites. Authored XML corpus covers well-formed positives, not-well-formed negatives, namespace cases, entity/char-ref cases, exhaustive carry-split corpus. Authored WS vectors cover handshake accept, masking, fragmentation, interleaved control, close, UTF-8 failure, size cap; do not claim Autobahn conformance from authored vectors.
- **G3/R14**: External conformance script is `scripts/stdlib/run_external_conformance.sh <xmltest|autobahn|litmus>`. Env: `Z98_XMLTEST_DIR`, `Z98_AUTOBAHN_DIR`, `Z98_LITMUS_DIR` (`Z98_LITMUS_URL` optional; DIR wins). Prints `CASE <id> PASS|FAIL` per case and `SUITE <name> cases=<n> fail=<n>`. Missing corpus prints `SKIP <suite>: corpus not present` and exits 0; present-but-failing exits 1. CI treats SKIP as report-only; operator gate requires all three suites present and passing.
- **G4/R16**: Perf entry point is `scripts/stdlib/p5m5_perf.sh <xml|flow|dav|ws|rss|apps>`, printing `METRIC <name> value=<n> unit=<u> threshold=<t> PASS|FAIL`; timing uses `std.time.highRes()/highResFreq()`; memory is arena+GPA high-water, not RSS; host reports numbers, target gates. Thresholds: XML tokenize ≥3 MB/s; flow 50 KB layout ≤60 ms and resident ≤200 KB; DAV 1000-entry PROPFIND ≤300 ms and parser+entry resident ≤64 KB; WS mask ≥30 MB/s; RSS 100 items ≤60 ms; all three apps peak <3 MB (A5 memory-budget ruling exception: z98epub import peak <5 MiB, runtime reader still <3 MiB). Fuzz entry point: `scripts/stdlib/p5m5_fuzz.sh <module>`, seeds=10000 under `-fsafe`; corpus `repro/p5m5/fuzz/<module>/`; pass = no trap/crash.
- **R15/Q7 seed**: Use existing `scripts/seed/archive_seed.sh <zig1> <gen_dir> release/seed/zig1-seed.tgz --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip`. CHANGELOG records the archiver's existing fixed-point gate output verbatim; do not invent a new verdict line. Label v182; QUICK_REF string `seed v182 (P5M5 stdlib batch)`.
- **R16/Q6 fixtures**: Primary fixtures remain `repro/mi_matrix/stdlib_<module>_*_xmod/` with `scripts/stdlib/expected_dirs.txt` updated in the same commit. Supplemental design/fuzz corpus lives under `repro/p5m5/<module>/` and `repro/p5m5/fuzz/<module>/`; both carry provenance READMEs. Supplemental dirs do not replace plan fixture scope.
- **Q13 assert**: Model-kind mismatch is checked once at widget bind with `@panic("std_ui: widget/model kind mismatch")`, unconditional in `-fsafe`/`-ffast`; no `std.debug.assert`.

### S2 — `std_xml`

- **R1/revert**: Accepted encoding declarations are exactly `UTF-8` and `ISO-8859-1`, case-insensitive. `US-ASCII`, `UTF8`, `LATIN1` aliases are withdrawn. BOM rules: UTF-8 BOM stripped; UTF-16/32 BOM → `UnsupportedEncoding`; decl conflicting with UTF-8 BOM → `Malformed`; no decl → UTF-8.
- **S2.1 errors**: `XmlError = error{ OutOfMemory, Malformed, BadUtf8, TooDeep, TooManyAttrs, NameTooLong, TooManyNs, TextTooLong, UnsupportedEncoding }`. Syntax errors, unknown/missing entity, bad char-ref, mismatched/unexpected end tag, unclosed EOF, bad XML declaration/BOM mapping → `Malformed`; invalid UTF-8 bytes → `BadUtf8`; caps keep distinct names.
- **S2.2 `decodeEntities`**: XML predefined five only (`lt gt amp quot apos`). Unknown entity or missing `;` → `Malformed`; `&#0;`, surrogate, `>U+10FFFF`, numeric overflow → `Malformed`; invalid literal UTF-8 → `BadUtf8`; output over scratch cap → `TextTooLong`; OOM → `OutOfMemory`; input is already-validated UTF-8. HTML named entities belong to `std_html`.
- **S2.3 `validateUtf8`**: strict RFC 3629 over whole string; empty accepted; overlong/surrogate/>U+10FFFF/truncated reject.
- **S2.4 namespaces**: `xmlns`/`xmlns:prefix` attrs are consumed into namespace stack and NOT returned by `attrs()`. `Attr.resolved=true` only when value materialized into scratch (entity/char-ref present); otherwise aliases input and false.
- **S2.5 `xml` prefix**: predefined to `http://www.w3.org/XML/1998/namespace`; `xml:lang`/`xml:space`/`xml:base` resolve; redeclaring `xml` to different URI → `Malformed`; same URI allowed.
- **S2.6 depth**: root element depth = 0; cap 64 trips `TooDeep` at depth == 64 on open.
- **S2.7 comment/pi**: emit `comment`/`pi` events (apps skip); DOCTYPE skipped internally with no event.
- **S2.8 name limits**: QName limit 256 applies to full raw QName as scanned; namespace URI limit 1024 also maps to `NameTooLong` (document both); `TooManyNs` only for declaration count.
- **S2.9 raw text chunks**: successive text events each ≤8192 bytes (scratch cap), split only at codepoint boundaries; consecutive text events concatenate; no artificial marker.
- **S2.10 encoding spelling**: spec list only (R1); declaration conflicting with BOM → `Malformed`.
- **S2.11 finish**: unclosed element/comment/CDATA/PI/attribute at EOF → `EventKind.malformed` + `Malformed`; clean end → `eof`.
- **S2.12 none**: `feed()` never returns `EventKind.none`; `none` only initial out.kind before first feed; empty chunk after event returns `need_more`.
- **S2.13 sticky**: after malformed, every further `feed()` returns malformed immediately without consuming input.

### S3 — `std_flow`

- **S3.1**: `FlowError = error{ OutOfMemory, TooManyBlocks, TooManyLines, TextTooLong }`; caps blocks 4096, lines 16384, total logical text 262144 bytes.
- **R2/Q2/R4a offsets/flags/page**:
  - Offset stream = rendered logical stream: per block `[rendered prefix] + [span texts with link markers] + [image placeholder] + exactly one '\n'` (including last block); pre keeps internal newlines. Blank paragraph separators are layout-only and own no offsets.
  - `Line.flags` bits: bits0–2 heading level (0 none, 1..6), bit3 first_of_block, bit4 pre, bit5 synthetic, bit6 pagebreak, bit7 `FLAG_LOGICAL_WRAP_SPACE` (public reserved bit set when a collapsed soft-wrap space belongs to this line's logical offset span; operator PE1-006 ruling).
  - Synthetic separator consumes one pager row and no offsets; `lineOffset(synthetic) = start offset of next non-synthetic line` (stream end if none); `offsetLine(offset)` never returns synthetic.
  - `PageRange`: `start_line` inclusive, `end_line` exclusive; `start_offset`/`end_offset` in S3.2 domain (end exclusive), first/last non-synthetic line; empty doc one `[0,0)` page with offsets `[0,0)`.
  - `pagebreak` emits one Line with bit6, zero rendered rows; paginator closes page before it (`end_line = pagebreak index`) and opens next at index+1; consecutive pagebreaks collapse; pagebreak at doc start/end ignored.
- **S3.4 wrapping**: normal blocks collapse space/tab runs to one space, tab→space, hard-break long words at measure, one empty layout line between paragraphs, trim trailing spaces; pre no collapse/no wrap, pager clips overflow.
- **S3.5 indents**: `Block.indent` = 2-space units; hanging list first line at indent, continuation indent+1; quote +1 unit muted token; headings indent 0; nested list indent = depth units.
- **S3.6 ordinals**: format `"N. "`; `Block.ordinal==0` unordered → prefix `"* "`; layout renders ordinals into runs (part of offset domain); `<ol start>` sets first ordinal and subsequent increment.
- **S3.7 rule/image/pagebreak**: rule one line of `'-'` repeated to measure (1 row); image one line `"[image: <alt>]"` or `"[image]"` (1 row); pagebreak 0 rows + page boundary.
- **S3.8 tokens**: h1→`T_SELECT`, h2→`T_ACC3`, h3→`T_ACC4`, h4/h5/h6→`T_TEXT` + strong flag; `Line.flags` as R2.
- **S3.9 links**: marker `"[n] "` inserted by layout at START of link span (base 1); `link_idx` sentinel `0xFFFF` absent; numbering document order across Doc.
- **S3.10 orphan rule**: heading line must not be last line of page unless last line of document; if heading would end page with no following line, move heading to next page; multi-line headings keep all lines together and require ≥1 following body line on same page when one exists.
- **S3.11 offset helpers**: empty line owns terminating `\n`; offset past end → last line; offset exactly at block boundary belongs to preceding block's newline; `lineOffset` OOB → total stream length (clamp); both pure/total.
- **S3.12 lifetime**: layout outputs arena-allocated `[]Line`/`[]Run`; `Run.text` aliases Doc span text except prefixes/markers/placeholders (arena copies); valid until layout arena reset; deterministic for same Doc+measure.

### S4 — `std_html`

- **S4.1 entities**: XML five + fixed 30-entry HTML named table (module-level const): nbsp copy reg trade hellip mdash ndash lsquo rsquo ldquo rdquo bull deg plusmn laquo raquo times divide euro pound yen cent sect para middot sup2 sup3 frac12 frac14 frac34. Unknown entity preserved literally `"&name;"` (tolerant, not error).
- **S4.2 tolerance**: void tags `area base br col embed hr img input link meta param source track wbr`; omitted-close rules: `p` closed by block start, `li` by `li`, `tr` by `tr`, `td/th` by `td/th/tr`, `h1–h6` by another heading or block; tag/attr names case-insensitive; unquoted attrs accepted; duplicate attrs FIRST wins; comments/PIs skipped; `script`/`style` raw text dropped.
- **S4.3 HtmlError/R3**: `HtmlError = error{ OutOfMemory, Malformed, TooManyBlocks, TooManyInlines, TooManyLinks, TextTooLong }`; no `HrefTooLong`. Href cap 1024 enforced on decoded raw href before base resolution; decoded raw href >1024 → `TextTooLong`; `TooManyInlines` fires at >256 inline spans per block (257th trips). `std_xml.BadUtf8`→`Malformed`; xml caps map to matching Html cap; xml Malformed→Malformed.
- **S4.4 style precedence**: single Style enum `link > code > strong > emph > normal`; nesting splits spans at boundaries; link inside strong keeps link style, strong flag dropped/documented.
- **S4.5 display:none**: inline style case-insensitive `display` `:` optional whitespace `none`; hidden state inherited via stack; nested hidden dropped; no other CSS honored.
- **S4.6 links**: document order base 1; href resolved against base (`xml:base`, else document base); fragment retained; empty/missing href plain text; cap 256 links → `TooManyLinks`; marker placement S3.9.
- **S4.7 lists**: indent = nesting depth units; `<ol start>` honored; `li` outside list treated as depth-0 list item.
- **S4.8 tables**: linearized, each row one pre block, cells joined `" | "`; nested tables flattened recursively; cap 256 rows / 64 cells per row → `TextTooLong`; documented limitation.
- **S4.9 placeholders**: MathML/SVG/ruby → `"[unsupported: <tag>]"`; img alt missing/empty → `"[image]"`, else `"[image: <alt>]"`.
- **S4.10 pre/code**: preserve whitespace/newlines; `<br>` in pre → newline; trim one leading and one trailing newline in pre; inline code wraps normally.
- **S4.11 caps/R3**: per-span 8192 bytes; total doc text 262144; blocks 4096; links 256; decoded raw href 1024 checked before base resolution; inline spans per block >256 → TooManyInlines; first exceeded in document order wins; checked before allocation.
- **S4.12 fragments**: tolerant; unclosed tags auto-closed at EOF; empty input empty Doc (0 blocks), no error; only invalid UTF-8 or cap trips error.

### S5 — `std_ui` / model contracts

- **Q1/R4**: `Widget` gains NO field; keep existing `Widget.app`, `Widget.items`, `Widget.flags`. New `WidgetKind` values append-only: `progress=9, table=10, tree=11, pager=12`. `Widget.kind` selects interpretation of `Widget.app`: progress→`ProgressModel`, table→`TableModel`, tree→`TreeModel`, pager→`PagerModel`; `items` remains for legacy list/textarea and unused for new kinds; `flags` existing bits only. Caller defect checked via `@panic("std_ui: widget/model kind mismatch")` at bind; `app` is `*void` non-optional; models plain structs cast with `@ptrCast`.
- **R6**: `stdlib_ui_xmod` and `stdlib_ui_qr_order_xmod` fixtures, backend, geometry unchanged and must pass byte-identical before/after S5.
- **Q5/R5**: new modules exact paths `sf/src/std_ui_keys.zig` and `examples/z98/common/ui_app.zig` (`.zig`, not `.z98`); key constants Win32 VK: PGUP `0x21`, PGDN `0x22`, INSERT `0x2D`, F1 `0x70` … F10 `0x79`; `ui_replay.zig` maps raw VK via this module; change `ui_gfx.zig` only if it filters/remaps, otherwise leave it; no duplicate constants.
- **Q2/Q13/Q17 model definitions**:
  - `ProgressModel` `{ kind:u8, mode:u8, label:[]const u8, value:u64, total:u64, rate_bps:u32, cancel_fn:fn(*void) void, ctx:*void }`.
  - `TableModel` `{ kind:u8, sort_dir:u8, col_count:u8, source:ItemSource, widths:[8]u16, aligns:[8]u8, sort_col:i16, selected:u32, top_row:u32, headers:[8][]const u8 }`.
  - `TreeModel` `{ kind:u8, err:bool, source:TreeSource, selected:u32, top_row:u32 }`; expanded state owned by callback (`source.expanded/toggle`).
  - `PagerModel` `{ kind:u8, mode:u8, rows:u16, measure:u16, doc:*const std_flow.Doc, lines:[]const std_flow.Line, pages:[]const std_flow.PageRange, offset:u32, top_line:u32, page_index:u32, selected_run:u32 }` (`0xFFFFFFFF` none; UI owns top_line/page_index/selected_run/rows; app owns doc/lines/pages/offset/measure/mode).
  - `kind` is `u8` at offset 0, value equals WidgetKind ordinal; sources embedded by value. `pagerRestore(m:*PagerModel) void` total/no error/in-place; empty lines/pages→zeros+sentinel; offset past end clamped; synthetic offset→next content line; scroll sets top_line from offsetLine, page sets page_index from containing PageRange.
- **Q5.7–Q5.9 / R4**:
  - Progress: `total==0`→indeterminate; value>total clamped; percentage right-aligned; rate/cancel supplied by app and rendered by UI. `ProgressModel` includes cancel/rate.
  - Table: sort done by app; UI renders indicator `^`/`v`; widths u16[8]; header fixed no horizontal scroll; truncation `...`; per-column align; `align: 0=left 1=center 2=right`; `mode` progress 0 determinate/1 indeterminate, pager 0 scroll/1 page; `sort_col` initial -1 and cycle asc→desc→none.
  - Tree: indent 2 spaces/depth; glyphs `[-]` expanded, `[+]` collapsed, `  \" leaf; expanded callback-owned; selected clamped; render callback error → row `?` and `model.err=true`.
  - Cross-app helpers live in `examples/z98/common/ui_app.zig`: F1 focus-trap, Ctrl+T dirty-all, Esc hierarchy, inline attention row, destructive-confirm modal, progress-cancel wiring.
  - Token-grid fixtures authored by task using format `"row NN | <text> | fg=<token> bg=<token>"`; row 38/39 strings specified per app.

### S6 — `std_dav`

- **Q3/R7/Q10/R8/Q14/Q18/Q22 binding API**: Spec §5.6 + current tree win. `Client{ arena:*std.arena.Arena, base_url:[]const u8, auth_value:[]const u8, factory:*std_http.TransportFactory }`; `clientInit(arena,base_url,auth_value,factory) DavError!Client`. Operations: `propfindDepth1(c:*Client,path:[]const u8,sink:*EntrySink) DavError!void`; `getToSink(c,path,headers:[]const std_http.Header,sink:*std_http.ResponseSink,out_head:*std_http.Response) DavError!void`; `putFromSource(c,path,src:*std_http.RequestSource,len:u64,content_type:[]const u8,etag:[]const u8,out:*std_http.Response) DavError!void`; `mkcol(c,path) DavError!void`; `delete(c,path,if_match:[]const u8) DavError!void`; `move(c,src_path,dst_path,overwrite:bool) DavError!void`; `copy(c,src_path,dst_path,overwrite:bool) DavError!void`. `EntrySink{ ctx:*void, emit_fn:fn(*void,*const Entry) DavError!void }`; error from emit_fn aborts PROPFIND; Entry pointer valid only during callback; no Entry error field.
- **Errors/status (R8/Q4/Q10)**: `DavError` spec set plus `AuthRequired` (spec prose gap). 200/201/204/207 success; 401→`AuthRequired`; 409 and 412→`Conflict`; 403/404/other 4xx/all 5xx→`BadResponse`; cross-host href→`BadResponse`; redirect policy denial→`RedirectDenied`; path failure→`InvalidPath`; entry count >4096→`TooManyEntries`; entry href >2048 bytes→`EntryTooLarge`; OOM→`OutOfMemory`. No Forbidden/NotFound/PreconditionFailed/Malformed. `out.status`/`out_head.status` only available for getToSink/putFromSource; other ops signal by error name. Non-2xx `<response>` elements skipped; propstat 404 properties retained as missing; Entry fields remain spec-defined; no error flag.
- **Q4 invalid path**: leading `..`, any backslash, drive prefix, absolute local path in remote param, byte `<0x20`/`0x7F` in a path segment → `InvalidPath`; std_dav rejects, never sanitizes.
- **Auth**: only via `Client.auth_value` from `clientInit`; full header value supplied by app; std_dav never constructs Basic; no 401 auto-retry.
- **Redirect loop (Q18/Q22)**: `DAV_REDIRECT` constant `{ .max_hops=5, .https_only=false, .allow_host_suffix=\"\", .forward_sensitive_headers=false }`; `NO_FOLLOW` `{ .max_hops=0, .https_only=false, .allow_host_suffix=\"\", .forward_sensitive_headers=false }`. Do NOT call `httpRequestRedirectOver` (`max_hops=0` returns RedirectDenied on first 3xx). Binding path: open transport via `c.factory.open_fn(...)` then call non-following `httpRequestOver(...)` (or exact tree equivalent recorded in S6 design note); inspect status/headers. Loop: issue one exchange; non-301/302/303/307/308 return; method not GET/HEAD/PROPFIND → `RedirectDenied`; hops++ and hops>5 → `RedirectDenied`; missing/empty Location → `BadResponse`, resolve against current URL; target host must equal ORIGINAL base host (case-insensitive; port may change) else `RedirectDenied`; https→http denied; latch once any hop https, later targets must be https; 303→GET/no body; 301/302/307/308 preserve method. Authorization built from `Client.auth_value` every hop: same-host http→https retains Authorization; https→http refused before request; any host change refused before request; http→http same host allowed. Module header states credential never leaves original host or travels on weaker scheme than already used.
- **Q4 redirect followable methods**: GET/HEAD/PROPFIND only; PUT/DELETE/MKCOL/MOVE/COPY never followed → `RedirectDenied`; `303`→GET; cap per logical operation.
- **Multistatus**: accept `HTTP/1.1 200 OK`, `HTTP/1.0 200`, bare `200`; multiple propstat merged; missing href skips response; getcontentlength invalid/missing→0; etag keeps quotes; collection trailing slash normalized; absolute/relative href resolved vs base; percent-decode display, re-encode requests/Destination; redirect cap 5; error mapping above.

### S7 — `std_ws`

- **R9/revert**: `std_ws` imports SHA-1 from `std_crypto`; `std_sha1` is withdrawn; no duplicate implementation. Gate `scripts/stdlib/check_ws_sha1_scope.sh` asserts std_ws's only SHA-1 source is std_crypto and no `std_tls*` imports SHA-1; fixture beside script.
- **R10/Q10 parser**: `parseInit(client_side: bool) -> WsParser`; `feed(p:*WsParser, bytes:[]const u8, sink:*FrameSink) WsError!void`; callbacks during feed; incomplete input returns; parser-owned carry; sticky-terminal. `WsParser` state cap 64 KB; aggregate message cap `1_048_576` (strictly greater→`TooLarge`+close 1009).
- **S7.1 errors**: `WsError = error{ OutOfMemory, Malformed, ProtocolError, BadAccept, Utf8Error, TooLarge, OutputTooSmall, Closed }`; 1002→`ProtocolError`, 1007→`Utf8Error`, 1009→`TooLarge`.
- **S7.2 FrameSink**: `ctx:*void`, `payload_fn: fn(*void,data:[]const u8,final:bool) WsError!void`, `control_fn: fn(*void,opcode:u8,data:[]const u8) WsError!void`, `end_frame_fn: fn(*void,opcode:u8) WsError!void`.
- **S7.4 handshake**: std_ws provides `acceptValue`/`verifyAccept` and `buildRequest(key_out, headers_out)`; HTTP 101 + header parsing in `std_http`; header split/carry owned there.
- **S7.5/6 control/fragments**: helpers `pongFrame(payload,out)`, `closeFrame(code,reason,out)`; parser emits controls, app sends pong via helper; fragment state `frag_opcode:u8, frag_len:u32, frag_count:u16 (max 1024)`; continuation order enforced; incremental UTF-8 for text owned by std_ws.
- **S7.8 close**: length 0 or ≥2; valid close codes `1000,1001,1002,1003,1007,1008,1009,1010,1011,3000–4999`; anything else (incl 1004/1005/1006/1015/0–999/1012–2999) → `ProtocolError`, close 1002; length 1 → `ProtocolError`; reason valid UTF-8; echo first two bytes + reason truncated to 123 bytes.
- **S7.9 frame encode**: `encodeClientFrame` returns `OutputTooSmall` if output short; `filled` bytes written; mask caller-supplied 4 bytes; align-safe head/tail scalar + u32 stride body; `maskPayload` same.

### S8 — `std_rss`

- **R11/Q5/Q11/Q15/Q19/Q23 public types**: `FeedFormat = enum(u8){ rss2, atom }`; `FeedItem{ title:[]const u8, link:[]const u8, guid:[]const u8, description:[]const u8, published_raw:[]const u8, published_unix:i64 }`; `Feed{ title:[]const u8, link:[]const u8, description:[]const u8, format:FeedFormat, items:[]const FeedItem }`. No `id`/`flags`/`summary` in std_rss (`id` fallback FNV-1a-64 hex16 and `flags` read are A3 app concerns).
- **Q5/Q11/Q23 FeedParser**: `FeedParser{ arena:*std.arena.Arena, xml:std_xml.Parser, items:[]FeedItem, count:u32, cur:FeedItem, meta:Feed, scratch:[8192]u8, slen:u32, state:u8, kind:u8, depth:u16, err:?RssError, finished:bool }`; init allocates `items` once as length-512 slice (24,576 B), one arena allocation; `init(arena) RssError!FeedParser`, `feed(p,bytes) RssError!void`, `finish(p) RssError!Feed`, `parse(arena,bytes) RssError!Feed` thin wrapper. Fields materialized incrementally into arena during `feed`; finish seals `meta.items = items[0..count]`, sets `meta.format` by explicit comparison of kind (1→rss2, 2→atom; never cast), returns `meta`, no allocation/conversion pass. kind==0 at finish → set/return `UnsupportedRoot`. State: `err != null` sticky; feed after err returns err unchanged consuming nothing; first failure stores error; finish after err returns err; feed after successful finish sets err=`Malformed`/returns it; finish after success is idempotent (unless intervening invalid feed); `parse` inherits.
- **S8.2 RssError**: `error{ OutOfMemory, Malformed, BadUtf8, TooManyItems, FieldTooLong, UnsupportedRoot }`; xml error mapping: BadUtf8→BadUtf8, Malformed→Malformed, caps→TooManyItems/FieldTooLong, UnsupportedEncoding→Malformed; finish truncated→Malformed; finish empty→UnsupportedRoot.
- **S8.3/8.4 defaults/links**: title/link/description/guid `""`, pubDate raw `""`, unix `-1`; Atom content precedence over summary; Atom link rel case-insensitive, prefer rel="alternate" with type text/html else first link href, first alternate. Root detection by local name "rss"/"feed" Atom namespace; prefix-invariant; other→UnsupportedRoot.
- **S8.6 caps**: items 512→TooManyItems; field 8192 (description/summary) and title/link 1024→FieldTooLong; oversized errors whole feed (never skip); global.
- **S8.7/Q15 retained markup subset**: no tag stripping/layout in std_rss; canonical re-serialization from std_xml events restricted to local names only (prefix dropped), no xmlns/xmlns:* emitted, attrs local name only double-quoted source order, namespace-qualified attrs dropped, entities decoded once, no whitespace insertion/collapse, nesting preserved; semantically equivalent HTML-subset markup, NOT byte-identical; document lossy namespace metadata normalization. No raw-capture added to std_xml.

### S9 — `std_epub`

- **R12/R13 caps/API**: entries ≤2048; chapter ≤1 MiB; archive ≤2 MiB; enforcement at open (entry count/name, archive size) and extractChapterRaw (chapter size). `resolveLink(...) ?EpubLink` returns null on unresolvable/invalid; no `EpubLink.external` field; app detects external scheme from raw href. `extractChapterRaw(arena, archive_bytes, book, spine_index)` where chapter index = position in `book.spine_order` (linear items only; spine linear="no" skipped). `open` container first rootfile media-type `application/oebps-package+xml`; multiple→first; OPF path relative to container dir; version accept `2.0`/`3.0` else UnsupportedVersion; title first non-empty, author first. Duplicate manifest ids/missing idref→Malformed; href relative to OPF dir, percent-decode, case-sensitive; spine linear="no" skipped. TOC EPUB3 nav via manifest properties containing "nav", `<nav epub:type=toc>`, depth cap 8; NCX navPoint order/titles; nav over NCX fallback when no nav. resolveLink: fragment-only same chapter offset; external app-level; percent-decode; resolve `../`; invalid→null (per spec); chapter boundary clamp. Extract checks media-type `application/xhtml+xml`; caps at open: entries ≤2048, name ≤256, archive ≤2 MiB; at extract: chapter ≤1 MiB; ZIP errors→Malformed/TooLarge; duplicate entries→Malformed. Allowed paths: relative, no leading '/', no backslash, no drive, no '..' after decode, collapse '//', allow './'. `parseChapterDoc` error union `HtmlError`; full XHTML or fragment accepted; images/tables/MathML via std_html placeholders; invalid UTF-8→Malformed. Empty title→""; multiple authors joined `", "`; cover ignored v1; book slices arena lifetime.

### S10 — freeze/gates/seed

- External conformance interface per G3/R14; missing-corpus CI skip report-only; operator all three mandatory. Fuzz harness `scripts/stdlib/p5m5_fuzz.sh <module>`, seeds 10000 `-fsafe`, corpus `repro/p5m5/fuzz/<module>/`; C-reference crosscheck NONE mandatory; optional xml libxml2 only if operator supplies. Seed rotation per R15/Q7; docs per S10.5: add/update stdlib docs `xml,flow,html,dav,ws,rss,epub`, add date-parser notes to `os_time.md` (do not create `time.md`).
- **S10 gate-count ruling**: S10 is authorized to update `scripts/stdlib/check_win32_bindings.sh` §11 expected counts for the 8 plan-authorized new std modules (S2-S5 `std_xml/std_flow/std_html/std_ui_keys`; S6-S9 `std_dav/std_ws/std_rss/std_epub`), baseline 122 → final: `std files=130`, `std_*.zig=129`, `reexports=17`, `by_path=112`, `public_core=94`, `pal_modules=17`, `data_modules=1`. Document baseline 122 → 130 as expected new-module additions; no other gate/fixture/seed changes. No pre-S10 task edits this gate.

### A0 — `z9gem` live request fix

- **A0/operator ruling**: Insert Task A0 immediately after S10 (after stdlib freeze/seed v182) and before A1; app-only fix, no stdlib/seed/IRC changes. Root cause: `examples/z98/z98gem/transport.zig` opens TLS and runs TOFU/pin/expiry checks, then reads a response without sending `<url>\r\n`; real servers wait for request then close/timeout, surfacing `header-truncated`; replay's eager response hides it. After successful pin checks and before `readResponse()`, send exact `<url>\r\n` over established TLS through the existing nonblocking `tls_io` write pump + wait loop; write failure closes and sets existing `g_error = "connect"`. Extend replay hook/output (`GEM_REQ`) to capture/assert exact request bytes for initial fetch, link navigation, and redirect target, and assert no request before TOFU acceptance/refusal or expiry continuation. Keep true truncated-header fixture behavior. Tests run `tier_gem.sh`, warning-clean, app strict-C89/no-CRT gates, `git diff --check`; commit `fix(z98gem): send Gemini request before reading response`. A7 adds operator live check per its amended ruling.

### A0b — `z9gem` real-site navigation verification

- **A0b/operator ruling**: Insert Task A0b immediately after A1 (after A1 review completion) and before A2; verification-only app task, no stdlib/seed/IRC changes. A0 replay proved request bytes but did not reach real servers; A0b must perform mandatory real live navigation against `gemini://geminiprotocol.net/` and `gemini://sdf.org/` with fresh temp dir/clean `known_hosts.ini`, real TOFU accept path, real request send and response read, and follow at least one real link discovered on one page. Assert per target: no `header-truncated`, error `none`, valid 2x/redirect-resolved response, body bytes >0, rendered lines/links >0, request sent through production path, pin accepted/persisted. No replay/synthetic substitution; if network/DNS/TLS/site unavailable or navigation fails, preserve logs and STOP-present with exact diagnosis; no speculative production fix in A0b. Update README/WIN98; run warning-clean, strict-C89, no-CRT/import gates for new harness, `git diff --check`; commit `test(z98gem): verify live Gemini navigation`. A7 re-runs live check as final regression.

### A1–A7 app rulings

- **A1/R17**: CLI `z98dav <sub> [flags] args`: `ls <remote>`, `get <remote> <local>`, `put <local> <remote>`, `rm <remote>`, `mkdir <remote>`, `move <src-remote> <dst-remote>`; flags `--url` (not `--base`), `--cred FILE`, `--depth N`, `--overwrite`; `--recursive` unsupported → usage error. Env `Z98DAV_URL`, `Z98DAV_CRED`; `--cred` ini `[dav]` url/user/pass; reuse `cred.zig`; TOFU/pin/root via existing tls config path. Exit codes: 0 success, 1 local/transfer, 2 bad args/path, 3 auth/transport/HTTP, 4 partial/rejected; A5.4 uses same mapping. Get dest via `std_path83` + `reserveUnique` existing pattern (observe/pin actual `~N`; do not change path83). Directory download recursive unsupported (usage error); put local existing regular file. stdout one line per entry `"name\tsize\tdate"`, stderr errors, progress stderr only when tty, redaction test greps stdout+stderr for password. Base+path single slash, percent-encode; move src/dst remote paths.
- **A2** (P5M5UI §3 + Q/R19): Ins toggles mark current row and advances; Ctrl+A marks all visible; F5/F6 operate marked set else current row; Enter dir enters, Enter file downloads to local pane current dir and selects (no shell-open). Ctrl+Q only expands/collapses queue; F10 quits with confirm if active (“twice quit” removed). F9 modal url/user/pass/remember; validate http/https; remember writes cred; disconnect closes transport/clears remote pane. Queue keys `c` cancel selected, `r` retry failed; order active/queued/failed/done; throughput window 5 s; quit-with-active confirm modal. Conflict rename `name~1.ext`; overwrite/skip; apply-all current batch; failed reason = DavError name. Pane keys Up/Down/j/k/Home/End/PgUp/PgDn; Ctrl+L/Ctrl+R local/remote root modal. Row 38 string exact `"N active · N done · N queued   RATE   host · state"`; row 39 exact hint string `"[Tab] pane [F5] copy [F6] move [F7] mkdir [F8] del [F9] connect [F10] quit"`; modal text task-authored using these verbs. Queue virtual 5 visible rows, memory ≤64 KB, per-transfer idle timeout 120 s.
- **A3** (R18/Q8/Q12/Q16/Q20/Q21): Store formats/schemas as in A3/Q8/Q21: `feeds.ini` `[feed.N]` N from 0 contiguous max 64, values raw UTF-8 no literal newline; duplicate URL rejected; removing renumbers N and renames cache in rollback transaction. `feedNNN.dat` (NNN 3-digit) LF TSV `id,published_unix,flags,title,link,summary`; escaping `\\ \t \n \r` + `\xHH` for other <0x20/0x7F; missing summary empty field; flags bit0 read; id guid else link else FNV-1a-64 over `(title ++ 0x00 ++ published_raw)` hex16; item line order = fetch order; dedupe preserves original line position; read change in place; eviction read-first then unread, ascending line index; `published_unix` never used as fetch age; per-feed 200 cap. `refresh.state` global key=value body ordered version=1,last_attempt_unix,last_success_unix, feed.<N>.last_status, feed.<N>.failures; std_state wrapper `refresh.state` (4096 cap); `feeds.ini`/`feedNNN.dat` via new `examples/z98/common/store_big.zig` with `MAX_BIG_BYTES=65536`, identical std_state frame format, `.tp`/`.bk` siblings replacing final extension, `StoreError{OutOfMemory,TooLarge,ReadFailed,WriteFailed,CrcMismatch,RenameFailed}`, `writeBig(path,body) StoreError!void`, `readBig(arena,path) StoreError![]u8`, read bounded MAX+32, TooLarge hard reject before file creation; overflow evict/skip per policy never truncate; write sequence write .tp, close, reread verify CRC, rename current→.bk, rename .tp→current, rollback. CLI `--refresh [--feed N] [--quiet]`; exit codes per R17; resident timer 3600s spawns worker; state refresh.state. Timeouts connect 10s/total 30s; redirects cap 5; auth cred; TLS pin config; partial refresh keeps old items; malformed feed retains previous/marks feed error; recorded tier raw HTTP bytes; spawn verified resident log; CRC rollback fault injection test.
- **A4** (P5M5UI §4/R19): pager keys Space/PgDn/PgUp/Home/End, scroll default, Enter focus pager, Esc list; columns date(6) title(70) feed(12) flag(2), unread `•`, selection inverted; empty `"No items. Ctrl+R to refresh."`; goldens task-authored; `/` live title search; add modal url/title; remove confirm count; Ctrl+R background refresh progress in status; `o` QR window caption article URL; Ctrl+C clipboard failure inline attention; n/p wrap, r mark item, R confirm, read on Enter; tabs 1..9 first nine feeds, 0=All, >9 via All/feed column only (Ctrl+F picker rejected).
- **A5** (R17/Q20): library dir beside exe `LIBRARY\`; record `bookNNN.ini`; chapters `bookNNN\chNNN.xhtml`; identity SHA-256 of epub bytes from std_crypto; library id first 8 hex; same-hash update metadata; different-content same-title id suffix `~1`; remove deletes dir+record; progress offset:i64; bookmarks list offset+label; CRC+rollback per record; `--import FILE`; exit codes per R17 (corrupt container/OPF rejected; use R17 mapping); chapter filename index-based, temp+rename rollback; library API list/open/remove/updateProgress/addBookmark/listBookmarks/search. **A5 memory-budget ruling (operator option 1)**: keep S9 caps/frozen `std_epub`; z98epub **import** peak budget is `<5 MiB` (`<5242880` bytes) measured honestly as arena+GPA high-water on a valid cap-sized EPUB; z98epub **runtime reader** peak remains `<3 MiB`. Reduce/reuse fixed work buffers and size chapter/metadata arenas so valid metadata under S9 caps does not OOM; update metric/tests/README truthfully. Peak test must exercise a valid cap-sized archive (not tiny fixture).
- **A6** (P5M5UI §5/R19): Ctrl+I import dialog path input or CLI; remove confirm; live search; columns title/author/size/progress; reader header `"title · chapter"`; keys Space/PgUp/PgDn/arrows/Home/End/t/b/B/g/[/]/Ctrl+L/Esc/1..9; row38 progress; row39 hints; measure min 40 max 96 step 4; restore offset after repaginate; TOC tree modal, bookmark add prompt label, goto percent input, search results list; links numbered internal jump, external copies URL to clipboard inline notice (no epub QR), 1..9; global offset = chapter_start_offset + local, mapping table in book record; placeholders per S4.9; missing chapter inline error; import progress modal with cancel.
- **A7** (R16/R19/Q7): prepare kit rows 17→20 add `z98dav/z98feed/z98epub` each prebuilt+source variants, re-derive counts from row list not hardcode; docs carry v182 labels, QUICK_REF external-conformance section per G3, each app README argv/exit codes/config/operator gate; final review fixes only in-scope findings, out-of-scope recorded not fixed; Wine/import checks mandatory when available, otherwise print `SKIP` and report-only (never silently pass). A0b is the mandatory first live proof for `z9gem` against `gemini://geminiprotocol.net/` and `gemini://sdf.org/`; at A7, re-run the live check as final regression (explicit `SKIP` report-only only if live/hardware unavailable at A7, never substitute synthetic for A0b); note IRC already passes real hardware and remains unchanged.

### PE1/FPE1–FPE3 — post-freeze audit gate (operator ruling)

- **Gate order**: `A4 complete -> PE1 audit -> operator triage -> FPE1 -> FPE2 -> FPE3 -> A5 fix round 2/re-measure -> A6 -> A7 -> SF1 -> SF2`. A5 remains BLOCKED until PE1 is complete, operator triage is clear, and FPE1/FPE2/FPE3 are complete/review clean. Do not dispatch A5 fix work before that gate clears.
- **PE1 scope (both stdlib and app/shared core)**: Read-only audit of `sf/src/std_xml.zig`, `std_flow.zig`, `std_html.zig`, `std_ui.zig`, `std_ui_keys.zig`, `std_dav.zig`, `std_ws.zig`, `std_rss.zig`, `std_epub.zig`; S1 additive APIs in `std_http.zig`/`std_time.zig`; shared common libs added/extended in P5M5 `examples/z98/common/ui_app.zig`, `store_big.zig`, `plain_http.zig`, `tls_http.zig`, `cred.zig` additions; app core libs `examples/z98/z98dav/{dav_client,queue}.zig`, `z98feed/{store,refresh}.zig`, `z98epub/{library,book}.zig`. Exclude UI paint/orchestration (`app.zig`, `ui.zig`, `main.zig`) except ownership/integration touchpoints; existing dependencies such as `std_zip` are read-only only when implicated.
- **PE1 output**: no tracked edits and no commits; report `task-PE1-report.md` plus ledger summary; 27 final findings (PE1-001 Critical; PE1-002/003/009/015/016/018/019/020/021/022 Important; PE1-004/006/007/008/010/011/012/013/014/017/023/024/025/026 Minor; PE1-027/028 Opportunity; PE1-005 removed as false positive). Independent reviewer verifies coverage/evidence; operator triage completed by selecting all findings + opportunities.
- **FPE1/FPE2/FPE3 mapping (all findings covered)**:
  - **FPE1 (stdlib non-EPUB)**: `003,004,006,007,008,009,010,011,012,013,014,025,026,027,028(stdlib)`; no seed rotation yet, freeze stays open. Operator rulings: PE1-006 amend S3 contract/docs to reserve documented public bit7 `FLAG_LOGICAL_WRAP_SPACE`; PE1-007 enforce decoded raw href `>1024 -> TextTooLong` before base resolution; PE1-011 preserve RSS cap/error policy while reducing allocations; PE1-026 `uiAdd` false / `uiInit` `@panic("std_ui: widget flags invalid")`; PE1-027 docs + round-trip test, no semantic API change; PE1-028 cleanup stdlib unused import/TableColumn/magic guards.
  - **FPE2 (`std_epub` + seed v183)**: `001,002,028(std_epub)`; transient/reusable scratch and validated-listing reuse (additive APIs allowed while preserving existing `open`/`extractChapterRaw` compatibility where feasible), worst-case EPUB fixture + repeated-extraction benchmark; after all stdlib edits rotate seed **v183** once via existing `archive_seed.sh` flow, update CHANGELOG/QUICK_REF/A7 labels to `seed v183 (P5M5 post-audit stdlib batch)`, verify fixed point; never overwrite v182 in place.
  - **FPE3 (shared/app core + perf gate)**: `015,016,017,018,019,020,021,022,023,024,028(common/app)`; no `sf/src` edits (STOP-present if required); fix TLS connection lifetime, feed rollback/overflow, z98epub library memory/remove/record-cap/open_cap and adopt FPE2 APIs, honest production-sized app perf gate, secret wipes, cleanup. Operator ruling PE1-017: recheck deadline immediately after `net.resolve` in `plain_http`/`tls_http`; document blocking OS DNS resolution as outside 30 s hard budget; no async DNS redesign.
- **FPE execution**: fresh implementer per task, operator-authorized scope only, no opportunistic refactors, new findings ledger-only, contract/seed/budget conflicts STOP-present; regression tests/benchmarks, affected + full gates, independent review + fix loop, `git diff --check`; commit messages fixed in task sections.
- **A5 resume gate**: after FPE1/FPE2/FPE3 review clean, resume A5 from new HEAD to resolve remaining Finding 2/compact-arena record-cap ordering and adopt FPE2 APIs; re-measure honest arena+GPA peak on cap-sized, metadata-heavy, and new worst-case valid EPUBs against import `<5242880` bytes and runtime `<3 MiB` (A6). If still impossible, STOP-present with exact measurements/options; no self-raised budget.

### SF1 — final safe-mode fixture hygiene (operator ruling)

- **Placement/scope**: final task after A7 (`... -> A7 -> SF1`), targeted only. Modify only the three frozen fixtures `stdlib_bool_size_align_xmod`, `stdlib_layout_align8_xmod`, `stdlib_intcast_widen_sign_runtime_xmod` plus generic optional safe golden override support in `scripts/stdlib/run_fixtures.sh`/`run_fixtures_fast_safe.sh`; no compiler source edits, no seed rotation, no full compiler/corpus/fuzz/discovery sweep, no fixture-name special-case branch.
- **Intent**: bool/layout fixtures were only goldened under legacy `-ffast`; direct `@intCast(i32, @ptrToInt(...))` can trap correctly under `-fsafe` based on address. Sanitize their pointer-offset/stride arithmetic in `usize` before narrowing while preserving exact stdout/rc. `stdlib_intcast_widen_sign_runtime_xmod` intentionally traps under `-fsafe` (empty stdout, rc 133, panic message); document this contract and add `expected.safe.txt` (empty) + `expected.safe.rc` (`133`). Runner safe pass selects optional safe goldens when present, fast mode and other fixtures unchanged.
- **Verification**: only targeted `run_fixtures_fast_safe.sh` on these three fixture dirs using current seed v183 compiler; `git diff --check`; independent review; commit `fix(std): sanitize safe-mode fixture expectations`.

### A7 gate rebaseline / no-rerun ruling (operator)

- **Pin rebaseline authorized**: `gate_lower_depth.sh` case-5 movement is emit-rc0 pin-only movement from committed v182/v183 stdlib changes; v181 lib reproduces old pins, no compiler regression. Authorize updating only the 8 pins in `scripts/compiler/gate_lower_depth.sh` and matching `docs/sf/QUICK_REF.md` table to observed v183 values: mud `85d9542c…`/`8649a5fa…`, gol `d3511104…`/`c0d1feb7…`, lisp `6c912f0d…`/`faeef939…`, json `bde6b4cb…`/`f063fb31…`.
- **No rerun**: do not rerun `gate_lower_depth.sh`, full verification, stdlib/fixtures, fuzz, perf, app tiers, or live z9gem checks already verified after v183 rotation; A7 reuses recorded post-v183 evidence, updates report to state no rerun per operator, updates pin table only, `git diff --check`, and commits A7 task files.

### SF2 — final legacy fixture catch-hygiene (operator ruling)

- **Placement/scope**: final task after SF1 (`... -> A7 -> SF1 -> SF2`), targeted only. Modify only `examples/z98/common/tests/ui_event_test.zig`, `examples/z98/z98wall/tests/cache_test.zig`, `examples/z98/z98wall/tests/fetch_test.zig`; no compiler/seed/other app edits, no full compiler/gates/corpus/stdlib rerun.
- **Root cause**: D34/F9 commit `f609df42` (2026-12-16, ancestor of P5M5 baseline `d0fb77a4`) introduced `catch fallback can continue without a value required by this catch` and `type mismatch in catch fallback -- fallback type may not be compatible with the catch payload type`. P5M5 `d0fb77a4..HEAD` changed only `sf/src/std_*.zig` (no semantic analyzer/lower/compiler); these three fixture files last changed 2026-12-09..14 before P5M5 and are stale fixture incompatibilities, not P5M5 regressions. SF2 records this provenance.
- **Fixes**: `ui_event_test.zig:593-596` replace wrapper `std.os.exit(1)` catch fallback with direct D34-allowed terminator (`@exit(1)`/`@panic`) preserving message/exit; `cache_test.zig:325,391` resolve `[]const u8` fallback vs `readAll []u8` (correct mutable type or direct terminator); `fetch_test.zig:439,498` resolve mutable `[]u8` vs const string fallback (mutable empty slice or direct terminator). No compiler behavior changes.
- **Verification**: targeted tiers only `tier_ui_gfx.sh`, `tier_wall_collection.sh`, `tier_wall_fetch.sh` with seed v183; `git diff --check`; independent review; commit `fix(z98): repair D34-invalid catch fallbacks in test fixtures`.

### Withdrawn/reverted answers (do not implement)

- `std_http.Transport` field; `Client.transport/redirect`; `propfindDepth1(ResponseSink)`; `del`; out params on mkcol/delete/move/copy; `EntrySink.entry_fn` (use `emit_fn`); custom `RedirectPolicy{max,allow_downgrade,strip_auth_on_cross_host}`; `httpRequestRedirectOver` in std_dav or `NO_FOLLOW` passed to it.
- `std_sha1` module; `std_rss.ArrayListUnmanaged`; public `Item{id,summary,flags}`; `Asm`; `Feed` missing `description/format`; `FeedParser.failed: bool`.
- `HrefTooLong`, href cap 2048, removal of `TooManyInlines`; 4096 EPUB entries / 2 MB chapter; `EpubLink.external`; `resolveLink` Malformed-on-invalid.
- `Widget.model` field / struct defaults; `.z98` filenames; `std_ui` `entry_fn`; `scripts/conformance/run_external.sh`; `scripts/rotate_seed.sh`; `scripts/perf/`, `scripts/fuzz/`, `fixtures/fuzz/`; `.tmp/.bak` appended naming; inline `crc32=` line; `US-ASCII`/`UTF8`/`LATIN1`; no streaming requirement; shell-open on Enter; Ctrl+F feed picker; epub external QR; `--base`/`Z98DAV_BASE`; alternate exit-code mapping; `oldest read then oldest fetched` old wording.
- Q18 `allow_host_suffix = false` (must be `""`) and `Authorization` enforcement via `forward_sensitive_headers` (host pin/https latch enforce it).
