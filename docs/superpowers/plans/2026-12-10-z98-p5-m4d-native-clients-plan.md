# P5-M4D Native Clients Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the final P5-M4 clients — `z98gem`, `z98irc`, `z98print` — on a shared cell-native `std_ui`, with all stdlib work completed and frozen before app work.

**Architecture:** One stdlib phase followed by one app phase. Part A adds `std_ui`, the `std_gfx` scroll path, TLS TOFU/line-framing/HTTP prerequisites, and the pure Gemini/IRC/IPP/PS/PWG codecs. The std surface is frozen at seed v175, or v176/v177 if the fallback or compiler contingency is invoked. Part B adds the three apps, the app-common UI adapter, PixelSource/z98shot, kit, and docs. No stdlib edits after Part B starts.

**Tech Stack:** Z98 subset, C89 emission, 32-bit/Win9x/no-CRT, `std_gfx` cell grid, stdlib arenas/fixed buffers, TLS 1.3, IRC, Gemini, CUPS/IPP, PWG Raster, PostScript.

**Spec:** `docs/superpowers/specs/2026-12-10-z98-p5-m4d-native-clients-design.md` (self-contained; no external discussion documents are required).

## Global Constraints

- Start from seed v174: fixed point `1a42993a219f5f402bd906503ba814d5`; 106 `std*.zig` / 105 `std_*.zig` / 17 re-exports / by-path 88; 434 fixture dirs.
- Part A adds six modules: `std_ui`, `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, `std_pwg`.
- Preferred freeze: v175 after all Part A work: **112 std files / 111 `std_*.zig` / 17 re-exports / by-path 94 = 82+11+1**; **443 fixture dirs**.
- Fallback if the foundation must freeze separately: v175 foundation 107/106/17/89 (438 dirs), v176 codecs 112/111/17/94 (443 dirs). Compiler contingency: v176 after the preferred v175 freeze; v177 only after the fallback v176 freeze.
- No new re-exports; new modules are imported by path.
- No app feature work until the std surface is frozen; mechanical `TlsConfig` initializer updates for the new fields are allowed in Part A. No stdlib edits after the freeze.
- Z98 constraints: no methods, generics, traits, closures, or `comptime`; no optional function-pointer calls; no struct-field defaults; explicit error sets; fixed arrays; caller-owned arenas; no hidden heap.
- Display text is ASCII 32–126; clipboard is CP1252; storage/URL/wire is original UTF-8. `Cell.attr` is reserved/zero in v1.
- Default grid 100×40; comfortable minimum 80×30; absolute floor 80×25 with compact layout down to the floor. 8×16 cell metrics.
- TOFU replaces chain trust, never key possession. CertificateVerify is still verified in `.tofu`.
- Hardware/Win98/OWC/MSVC/live Gemini/Libera/CUPS runs are operator-only PENDING. CI uses pure codecs and recorded transport replay.
- Use `edit`/`fastedit` for source changes; no Python/sed/awk source rewrites; no push; no merge without operator approval.
- New stdlib fixtures and all app builds/tiers run `-fsafe`; each Task 1-13 fixture run also executes under `-fsafe` via `run_crypto_safe.sh` or a direct `-fsafe` build, and `tier_common.sh` uses `-fsafe`. The existing canonical stdlib full gate (`run_fixtures.sh`/crosscheck) and the seed fixed-point recipe use `-ffast`; those are the only mandated exceptions until D36 is fixed. Do not claim a `-ffast` app build.

## Operator Amendment 2026-12-11 — Part A reopen

- Task 14 froze v175 for the initial Part A pass. Task 15 exposed a D38 recurrence: `std_ui.MAX_CELLS` (4000), `std_gfx.MAX_CELLS` (20000), and `std_qr.MAX_CELLS` (1681) collide. D38's documented workaround is unique-prefix top-level constants; import order is not the workaround.
- The operator authorized a Part A reopen. Task 14A applies the D38 workaround plus the accepted Important stdlib fixes; Task 14B re-freezes **v176** with **444 fixture dirs**. Task 15A hardens app-common PixelSource/text folding before app work resumes.
- Final Part A counts remain **112/111/17/94 = 82+11+1**; the added D38 import-order regression fixture raises the pin count to **444**. No new re-exports.
- After Task 14B, the current seed is **v176**; later Tasks 16-21 reference v176, not v175/v176 contingency text. The Task 8A fallback and v177 text remain historical.

## Review Focus

1. **TOFU with a valid certificate but no private key**: `.tofu` must accept chain trust bypass only, and CertificateVerify must still fail for an attacker replaying a pinned certificate.
2. **TLS line framing over partial records**: split records, trailing CR, exact-multiple overflow, and overlong IRC lines must not lose or reinterpret bytes.
3. **UI token/theme/diff**: theme changes must dirty every cell; empty diff must skip `begin`/`end`; focus/selection tokens must survive theme switches.
4. **IPP/PWG binary correctness**: operation-attribute ordering, `1setOf`, request-id progression, 1796-byte PWG header, and text/image format negotiation.
5. **IRC correctness**: casefold per ISUPPORT, CAP LS 302 multiline, SASL PLAIN, overlong continuation discard, and 10k-message bounded scrollback.

---

**Test event format:** `--test-events <path>` reads ASCII lines `kind target ch code mods x y button clicks wheel cmd now_ms cols rows`; blank lines and `#` comments are ignored. App tiers ship `events.txt`; the TOFU tiers (`z98gem`, `z98print`) copy `known_hosts.ini` into the test cwd before each run.

---

### Task 0: Preflight and source-truth sync

**Files:**
- Modify: `sf/docs/std_lib/gfx.md`
- Create: `docs/superpowers/specs/2026-12-10-z98-p5-m4d-preflight.md` (read-only evidence report, optional)
- Inspect: `sf/src/std_gfx.zig`, `sf/src/std_gfx_pal.zig`, `sf/src/std_tls.zig`, `sf/src/std_tls_io.zig`, `sf/src/std_stream.zig`, `sf/src/std_http.zig`, `sf/src/std_base64.zig`, `sf/src/std_x509.zig`

