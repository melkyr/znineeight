# Z98 P5-M4C — Publish and Local Pairing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the M4 publish and local-pairing apps: Internet Archive (`z98arch`), Bluesky (`z98sky`), YouTube (`z98up --youtube`), clipboard handoff (`z98clip`), and photo-ingest automation. Bilibili is removed; phone-as-input is excluded.

**Architecture:** Extend the v170 stdlib with a shared upload substrate (`std_http` streaming PUT + `Expect: 100-continue`, `std_upload`, `std_jsonw`, `std_time` ISO8601, fixed-Huffman `std_pngenc`, `std_qr` v4-v6, `std_shell` clipboard get/set), freeze v171, reopen stdlib for robust streaming redirects/replayable upload bodies (seed **v173**), build the shared app TLS/credential helpers and publish apps, then close regression edges and freeze seed **v174** before Task 16 kit/docs/final review.

**Tech Stack:** Z98 -> C89, seed-built `zig1_5_clean`, M4B TLS/root-CA/time gate reused through a shared app helper, existing HTTP/JSON/QR/file modules, recorded HTTP fixtures, Win9x PE32 no-CRT, Wine/Xvfb evidence only.

**Spec:** `examples/P5-M4.txt` (Part 4 P8; Addendum P13-P15) and `examples/P5-M4CAddendum.txt` with the current-reality amendments below.

## Current-Reality Amendments

- **Bilibili P9 is removed entirely.** No `std_cookies`, no Bilibili QR/WBI/upos/submit, no `X-Upos-Auth`, no Bilibili fixtures, no MD5 work. A CI grep gate enforces the absence.
- **P12 `z98ctl` phone-as-input is excluded.**
- **P8 YouTube stays adopted.** P13 Internet Archive is the primary publish demo; P14 Bluesky is secondary; P8 is a required official adapter over the shared substrate.
- **P11 `z98clip` and P15 photo-ingest stay inside M4C.**
- `std_file64` does not exist; `std_file.seek` is already `i64` and `std_file_pal` binds `pal_file_seek64`. The `stdlib_file_seek64_xmod` fixture already exists and is GREEN; do not recreate it. Add only the Windows high-word fixture and exact commands.
- `std_font8x16` and `std_md5` do not exist; do not add them.
- `std_http1` is the server module; the client is `std_http`. `std_http` high-level helpers are plain TCP; reuse the M4B TLS/root-CA/time gate through a shared app helper, do not duplicate z98wall's `RealFactory`.
- `std_json` is a parser only; this plan adds `std_jsonw`.
- `std_pngenc` emits stored DEFLATE blocks; Bluesky’s 1 MB blob limit requires fixed-Huffman DEFLATE + greedy LZ77. `encodeCompressed` takes a caller/GPA workspace <=64 KB.
- `std_shell.clipboardSetText` already exists; this plan adds `clipboardGetText` for bidirectional handoff. Windows clipboard is OS-global; no `std_gfx` window or second message pump is required. `std_shell_pal.zig` must be modified; the getter does not exist.
- `std_qr` is v1-v3, ECC L, max 53 bytes. Output URLs for IA/Bluesky and some clipboard URLs can exceed that; extend to v4-v6 with exact capacities 78/106/134 bytes and update every consumer. v1-v3 output remains byte-identical.
- Live IA/Bluesky/YouTube success is operator-only. CI uses recorded/mock transports; no real credentials are committed.

## Global Constraints

- Start from committed seed **v170 (M4B)**. If v170 is absent or mismatched, STOP; do not use the latest M4 seed. Task 0 pins the exact fixed point/counts.
- No compiler feature change. D36 blocks real `-ffast`; use `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" <dirs>` (the default-mode `-fsafe` harness, usable for any fixture dirs) for tests and release unless D36 is separately fixed. `run_fixtures.sh` is not sufficient for safety gates.
- One full stdlib gate at Task 9; focused fixtures during stdlib tasks.
- Tasks 0A and 0B are mandatory closures before Task 1: WireGuard `-fsafe` passes and `httpgit.zig` emits; do not carry either as a waiver. Task 0A must refresh `/tmp/p5m4c_work/lib/` after the std change.
- Standard focused command: `ZIG=/tmp/p5m4c_work/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m4c_work/lib/; bash scripts/stdlib/run_fixtures.sh "$ZIG" <task fixture dirs>`.
- Reuse existing modules; do not add `std_md5`, `std_file64`, `std_font8x16`, or a second HTTP client.
- No hidden heap; upload/encode buffers come from `std_gpa` and are freed; no multi-MB BSS, no local array >4 KB.
- 64-bit offsets stay in `i64` locals, not struct fields that force align-8 across the app surface unless already established.
- Chunk sizes: YouTube 256 KiB; IA uses one streamed PUT with known `Content-Length`; never load the whole file. IA files at/above 4 GiB are rejected as `TooLarge` before any PUT.
- TLS: every publish/ntfy request uses the shared M4B TLS transport helper, M1 root CA, and M1 time gate. No plaintext HTTP for IA/Bluesky/YouTube/ntfy.
- OAuth/token/session/credential state uses CRC + rollback; never log secrets; redact credentials from crash state; every credential-bearing app provides a `--forget` path.
- No push; local merge only after independent review and operator approval; hardware remains PENDING.
- Use `fastedit`/`edit`; no Python/sed/awk source rewrites.

## Review Focus

- **Credential hygiene:** IA keys and Bluesky app passwords are never logged or included in crash state; “forget credentials” exists; the CI grep gate passes.
- **Upload correctness:** IA `LOW` auth and `Expect: 100-continue`; YouTube 256 KiB resumable chunks; no full-file buffering; no Bilibili headers.
- **Bluesky size loop:** 1 MB blob boundary; downscale/PNG retry terminates; `createdAt` uses corrected UTC.
- **Clipboard:** true bidirectional text handoff, ANSI-only 32 KB cap, no second window/pump, OpenClipboard contention handled, TTL/visible indicator.
- **Photo ingest:** polling, CRC dedupe, reject directory, worker crash isolation, EXIF orientation, all M3 formats/WebP reject, move-original, optional ntfy.
- **QR capacity:** v4-v6 output encodes; v1-v3 output remains byte-identical; every consumer buffer is updated.
- **Known-defect closure:** WireGuard `-fsafe` passes and `httpgit.zig` emits, both with committed evidence; neither is excluded or waived.

---

### Task 0: Publish-app preflight and addendum audit

**Files:**
- Create: `docs/superpowers/specs/2026-12-07-z98-p5-m4c-preflight.md`
- Create: `/tmp/p5m4c_preflight/` probes (not committed)

**Interfaces:**
- Consumes: committed seed v170 (M4B); current `std_http`, `std_tls`, `std_tls_io`, `std_rootca`, `std_time_sync`, `std_file`, `std_qr`, `std_json`, `std_pngenc`, `std_shell`, `std_gfx`, `std_resident`.
- Produces: GO/NO-GO and pinned service/fixture facts.

