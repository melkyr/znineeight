# P5M5 Wire-Up + UI Implementation Plan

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

### Task A1: `z98dav` CLI and protocol client

**Files:**
- Create: `examples/z98/z98dav/main.zig`, `cli.zig`, `dav_client.zig`, `README.md`, `tests/tier_dav.sh`, `tests/dav_test.zig` + fixtures; reuse `common/tls_http.zig`, `cred.zig`, `plain_http.zig`, `mock_http.zig`, `cli.zig`, `app_boot.zig`.

**Interfaces:**
- Consumes: `std_dav`, S1 `std_http` helpers, `std_time` dates, `common/tls_http`/`plain_http`/`cred`, `std_path83`.
- Produces: `z98dav ls|get|put|rm|mkdir|move` with pinned usage/flags (`--url`, `--cred`, documented env/credential file names), TOFU/plain TLS policy, streaming upload/download, `std_path83` local destination sanitization with unique names, documented exit codes (0 success, 1 local/transfer failure, 2 bad args/path, 3 auth/transport/HTTP status, 4 partial/rejected), recorded tier.

- [ ] **Step 1:** Write RED recorded tests for CLI args/exit codes, Basic auth/credential redaction, directory URL redirect, listing/GET/PUT/mkdir/delete/move, streaming, traversal/percent-encoded href, collision/8.3 local names, 401/412, missing creds.
- [ ] **Step 2:** Implement CLI on frozen `std_dav`; app never parses wire; enforce unique sanitized local writes and secret redaction.
- [ ] **Step 3:** Run recorded tier, measure `z98dav` peak <1 MB for 1000-entry listing/listing ≤64 KB; no-CRT cross-build/import gate; commit: `feat(z98dav): add CLI and WebDAV client`.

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

### Task A5: `z98epub` import and library store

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

**Execution recommendation:** Subagent-driven development — fresh implementer + independent reviewer per task; stdlib interfaces shared and app UI depends on frozen contracts.