**Interfaces:**
- Consumes: seed v174 baseline.
- Produces: corrected `gfx.md`; recorded baseline counts; no product code.

- [ ] **Step 1: Record baseline.** Build from v174; confirm fixed point, 106/105/17/88, 434 dirs, and current 30/30 matrix baseline.
- [ ] **Step 2: Re-derive gfx facts.** Confirm `gfxEndFrame` clean skip, `gfxBeginFrame` DC reacquire, existing `focus_lost`/`focus_gained`, 95-glyph range, `gfxFillRect` one-pixel frame, no `gfxScroll`, and memory-mode no-color behavior.
- [ ] **Step 3: Update `gfx.md`.** Replace stale present/focus/EventKind claims with source-accurate text. No code change.
- [ ] **Step 4: Record blockers.** Note missing peer fingerprint/trust mode, no TLS line reader, `Expect` without wait, `std_http1` being server-only, and existing `std_base64`.
- [ ] **Step 5: Commit.** `docs(p5m4d): sync gfx truth and preflight`

### Task 1: `std_ui` contracts and token model

**Files:**
- Create: `sf/src/std_ui.zig`
- Test: `repro/mi_matrix/stdlib_ui_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`
- Modify: `scripts/stdlib/check_win32_bindings.sh`

**Interfaces:**
- Produces: `Cell`, `ThemeToken`, `WidgetKind`, `Dock`, `Widget`, `WidgetState`, `UiEventKind`, `UiEvent`, `UiBackend`, `ItemSource`, `Ui`.
- `Cell = struct { ch: u8, fg: u8, bg: u8, attr: u8 }`; `attr` stays 0.
- Tokens 0–15 exactly as the design; `bright` is reserved/unused.
- `UiBackend` fields: `ctx`, `metrics`, `begin`, `rect`, `draw`, `scroll`, `end`, `clip_set`, `clip_get`, `title`; all plain `fn`.
- `WidgetState` includes edit gap/cursor/text_len, list/textarea scroll/selection, drag, last-click, hover/focused/pressed.
- `Ui` owns 64 widgets and 64 states; no allocation after init; `uiAdd` returns `false` when full.
- Public entry points are free functions, not methods: `uiInit(out: *Ui, backend, arena, widgets: []const Widget) void`, `uiAdd(ui, widget) bool`, `uiDumpCells(ui, out) usize`, `uiResetDirty(ui)`. `uiHandle(ui, ev)`, `uiDraw(ui, now_ms) bool`, and `uiThemeChanged(ui)` land in Tasks 3-4.
- `UiEvent` carries app-supplied `now_ms` for time-based behavior.
- `Widget.flags` bits: focusable=1, read-only=2, hidden=4, default=8, disabled=16; all other bits zero.

- [ ] **Step 1: Write the failing contract fixture.** Assert `@sizeOf(Cell) == 4`, token count 16, `@sizeOf(WidgetState) <= 72` (the drag timestamp added four bytes), construct a `UiBackend` literal that initializes all nine callbacks plus `ctx` and invoke each through stubs, assert `uiAdd` returns false on the 65th widget, assert `uiInit` zeroes states/front/back/counters/scroll/now_ms/modals/last_activity/dirty_all, assert flag bits reject unknown values, and assert the token table is exact.
- [ ] **Step 2: Run the fixture.** Expected: missing `std_ui` symbol.
- [ ] **Step 3: Implement the contracts.** Fixed structs/arrays; no allocation; explicit errors. Update `check_win32_bindings.sh` to 107/106/17/89/77/11/1 now that `std_ui` exists.
- [ ] **Step 4: Run the fixture and binding gate.** Expected: fixture PASS; binding gate OK at the new count.
- [ ] **Step 5: Commit.** `feat(std): add std_ui contracts`

### Task 2: `std_ui` layout, dock solver, and token grid

**Files:**
- Modify: `sf/src/std_ui.zig`
- Test: `repro/mi_matrix/stdlib_ui_xmod/main.zig` and `expected.txt`

**Interfaces:**
- Consumes: Task 1 types.
- Produces: `uiLayout(ui)`, `uiHitTest(ui,x,y) ?u16`, `uiDumpTree(ui,out) usize`, widget rect fields; `uiDumpTree` emits declaration-order id/kind/rect lines; `uiDumpCells` is consumed from Task 1.
- Layout order: top, bottom, left, right, fill; one pass; no flexbox.
- 100×40 default; 80×30 comfortable minimum; 80×25 absolute floor with compact layout; pane minimum 20×3 then a muted `pane too small` stub; resize updates `Ui.cols/rows` and clamps above 100×40.

- [ ] **Step 1: Write layout fixture.** Three panels with top/left/fill and a 100×40 grid; assert exact rects, hit-test identity, hidden-flag layout exclusion, token dump, widget-tree dump order, and resize/clamp across 80×30 minimum, 80×25 floor, 80×26/80×27/80×29 compact widths, and pane stub.
- [ ] **Step 2: Run.** Expected: missing layout/hit-test.
- [ ] **Step 3: Implement dock solver and token dump.** Use `i32` math; clamp; no overflows.
- [ ] **Step 4: Run.** Expected: PASS; no trailing-whitespace in golden.
- [ ] **Step 5: Commit.** `feat(std): add std_ui dock layout`

### Task 3: `std_ui` dirty diff, frame skip, and scroll

**Files:**
- Modify: `sf/src/std_ui.zig`
- Test: `repro/mi_matrix/stdlib_ui_xmod/main.zig`
- Modify: `repro/mi_matrix/stdlib_ui_xmod/expected.txt`

**Interfaces:**
- Consumes: Task 2 layout.
- Produces: `uiSetScroll(ui,x,y,w,h,dy)`, `uiDraw(ui, now_ms) bool`, `uiThemeChanged(ui)`, dirty run emission, `scroll` emission, `begin/end` skip.
- Empty diff skips `begin` and `end`; dirty diff emits runs; `uiThemeChanged` marks all; resize marks all; vertical scroll uses `UiBackend.scroll`. Scroll is detected before drawing: on `true`, shift both ghosts first, then draw the new frame into back and emit exposed rows; on `false`, do not shift, draw normally, and full-diff the rectangle.