- [ ] **Step 1: Build the work compiler.** `rm -rf /tmp/p5m4c_work && bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4c_work`; require the exact M4B v170 fixed point `1a42993a219f5f402bd906503ba814d5` and counts (103 std files / 102 `std_*.zig` / by-path 85) and lib byte-identity to `sf/src`. If v170 is absent or mismatched, STOP.
- [ ] **Step 2: Run existing app/stdlib baselines and record the two known pre-M4C defects.** Run TIER_VIEW, TIER_WALL, TIER_RES, TIER_DROP, TIER_ZIP, HTTP/TLS/JSON/PNG fixtures. Record the baseline failures to close in Task 0A (`stdlib_wg_transport_xmod` under `-fsafe`) and Task 0B (`httpgit.zig` emit).
- [ ] **Step 3: Audit `std_file` 64-bit behavior.** Read `std_file.seek`, `std_file.size`, `std_file_pal.pal_file_seek64`, the existing `repro/mi_matrix/stdlib_file_seek64_xmod`, and the Win9x path; record the exact high-word behavior. Do not recreate the existing Linux fixture.
- [ ] **Step 4: Audit HTTP and TLS request construction.** Record `buildPostHead`, `httpPostStreamBodyOver`, `httpGetHeadersOver`, redirect behavior, the missing PUT/header/`100-continue` surface, and z98wall's app-local `RealFactory` TLS/root-CA/time path. Design the shared app helper; do not duplicate it.
- [ ] **Step 5: Audit clipboard, PNG, and QR limits.** Confirm `std_shell.clipboardSetText` and the absent getter; record `std_pngenc` stored-block output; record `std_qr` fixed `[29][29]`/`CELLS=841` buffers and all consumers; record IA/Bluesky/clip URL lengths and the v4-v6 capacities 78/106/134.
- [ ] **Step 6: Read service docs.** IA S3-like API, Bluesky XRPC/session/blob/post, Google device flow/resumable upload, YouTube quota, ntfy optional hook; record exact endpoints/fields, including YouTube `user_code`, `authorization_pending`/`slow_down`/`access_denied`/`expired_token`, and status-query behavior.
- [ ] **Step 7: Pin credential-hygiene evidence.** Record where IA keys, Bluesky app passwords, YouTube tokens, and crash state live; define the `--forget` paths and the CI grep gate. Add a no-Bilibili/no-`X-Upos-Auth` source gate.
- [ ] **Step 8: Write GO/NO-GO.** If a required API cannot be expressed in Z98, STOP and reopen a compiler plan.
- [ ] **Step 9: Commit docs only.** `git add docs/superpowers/specs/2026-12-07-z98-p5-m4c-preflight.md`; `git commit -m "docs(p5m4c): preflight publish and pairing apps"`.

---

### Task 0A: Close the WireGuard `-fsafe` trap

**Files:**
- Modify: `sf/src/std_wireguard.zig`
- Modify: `repro/mi_matrix/stdlib_wg_transport_xmod/NOTES.md`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: existing `std_wireguard` API; no signature change.
- Produces: `stdlib_wg_transport_xmod` passes under the default `-fsafe` harness; `stdlib_wireguard_cross_xmod` and fast-mode output stay unchanged.

- [ ] **Step 1: Reproduce the RED.** `ZIG=/tmp/p5m4c_work/zig1_5_clean; bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod`; expect `RUN1-RC133`.
- [ ] **Step 2: Fix the two safe-mode left shifts in `sf/src/std_wireguard.zig`.** In `replayAccept`, mask the high bit before the per-word left shift (`bitmap[w] & 0x7FFFFFFFFFFFFFFF`) so the shift cannot discard a set bit; keep the existing `next = bitmap[w] >> 63` carry. In `rotl32`, mask the low `32 - s` bits before `keep << s`, matching `sf/src/std_bits.zig`. No compiler change and no other behavior change.
- [ ] **Step 3: Refresh the work compiler lib and run GREEN.** `cp sf/src/std*.zig /tmp/p5m4c_work/lib/`; `run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod` must PASS; `run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod` must still PASS with `wireguard transport ok`.
- [ ] **Step 4: Update the record.** Remove the out-of-scope note from `repro/mi_matrix/stdlib_wg_transport_xmod/NOTES.md` and update the known-failure paragraph in `sf/docs/tech_docs/14_p5_tool_suite.md` to state that the trap is fixed and the fixture is included in the M4C safe gate.
- [ ] **Step 5: Commit.** `git add sf/src/std_wireguard.zig repro/mi_matrix/stdlib_wg_transport_xmod/NOTES.md sf/docs/tech_docs/14_p5_tool_suite.md`; `git commit -m "fix(std): make WireGuard replay safe-mode clean"`.

---

### Task 0B: Fix z9git `httpgit.zig` emit collision

**Files:**
- Modify: `examples/z98/z9git/objects.zig`
- Modify: `examples/z98/z9git/tests/store_test.zig`
- Modify: `examples/z98/z9git/README.md`
- Create: `examples/z98/z9git/tests/emit_httpgit.sh`

**Interfaces:**
- Consumes: seed v170 compiler; existing z9git sources.
- Produces: `examples/z98/z9git/httpgit.zig` emits without the `std_slhdsa.MAX_LEN` collision; no behavior or wire change.

- [ ] **Step 1: Reproduce the RED.** `ZIG=/tmp/p5m4c_work/zig1_5_clean; OUT=/tmp/p5m4c_httpgit_emit; rm -rf "$OUT"; mkdir -p "$OUT"; "$ZIG" -osw -o "$OUT" examples/z98/z9git/httpgit.zig`; expect `std_slhdsa` `MAX_LEN * MAX_N` errors.
- [ ] **Step 2: Rename the private constant.** In `examples/z98/z9git/objects.zig` and `examples/z98/z9git/tests/store_test.zig`, rename `MAX_LEN` to `Z9GIT_MAX_LEN` and update every use. No behavior change.
- [ ] **Step 3: Add the focused regression script.** Create `examples/z98/z9git/tests/emit_httpgit.sh` that requires `ZIG`, defaults `OUT=/tmp/p5m4c_httpgit_emit`, removes and recreates `OUT`, runs `timeout 300 "$ZIG" -osw -o "$OUT" examples/z98/z9git/httpgit.zig`, asserts at least one `httpgit_*.c` exists, and prints `httpgit emit PASS`.
- [ ] **Step 4: Update docs and run GREEN.** In `examples/z98/z9git/README.md`, replace the known-failure section with the fixed status and the script command. Run `ZIG=/tmp/p5m4c_work/zig1_5_clean bash examples/z98/z9git/tests/emit_httpgit.sh`; expect `httpgit emit PASS`.
- [ ] **Step 5: Commit.** `git add examples/z98/z9git/objects.zig examples/z98/z9git/tests/store_test.zig examples/z98/z9git/README.md examples/z98/z9git/tests/emit_httpgit.sh`; `git commit -m "fix(z9git): rename MAX_LEN emit collision"`.


---

### Task 1: Streaming PUT, headers, and 100-continue

**Files:**
- Modify: `sf/src/std_http.zig`
- Create: `repro/mi_matrix/stdlib_http_put_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `HttpTransport`, `RequestSource`, `ResponseSink`, `Header`, `Response`.
- Produces: `httpRequestBodyOver(arena: *std.arena.Arena, t: *HttpTransport, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *RequestSource, sink: *ResponseSink, out_head: *Response) !void` and `httpPutStreamBodyOver` with the identical parameter list (delegates with `method="PUT"`). Existing POST/GET signatures unchanged.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Mock transport asserts `PUT`, `Host`, caller headers (`Content-Range`, IA `x-archive-auto-make-bucket`, `x-archive-meta-*`), `Content-Length`, `Content-Type`, `Accept`, streamed body bytes, `Expect: 100-continue`, interim `100 Continue`, and a `308 Resume Incomplete` response with `Range`. Assert the fixture emits only the caller headers and that no Bilibili/upos header is added by the API; the repo grep gate enforces the broader absence.
- [ ] **Step 3: Run RED.** Run the focused HTTP PUT fixture; expect missing API.
- [ ] **Step 4: Implement.** Add method validation, caller-header validation (no CR/LF/NUL), exact body length enforcement, interim-100 handling, and the same response/chunked handling as POST. Keep `Connection: close`.
- [ ] **Step 5: Run GREEN.** Run the new fixture plus existing HTTP GET/POST/chunked/redirect fixtures.
- [ ] **Step 6: Commit.** `git add sf/src/std_http.zig repro/mi_matrix/stdlib_http_put_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add streaming PUT requests"`.

---

### Task 2: 64-bit file offset audit

**Files:**
- Modify: `sf/src/std_file.zig` only if the existing fixture exposes a defect
- Modify: `sf/src/std_file_pal.zig` only if the existing fixture exposes a defect
- Reuse: `repro/mi_matrix/stdlib_file_seek64_xmod` (already in `expected_dirs.txt`)
- Create Windows-only fixture: `repro/mi_matrix/win_m4c_file64_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Do not add a duplicate Linux fixture or `expected_dirs.txt` entry.

**Interfaces:**
- Consumes: existing `std_file.open/seek/size/read/write` and the existing `stdlib_file_seek64_xmod`.
- Produces: pinned 64-bit semantics; no `std_file64` module.

- [ ] **Step 1: Run the existing Linux fixture and record its current GREEN result.** Do not write a new RED; this fixture already pins the high-word path.
- [ ] **Step 2: Add the Windows-only high-word fixture.** Check `SetFilePointer` high-word/`GetFileSize` high-word behavior without requiring a >2 GB file; record exact cross-build/Wine commands in NOTES.
- [ ] **Step 3: Run the Windows/Wine fixture and the existing Linux fixture.** Expect GREEN; no source change unless the existing fixture fails.
- [ ] **Step 4: Commit only if a source defect is found.** Otherwise commit the Windows fixture/docs only; do not touch `expected_dirs.txt`. `git commit -m "test(std): pin Windows 64-bit file offsets"`.

---

### Task 3: JSON writer

**Files:**
- Create: `sf/src/std_jsonw.zig`
- Create: `repro/mi_matrix/stdlib_jsonw_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `JsonWriteError = error{ OutputFull, BadState, BadString }` and fixed-buffer `JsonWriter` with `init(out: []u8) JsonWriter`, `objBegin`, `objKey`, `str`, `int`, `boolValue` (the Z98-compatible name for `bool`), `nullValue` (the Z98-compatible name for `null`), `raw`, `objEnd`, `arrayBegin`, `arrayEnd`, `finish() JsonWriteError![]u8`; depth cap 32; escaping of `"`, `\`, and control bytes; `BadString` means invalid UTF-8 passed to `str`/`objKey`.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Escape quotes/backslashes/control bytes; test depth 32/33, buffer-full, nested object/array, integer/negative values, empty string, and `finish()` byte length.
- [ ] **Step 3: Run RED.** Run the focused JSON writer fixture; expect missing module.
- [ ] **Step 4: Implement.** Fixed caller buffer, no allocation, deterministic output, depth-limited, exact error set.
- [ ] **Step 5: Run GREEN.** Run the fixture twice for deterministic output.
- [ ] **Step 6: Commit.** `git add sf/src/std_jsonw.zig repro/mi_matrix/stdlib_jsonw_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add JSON writer"`.

---

### Task 4: ISO8601 UTC formatting

**Files:**
- Modify: `sf/src/std_time.zig`
- Create: `repro/mi_matrix/stdlib_iso8601_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `formatIso8601Utc(unix: i64, out: []u8) ?[]const u8` returning `YYYY-MM-DDTHH:MM:SSZ`; `formatIso8601UtcMillis(unix: i64, out: []u8) ?[]const u8` returning `YYYY-MM-DDTHH:MM:SS.000Z` (millis fixed 000; no sub-second source); reuse `civilFromDays`.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Cover 1970, 2000, 2026, 2038, leap day, a pre-1970 reject, both seconds and `.000Z` forms, and too-small buffers (exact null result, no partial write).
- [ ] **Step 3: Run RED.** Run the focused ISO fixture; expect missing symbols.
- [ ] **Step 4: Implement.** Add both formatters with fixed widths; no allocation; no locale; require 21 bytes for seconds and 25 bytes for `.000Z`.
- [ ] **Step 5: Run GREEN.** Run the fixture and existing M1 time fixtures; run `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_iso8601_xmod`.
- [ ] **Step 6: Commit.** `git add sf/src/std_time.zig repro/mi_matrix/stdlib_iso8601_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add ISO8601 UTC formatting"`.

---

### Task 5: Fixed-Huffman PNG encoding

**Files:**
- Modify: `sf/src/std_pngenc.zig`
- Create: `repro/mi_matrix/stdlib_pngenc_fixed_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `PngEncodeError` gains `WorkspaceTooSmall`; `encodeCompressed(img: std_image.Image, out: []u8, workspace: []u8) PngEncodeError!usize` using fixed-Huffman DEFLATE + greedy LZ77 (32 KiB window, 3–258 match lengths, literal/length + distance fixed tables, zlib header/Adler32, PNG IDAT CRC). `workspace` must be at least 65,536 bytes and comes from caller/GPA; no hidden allocation. Existing `encode` stored-block path remains.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Synthetic screenshot with long runs; assert output < 1 MB, round-trip through `std_png.decode` byte-exact, zlib/Adler/CRC correctness, deterministic output, exact `workspace=65536` success, and `workspace=65535` -> `WorkspaceTooSmall`.
- [ ] **Step 3: Run RED.** Run the focused encoder fixture; expect missing symbol or oversized output.
- [ ] **Step 4: Implement.** Fixed tables only; hash-chain greedy matcher; no dynamic Huffman; output-size boundary; workspace size check; keep stored encoder tests unchanged.
- [ ] **Step 5: Run GREEN.** Run the new fixture plus existing PNG encode/decode fixtures and the PngSuite decode of our output.
- [ ] **Step 6: Commit.** `git add sf/src/std_pngenc.zig repro/mi_matrix/stdlib_pngenc_fixed_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add fixed-Huffman PNG encoding"`.

---

### Task 6: Larger QR versions