- [ ] **Step 1: Write frame fixture.** Clean frame emits 0 runs and 0 begin/end; one cell change emits one run; `uiThemeChanged` forces all 4000 cells to emit even though tokens are unchanged; the same holds after a resize; `uiSetScroll` + successful scroll shifts both ghosts before drawing and emits exposed rows; failed scroll falls back to a full diff; `uiResetDirty` clears pending dirty state. The non-pure-shift/double-shift regression is Task 4 because Task 3 has no renderer seam.
- [ ] **Step 2: Run.** Expected: missing draw/skip.
- [ ] **Step 3: Implement scroll-before-draw front/back diff.** No `gfxClear`; no per-frame allocation.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(std): add std_ui dirty diff and scroll`

### Task 4: `std_ui` widgets, focus, modal, input

**Files:**
- Modify: `sf/src/std_ui.zig`
- Create: `sf/docs/std_lib/ui.md`
- Test: `repro/mi_matrix/stdlib_ui_xmod/main.zig`
- Modify: `repro/mi_matrix/stdlib_ui_xmod/expected.txt`

**Interfaces:**
- Produces: panel/label/button/edit/list/textarea/scrollbar/tabs/splitter behavior; `uiHandle(ui,ev)`; `uiReplay(ui, events: []const UiEvent) void`; the widget renderer that paints the new frame into `back` after any successful scroll ghost shift.
- Edit widgets use `edit_buf`/`edit_cap` and UI-owned gap/cursor/selection.
- Modal stack depth 2; focus trap; Enter default; Esc cancel; background dim.
- Tab/Shift-Tab focus; wheel under cursor; 3 lines/notch; double-click 400 ms; drag capture-tolerant; caret hides after 3 s without `now_ms` activity and on focus loss.

- [ ] **Step 1: Write widget/input fixture.** Exercise edit insert/delete, gap movement, focus cycle, disabled focus/click exclusion and disabled token rendering, modal Enter default/Esc cancel/background dim, wheel routing, double-click at fixed `now_ms` values, 2 s drag expiry, drag end on mouse-up and elsewhere mouse-down, hidden-widget hit exclusion, timer event, caret 3 s/focus-loss hiding, mods mask (shift/ctrl tested; alt/meta bits defined but not sourced by std_gfx; all-other-zero), `uiReplay` equivalence with direct `uiHandle` calls, and a frame that differs from a pure shift does not double-shift content after the renderer paints into `back`.
- [ ] **Step 2: Run.** Expected: missing handlers.
- [ ] **Step 3: Implement widgets and input routing.** Fixed state only; no hidden allocation.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(std): add std_ui widgets and modality`

### Task 5: `std_gfx` scroll and docs