**Files:**
- Modify: `sf/src/std_qr.zig`
- Modify: `sf/src/std_resident.zig` (M4A `renderQrDib` and window consumers)
- Modify: `examples/z98/z98res/main.zig`, `examples/z98/z98drop/drop.zig`, `examples/z98/qrtool/main.zig`
- Modify: `examples/z98/z98res/tests/tier_res.sh`, `examples/z98/z98drop/tests/tier_drop.sh`, `examples/z98/qrtool/tests/tier_qr.sh`, `examples/z98/qrtool/tests/qr_core_test.zig`
- Modify: `examples/z98/qrtool/README.md`, `examples/z98/qrtool/WIN98.md`, `examples/z98/z98res/README.md`, `examples/z98/z98res/WIN98.md`
- Modify: `repro/mi_matrix/stdlib_qr_encode_xmod/main.zig`, `expected.txt` (existing `[29][29]/[841]` copies and 53/54 boundary)
- Modify: `repro/mi_matrix/stdlib_qr_dib_xmod/main.zig`, `expected.txt` (M4A QR DIB)
- Create: `repro/mi_matrix/stdlib_qr_large_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `pub const MAX_URL: usize = 134`; `pub const MAX_MODULES: usize = 41`; `pub const MAX_CELLS: usize = 1681`; versions 4-6, ECC L, byte mode. `QrCode.modules` becomes `[41][41]u8`; codeword buffers become `[172]u8`.
- `QrWorkspace` owns all encode scratch (data/ecc/bits/base/reserved/best/cand/out_mods and v6 block arrays), allocated from GPA or a module-scope static; `encodeBytes` keeps its existing caller signature and uses the module-scope workspace, while `encodeBytesWithWorkspace(src, out, ws: *QrWorkspace)` is the explicit form. No encode call has a >4 KB stack frame.
- Capacity thresholds: v1 17, v2 32, v3 53, v4 78, v5 106, v6 134; 135 -> `TooLong`. Block structure: v4 80 data/20 ECC (1 block), v5 108/26 (1 block), v6 136/36 (2 blocks, 68/18 each with interleaving). Alignment centers: v4 `{6,26}`, v5 `{6,30}`, v6 `{6,34}`. Version information remains unnecessary below version 7. v1-v3 output unchanged.

- [ ] **Step 1: Add the fixture dirs to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture and update the pinned QR fixtures.** In `stdlib_qr_large_xmod`, use pinned IA output, Bluesky output, and clipboard URLs; assert v4/v5/v6 matrix sizes 33/37/41, exact capacities 78/106/134, 135 -> `TooLong`, v6 two-block interleaving, alignment centers, and independent v4-v6 matrix goldens (not just self-consistency). In `stdlib_qr_encode_xmod`, replace every `[29][29]`, `[841]` local with `std_qr.MAX_MODULES`/`MAX_CELLS` and change the old 53/54 boundary to 134/135; keep v1-v3 golden matrices byte-identical. Grow the `std_qr` internals: bit scratch `[56]` -> at least 172 bytes, RS generator `[16]` -> at least 27 coefficients (v5 needs 27; v4 21; rem `[16]` -> at least 26), penalty `run: [30]i32` -> at least 42, penalty data `[841]` -> `MAX_CELLS`, module/penalty signatures `*const [29][29]u8` -> `[MAX_MODULES][MAX_MODULES]u8`, `cell()` stride `y*29+x` -> `MAX_MODULES`, and all data/base/reserved/best/cand/out_mods/render buffers to 41x41/1681 via `QrWorkspace`. In `stdlib_qr_dib_xmod`, assert the M4A `renderQrDib` still passes with the larger `QrCode`. Update `qr_core_test.zig` buffers and both qrtool/z98res README/WIN98 "max 53" text.
- [ ] **Step 3: Run RED.** Run the focused QR fixtures; expect `TooLong`.
- [ ] **Step 4: Implement versions 4-6.** Extend `QrCode`, `CELLS`, `versionForLength`, data/ECC tables, multi-block interleaving, alignment patterns, and placement; keep ECC L and existing masks. Grow bit scratch to >=172 bytes, RS generator/rem to >=27/26, penalty runs to >=42, penalty data to MAX_CELLS, and all module/render signatures to MAX_MODULES; move all large scratch into `QrWorkspace`; assert the encode stack frame is <=4 KB.
- [ ] **Step 5: Update every consumer.** Replace the 53-byte `QR_MAX_URL`/buffers in z98res, z98drop, qrtool, and M4A `std_resident` with `std_qr.MAX_URL`; grow qrtool `QR_MAX_CELLS/QR_MAX_MONO/cells` and z98res `CELL_BUF` to 49x49/196x196 equivalents; update hardcoded “max 53” strings; update tests, including 134 accept / 135 fallback or reject and the >134 output-URL fallback.
- [ ] **Step 6: Run GREEN.** Run the new fixture, `stdlib_qr_encode_xmod`, `stdlib_qr_dib_xmod`, existing QR fixtures, and the affected app tiers.
- [ ] **Step 7: Commit.** `git add sf/src/std_qr.zig sf/src/std_resident.zig examples/z98/z98res examples/z98/z98drop examples/z98/qrtool repro/mi_matrix/stdlib_qr_encode_xmod repro/mi_matrix/stdlib_qr_dib_xmod repro/mi_matrix/stdlib_qr_large_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): extend QR capacity"`.

---

### Task 7: Shared upload substrate

**Files:**
- Create: `sf/src/std_upload.zig`
- Create: `repro/mi_matrix/stdlib_upload_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_http.httpPutStreamBodyOver`, `std_file`, `std_time`, `std_state`.
- Produces: `UploadError = error{ ReadFailed, BadState, HttpFailed, NonRetryable, ResumeMismatch, TooLarge }`; `UploadSource = struct { ctx: *void, read_fn: fn (*void, []u8) UploadError!usize, total_lo: u32, total_hi: u32 }`; `UploadState = struct { version: u8, offset_lo: u32, offset_hi: u32, attempts: u8, next_delay_ms: u32 }`; `UploadResult = struct { location: [2048]u8, location_len: usize }`; `uploadStream(t, method, url, headers, content_type, source, state, chunk_size: usize, arena: *Arena, out: *UploadResult) UploadError!void`; it wraps `UploadSource.read_fn` (UploadError) in the `std_http.RequestSource` (HttpError) shim, mapping non-retryable read failures to `NonRetryable`.
- `chunk_size=262144` for YouTube; `chunk_size=0` means one streamed PUT for IA. 64-bit lengths/offsets are stored as `lo/hi` `u32` pairs and combined into `i64` only in locals, never as `u64` struct fields. For `chunk_size=0`, `total_hi != 0` (at/above 4 GiB) returns `TooLarge` before any request; never truncate into `usize`. Resume state is `version=1`, 4-byte CRC via `std_state`, and survives restart. Backoff is 1s/2s/4s/8s/16s/32s/60s with deterministic jitter. `redactHeader`/`redactUrl` remove credentials from all error/log text.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Mock transport: one-shot PUT and 256 KiB chunks, 308/Range resume, exact content length, retry/backoff, resume-state CRC/rollback, non-retryable abort, redacted URL/header, `TooLarge` (including `chunk_size=0` with `total_hi != 0`), lo/hi length reassembly, and a 2 KB `location` session URI.
- [ ] **Step 3: Run RED.** Run the focused upload fixture; expect missing module.
- [ ] **Step 4: Implement.** Fixed buffers from caller/GPA, no full-file read, no secrets in error text, deterministic jitter, 4 KB max stack frame.
- [ ] **Step 5: Run GREEN.** Run the fixture and existing HTTP/TLS fixtures; run the default `-fsafe` harness.
- [ ] **Step 6: Commit.** `git add sf/src/std_upload.zig repro/mi_matrix/stdlib_upload_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add shared upload substrate"`.

---

### Task 8: Resident-safe bidirectional clipboard

**Files:**
- Modify: `sf/src/std_shell.zig`
- Modify: `sf/src/std_shell_pal.zig` (required; no getter exists)
- Create: `sf/src/std_shell_clip.zig` (target-neutral pure filter/cap helper; no Windows/PAL imports)
- Create: `repro/mi_matrix/stdlib_clipboard_filter_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create Windows-only fixture: `repro/mi_matrix/win_m4c_clipboard_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt` (filter fixture only)

**Interfaces:**
- Produces: `std_shell_clip.MAX_CLIP: usize = 32768`; `pub fn filterText(src: []const u8, out: []u8, dropped: *usize) usize` accepts only bytes 32-126, CR/LF/TAB, caps at 32768, and reports dropped control bytes through `dropped`; `pub fn clipboardGetText(arena: *arena.Arena) ?[]u8` using `OpenClipboard(null)`, `GetClipboardData(CF_TEXT)`, `GlobalLock/GlobalSize`, copy, `GlobalUnlock`, `CloseClipboard`; 32,768-byte cap. Existing `clipboardSetText` remains. `clipboardGetText` returns null on OpenClipboard busy after a bounded retry. The Linux fixture tests only `std_shell_clip`; the Windows/Wine fixture tests the PAL getter.

- [ ] **Step 1: Add the filter fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixtures.** Linux `stdlib_clipboard_filter_xmod`: ANSI-only pass-through, CR/LF/TAB retained, control bytes dropped with count, 32,768 cap, empty input. Windows `win_m4c_clipboard_xmod`: round-trip, empty/missing clipboard, oversized text, and an `OpenClipboard` busy/failure path with a bounded retry.
- [ ] **Step 3: Run RED.** Run the filter fixture; expect missing `std_shell_clip`.
- [ ] **Step 4: Implement.** Add the pure filter module and import it by path; do not modify `sf/src/std.zig` (17 re-exports stay fixed). Implement the PAL getter with no window dependency; the resident’s hidden HWND is optional for ownership. The OS clipboard remains the source of truth. Handle `OpenClipboard` failure without leaking or hanging.
- [ ] **Step 5: Run GREEN.** Run the Linux filter fixture and the Windows/Wine fixture with exact NOTES commands; existing shell fixtures unchanged.
- [ ] **Step 6: Commit.** `git add sf/src/std_shell.zig sf/src/std_shell_pal.zig sf/src/std_shell_clip.zig repro/mi_matrix/stdlib_clipboard_filter_xmod repro/mi_matrix/win_m4c_clipboard_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add clipboard getter"`.

---

### Task 9: Full stdlib gate and seed v171

**Files:**
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh` seed comments
- Modify: `scripts/stdlib/check_win32_bindings.sh`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Create: `/tmp/p5m4c_gate/` logs (not committed)

**Interfaces:**
- Consumes: Tasks 1-8.
- Produces: frozen seed v171 before app work.

- [ ] **Step 1: Update the binding contract before any gate.** Change `scripts/stdlib/check_win32_bindings.sh` to expect **106 std files / 105 `std_*.zig` / 17 re-exports / by-path 88 = 76 + 11 + 1**. Commit this script change in the seed commit; do not run `verify_stdlib.sh` before it is applied.
- [ ] **Step 2: Run the full stdlib gate once.** `ZIG=/tmp/p5m4c_work/zig1_5_clean; bash scripts/stdlib/verify_stdlib.sh "$ZIG"`; expect `STDLIB GATE OK`, 0 failures over 434 fixture dirs (M4B 427 + 7 M4C Linux fixtures), including `stdlib_http_put_xmod`, `stdlib_jsonw_xmod`, `stdlib_iso8601_xmod`, `stdlib_pngenc_fixed_xmod`, `stdlib_qr_large_xmod`, `stdlib_upload_xmod`, and `stdlib_clipboard_filter_xmod`. Windows-only fixtures are not in `expected_dirs.txt`.
- [ ] **Step 3: Run the default `-fsafe` gate.** Run `bash scripts/stdlib/run_crypto_safe.sh "$ZIG"` and `bash scripts/stdlib/run_ecc_safe.sh "$ZIG"` over the M4B crypto/KEM/signature/TLS/X.509 safe sets plus the seven M4C fixtures; the crypto set must now include `repro/mi_matrix/stdlib_wg_transport_xmod` (Task 0A). Record the exact directory list, pass count, and no traps/panics.
- [ ] **Step 4: Run crosscheck and emit.** Run `bash scripts/stdlib/run_crosscheck.sh "$ZIG"` and `bash scripts/check_emit_support.sh "$ZIG"`; record exact counts. Any mismatch is a STOP.
- [ ] **Step 5: Rotate seed v171.** Base must be v170; fixed point unchanged; lib byte-identical to `sf/src`; use `bash scripts/seed/archive_seed.sh`; record exact archive/zip/manifest md5s.
- [ ] **Step 6: Update docs.** Seed facts, three new modules (`std_jsonw`, `std_upload`, `std_shell_clip`), PNG compression, QR v4-v6 capacities/consumers, clipboard, 64-bit audit, credential-hygiene expectations.
- [ ] **Step 7: Commit.** `git add README.md STD_README.MD docs/sf/QUICK_REF.md release/seed/CHANGELOG.md sf/docs/tech_docs/14_p5_tool_suite.md scripts/seed scripts/stdlib/check_win32_bindings.sh release/seed`; `git commit -m "chore(p5m4c): freeze stdlib and rotate seed v171"`.

---

### Task 9A: Shared TLS/root-CA/time transport helper

**Files:**
- Create: `examples/z98/common/tls_http.zig`
- Create: `examples/z98/common/mock_http.zig` (scripted `HttpTransport` factory for native tests)
- Create: `examples/z98/common/tests/tls_http_test.zig`
- Create: `examples/z98/common/tests/fixtures/` (recorded local-server responses only)
- Modify: `examples/z98/z98wall/fetch.zig` (replace app-local `RealFactory` with the shared helper)

**Interfaces:**
- Consumes: `std_tls`, `std_tls_io`, `std_net`, `std_rootca`, `std_time_sync`, `std_http.HttpTransport`.
- Produces: `pub fn openTransportUrl(url: []const u8, arena: *Arena, store: *std_x509.TrustStore, now_unix: i64) HttpTlsError!std_http.HttpTransport` (parses and rejects any non-`https://` URL), and `pub fn openTransport(host: []const u8, port: u16, ...)` for already-validated callers; it uses the caller-loaded M4B root store, enforces the M1 time gate, connects over TLS, and returns the existing `HttpTransport`. `MockHttp` scripts request/response bytes and is the only transport used by native app tiers. No app-local `RealFactory` copy remains.

- [ ] **Step 1: Write the failing helper test.** `MockHttp` returns a fixed response; a pre-2026 clock fails with a time-gate error; a missing root fails; `openTransportUrl("http://...")` is rejected before any connect. Every app tier consumes `MockHttp`, never live network.
- [ ] **Step 2: Run RED.** Run the helper test; expect missing module.
- [ ] **Step 3: Implement.** Reuse the M4B TLS/root-CA/time APIs; replace z98wall's `RealFactory` with the helper; no duplicate TLS code; close the transport on every error path.
- [ ] **Step 4: Run GREEN.** Run the helper test, z98wall fetch tier, and existing TLS/HTTP fixtures. No live network.
- [ ] **Step 5: Commit.** `git add examples/z98/common examples/z98/z98wall/fetch.zig`; `git commit -m "example(p5m4c): add shared TLS transport"`.

---

### Task 9B: Shared credential state and redaction helper

**Files:**
- Create: `examples/z98/common/cred.zig`
- Create: `examples/z98/common/tests/cred_test.zig`

**Interfaces:**
- Produces: `CredentialSlot = struct { bytes: [2048]u8, len: usize }`, `load(slot, path)`, `save(slot, path)`, `forget(slot, path)`, `redactForLog(slot) []const u8`, and `redactCrashState(text: []u8) void`; `installCrashRedaction()` used by every publish app before any credential is loaded. Uses `std_state` CRC+rollback; no secrets in error text. Access/JWT tokens are memory-only; the YouTube refresh token is persisted through `CredentialSlot` with CRC+rollback+redaction. The 2 KB slot covers IA keys, Bluesky app passwords, YouTube refresh tokens, and BYO client id/secret pairs.

- [ ] **Step 1: Write the failing helper test.** Save/load/forget round-trip; CRC mismatch rejects; `redactForLog` never returns the raw secret; `redactCrashState` removes a known secret; too-small buffer fails cleanly; 2 KB slot accepts a long token.
- [ ] **Step 2: Run RED.** Run the helper test; expect missing module.
- [ ] **Step 3: Implement.** Fixed buffers, no hidden heap, CRC+rollback, deterministic redaction, and `installCrashRedaction` wired before credential load.
- [ ] **Step 4: Run GREEN.** Run the helper test and the default `-fsafe` harness.
- [ ] **Step 5: Commit.** `git add examples/z98/common`; `git commit -m "example(p5m4c): add credential helper"`.

---

### Task 9C: Robust streaming redirects and replayable upload bodies