**Files:**
- Modify: `sf/src/std_gfx.zig`
- Modify: `sf/src/std_gfx_pal.zig`
- Modify: `sf/src/std_win32_gdi.zig`
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Modify: `scripts/stdlib/check_win32_bindings.sh`
- Modify: `sf/docs/std_lib/gfx.md`
- Test: `repro/mi_matrix/win_m4d_gfx_scroll_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Do not pin in `scripts/stdlib/expected_dirs.txt`; this is a Windows-only cross fixture, like existing `win_*` fixtures.

**Interfaces:**
- Produces: `gfxScroll(g: *Gfx, x: u32, y: u32, w: u32, h: u32, dy: i32) bool`.
- Memory mode shifts cells; GDI windowed mode uses `ScrollDC`; DirectDraw returns `false` so `std_ui` falls back to full diff. `ScrollDC` is USER32, not GDI32: add the declaration to `std_win32_gdi.zig` (DC/blit family owner), add it to `USER32_ALL` in `check_win9x_imports.sh`, and add it to `GDI_SYMBOLS`/`EXPECTED_SIG` in the binding script with signature `stdcall|*void,i32,i32,*void,*void,*void,*void|i32`. Dirty state remains coherent. Every successful `gfxScroll` path also shifts `s.cells`; `gfxDumpGrid` is tested after a GDI scroll.
- Windowed `std_gfx` sizes the client/offscreen/back surfaces from `cols×8` by `rows×16`, including the 100×40 default (800×640), and updates `last_client_w/h` after its own resize so `pollEvent` does not clip the grid.
- Update the `std_win32_gdi.zig` header comment: it remains the shared DC/blit owner and now also owns USER32 `ScrollDC`.
- `gfx.md` documents actual focus events, clean skip, DC cost, 95 glyphs, scroll.

- [ ] **Step 1: Write failing Windows cross fixture.** Memory grid 4×4 shift by +1 and -1; GDI windowed path; forced DirectDraw path via test-only `Z98_GFX_FORCE_DDRAW=1` returns false; 100×40 open/resize is 800×640 with no clipping; post-GDI-scroll `gfxDumpGrid` matches the shifted cells.
- [ ] **Step 2: Run.** Expected: missing `gfxScroll` or wrong sizing.
- [ ] **Step 3: Implement scroll/sizing in `std_gfx` and PAL plus the binding owner/whitelist.** Handle bounds, zero dimensions, DirectDraw fallback, cell-buffer shift, and 100×40 sizing; keep `last_client_w/h` coherent after programmatic resize.
- [ ] **Step 4: Run.** Expected: cross fixture PASS; existing gfx fixtures unchanged; binding gate OK.
- [ ] **Step 5: Commit.** `feat(std): add gfx cell scroll`

### Task 6: TLS trust modes and peer identity

**Files:**
- Modify: `sf/src/std_tls.zig`
- Modify: `sf/src/std_tls_io.zig` if a wrapper is needed
- Modify: `sf/docs/std_lib/tls.md`
- Test: `repro/mi_matrix/stdlib_tls_tofu_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`
- Modify: all active `TlsConfig` initializers in `sf/src`, `examples/z98`, `repro/mi_matrix`; historical `release/staging/*` snapshots are out of scope.

**Interfaces:**
- Produces: `TrustMode = enum(u8){ca=0, tofu=1}`, `TlsConfig.trust_mode: TrustMode`, `tlsPeerFingerprintSha256(s,out) bool`, `tlsPeerNotAfter(s) i64`.
- `.ca` unchanged. `.tofu` skips chain trust, parses leaf, stores fingerprint/not_after, and still verifies CertificateVerify.
- Explicit `trust_mode` in every initializer; compiler rejects field defaults.

- [ ] **Step 1: Write TOFU fixture.** Self-signed leaf with an empty store, fingerprint match, mismatch, expired warn, valid CertificateVerify, invalid CertificateVerify, `peer_cert_valid`, and no-cert `tlsPeerFingerprintSha256` false / `tlsPeerNotAfter` 0.
- [ ] **Step 2: Run.** Expected: missing trust mode/accessors.
- [ ] **Step 3: Implement.** Store `peer_fingerprint`, validity, `peer_not_after`, and `peer_cert_valid`; reset them in `tlsInit`; skip chain only in `.tofu`; keep CertificateVerify.
- [ ] **Step 4: Run.** Expected: PASS; all existing TLS fixtures still pass with `.ca`.
- [ ] **Step 5: Commit.** `feat(std): add TLS TOFU trust`

### Task 7: TLS line reader

**Files:**
- Modify: `sf/src/std_stream.zig`
- Modify: `sf/docs/std_lib/io.md`
- Test: `repro/mi_matrix/stdlib_tls_line_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `ByteSource = struct { ctx:*void, read_fn: fn(*void, []u8) i32 }` (`>0` bytes, `0` would-block, `<0` closed/error) and `TlsLineReader = struct { source: ByteSource, buf:[8192]u8, len:usize, pending_cr:bool, overflow_cont:bool }`, `tlsLineReaderInit(source) TlsLineReader`, `tlsLineReaderRead(out) ![]const u8`; synchronous read; no async suspension.
- Preserve LF/CRLF, final unterminated line, boundary CR, exact-multiple overflow, overlong prefix + continuation.

- [ ] **Step 1: Write line fixture.** Split TLS record, would-block before/after CR and overflow, CR at boundary, exact-multiple, 8192-byte line, overlong continuation discard, retry state preservation.
- [ ] **Step 2: Run.** Expected: missing reader.
- [ ] **Step 3: Implement reader over byte source.** Reuse existing line contract; no duplicate async machinery.
- [ ] **Step 4: Run.** Expected: PASS; `FileLineReader`/`SocketLineReader` regressions pass.
- [ ] **Step 5: Commit.** `feat(std): add TLS line reader`

### Task 8: HTTP 100-continue and IPP transport

**Files:**
- Modify: `sf/src/std_http.zig`
- Modify: `sf/docs/std_lib/http.md`
- Test: `repro/mi_matrix/stdlib_http_continue_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `ContinueWait = struct { ctx: *void, wait_fn: fn(*void, u32) bool }` and `httpRequestBodyContinueOver(..., timeout_ms: u32, wait: *const ContinueWait, ...)`; existing `httpRequestBodyOver` and upload callers keep immediate-body behavior; binary POST with `Content-Type`/`Content-Length`/401.
- Plain IPP uses the opt-in path; TLS/TOFU transport stays in `examples/z98/common/tls_http.zig` and supplies the same wait seam. `std_http1` remains server-only.

- [ ] **Step 1: Write fixture.** 100 → body; final response before 100 → no body; timeout; 401; binary body; existing `httpPut`/`httpRequestBodyOver` regression.
- [ ] **Step 2: Run.** Expected: body sent before 100 on the new API.
- [ ] **Step 3: Implement opt-in wait.** Preserve existing streaming body paths; call `wait.wait_fn` with the remaining caller timeout before each read; fail closed default; do not change existing callers.
- [ ] **Step 4: Run.** Expected: PASS; existing HTTP/TLS fixtures pass.
- [ ] **Step 5: Commit.** `feat(std): wait for 100-continue`

### Task 8A: Conditional foundation freeze

Use only if the operator invokes the fallback; otherwise skip.

**Files:**
- Modify: `scripts/stdlib/check_win32_bindings.sh`, `scripts/stdlib/expected_dirs.txt`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh`
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`

**Interfaces:**
- Counts: 107/106/17/89 = 77+11+1; 438 dirs.
- Produces: foundation seed v175. Task 14 then freezes v176 at 112/111/17/94 and 443 dirs.

- [ ] **Step 1: Set fallback binding contract.** 107/106/17/89/77/11/1 before any gate.
- [ ] **Step 2: Pin 438 dirs and run the gate.** Full stdlib gate, safe gates, crosscheck, binding, emit.
- [ ] **Step 3: Freeze v175.** Archive/zip/manifest; verify lib byte-identity and fixed point.
- [ ] **Step 4: Update docs.** Foundation counts and v175 provenance.
- [ ] **Step 5: Commit.** `chore(p5m4d): freeze foundation seed v175`

### Task 9: `std_gemini`

**Files:**
- Create: `sf/src/std_gemini.zig`
- Create: `sf/docs/std_lib/gemini.md`
- Test: `repro/mi_matrix/stdlib_gemini_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `GeminiLineKind`/`GeminiLine`, `geminiHeader(src, meta, consumed) ?u16`, `geminiLines(src, out) ?usize`, `geminiResolveUri(base, ref, out) ?[]const u8`, `geminiRedirect(status, meta, current, next) ?[]const u8`, URI parse/percent-encoding, `text/gemini` typed lines and links.
- ASCII host; IDN reject in v1. No sockets.

- [ ] **Step 1: Write fixture.** All status classes, 1024-byte meta, `geminiRedirect` target resolution, `geminiResolveUri`, all six line types, preformat toggle, cached render lines, percent encoding, IDN reject.
- [ ] **Step 2: Run.** Expected: missing module.
- [ ] **Step 3: Implement pure codec.** Caller buffers; fixed arrays.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(std): add Gemini codec`

### Task 10: `std_irc`

**Files:**
- Create: `sf/src/std_irc.zig`
- Create: `sf/docs/std_lib/irc.md`
- Test: `repro/mi_matrix/stdlib_irc_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `IrcMessage`, `IrcIsupport`, `ircParseLine`, `ircCasefold`, `ircIsupport`, `ircCapAccumulate`, `ircCtcp`, `ircMircRuns`, `ircSaslPlain` via `std_base64`.
- 512/8192 line caps; overlong continuation discard; no sockets.

- [ ] **Step 1: Write fixture.** Tags, tag escaping, prefix, 15 params, trailing, 512-byte and 8192-byte caps, casefold vectors, all 11 ISUPPORT tokens, CTCP, DCC ignore, mIRC RLE, CAP multiline, overlong discard, base64 vector.
- [ ] **Step 2: Run.** Expected: missing module.
- [ ] **Step 3: Implement pure codec.** Use `std_base64`, no new encoder.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(std): add IRC codec`

### Task 11: `std_ipp`

**Files:**
- Create: `sf/src/std_ipp.zig`
- Create: `sf/docs/std_lib/ipp.md`
- Test: `repro/mi_matrix/stdlib_ipp_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `Attr = struct { group: u8, name: []const u8, value_tag: u8, value: []const u8 }`, `IppResponse = struct { major: u8, minor: u8, status: u16, request_id: u32, attrs: []Attr }`, `ippEncode(out, operation, request_id, attrs) ?usize`, `ippDecode(src, resp, attrs) ?usize`, operation/status parsing, value tags, group/set handling, CUPS operations.
- Operation attributes `attributes-charset`/`attributes-natural-language` first; request-id is caller-supplied and must be nonzero. The app increments per connection.

- [ ] **Step 1: Write fixture.** Round-trip, `1setOf`, nested groups and group delimiters, every listed value tag, truncated input, trailing bytes, full-buffer consumption, attribute order, request-id/status passthrough and zero reject, and each listed CUPS operation.
- [ ] **Step 2: Run.** Expected: missing module.
- [ ] **Step 3: Implement pure codec.** Bounds-checked; consume the whole buffer; skip large unknown values without allocation.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(std): add IPP codec`

### Task 12: `std_ps`

**Files:**
- Create: `sf/src/std_ps.zig`
- Create: `sf/docs/std_lib/ps.md`
- Test: `repro/mi_matrix/stdlib_ps_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `PsPage = struct { width_pt:u32, height_pt:u32, cell_w_pt:u32, cell_h_pt:u32, font_size_pt:u32 }`, `psBegin(page,out)?usize`, `psText(page,x_cells,y_cells,text,out)?usize`, `psEnd(out)?usize`.
- `psBegin` writes the Level 2 header and selects Courier at `font_size_pt`; `psText` writes one `moveto`/`show` line with top-left cell coordinates converted by `cell_w_pt`/`cell_h_pt` (`y` from the top); `psEnd` writes `showpage` and trailer. Escape `(`, `)`, `\` with a backslash. Caller buffer; append and return bytes written or `null` if too small.

- [ ] **Step 1: Write byte golden.** Known text page with `(`, `)`, `\` exercising `psBegin`, `psText`, `psEnd`.
- [ ] **Step 2: Run.** Expected: missing module.
- [ ] **Step 3: Implement renderer.** Caller buffer; no allocation; exact API above.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(std): add PostScript text`

### Task 13: `std_pwg`

**Files:**
- Create: `sf/src/std_pwg.zig`
- Create: `sf/docs/std_lib/pwg.md`
- Test: `repro/mi_matrix/stdlib_pwg_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `PwgPage = struct { width:u32, height:u32, dpi:u32 }` with `dpi` required to be 600, `pwgHeader(page: PwgPage, out) usize` for the 1796-byte page header, and `pwgRow(page: PwgPage, row: u32, rgb: []const u8, out) usize` for one 8-bit sRGB row; never allocate or materialize a full page.

- [ ] **Step 1: Write 2×2 golden and full-page bounds fixture.** Assert exact header size/row output and 5100×6600 row-count/size arithmetic using a single row buffer; do not allocate a full page.
- [ ] **Step 2: Run.** Expected: missing module.
- [ ] **Step 3: Implement header and row encoders.** No hidden allocation.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(std): add PWG raster encoder`

### Task 14: Part A gate and seed freeze (v175, v176, or v177)

**Files:**
- Modify: `scripts/stdlib/check_win32_bindings.sh`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh`
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`

**Interfaces:**
- Counts: 112/111/17/94 = 82+11+1; 443 dirs.
- Fallback split (only if Task 8A ran): v175 foundation 107/106/17/89, 438 dirs; v176 112/111/17/94, 443 dirs. Preferred-path contingency is v176; fallback-path contingency is v177.

- [ ] **Step 1: Update binding contract before gate.** Set expected 112/111/17/94/82/11/1.
- [ ] **Step 2: Run full gate and safe gates.** Expect fixtures PASS, crosscheck 10/10, binding OK, emit 9/9.
- [ ] **Step 3: Freeze seed.** Archive zip and manifest; verify byte-identical to `sf/src`, fixed point unchanged.
- [ ] **Step 4: Update docs and counts.** Seed facts, new module list, no post-freeze stdlib edits.
- [ ] **Step 5: Commit.** `chore(p5m4d): freeze stdlib and rotate seed v175`; use a v176 commit for the preferred-path compiler contingency or the Task 8A fallback; use v177 only if the fallback path needed a compiler contingency.

### Task 14A: Part A reopen — D38 and std_ui/TOFU/IPP fixes

**Files:**
- Modify: `sf/src/std_ui.zig`
- Modify: `sf/src/std_gfx.zig`
- Modify: `sf/src/std_qr.zig`
- Modify: `sf/src/std_ipp.zig`
- Modify: `sf/src/std_http.zig`
- Modify: `sf/docs/std_lib/ui.md`, `sf/docs/std_lib/gfx.md`, `sf/docs/std_lib/http.md`, `sf/docs/std_lib/ipp.md`, `sf/docs/std_lib/io.md`
- Modify: `examples/compiler_defects.md`
- Modify: `repro/mi_matrix/stdlib_ui_xmod/{main.zig,expected.txt}`
- Modify: `repro/mi_matrix/stdlib_tls_tofu_xmod/{main.zig,expected.txt}`
- Modify: `repro/mi_matrix/stdlib_qr_encode_xmod/main.zig`
- Modify: `repro/mi_matrix/stdlib_qr_large_xmod/main.zig`
- Modify: `examples/z98/qrtool/tests/qr_core_test.zig`
- Create: `repro/mi_matrix/stdlib_ui_qr_order_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- D38 workaround: rename top-level `MAX_CELLS` to unique names in all three modules: `UI_MAX_CELLS`, `GFX_MAX_CELLS`, `QR_MAX_CELLS`; update every use and fixture. Do not rely on import order. Extend D38 with this recurrence and the new hostile-order fixture.
- `std_ui`: omitted panels below 20x3 get a one-row muted `pane too small` stub at their dock edge, without consuming layout space; hit-test excludes panel rects with `h < 3`. Pending scroll is ignored when `dirty_all` is set (one full redraw, never backend scroll plus full redraw). Background drag state updates are gated by `pointerAllowed`.
- `std_ui` fixture adds rendering/state coverage for textarea, scrollbar, tabs, list selection, pressed/hover/selected, and the pane stub.
- `std_ipp`: encoder rejects an attribute list whose first two entries are not exactly `attributes-charset` then `attributes-natural-language`.
- `std_http`: `connFill` returns `error.Timeout` when the remaining caller deadline is 0 before calling `wait_fn`.
- `stdlib_tls_tofu_xmod`: invalid CertificateVerify uses an allowed scheme with a tampered signature (not forbidden PKCS#1 v1.5).
- `io.md`: document that `tlsLineReaderRead(out)` uses `out` as source scratch and the returned line aliases the reader's internal 8192-byte buffer.

- [ ] **Step 1: Add failing regression coverage.** D38 UI/QR order fixture; pane stub; scroll+dirty; modal drag; textarea/scrollbar/tabs/list states; TOFU allowed-scheme tamper; IPP attribute order; HTTP zero remaining.
- [ ] **Step 2: Run.** Expected: failures matching the old behavior.
- [ ] **Step 3: Implement the fixes.** Use unique-prefixed constants, checked/explicit conditions, no new allocation.
- [ ] **Step 4: Run.** Expected: focused fixtures PASS under `-ffast` and `-fsafe`; existing UI/GFX/QR/IPP/HTTP/TLS fixtures pass; pin count 443 -> 444.
- [ ] **Step 5: Commit.** `fix(std): reopen part A for D38 and UI invariants`

### Task 14B: Re-freeze Part A seed v176

**Files:**
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh`
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`

**Interfaces:**
- Counts: 112/111/17/94 = 82+11+1; 444 dirs.
- Produces seed **v176**. Binding counts are unchanged.

- [ ] **Step 1: Run full gate and safe gates.** Fixtures 444 PASS, crosscheck 10/10, binding OK, emit 9/9; safe gates PASS.
- [ ] **Step 2: Freeze seed v176.** Archive/zip/manifest; verify lib byte-identical to `sf/src`, fixed point unchanged.
- [ ] **Step 3: Update docs and counts.** v176 provenance, 444 dirs, D38 workaround, no post-freeze stdlib edits.
- [ ] **Step 4: Commit.** `chore(p5m4d): re-freeze stdlib seed v176`

### Task 15: App-common UI, text fold, PixelSource

**Files:**
- Create: `examples/z98/common/ui_gfx.zig`
- Create: `examples/z98/common/text_fold.zig`
- Create: `examples/z98/common/pixel_source.zig`
- Create: `examples/z98/common/pixel_source_win.zig`
- Modify: `examples/z98/common/tls_http.zig`
- Modify: `examples/z98/common/tests/tls_http_test.zig`
- Create: `examples/z98/common/tests/{ui_gfx_test.zig,text_fold_test.zig,pixel_source_test.zig}`
- Create: `examples/z98/common/tests/tier_ui_gfx.sh`
- Modify: `examples/z98/common/tests/tier_common.sh`

**Interfaces:**
- `ui_gfx`: `UiBackend` implementation; token→palette; `rect`, `draw`, `scroll`, clipboard, theme, `begin/end`.
- `text_fold`: UTF-8→ASCII display, UTF-8→CP1252 clipboard, unmapped counter.
- `pixel_source`: neutral `PixelSource` with `size`/`row`; PNM in neutral code; GDI screen in `pixel_source_win.zig`.
- `tls_http`: extend the shared transport to accept a TOFU `TlsConfig`, allow an empty store in `.tofu`, keep the time gate, expose peer fingerprint/not-after for IPPS, accept `ipps://` on port 631, and provide the `ContinueWait` readiness seam.
- `tier_common.sh` stays native, builds neutral helpers with `-fsafe`, and excludes `ui_gfx`.
- `tier_ui_gfx.sh` builds the UI adapter as a no-CRT Windows PE with `cross_nocrt.sh` and runs it under Wine/Xvfb.

- [ ] **Step 1: Write common tests.** Native text_fold/PNM tests (combining-mark drop, unmapped counted once per session); empty-store `ipps://` TOFU transport; Windows cross `ui_gfx` token mapping/unknown-token rejection.
- [ ] **Step 2: Run.** Expected: missing modules.
- [ ] **Step 3: Implement.** No stdlib changes; no Win32 in neutral modules; GDI headers only in `pixel_source_win.zig`; `tier_common.sh` uses `-fsafe`; `ui_gfx` only in `tier_ui_gfx.sh`.
- [ ] **Step 4: Run.** Expected: native `tier_common` PASS and `TIER_UI_GFX PASS` under Wine/Xvfb.
- [ ] **Step 5: Commit.** `example(p5m4d): add UI and pixel adapters`

### Task 15A: App-common safety fixes

**Files:**
- Modify: `examples/z98/common/pixel_source.zig`
- Modify: `examples/z98/common/text_fold.zig`
- Modify: `examples/z98/common/ui_gfx.zig`
- Modify: `examples/z98/common/tests/pixel_source_test.zig`
- Modify: `examples/z98/common/tests/text_fold_test.zig`
- Modify: `examples/z98/common/tests/ui_gfx_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh`
- Modify: `examples/z98/common/tests/tier_ui_gfx.sh`

**Interfaces:**
- `pixel_source`: enforce `PNM_MAX_WIDTH=8192`, `PNM_MAX_HEIGHT=8192`, `PNM_MAX_PIXELS=4_000_000`; use u64 for `w*h` and `w*3` checks before any 32-bit usize cast/slice. Reject over-cap as `TooLarge`/`BadHeader`.
- `text_fold`: increase the seen table to 64 and document the cap; counting remains once per distinct codepoint within the table.
- `ui_gfx`: remove the `MAX_CELLS` import-order workaround comment; after Task 14A the constants are uniquely named. Tests no longer depend on import order.
- Tier defaults pin the v176 compiler/output paths; no stale v174/v175 defaults.

- [ ] **Step 1: Add failing tests.** Capped/overflow PNM header; text_fold repeated-unmapped behavior; ui_gfx no-order dependency.
- [ ] **Step 2: Run.** Expected: failure on overflow/cap and stale-order assumptions.
- [ ] **Step 3: Implement.** Checked u64 math, explicit caps, updated comments/tests, tier defaults.
- [ ] **Step 4: Run.** `tier_common` and `TIER_UI_GFX` PASS; no real Win98 claim.
- [ ] **Step 5: Commit.** `fix(p5m4d): harden app-common pixel and text adapters`

### Task 16: `z98gem`

**Files:**
- Create: `examples/z98/z98gem/{main.zig,known.zig,README.md,WIN98.md}`
- Create: `examples/z98/z98gem/tests/{tier_gem.sh,gem_test.zig}`
- Create: `examples/z98/z98gem/tests/fixtures/{response.gmi,server.bin,known_hosts.ini,events.txt}`

**Interfaces:**
- Consumes: `std_ui`, `ui_gfx`, `text_fold`, `std_tls`/`std_tls_io` TOFU, `std_stream.TlsLineReader`, `std_gemini`, time-ensure.
- Produces: address bar, document pane, status; TOFU first/mismatch modals; links, history, bookmarks, save; body read to TLS close/EOF with truncation surfaced; `Ui` in static storage.
- Calls `timeEnsure` before connecting.
- `tier_gem.sh` cross-builds the app and runs under Wine/Xvfb with recorded TLS. A test-only `--test-events <path>` replays fixed `UiEvent` records; it is not part of normal CLI.
- KnownHost: `host[256]`, `port u16`, `sha256[32]`, `first_seen i64`, `not_after i64`; text serialization.

- [ ] **Step 1: Write recorded cross/Wine tier.** TOFU unknown/match/mismatch/CHANGED, same-host/different-port pins, expired-cert continuation, pin persistence across runs, header classes, 5-hop redirect cap and loop detection, text/gemini render, link navigation, `Ctrl+1..9`, back/forward, bookmark, save, status fields, body-to-EOF and truncated-body cases.
- [ ] **Step 2: Run.** Expected: missing app.
- [ ] **Step 3: Implement UI and transport.** Reuse common fold/UI; no capture; no new stdlib.
- [ ] **Step 4: Run.** Expected: `TIER_GEM PASS`.
- [ ] **Step 5: Commit.** `example(p5m4d): add Gemini client`

### Task 17: `z98irc`

**Files:**
- Create: `examples/z98/z98irc/{main.zig,client.zig,profile.zig,README.md,WIN98.md}`
- Create: `examples/z98/z98irc/tests/{tier_irc.sh,irc_test.zig}`
- Create: `examples/z98/z98irc/tests/fixtures/{server.bin,profile.ini,events.txt}`

**Interfaces:**
- Consumes: `std_ui`, `ui_gfx`, `text_fold`, `std_tls`, `std_stream` TLS line reader, `std_irc`, `std_base64`, common `cred`, time-ensure.
- Produces: tabs, topic, virtual message pane, nick list, splitter, input, status; CAP/SASL/join/PING; 2000-line RLE ring; 10k messages; completion/history/flood/reconnect; `--set-password`/`--forget`; `Ui` in static storage; `cred.installCrashRedaction` before credential load; `timeEnsure` before connecting.
- `tier_irc.sh` cross-builds the app and runs under Wine/Xvfb with recorded IRC. A test-only `--test-events <path>` replays fixed `UiEvent` records; it is not part of normal CLI.

- [ ] **Step 1: Write recorded cross/Wine tier.** TLS 1.3-only enforcement, `timeEnsure`, CAP multiline, SASL OK/fail, NICK/USER, PING/PONG, 001/join, 10k message survival, 2000-line RLE ring, completion, history, flood, reconnect, overlong discard, 512-byte classic cap, ISUPPORT token parsing, no DCC, `--set-password`/`--forget`, credential persistence/redaction, `installCrashRedaction`, tabs/topic/nick list/status.
- [ ] **Step 2: Run.** Expected: missing app.
- [ ] **Step 3: Implement.** Reuse common UI/fold/cred; no duplicate credential store.
- [ ] **Step 4: Run.** Expected: `TIER_IRC PASS`.
- [ ] **Step 5: Commit.** `example(p5m4d): add IRC client`

### Task 18: `z98print`

**Files:**
- Create: `examples/z98/z98print/{main.zig,ipp_client.zig,format.zig,known.zig,README.md,WIN98.md}`
- Create: `examples/z98/z98print/tests/{tier_print.sh,print_test.zig}`
- Create: `examples/z98/z98print/tests/fixtures/{printers.bin,validate.bin,print.bin,known_hosts.ini,events.txt,401.bin,image.png,truncated.png,page.ps}`

**Interfaces:**
- Consumes: `std_ui`, `ui_gfx`, `std_ipp`, `std_ps`, `std_pwg`, `std_http` plain, `common/tls_http` TOFU, `std_tls` TOFU, `std_image`, `std_png`, `std_jpeg`, `std_pnm`, `std_pngenc`, time-ensure.
- Produces: CLI and no-arg picker; `--list`/`--attrs`/`--printer`/`--file`; both ipp/ipps; `ipp_client.zig` maps `ipp://` to plain `http` on port 631 and `ipps://` to TOFU TLS; strictly increasing request IDs; printer list/options/validate/progress/cancel; text and image files; PS text-only, PNG/JPEG/PWG images, PS-only image reject; exit codes 0–4; `Ui` in static storage; `timeEnsure` before IPPS.
- `tier_print.sh` cross-builds the app and runs under Wine/Xvfb with recorded IPP. A test-only `--test-events <path>` replays fixed `UiEvent` records; it is not part of normal CLI. Plain IPP uses the opt-in 100-continue API.

- [ ] **Step 1: Write recorded cross/Wine tier.** Printer list, options, Validate-Job, Print-Job, progress, 401, unsupported format, text, PNG, JPEG, PNM, PWG fallback, PS-only image reject, full-file read and truncated reject via `truncated.png` (trailing bytes follow frozen decoder policy and are documented), `ipp://` default-port mapping, `ipps://` TOFU first/mismatch/CHANGED/expired plus pin persistence and same-host/different-port pins, 100-continue timeout, request-id increments, Cancel, exit codes 0–4.
- [ ] **Step 2: Run.** Expected: missing app.
- [ ] **Step 3: Implement CLI and picker.** No spooler; no capture; reuse std codecs.
- [ ] **Step 4: Run.** Expected: `TIER_PRINT PASS`.
- [ ] **Step 5: Commit.** `example(p5m4d): add IPP print client`

### Task 19: `z98shot` PixelSource integration

**Files:**
- Modify: `examples/z98/z98shot/main.zig`
- Modify: `examples/z98/z98shot/tests/tier_shot.sh`
- Create: `examples/z98/z98shot/tests/fixtures/sample.ppm`

**Interfaces:**
- Consumes: `common/pixel_source.zig`.
- Produces: GDI screen source and PNM source; z98shot still captures; z98print remains file-only.

- [ ] **Step 1: Write source test.** PNM source rows and size; GDI source compile/import.
- [ ] **Step 2: Run.** Expected: missing adapter.
- [ ] **Step 3: Wire z98shot through PixelSource.** No UI/print capture.
- [ ] **Step 4: Run.** Expected: `TIER_SHOT PASS`.
- [ ] **Step 5: Commit.** `example(p5m4d): add pixel source adapter`

### Task 20: Kit, imports, matrix, docs

**Files:**
- Modify: `scripts/win32_cross/prepare_p5_m4_kit.sh`
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Modify: `scripts/check_credential_hygiene.sh` (accept `TARGET` override for tests)
- Create: `repro/mi_matrix/cred_hygiene_bad_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Create: `repro/mi_matrix/cred_hygiene_good_xmod/{main.zig,expected.txt,expected.rc,NOTES.md}`
- Modify: `lin_bin/README.md`, `lin_bin/cookbook.md`
- Modify: `docs/sf/QUICK_REF.md`, `README.md`, `STD_README.MD`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Adds `z98gem`, `z98irc`, `z98print`; z98shot if built.
- Seed v176; 444 dirs; wrappers; import gates; matrix/corpus; docs.

- [ ] **Step 1: Update kit app/variant lists and libs.** Source-only; pin the actual final seed; no build outputs (`.o/.obj/.exe/.log/.zip`) committed; seed archives are updated by Task 14.
- [ ] **Step 2: Run import gates and Wine evidence.** All new PEs PASS Win9x whitelist; no unwhitelisted new symbols; new apps are recorded as Windows-only non-matrix entries; Wine smoke evidence recorded.
- [ ] **Step 3: Run tiers, matrix, corpus, credential gates.** `tier_common`, `tier_ui_gfx`, and all app tiers PASS; matrix remains 30/30 because the new apps transitively include Windows headers through `std_gfx_pal`; document seed v176 and 444 dirs; extend/run `scripts/check_credential_hygiene.sh` to reject committed secrets, missing `installCrashRedaction` in `examples/z98/z98irc`, and calls to `std.io.print`/`printInt`/`write` whose arguments are identifiers named `password`, `passwd`, `secret`, `token`, `api_key`, or `refresh_token` (including `_password`/`_token` suffixes; string literals such as help text exempt); the script accepts `TARGET=<dir>` and the `cred_hygiene_good_xmod`/`cred_hygiene_bad_xmod` fixtures are run explicitly (good passes, bad fails); exempt the IRC flood-token identifier from the credential scan; corpus counts recorded.
- [ ] **Step 4: Docs.** TOFU, plaintext-at-rest for IRC credentials, Gemini pins, and z98print IPPS pins, IPP/PWG, seed v176 and 444 dirs, live/hardware PENDING; no PASS claim.
- [ ] **Step 5: Commit.** `docs(p5m4d): add native clients kit`

### Task 21: Final review and operator gate

**Files:**
- Verify: all tasks; review package
- Create: `/tmp/p5m4d_final/` logs (not committed)

**Interfaces:**
- Consumes: Tasks 0–20.
- Produces: whole-branch review evidence; merge decision.

- [ ] **Step 1: Run whole-branch review.** Spec compliance + quality.
- [ ] **Step 2: Fix wave.** One fixer for all Critical/Important findings; one scoped re-review.
- [ ] **Step 3: Verify seed and gates.** Actual final seed v176 with 112/111/17/94 = 82+11+1 and 444 fixture dirs; fixed point, lib byte-identity, no post-freeze stdlib changes, and the extended `scripts/check_credential_hygiene.sh` PASS.
- [ ] **Step 4: Hardware STOP.** Report operator PENDING items; do not merge or push without approval.
- [ ] **Step 5: Commit.** `docs(p5m4d): final review evidence`