**Files:**
- Modify: `sf/src/std_http.zig`
- Modify: `sf/src/std_upload.zig`
- Modify: `repro/mi_matrix/stdlib_http_put_xmod/main.zig`, `expected.txt`
- Modify: `repro/mi_matrix/stdlib_upload_xmod/main.zig`, `expected.txt`
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh` seed comments
- Do not add fixture directories or `expected_dirs.txt` entries; counts stay 434.

**Interfaces:**
- `std_http` adds:
  - `RedirectPolicy = struct { max_hops: u8, https_only: bool, allow_host_suffix: []const u8, forward_sensitive_headers: bool }`.
  - `TransportFactory = struct { state: *void, open_fn: fn (*void, []const u8) HttpError!HttpTransport }`.
  - `ReplaySource = struct { state: *void, read_fn: fn (*void, []u8) HttpError!usize, reset_fn: fn (*void) HttpError!void }`.
  - `httpRequestBodyRedirectOver(arena, factory: *TransportFactory, method, url, headers, body_len, content_type, accept, body: *ReplaySource, policy: RedirectPolicy, sink, out_head) HttpError!void`.
- Redirect semantics: only `307` and `308` with `Location` are followed for a body request; `301/302/303`, missing `Location`, HTTPS downgrade, a disallowed host, or `max_hops` exceeded is `BadResponse`. Relative `Location` resolves against the current URL and preserves the scheme. `308` with `Range` and no `Location` is returned to the caller as resume; `308` with both `Location` and `Range` is `BadResponse`. Before every replay, call `reset_fn`; reset failure is `BadResponse`. `Authorization` and `Proxy-Authorization` are sensitive: keep them only on an allowed host when `forward_sensitive_headers` is true; otherwise strip them. `allow_host_suffix` empty means exact same host; a non-empty suffix matches that host or `*.` suffix (case-insensitive, dot boundary). Every transport opened through the factory is closed on all paths.
- `std_upload` adds `UploadSource.reset_fn: fn (*void) UploadError!void`, `UploadRedirect = struct { factory: *http.TransportFactory, policy: http.RedirectPolicy }`, and `uploadPutRedirect(factory: *http.TransportFactory, method, url, headers, content_type, source: *UploadSource, state: *UploadState, arena: *Arena, out: *UploadResult, redirect: *UploadRedirect) UploadError!void`. It is the single-PUT IA path: `state offset != 0` -> `ResumeMismatch`; `total_hi != 0` -> `TooLarge`; it wraps the source in `ReplaySource` and delegates to `httpRequestBodyRedirectOver`. Existing `uploadStream`/chunked 308 behavior remains unchanged for YouTube.
- `z98arch` policy: `max_hops=5`, `https_only=true`, `allow_host_suffix="archive.org"`, `forward_sensitive_headers=true`; any other host fails closed.

- [ ] **Step 1: Extend the existing fixtures with redirect cases before RED.** Add to `stdlib_http_put_xmod`: 307 absolute same-host, relative Location, allowed cross-host with auth forwarded, disallowed cross-host rejected, HTTPS downgrade rejected, missing Location, loop/max-hop failure, reset failure, and 308+Range vs 308+Location vs both. Add to `stdlib_upload_xmod`: single-PUT 307 then success, reset called once, 4 GiB `TooLarge`, and chunked 308+Range unchanged.
- [ ] **Step 2: Run RED.** Run both focused fixtures; expect missing redirect APIs/semantics.
- [ ] **Step 3: Implement `std_http` redirect/replay.** Add the resolver, policy, factory, source reset, bounded hops, scheme/host checks, sensitive-header handling, and 308 disambiguation. Keep existing `httpRequestBodyOver` and non-redirect behavior unchanged.
- [ ] **Step 4: Implement `std_upload.uploadPutRedirect`.** Add `UploadSource.reset_fn` and update the existing upload fixture/callers. Do not change `uploadStream` chunked 308 resume.
- [ ] **Step 5: Run GREEN.** Run both focused fixtures, existing HTTP/TLS fixtures, `stdlib_wg_transport_xmod` safe, and the default `-fsafe` harness.
- [ ] **Step 6: Run the full stdlib gate once.** Refresh `/tmp/p5m4c_work/lib/`; `verify_stdlib.sh` must be 434/0, safe crypto/ecc 49/49 each, crosscheck 10/10, emit 9/9; record exact counts.
- [ ] **Step 7: Rotate seed v173.** Base v171; fixed point unchanged; lib 106/106 byte-identical; record archive/zip/manifest md5s. Update docs/seed comments from v171 to v173 and note the redirect/replay behavior.
- [ ] **Step 8: Commit.** `git add sf/src/std_http.zig sf/src/std_upload.zig repro/mi_matrix/stdlib_http_put_xmod repro/mi_matrix/stdlib_upload_xmod README.md STD_README.MD docs/sf/QUICK_REF.md release/seed/CHANGELOG.md sf/docs/tech_docs/14_p5_tool_suite.md scripts/seed release/seed`; `git commit -m "fix(std): harden streaming redirects and upload replay"`.


---

### Task 10: P13 `z98arch` Internet Archive publish

**Files:**
- Create: `examples/z98/z98arch/main.zig`
- Create: `examples/z98/z98arch/ia.zig`
- Create: `examples/z98/z98arch/README.md`, `WIN98.md`
- Create: `examples/z98/z98arch/tests/tier_arch.sh`
- Create: `examples/z98/z98arch/tests/fixtures/` (recorded responses only)

**Interfaces:**
- Consumes: `std_upload.uploadPutRedirect`, `std_http.TransportFactory`, `std_file`, `std_crypto.crc32`, `std_time` civil/ISO, `std_qr`, `examples/z98/common/tls_http.zig`, `examples/z98/common/mock_http.zig`, `examples/z98/common/cred.zig`.
- Produces: `z98arch <file>`, `z98arch --set-key <access>:<secret>`, and `z98arch --forget`; streaming PUT to `s3.us.archive.org/<identifier>/<filename>`, `Authorization: LOW <access>:<secret>`, `x-archive-auto-make-bucket: 1`, ASCII `x-archive-meta-*`, `x-archive-queue-derive: 0`, optional `x-archive-size-hint`, `Expect: 100-continue`; deterministic `z98-image-<yyyymmdd>-<crc32hex>` (ASCII, max 100 chars; filename percent-encoded); item/file/metadata URLs; QR of the item URL, with a BMP fallback if >134 bytes; files at/above 4 GiB are rejected as `TooLarge` before any PUT.

- [ ] **Step 1: Write the failing IA tier.** Recorded fixture asserts PUT line, `LOW` header shape, metadata headers, exact `Content-Length`, deterministic identifier, output URLs/QR, 401/403 auth failure, same-content -> same id / different-content -> different id, `--set-key`/`--forget`, and >=4 GiB -> `z98arch: file too large` with no PUT.
- [ ] **Step 2: Run RED.** Run `tier_arch.sh`; expect missing app.
- [ ] **Step 3: Implement.** Stream the file; never load it; use the shared TLS/mock transport and `std_upload.uploadPutRedirect` with the Task 9C policy (`max_hops=5`, HTTPS-only, `allow_host_suffix="archive.org"`, forward sensitive headers); store keys through `cred.zig`; add `--set-key`/`--forget`; redact credentials from logs and crash state; retry transient failures; reject non-image files cleanly; files at/above 4 GiB (`total_hi != 0`) are rejected as `TooLarge` before any PUT and print `z98arch: file too large`.
- [ ] **Step 4: Run GREEN.** Run `tier_arch.sh`; no live network.
- [ ] **Step 5: Commit.** `git add examples/z98/z98arch`; `git commit -m "example(p5m4c): add Internet Archive publish"`.

---

### Task 11: P14 `z98sky` Bluesky publish

**Files:**
- Create: `examples/z98/z98sky/main.zig`
- Create: `examples/z98/z98sky/atproto.zig`
- Create: `examples/z98/z98sky/README.md`, `WIN98.md`
- Create: `examples/z98/z98sky/tests/tier_sky.sh`
- Create: `examples/z98/z98sky/tests/fixtures/` (recorded responses only)

**Interfaces:**
- Consumes: `std_upload`, `std_http`, `std_jsonw`, `std_json`, `std_pngenc.encodeCompressed`, `std_image`, `std_bmp` read, `std_time.formatIso8601UtcMillis`, `std_qr`, shared TLS/cred/mock helpers.
- Produces: `z98sky <image>`, `z98sky --set-app-password <handle>:<password>`, and `z98sky --forget`; app-password session (`createSession`), `uploadBlob` (≤1 MB), `createRecord` with `createdAt` exact `YYYY-MM-DDTHH:MM:SS.000Z`, downscale/PNG retry loop, output post URL/QR; if the post URL exceeds `std_qr.MAX_URL=134`, write a BMP and print the URL instead of a QR.

- [ ] **Step 1: Write the failing Bluesky tier.** Fixtures for session success/auth failure/refresh; blob 1 MB boundary; downscale-and-retry termination; `createdAt` exact `.000Z` form; createRecord JSON shape; output URL; long-handle >134 URL BMP fallback; 300-byte text accept / 301 reject; `--set-app-password`/`--forget`.
- [ ] **Step 2: Run RED.** Run `tier_sky.sh`; expect missing app.
- [ ] **Step 3: Implement.** Downscale long edge to ≤1000 px, encode fixed-Huffman PNG, retry 20% smaller up to 4 attempts, reject with a reason; ASCII 300-byte text cap; implement `createSession` and `refreshSession`; use shared TLS/cred/mock helpers; never log app password; fall back to text-only post if the image cannot fit.
- [ ] **Step 4: Run GREEN.** Run `tier_sky.sh`; no live network.
- [ ] **Step 5: Commit.** `git add examples/z98/z98sky`; `git commit -m "example(p5m4c): add Bluesky publish"`.

---

### Task 12: P8 `z98up --youtube` adapter

**Files:**
- Create: `examples/z98/z98up/main.zig`
- Create: `examples/z98/z98up/oauth.zig`
- Create: `examples/z98/z98up/upload.zig`
- Create: `examples/z98/z98up/state.zig`
- Create: `examples/z98/z98up/README.md`, `WIN98.md`
- Create: `examples/z98/z98up/tests/tier_up.sh`
- Create: `examples/z98/z98up/tests/fixtures/` (recorded responses only)

**Interfaces:**
- Consumes: `std_upload`, `std_http`, `std_json`, `std_qr`, `std_state`, `std_file`, `std_crypto.crc32`, shared TLS/cred/mock helpers.
- Produces: `z98up --youtube <file>`, `z98up --set-client <id>:<secret>`, `z98up --paste-refresh-token <token>`, and `z98up --forget`; official device flow (`device/code`, `token`), QR of verification URL, **large `user_code` text**, 256 KiB resumable upload, `Content-Range`, 308/Range resume, status query, token/session state, quota display, BYO client id/secret; `refreshSession()` and a paste-refresh-token fallback when the device flow is unavailable. `state.zig` persists the session URI (2 KB), confirmed bytes lo/hi, file identity (size + CRC), and the refresh token (through `CredentialSlot` with CRC+rollback+redaction; access/JWT tokens stay memory-only); 5xx status queries retry with the same session.

- [ ] **Step 1: Write the failing tier.** Mock `authorization_pending`, `slow_down` (+5 s), `access_denied`, `expired_token`, success; assert early eligibility check, `user_code` large text, BYO client id/secret, session-init `Location`, status query, 5xx retry, 256 KiB alignment, resume after restart, paste-refresh-token fallback, quota, QR, token redaction, `--set-client`/`--forget`.
- [ ] **Step 2: Run RED.** Run `tier_up.sh`; expect missing app.
- [ ] **Step 3: Implement.** Use the shared TLS/mock transport and upload substrate; keep file offsets in `i64` locals and lo/hi in state; persist confirmed bytes and session URI; resume after restart; no live network in CI.
- [ ] **Step 4: Run GREEN.** Run `tier_up.sh`.
- [ ] **Step 5: Commit.** `git add examples/z98/z98up`; `git commit -m "example(p5m4c): add YouTube upload adapter"`.

---

### Task 13: P11 `z98clip` clipboard handoff

**Files:**
- Create: `examples/z98/z98clip/main.zig`
- Create: `examples/z98/z98clip/clip.zig` (shared route logic)
- Create: `examples/z98/z98clip/README.md`, `WIN98.md`
- Create: `examples/z98/z98clip/tests/tier_clip.sh`
- Modify: `examples/z98/z98res/main.zig` only for the detached menu entry

**Interfaces:**
- Consumes: `std_http1` server, `std_resident`, `std_shell.clipboardSetText`, new `clipboardGetText`, `std_shell_clip.filterText`, `std_qr`.
- Produces: standalone `z98clip` server with `GET /clip?t=TOKEN` (textarea) and `POST /clip?t=TOKEN` (set clipboard); Win98→phone page renders current clipboard. Token, LAN bind, 32 KB ANSI cap, default `clip_ttl=300` seconds (max 3600), visible tray-tip indicator, default off unless `clip_enabled=1`; QR of `http://HOST:PORT/clip?t=TOKEN`, with BMP fallback if >134 bytes. z98res launches `z98clip.exe` detached; it does not share z98drop's listener.

- [ ] **Step 1: Write the failing clip tier.** Token required; GET page; POST stores clipboard; GET reads clipboard; ANSI filter; 32 KB cap; no file access; default-off; TTL expires; visible indicator; OpenClipboard busy path; >134 URL BMP fallback.
- [ ] **Step 2: Run RED.** Run `tier_clip.sh`; expect missing app.
- [ ] **Step 3: Implement.** Reuse z98drop server patterns; no second message pump; default off unless enabled; enforce TTL; show a tray tip while active; use `std_shell_clip.filterText` for the ANSI/32 KB filter with no local duplicate; QR of `http://HOST:PORT/clip?t=TOKEN`.
- [ ] **Step 4: Run GREEN.** Run `tier_clip.sh` and `TIER_RES`; Wine evidence only.
- [ ] **Step 5: Commit.** `git add examples/z98/z98clip examples/z98/z98res`; `git commit -m "example(p5m4c): add clipboard handoff"`.

---

### Task 14: P15 photo-ingest automation

**Files:**
- Modify: `examples/z98/z98wall/main.zig` (add `--ingest <file>`)
- Modify: `examples/z98/z98wall/wall.zig` only if ingest needs shared compose helpers
- Modify: `examples/z98/z98wall/README.md`, `WIN98.md`
- Modify: `examples/z98/z98res/main.zig` (5 s inbox poll)
- Modify: `examples/z98/z98res/README.md`, `WIN98.md`
- Create: `examples/z98/z98res/tests/tier_ingest.sh`

**Interfaces:**
- Consumes: z98drop inbox, `std_file.readDir`, `std_image.sniff`, codec decode, `std_image.fitCrop`, `std_pngenc`, `std_crypto.crc32`, `std_resident.timerSet`, shared TLS helper for ntfy.
- Produces: `z98wall --ingest <file>`; resident 5 s poll; CRC dedupe; reject dir on unsupported/oversized; collection update; BMP/wallpaper; move original into collection; spawn worker per file; optional ntfy. The ingest worker keeps the existing z98wall 24,000,000-byte image-pipeline budget; it does not claim an 8 MB budget.

- [ ] **Step 1: Write the failing ingest tier.** Drop PNG/JPEG/GIF/BMP/TGA/PNM into INBOX; assert collection add, dedupe by CRC, WebP and oversized -> `REJECT`, EXIF orientation honored, original moved, manifest updated, 5 s timer fires exactly once per poll, worker crash isolated, resident keeps running, optional ntfy uses TLS, and the worker peak stays within the 24 MB stage budget.
- [ ] **Step 2: Run RED.** Run `tier_ingest.sh`; expect missing mode/poll.
- [ ] **Step 3: Implement.** Poll with `ReadDir` on a 5 s timer; create `COLLECT/INBOX` and `COLLECT/INBOX/REJECT` if missing; spawn `z98wall.exe --ingest`; validate path; no `ReadDirectoryChangesW`; keep last wallpaper on failure; move rejected originals to `COLLECT/INBOX/REJECT`; move accepted originals into `COLLECT`; update manifest; optional ntfy only if configured.
- [ ] **Step 4: Run GREEN.** Run `tier_ingest.sh`, `tier_wall*`, `tier_res*`.
- [ ] **Step 5: Commit.** `git add examples/z98/z98wall examples/z98/z98res`; `git commit -m "example(p5m4c): add photo ingest automation"`.

---

### Task 15: Harden regression edges and rotate seed v174

**Files:**
- Modify: `sf/src/std_http.zig`
- Modify: `sf/src/std_upload.zig`
- Modify: `repro/mi_matrix/stdlib_http_put_xmod/main.zig`, `expected.txt`
- Modify: `repro/mi_matrix/stdlib_upload_xmod/main.zig`, `expected.txt`
- Create: `examples/z98/common/tests/tier_common.sh`
- Modify: `examples/z98/z98wall/tests/fetch_test.zig` to use `examples/z98/common/mock_http.zig`
- Modify: `examples/z98/qrtool/main.zig`, `examples/z98/qrtool/tests/qr_core_test.zig` or `tier_qr.sh`
- Modify: `examples/z98/z98up/tests/up_test.zig`
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`, `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh`
- Do not add fixture directories or `expected_dirs.txt` entries; counts stay 434.

**Interfaces:**
- `std_http.HttpError` gains `RedirectDenied`; `httpRequestBodyRedirectOver` returns it for disallowed host, HTTPS downgrade, over-hop/loop, missing/ambiguous `Location`, or reset failure.
- `std_upload.uploadPutRedirect` maps `RedirectDenied` to `NonRetryable`; chunked `doRequest` maps `BadUrl`, `BadHeader`, `TooLarge`, and `RedirectDenied` to `NonRetryable`, so policy/encoding failures do not enter the 1/2/4/8/16/32/60 s retry ladder.
- `std_upload` chunk header array uses a fixed `[16]Header` local copy (reject `headers.len + 1 > 16` as `NonRetryable`); remove the unaligned byte-arena `@ptrCast([*]Header, ...)`.
- URL resolution normalizes absolute, protocol-relative (`//host/path`), relative, query-only, trailing-slash, duplicate-slash, and dot-segment `Location` values; host/scheme policy applies to every form.
- `qrtool --show` never underflows: if `cdim * 2 > SHOW_COLS` or `cdim > SHOW_ROWS`, print a clear `QR too large for preview; use --bmp` and do not index off-screen.
- Task 1 fixture adds CR/LF/NUL header rejection and short/over body-length rejection. Task 12 fixture adds identity-mismatch discard, 404 session-lost, and >2 KB Location rejection.
- `tier_common.sh` runs `tls_http_test` and `cred_test`; z98wall fetch test consumes `common/mock_http.zig` (no inline duplicate).

- [ ] **Step 1: Write/extend the RED fixtures.** Add redirect-policy fail-fast and URL-form cases to `stdlib_http_put_xmod`; add non-retryable and fixed-header cases to `stdlib_upload_xmod`; add qrtool v4-v6 preview bounds; add Task 1 header/body and Task 12 resume-edge cases; create `tier_common.sh`.
- [ ] **Step 2: Run RED.** Run the focused HTTP/upload/qrtool/up/common tests; expect missing `RedirectDenied`, normalization, bounds, resume-edge, or tier coverage.
- [ ] **Step 3: Implement `std_http`.** Add `RedirectDenied`, full Location normalization, and fail-fast policy mapping; keep 307/308 payload/replay semantics and auth policy unchanged.
- [ ] **Step 4: Implement `std_upload`.** Map non-retryable errors, replace the unaligned header cast with the fixed 16-header copy, and keep chunked 308 resume unchanged.
- [ ] **Step 5: Close app/test edges.** Fix qrtool preview bounds; add Task 12 resume-edge tests; wire `tier_common.sh`; switch z98wall fetch test to shared `mock_http.zig`.
- [ ] **Step 6: Run GREEN.** Focused fixtures, `tier_common.sh`, qrtool tier, z98up tier, z98wall fetch tier, existing HTTP/TLS fixtures, and default `-fsafe` for changed fixtures.
- [ ] **Step 7: Run full gate and rotate seed v174.** Full gate 434/0, safe crypto/ecc 49/49 each, crosscheck 10/10, emit 9/9. Base v173; fixed point unchanged; lib 106/106 byte-identical; record archive/zip/manifest md5s and update docs/seed comments to v174.
- [ ] **Step 8: Commit.** `fix(std): close redirect and upload regression edges`, followed by app/test commit `test(p5m4c): close app regression edges`, then `chore(p5m4c): rotate seed v174`; record exact hashes.

---

### Task 16: Resident menu, kit, imports, matrix, docs, and final review

**Files:**
- Modify: `examples/z98/z98res/main.zig`, `examples/z98/z98res/resident.ini.sample` (now exists from M4A)
- Modify: `scripts/win32_cross/prepare_p5_m4_kit.sh`
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Create: `scripts/check_credential_hygiene.sh`
- Modify: `lin_bin/README.md`, `lin_bin/cookbook.md`
- Modify: `docs/sf/QUICK_REF.md`
- Verify: all app tiers, import gates, matrix, corpus
- Create: `/tmp/p5m4c_final/` logs (not committed)

**Interfaces:**
- Consumes: Tasks 10-15.
- Produces: M4C kit and evidence.

- [ ] **Step 1: Verify the resident menu and wire crash redaction.** Confirm Task 13's `Share clipboard` entry and add `Publish to Internet Archive...`, `Post to Bluesky...`, `Upload to YouTube...`, and `Open collection` with ASCII labels; load via `[menu.N]`. Wire `installCrashRedaction()` into z98res and every publish app before credentials load; no duplicate `Share clipboard` owner.
- [ ] **Step 2: Update the kit generator.** Pin `ZIG=/tmp/p5m4c_work/zig1_5_clean` (v174) explicitly; add z98arch/z98sky/z98up/z98clip source and wrappers; include z98res/z98drop/qrtool; keep source-only output; rebuild MinGW wrappers; `LOG CHECK OK`.
- [ ] **Step 3: Update import whitelist.** Add only symbols actually imported; keep Win9x gate exact.
- [ ] **Step 4: Run import gates.** z98view/z98wall/z98res/z98drop/z98arch/z98sky/z98up/z98clip/qrtool; expect PASS.
- [ ] **Step 5: Run app and helper tiers.** TIER_ARCH, TIER_SKY, TIER_UP, TIER_CLIP, TIER_INGEST, TIER_RES, TIER_DROP, TIER_WALL*, plus `examples/z98/common/tests/tls_http_test.zig`, `cred_test.zig`, `examples/z98/z9git/tests/emit_httpgit.sh`, and `ingest` helper tests with exact commands recorded.
- [ ] **Step 6: Run the credential and Bilibili gates.** `scripts/check_credential_hygiene.sh` greps only `examples/z98` app sources/logs/crash state (exclude `examples/P5-*.txt`, plans, specs, and case-insensitive false positives like `wBitsPerSample`) for committed-secret patterns, `X-Upos-Auth`, `std_cookies`, `WBI`, `bili_jct`, `SESSDATA`, `qrcode_key`, Bilibili, and upos; expect clean.
- [ ] **Step 7: Run matrix/corpus.** 30/30 matrix; corpus counts recorded; new dirs classified.
- [ ] **Step 8: Update docs.** IA/Bluesky/YouTube usage, credential warning, no-Bilibili statement, P11/P15 flow, seed v174, live-operator gate, ingest 24 MB image budget (not 8 MB).
- [ ] **Step 9: Commit.** `git add scripts/win32_cross scripts/check_credential_hygiene.sh lin_bin docs examples/z98`; `git commit -m "docs(p5m4c): add publish and pairing kit"`.
- [ ] **Step 10: Review.** No merge until independent review and operator approval; hardware remains PENDING.
