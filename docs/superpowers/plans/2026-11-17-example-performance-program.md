# Example Performance and Std/Examples Safety Program Implementation Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: Tasks 0-19 and follow-on P2/P3 work landed through the P5 plans; manual/TLS refinement work folded into the program is accepted as completed; remaining appended/unchecked items are accepted as closed/deferred.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Z98 showcase examples perform credibly on Win9x-era hardware and remove the highest-risk stdlib/example correctness debt before broader refactoring. The existing performance tasks are historical; the executable work starts with P0 safety tasks 21-25.

**Architecture:** Part A is the historical performance program. Part B is a correctness-first cleanup: allocator/upload/HTTP/crypto safety, then a post-P0 decision on app-common extraction, stdlib boundary cleanup, and example decomposition. Refactor work is gated behind the P0 stop; stdlib changes do not start until the operator decides whether they justify a new seed.

**Tech Stack:** Z98 (strict Zig subset) emitting C89; current seed baseline **v179**, fixed point `0e78817e97d520355ea13406a38c5637`; `-fsafe` is the current gate/release profile (`-ffast` remains blocked by D36); Linux host gates build `-m32 -std=c89`; per-example `tests/tier_*.sh`. OWC `/ox` and Win98 execution remain operator-only. Amendment 5 merges TLS remediation into P2 (Tasks 31-35) and freezes **v179** at Task 35A; the manual refinement is Part C after P3.

**Spec:** This plan implements the findings recorded in `examples/z98/z9gb/KNOWN_GAPS.md` (§3, §3.1), `examples/z98/z9play/NOTES.md`, `examples/z98/z9play/demo/win9x_README.txt`, and the audit in this plan's task list. Where a spec doc exists it is the authority: `docs/superpowers/specs/2026-10-11-z9play-ogg-player-design.md`, `docs/superpowers/specs/2026-10-19-z9play-streaming-playback-design.md`. Amendment 5 adds the operator-authored specs `docs/superpowers/specs/2026-12-14-tls-handshake-remediation-design.md` and `docs/superpowers/specs/2026-12-14-manual-presentation-refinement-design.md` (raw copies: `examples/tls_issue_plan.txt`, `examples/manuals_style_refinement.txt`); the audit source is `examples/tls_issue.md`.

## Global Constraints

- Z98 subset only (see `docs/sf/AGENTS.md` §1.3): no generics/`anytype`/`@Type`, no `@cImport`, no pointer captures, `switch` requires `else`, no method syntax, strict `i32`/`usize` `@intCast`.
- Edits: use only the `edit` tool or `fastedit` (line-based). **Python/sed bulk transforms are prohibited** (`docs/sf/AGENTS.md` X.3). Re-read before every `fastedit`.
- Do not make compiler/emitter changes. The 8-pin `--dump-c89` table in `docs/sf/QUICK_REF.md` must not move for example-only changes; the only permitted movement is the documented seed-freeze re-baseline at Task 35A (v179), matching the v178 rotation (update `docs/sf/QUICK_REF.md`, `scripts/compiler/gate_lower_depth.sh`, CHANGELOG, plan baseline, and record checksums). Example sources are user code; each example's own recorded dump md5 (in its `NOTES.md`/`README.md`) must be re-baselined in the task that changes it.
- Current build profile: `-osw` + default `-fsafe`. `-ffast` is blocked by D36 and must not be used for release or P0 safety gates. The existing `run_fixtures.sh` `-ffast` sweep is a deterministic regression harness only; P0 safety cases use `run_crypto_safe.sh`/`run_gpa_safe.sh`. App-tier fixture recorders may use `-ffast` only as test data generators, never as the shipped app build. OWC `/ox` remains operator-only.
- Tasks 0-20 are historical performance work. Do not re-run them. Part B starts at Task 21 on seed v178; P1 is operator-authorized (Tasks 26-30) and P2/P3 remain blocked until the next operator STOP.
- P0 is correctness/security only. P1 Tasks 26-30 are authorized; P2 merged/TLS remains blocked until the post-P1 operator STOP; P3 requires its own later gate. P2 stdlib changes are authorized only within the approved P2 scope and freeze at Task 35A (v179); no compiler/emitter edits, and no mixing phases.
- Do not re-plan or duplicate modules already delivered: `common/cred.zig`, `common/tls_http.zig`, `common/mock_http.zig`, `common/text_fold.zig`, `common/ui_gfx.zig`, `common/pixel_source.zig`, `common/pixel_source_win.zig`, `common/ui_replay.zig`, `common/ui_settings.zig`, `common/ui_geom.zig`.
- No compiler/emitter changes, no new generic/method/trait abstractions, no hidden heap, no local array over 4 KiB, and no changes to the do-not-refactor areas listed in this plan's Z98 constraints.
- Every Part B task is RED-first and must name the covering test. A compile-only pass is not acceptance.
- Every example fix keeps runtime behavior byte/bit-identical where a golden exists: z9play PCM (tolerance + RMS LSB + 3× SHA-1 determinism), z9play WAV output, z9gb frame output (headless), z9edit save bytes and screenshots, z9torr/z9git data correctness.
- All build/dump invocations run sequentially from the repo root (`.zig1_*.tmp` CWD collision hazard, QUICK_REF).
- Gates are runtime gates; a compile-only pass is not acceptance (`docs/sf/AGENTS.md` §2.5.3).
- Do not weaken or skip a gate to make a task pass. Missing external ROM/tool = truthful `SKIP`, never `PASS`.

## Review Focus

1. **Bit-reader output drift.** A refactored reader that mis-orders LSB/MSB, mis-handles the `n <= 32` boundary, or drops the accumulator on `brSkip` changes decoded PCM silently. Pinned by each reader task's golden comparison (z9play tolerance/RMS + FLAC exact; 3× determinism).
2. **End-of-stream/truncation semantics.** Vorbis must keep tolerating short packets (past-end reads yield zero bits, `decodeScalar` returns `-1`/single-symbol; `brRead` returns `error.Truncated` before consuming), and FLAC must keep returning `error.Truncated`/`error.BadFrame` with the frame-header CRC-8 recording intact. Pinned per reader task with truncated-packet tests.
3. **Win9x vs host toolchain ABI.** The dynarec call is emitted C calling hand-emitted machine code; Watcom default `__watcall` (register args) vs `Z98_STDCALL` (callee-clean stack args) changes where the `*DynCtx` argument lands and who pops it. Any fix must be verified in the OWC no-CRT build (Wine + operator hardware), not only the mingw build. Pinned by Task 4's Wine OWC reproduction, the `ret $N` evidence, and `tier_dynarec`/`tier_win32`.
4. **z9edit cache invalidation.** The cached line map must stay correct across insert/delete, newline edits, CRLF folding, gap moves, undo, and large pastes; a stale map shows wrong gutter numbers/line text. Pinned by Task 7's differential test vs the naive scan.
5. **Idle-behavior regressions.** z9torr's added sleep must not delay stall detection/timeouts or the `<500 ms` fallback gate; z9edit skipping repaints must not break the smoke-byte or theme-screenshot goldens. Pinned in Tasks 8 and 9.

---

## Amendment 4 — Part B safety first, then refactor

Baseline: seed v179 (rotated 2026-12-14 from P2/TLS HEAD `a533cea6`; fixed point unchanged `0e78817e…`); 122 std files / 121 `std_*.zig` / 17 re-exports / by-path 104 = 86+17+1; 478 fixture dirs.

Build the P0 work compiler once:
```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5post_p0
ZIG=/tmp/p5post_p0/zig1_5_clean
```
All P0 commands below use `$ZIG`.

Execution order from this amendment:

1. Task 21 allocator and buffer bounds.
2. Task 22 upload and crypto contracts.
3. Task 23 HTTP transport and redirect unification.
4. Task 24 small core correctness.
5. Task 25 P5-M4D and test-seam safety.
6. **STOP-P0.** Operator reviews P0 and decides whether P1-P3 proceed and whether P0 stdlib changes justify seed v178.
7. If approved: Phase 9 app-common (Tasks 26-30), then **STOP-P1 operator approval** before Phase 10 merged stdlib boundaries + TLS remediation (Tasks 31-35 including split 32Ba/32Bb, 35A seed freeze, 35B TLS app policy/live validation; one **v179** freeze), Phase 11 example decomposition (Tasks 36-41) plus Final Task 42, then Part C manual presentation refinement (Tasks 43-48). If P2 changes stdlib after v178, the operator either freezes v179 or explicitly defers that change; Amendment 5 defines the merged P2/TLS scope but does not authorize P2 dispatch before the post-P1 STOP.

Part B does not authorize compiler changes. It preserves the Part B Z98 constraints below and the existing performance plan's do-not-refactor lists. P0 tasks may change stdlib source, but no seed freeze occurs until STOP-P0.

### Part B Z98 constraints and do-not-refactor

- No methods, generics, traits, closures, `comptime`, or new aggregate `std` barrel imports. Existing modules that already do this are grandfathered; do not refactor them in P0.
- Use free functions, fixed arrays, tagged unions, explicit error sets, function-pointer seams, and caller-owned arenas/buffers.
- No hidden heap; no local array over 4 KiB; no `[]synthetic`.
- Preserve `@cInclude` isolation in `_pal` modules; neutral modules must not import Windows headers.
- Preserve COM vtable slot order, Win98 struct sizes/layouts, `extern "stdcall"` types, and closed-world symbol behavior.
- Manual cleanup is intentional; `defer`/`errdefer` are not reliable in this compiler. Use app-local fail helpers.
- Inner `undefined` in returned structs lowers incorrectly; use out-params.
- `switch` requires `else`; use masked shifts and `+%`/`-%`/`*%` where intentional; keep constant-time selects.
- Keep module globals where 1 MiB stack/32-bit/coroutine frame stability requires them.
- Do not refactor: unrolled SHA/MD5/Keccak/Poly1305/ChaCha/GHASH, X25519/ECC engines, ML-KEM/ML-DSA/SLH-DSA ordering and tables, FIPS parameter tables, QR ECC/mask/font tables, DDraw COM vtables, Win98 layouts, `std_stream` async frame workaround, `std_sort` concrete wrappers, generated `std_rootca_data`, GPA fixture introspection.
- P1-P3 must not add compiler/emitter changes. Any stdlib change after P0 requires the STOP-P0 seed decision; later P2 changes require a new decision (v179 or defer).

---

## File Structure

New/modified files (all existing paths except the new plan/test files):

| File | Responsibility |
|---|---|
| `examples/z98/z9play/vorbis_setup.zig` | Vorbis bit reader (`BitReader`, `brInit`, `brRead`, `brSkip`) — word accumulator |
| `examples/z98/z9play/codebook.zig` | `decodeScalar` bit sink — accumulator fast path |
| `examples/z98/z9play/residue.zig` | `decodeScalarEop` bit sink — accumulator fast path |
| `examples/z98/z9play/flac.zig` | FLAC `StreamBitReader` — word accumulator, batched file refill, recording-safe |
| `examples/z98/z9play/platform/audio_win9x.zig` | `waitFree`/`drain` poll interval; bulk buffer copy |
| `examples/z98/z9play/main.zig`, `examples/z98/z9play/ui.zig` | `mixWrite` volume multiply (no per-sample divide) |
| `examples/z98/z9play/player.zig` | `playerRingAppend` bulk copy |
| `examples/z98/z9gb/dynarec/dynarec.zig`, `dynarec/x86.zig`, `dynarec/helpers.zig`, `dynarec/cache.zig` | Dynarec stdcall entry/helper ABI, glue offsets |
| `examples/z98/z9gb/timer.zig` | Batched `timerTick` |
| `examples/z98/z9gb/emu.zig` | Dirty-only `ppuSyncIn` |
| `examples/z98/z9gb/ppu.zig` | Single-pass line render (bg/window write fb directly) |
| `examples/z98/z9edit/buffer.zig` | Cached line-start map + incremental invalidation |
| `examples/z98/z9edit/ui.zig` | Dirty-driven paint, glyph runs, cached status scan |
| `examples/z98/z9edit/main.zig` | Paint-on-dirty loop (present stays each frame) |
| `examples/z98/z9torr/main.zig`, `wire.zig` | Idle sleep, single-pass slot scans, bulk copies |
| `examples/z98/z9git/httpgit.zig`, `packhash.zig` (new), `delta.zig`, `pack.zig` | Batched SHA-1 tail window, bulk copies |
| `examples/z98/z9play/tests/bitreader_test.zig` (new, wired into `tier_setup.sh`), `z9gb/tests/tier_dmg.sh` (inline `timer_test.zig` heredoc), `z9edit/tests/buffer_test.zig` (extended), `z9git/tests/packhash_test.zig` (new, wired into `unit_store.sh`) | Differential/unit tests for the refactors |
| `diagnostic-tier-flac-report.md` (scratch, under `.superpowers/sdd/…`) | per-failure ownership verdict for the z9play tier_flac/tier_tui failures (no source change) |
| `examples/z98/z9play/tests/tier_flac.sh`, `tier_tui.sh` | frame-aware mixed-completion/playlist waits (no program change) |
| `examples/z98/z9play/tests/tier_stream.sh` | sync the expected `tier_setup` count (22) after Task 1 |
| `z9play-profile-report.md` (scratch, under `.superpowers/sdd/…`) | decode-cost attribution for Vorbis/FLAC (no source change) |
| `z9play-fast-o2-report.md` (scratch) | pre/post `-ffast`+`-O2` z9play rates and callgrind attribution |
| `z9torr-idle-report.md` (scratch) | idle CPU per-wake attribution and backoff design |
| `z9gb-playability-report.md` (scratch, under `.superpowers/sdd/…`) | Task 18 measured throughput/fps, dynarec stats, ranked cost model (no source change) |
| `z9edit-responsiveness-report.md` (scratch, under `.superpowers/sdd/…`) | Task 19 backend identity, per-frame cost breakdown, ranked fixes (no source change) |

---

## Phase 0 — Baselines

### Task 0: Measurement harness and baseline table

**Files:**
- Create: `docs/superpowers/plans/2026-11-17-example-performance-baselines.md` (evidence log; tracked)
- Read: `docs/sf/QUICK_REF.md` seed recipe, each example's tier scripts

**Interfaces:**
- Consumes: nothing.
- Produces: the before/after metric table every later task appends to: z9play decode-rate (audio-s per wall-s), z9gb headless fps, z9torr idle CPU %, z9git clone/hash wall time, z9edit frame cost estimate.

- [ ] **Step 1: Build the compiler under test**

```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/perf_seed
# gate: script closure line (hop1 == hop2 for a std-only seed)
```

- [ ] **Step 2: z9play baseline** — emit + build Linux, time flat-out decode of both formats:

```bash
mkdir -p /tmp/perf_z9play
/tmp/perf_seed/zig1_5_clean -fsafe -o /tmp/perf_z9play examples/z98/z9play/main.zig
sh /tmp/perf_z9play/build_target.sh linux /tmp/perf_z9play/prog
/usr/bin/time -v /tmp/perf_z9play/prog --wav examples/z98/z9play/testdata/sine_stereo_44100.ogg /tmp/perf_z9play/ogg.wav
# repeat for a FLAC fixture (tests/mkfixtures.sh output or operator ROM sample path)
```

Record: fixture duration, wall seconds, derived decode-rate (audio-s/wall-s).

- [ ] **Step 3: z9gb baseline**

```bash
mkdir -p /tmp/perf_z9gb
/tmp/perf_seed/zig1_5_clean -fsafe -o /tmp/perf_z9gb examples/z98/z9gb/main.zig
sh /tmp/perf_z9gb/build_target.sh linux /tmp/perf_z9gb/prog
# headless, unpaced, fixed frame count with a public-domain test ROM from the tier harness
/tmp/perf_z9gb/prog --headless --turbo --no-audio --frames 600 --rom <rom> --fb-out /tmp/perf_z9gb/fb.bin
```

Record: frames/s.

- [ ] **Step 4: z9torr idle CPU + z9git throughput baselines**

```bash
mkdir -p /tmp/perf_z9torr /tmp/perf_z9git
# emit + build both; run z9torr against a local seed for 10 s and sample CPU with `timeout` + `/usr/bin/time -v`
# z9git: sh examples/z98/z9git/tests/profile_small.sh (existing perf harness)
```

Record: z9torr idle CPU% (expected ~100% today) and z9git `profile_small.sh` numbers.

- [ ] **Step 5: z9edit frame-cost estimate (no Linux GUI target)**

Read `ui.zig/uiPaint` and count per-frame work analytically (rows × `bufLineRange` rescans + per-char draw calls); record the count for a 5k-line file. GUI timing is operator-side (Wine smoke later).

- [ ] **Step 6: Commit the baseline log**

```bash
git add docs/superpowers/plans/2026-11-17-example-performance-baselines.md
git commit -m "docs(perf): baseline metrics for example performance program"
```

---

## Phase 1 — z9play (49% CPU)

### Task 1: Vorbis bit-reader word accumulator

**Files:**
- Modify: `examples/z98/z9play/vorbis_setup.zig:152-181` (`BitReader`, `brInit`, `brRead`, `brSkip`)
- Modify: `examples/z98/z9play/codebook.zig:265-284` (`decodeScalar`)
- Modify: `examples/z98/z9play/residue.zig:63-96` (`decodeScalarEop`)
- Test: `examples/z98/z9play/tests/bitreader_test.zig` (new; compile+run wired into `examples/z98/z9play/tests/tier_setup.sh` following the `tier_console.sh:67` pattern)

**Interfaces:**
- Consumes: existing `ogg.OggError`, `BitReader.pos` semantics (bit position, LSB-first reads).
- Produces: `BitReader` gains `acc: u64`, `acc_bits: u32`, `next_byte: usize`; `brInit(data: []const u8) BitReader` unchanged signature; `brRead(br: *BitReader, n: u32) ogg.OggError!u32` unchanged signature/semantics; `brSkip(br: *BitReader, n: u32) ogg.OggError!void` unchanged signature; new `pub fn brBitZero(br: *BitReader) u32` returning the next bit (0/1) and 0 past end **without** advancing `pos` past `nbits`.
- `brSkip` advances `n` bits; `pos` stays authoritative (consumed bits). It MUST NOT re-anchor by clearing `acc` and setting `next_byte = pos >> 3`, because that rewinds up to 7 bits when `pos % 8 != 0`. Correct behavior: discard prefetched accumulator bits and consume the partial byte first (`8 - (pos & 7)` bits, if non-zero), then advance whole bytes; `pos` ends at exactly the requested position.
- Keep the existing `decodeScalar` `used == 1` semantics: consume one bit when available, consume nothing past `nbits` (matches `vs.brRead(bits,1) catch 0`); `brBitZero` implements that same one-bit behavior for the fast path.

- [ ] **Step 1: Write the failing differential test**

`bitreader_test.zig`: for lengths 0..64 and bit counts 1..32, compare `brRead` against a naive bit-by-bit reference; assert `pos` equals total consumed bits; assert past-end returns `error.Truncated` with `pos` unchanged; assert `brSkip` then `brRead` equals naive; assert `brBitZero` past end returns 0 and clamps `pos` at `nbits`. The differential test must include non-byte-aligned `brSkip` values (1, 3, 7, 9, 13) followed by `brRead`, plus `brSkip` past `nbits` returning `Truncated` with `pos` unchanged (`vorbis_setup.zig:180-183` is the current skip).

- [ ] **Step 2: Run it to verify it fails**

Run: `sh examples/z98/z9play/tests/tier_setup.sh`
Expected: FAIL — `brBitZero` undefined (the new test entry does not compile).

- [ ] **Step 3: Implement the accumulator**

Refill from `data` in 8-bit steps into `acc`/`acc_bits` (max 7 bits resident before a 32-bit read); `brRead` shifts `acc` by `n`; `brSkip` discards prefetched accumulator bits, consumes the partial byte first (`8 - (pos & 7)` bits if non-zero), then advances whole bytes and leaves `pos` at exactly the requested bit; do not clear `acc` and re-anchor `next_byte` from `pos` (that rewinds up to 7 bits when `pos % 8 != 0`). `brBitZero` consumes from `acc`, refilling one byte at a time. Keep the bounds check `br.pos + n > br.nbits → error.Truncated` before any consumption.

- [ ] **Step 4: Switch the codebook hot path**

`decodeScalar` and `decodeScalarEop` use `brBitZero` for their one-bit tree walks (no error-union return per bit).

- [ ] **Step 5: Verify**

Run: `sh examples/z98/z9play/tests/tier_setup.sh` (new bitreader entry passes), then `sh examples/z98/z9play/tests/tier_decode.sh`, `tier_math.sh`, `tier_info.sh`.
Expected: PASS; PCM tolerance + 3× determinism unchanged.

- [ ] **Step 6: Commit**

```bash
git add examples/z98/z9play/vorbis_setup.zig examples/z98/z9play/codebook.zig examples/z98/z9play/residue.zig examples/z98/z9play/tests/bitreader_test.zig examples/z98/z9play/tests/tier_setup.sh
git commit -m "perf(z9play): word-accumulator Vorbis bit reader"
```

### Task 2: FLAC bit-reader word accumulator

**Files:**
- Modify: `examples/z98/z9play/flac.zig:660-760` (`StreamBitReader`, `sLoadByte`, `sReadBit`, `sReadBits`, `sReadSigned`, `sReadUnary`, `sAlignByte`)
- Test: extend `examples/z98/z9play/tests/flac_test.zig` (existing) with a truncated-frame + recording + prefetch multi-frame test

**Interfaces:**
- Consumes: `stream.bufferedFileRead(bf, out) StreamError!usize`, `bufferedFileReadByte` semantics.
- Produces: this reader is **MSB-first** (`sReadBit` uses `7 - bit_pos`; `sReadBits` builds `v = (v << 1) | bit` in `flac.zig:691-702`). The accumulator must preserve MSB-first order; do not copy the Vorbis LSB-first design. `StreamBitReader` gains `acc: u64`, `acc_bits: u32`; the existing `cur`/`bit_pos` fields are removed or kept only for the recording/provenance path; `sReadBit/sReadBits/sReadSigned/sReadUnary/sAlignByte` signatures unchanged.
- Produces: record bytes **as they are consumed while recording** (keep provenance for prefetched bytes; append the consumed byte to `hdr`), or otherwise guarantee the accumulator is empty at frame start. Current `sLoadByte` records at *load* (`flac.zig:679-682`) and `recording` is enabled per frame (`:956-957`); CRC-8 is computed over `hdr[0..hdr_len]` (`:1067-1069`). With prefetch, header bytes of the next frame can already be in the accumulator when `recording` turns on, so load-time recording loses them. Prefetching must never put next-frame payload bytes into `hdr`.
- Produces: `sAlignByte` consumes to the next byte boundary (discard `acc_bits & 7`). Prefetch must tolerate a short read at EOF (`bufferedFileRead` returns a short count; do not report `Truncated` while the bits actually needed are present).

- [ ] **Step 1: Write the failing test** — a bit-stream differential test over a fixed byte array: `sReadBits`/`sReadSigned`/`sReadUnary` vs the current per-bit reference; a truncated stream returns `error.Truncated` at the same bit; with `recording = true` the captured `hdr` bytes/`hdr_len` equal the byte-by-byte path for a header-length read. Add a multi-frame test with prefetch enabled — frame 1 followed by frame 2 must keep frame 2's header CRC-8 exact (the existing `tests/flac_test.zig` + `tier_flac.sh` must stay green).

- [ ] **Step 2: Run it — expect FAIL** (recording path not yet split).

- [ ] **Step 3: Implement** — prefetch 8 bytes via `bufferedFileRead` into `acc` when `!recording`; while `recording`, append each byte to `hdr` at consumption time (not at load time), preserving prefetched-byte provenance, and never append next-frame payload bytes. `sReadUnary` counts zero bits in `acc` word-wise (refilling between words) with the same `q > 0x00ffffff → error.BadFrame` cap. `sAlignByte` discards `acc_bits & 7` and realigns.

- [ ] **Step 4: Verify** — `sh examples/z98/z9play/tests/tier_flac.sh` (58/0: the current check inventory after `38a18deb` removed the pinned rotating-seed md5 check; lossless exact PCM, 3× deterministic), `tier_decode.sh`; the multi-frame prefetch test keeps frame 2's header CRC-8 exact.

- [ ] **Step 5: Commit**

```bash
git add examples/z98/z9play/flac.zig examples/z98/z9play/tests/flac_test.zig
git commit -m "perf(z9play): word-accumulator FLAC bit reader"
```

---
### Task 12: Diagnostic — z9play `tier_flac`/`tier_tui` failures (historical, do not execute)

> **Historical (Part A):** this task was completed before v177. Do not re-run it. Current work starts at Task 21.

**Files:**
- Read: `examples/z98/z9play/tests/tier_flac.sh`, `tier_tui.sh`, `tier_decode.sh`, `tests/flac_test.zig`, `main.zig`, `ui.zig`, and the emitted C for the failing paths
- Create (scratch, **not committed**): `.superpowers/sdd/2026-11-17-example-performance-program/diagnostic-tier-flac-report.md`
- Modify: none

**Interfaces:**
- Consumes: Task 2 report (`task-2-report.md`), the recorded baseline result at `c6028b11` (`tier_flac` 55/3 with the same three failures), HEAD `abafb620`.
- Produces: one ownership verdict per failure — compiler defect (minimal repro), tier/harness defect (exact line), example defect (exact line), or environment flake — with reproducible command evidence and candidate fix scopes. No code change.

- [ ] **Step 1: Reproduce at HEAD.** With `/tmp/perf_seed/zig1_5_clean`, run `sh examples/z98/z9play/tests/tier_flac.sh`; capture the three failing check names and their assertion output. Run `sh examples/z98/z9play/tests/tier_tui.sh` standalone 3 times; capture each failing case name and repeat pattern (`playlist-add-status`, `playlist-add-no-stale-zero` are the reported flakes).
- [ ] **Step 2: Baseline parity.** In a detached worktree (do not disturb the main worktree), check out `c6028b11`, build with the same compiler, and run the same checks. Confirm identical failures or characterize any difference.
- [ ] **Step 3: Isolate each failure.** Read the tier scripts and run the smallest command each failing check runs. Record exit codes, stdout/stderr, fixtures used, temp paths, ports and timing. Repeat 3-5 times to separate deterministic defects from flakes.
- [ ] **Step 4: `mixed TUI OGG payload out of bound (max_delta=999999 rms_milli=999999)`.** Determine how the payload is produced and compared (fixture, WAV, TUI mode, file reuse), whether the comparison reads a stale/wrong file, and whether the `999999` sentinel means the comparison never ran. State exactly which line produces it.
- [ ] **Step 5: `mixed-ogg-wav-complete`.** Identify the exact completion assertion and the input/order that triggers it; run it in isolation.
- [ ] **Step 6: `tier_tui` 38/1.** Identify the failing case per run and whether it is a race/timeout/port/temp-file issue or a real behavior bug; report repeat counts.
- [ ] **Step 7: Verdicts.** For each failure: owner (compiler / tier / example / environment), file:line evidence, and the candidate fix scope, risk and cost. If compiler is suspected, include a minimal repro (command, rc, emitted C excerpt, expected vs actual).
- [ ] **Step 8: STOP.** Write the report to the scratch path above and return; do not implement any fix and do not commit.
---
### Task 13: Fix z9play tier-harness framing races (tier fixes only)

> **Why:** Task 12 proved the `tier_flac` 55/3 and `tier_tui` 38/1 failures are pty frame-timing defects in the tier drivers, identical at baseline `c6028b11`; FLAC/OGG/UI behavior is correct. This task makes the gates honest; it does not change the program.

**Files:**
- Modify: `examples/z98/z9play/tests/tier_flac.sh` (`mixed` driver heredoc)
- Modify: `examples/z98/z9play/tests/tier_tui.sh` (playlist-add checks)
- Read: `diagnostic-tier-flac-report.md` (`task-12` report path)

**Interfaces:**
- Consumes: Task 12's evidence: `tier_flac.sh:450-471` (stale pre-Enter `State: Ended` after the play mark), `tier_flac.sh:174-181,530-547` (empty-payload `999999` sentinel), `tier_tui.sh:330-334` plus `:204-210` (non-frame-aware `wait_bytes`).
- Produces: same checks and thresholds, frame-aware waits; `tier_flac.sh` 58/0 (current inventory; `38a18deb` removed the pinned rotating-seed md5 check) and `tier_tui.sh` 39/0 on repeated runs. No app, compiler, std, plan, or fixture changes.

- [ ] **Step 1: Read the Task 12 report.** Confirm the exact failing offsets/checks before editing.
- [ ] **Step 2: Fix `tier_flac.sh` mixed completion.** After the `b.ogg` play marker, wait for a *new* `State: Ended` occurrence (compare occurrence counts vs at-mark), or poll the WAV sink until `44 + OGG_DATA` before asserting, copying, and sending `q`. Replace the stale-text match; do not delete `mixed-ogg-ended`, `mixed-ogg-wav-complete`, or the bound checks.
- [ ] **Step 3: Fix the empty-payload sentinel.** In the payload comparator (`tier_flac.sh:174-181`), treat `n == 0` as an explicit empty/stale-payload failure with a descriptive line; keep the numeric tolerance path and `MAX_DELTA_BOUND`/`RMS_MILLI_BOUND` unchanged.
- [ ] **Step 4: Fix `tier_tui.sh` add checks (`:330-334`).** Set `add_mark` at a frame boundary (e.g. drain a short quiet period before pressing `a`), wait for `added to playlist` with `wait_bytes(..., add_mark)`, and replace `b"Playlist: 0" not in buf[add_mark:]` with an assertion on the last complete post-add frame's `Playlist:` value. Keep `playlist-add-counts-one` and all other checks.
- [ ] **Step 5: Verify.** Run `tier_tui.sh` 5× expecting 39/0; run `tier_flac.sh` 3× expecting 58/0 (all FLAC checks still exact); run `tier_decode.sh` once expecting 25/0. Record every run in the report.
- [ ] **Step 6: Commit** only the two tier scripts:
```bash
git add examples/z98/z9play/tests/tier_flac.sh examples/z98/z9play/tests/tier_tui.sh
git commit -m "test(z9play): fix tier_flac/tier_tui pty framing races"
```

---

### Task 3: z9play audio wait + copy/mix micro-fixes

**Files:**
- Modify: `examples/z98/z9play/platform/audio_win9x.zig:128-137,261` (poll interval), `:232-245` (bulk copy)
- Modify: `examples/z98/z9play/player.zig:287-298` (`playerRingAppend` bulk copy)
- Modify: `examples/z98/z9play/main.zig:158-165`, `ui.zig:393-405` (`mixWrite`)
- Test: `examples/z98/z9play/tests/audio_test.zig`, `tier_audio.sh`, `tier_win9x.sh`

**Interfaces:**
- Consumes: `std_mem.copyU8(dst: [*]u8, src: [*]const u8, n: usize)` (`sf/src/std_mem.zig:1`), `@memcpy` if supported by the seed (check; otherwise `copyU8`).
- Produces: `waitFree`/`drain` poll `sleepMs(10)`; `mixWrite` uses a precomputed scale (`s * vol * 32768 / 100` → shift) with no per-sample division.

- [ ] **Step 1: Baseline check** — `tier_audio.sh` + `tier_win9x.sh` PASS before edits.
- [ ] **Step 2: Apply poll interval change** — 1 ms → 10 ms in `waitFree` and `drain` (500 ms buffers tolerate it).
- [ ] **Step 3: Apply bulk copies** — `copyU8` in the win9x `write` inner loop, `playerRingAppend` (handle the wrap by two bulk copies), and the mix buffer.
- [ ] **Step 4: Apply mix scale** — precompute `g_mix_mul: i32 = vol * 32768 / 100` in the volume handler; apply `@intCast(i16, (s * g_mix_mul) >> 15)`; clamp only if the existing behavior clamps.
- [ ] **Step 5: Verify** — `tier_audio.sh`, `tier_win9x.sh`, `tier_cli.sh`, `tier_tui.sh`; WAV byte parity under Wine.
- [ ] **Step 6: Re-measure z9play decode rate, append to baseline log, commit.**

---

## Phase 2 — z9gb dynarec fatal (Win9x)

### Task 4: Root-cause and fix the dynarec Win9x fault

**Files:**
- Modify: `examples/z98/z9gb/dynarec/dynarec.zig` (dispatcher call, glue entry/exit), `examples/z98/z9gb/dynarec/x86.zig` (body epilogue, helper-call cleanup), `examples/z98/z9gb/dynarec/helpers.zig` (helper ABI), `examples/z98/z9gb/dynarec/cache.zig` (allocation/protection if implicated)
- Modify: `examples/z98/z9gb/KNOWN_GAPS.md` (§3.1 → root cause + status)
- Test: `examples/z98/z9gb/tests/tier_dynarec.sh`, `tier_win32.sh`, `tier_dmg.sh`, `tier_cgb.sh`, Wine OWC run

**Interfaces:**
- Consumes: fault evidence `EIP=011c0004`, `EAX=0`, faulting bytes `8b 10 8b 48 04` (`mov (%eax),%edx; mov 0x4(%eax),%ecx`), `KNOWN_GAPS.md:111-159`.
- Produces: machine-callable helper entries with the Win32 stack convention: `pub extern "stdcall" fn helperRead8(ctx: *DynCtx, addr: u16) u8`, `pub extern "stdcall" fn helperWrite8(ctx: *DynCtx, addr: u16, value: u8) void`, `pub extern "stdcall" fn helperIoRead(ctx: *DynCtx, addr: u16) u8`, `pub extern "stdcall" fn helperIoWrite(ctx: *DynCtx, addr: u16, value: u8) void`, `pub extern "stdcall" fn helperSync(ctx: *DynCtx) void`. Support exists today: `repro/mi_matrix/known_excluded/stdcall_def_ok/main.zig:12`, `sibling_fnptr.zig:5`; `dynarec/cache.zig:23-26` already uses `extern "stdcall"` Win32 APIs.
- Produces: `examples/z98/z9gb/dynarec/dynarec.zig`: `const GlueFn = extern "stdcall" fn (*DynCtx) u32;` and `@ptrCast(GlueFn, d.mem + @intCast(usize, e.glue_off))` replacing the bare `fn (*DynCtx) u32` cast (`dynarec.zig:554`).
- Produces: a documented stdcall entry-ABI contract: dispatcher calls glue at `glue_off` with the `*DynCtx` argument on the stack; chained entries jump to `glue_off + GLUE_BODY_OFF` with the same frame; block bodies receive ctx where they read it.

**Root cause (established):** the emitted C type for the dispatcher/glue call is plain (`typedef unsigned int (*...)(DynCtx*)`, no convention attribute; `QUICK_REF.md:253`: `"cdecl"` is byte-identical to bare = no annotation). OpenWatcom `wcc386` defaults to `__watcall` (register args), so the glue's stack read `push [esp+0xC]` (`buildGlue`, `dynarec.zig:114-121`) yields 0; the body prologue (`x86.zig:1470-1479`) then faults at body+4 (`8b 10 8b 48 04`, EAX=0 = `KNOWN_GAPS.md` §3.1). Mingw/gcc default cdecl, which is why the host passes. Helpers (`helpers.zig` header says cdecl) are plain too, so the helper ABI must change as well — entry-only fixes are insufficient.

**Machine-code ABI, Win32 only (`@isWindows()`)**, because stdcall is callee-clean:
- body epilogue (`x86.zig:1560`) `C3` → `C2 04 00` (`ret 4`);
- glue exit (`dynarec.zig:240-245`) `C3` → `ret 4`;
- remove the `83 C4 04` cleanup after the internal body call in `buildGlue`;
- remove the helper-call cleanups (`add esp,4/8/0xC`) at `x86.zig:544-578` and `emitChargeResidual` (`x86.zig:1507-1519`);
- Linux keeps today's cdecl sequence (plain `ret`, `add esp`) because `Z98_STDCALL` is empty non-Windows.
- Argument layout unchanged: args stay at `[esp+4]`; keep `mov 4(%esp),%eax` and glue's `push [esp+0xC]`.

- [ ] **Step 1: Reproduce under Wine with the OWC no-CRT build** and capture EIP/registers; confirm it matches `KNOWN_GAPS` §3.1.

- [ ] **Step 2: Disassemble the OWC-built `helperRead8` and the OWC dispatcher call site** — prove callee-clean (`ret $N`) vs caller-clean/register args; record the evidence in the task/report.

- [ ] **Step 3: Implement the stdcall changes** — helper signatures, `GlueFn`, and the Win32-only machine-code epilogue/cleanup edits above.

- [ ] **Step 4: Verify `objdump` shows `ret $N` for an OWC helper.**

- [ ] **Step 5: Run a ROM under Wine with `--dynarec` (OWC exe) without fault.**

- [ ] **Step 6: Mingw build parity** + `tier_dynarec.sh` + `tier_win32.sh` + `tier_dmg.sh`/`tier_cgb.sh`.

- [ ] **Step 7: Operator real-Win98 run.**

- [ ] **Step 8: Update `KNOWN_GAPS.md` §3.1** with root cause and status; commit the ABI fix and the gap update.

- **Fallback (keep):** if the OWC check disproves the workaround, fail closed on Win9x (dynarec disabled with an explicit diagnostic, interpreter default) and document it — do not ship a crashing dynarec.

- **Notes:** D22 (bare/cdecl fn types are not cdecl on OpenWatcom) is a deferred doc-only defect; the stdcall workaround is this plan's deliverable. Do not edit the defects file here.

---

## Phase 3 — z9gb interpreter performance

### Task 5: Batched timer advance

**Files:**
- Modify: `examples/z98/z9gb/timer.zig:29-48` (`timerTick`)
- Test: extend the inline `timer_test.zig` heredoc in `examples/z98/z9gb/tests/tier_dmg.sh:399` (the existing timer-gate builder)

**Interfaces:**
- Consumes: `Timer { divider: u16, tima: u8, tma: u8, tac: u8, reload: u8 }`, `selectedMask(tac) u16`, `bumpTima(t)`, `mmumod.busRaiseIrq(bus, 0x04)`.
- Produces: `timerTick(t: *Timer, cycles: u32, bus: *mmumod.Bus) void` with identical observable state to the per-cycle loop for any `cycles`.

- [ ] **Step 1: Write the failing differential test** — inside the `tier_dmg.sh:399` `timer_test.zig` heredoc add a `naiveTimerTick` reference copy of the current per-cycle loop and compare it against `timerTick` over random `(divider, tima, tma, tac, reload, cycles)` sequences (divider + TIMA + irq counter).

- [ ] **Step 2: Implement** — advance in chunks bounded by the next TIMA increment (period `2^(k+1)` for mask bit `k`) and by `reload` remaining; preserve the `reload`/overflow IRQ ordering exactly.

- [ ] **Step 3: Verify** — differential test 3×, `tier_dmg.sh`, `tier_cgb.sh`, `tier_audio.sh` (`dmg_sound`).

- [ ] **Step 4: Re-measure z9gb headless fps; commit.**

### Task 6: Dirty-only PPU sync + single-pass line render

**Files:**
- Modify: `examples/z98/z9gb/emu.zig:215-237` (`ppuSyncIn`/`ppuSyncOut`)
- Modify: `examples/z98/z9gb/ppu.zig:406-423` (`renderBackground` writes `fb` directly), `:560-583` (`renderLine` no second pass)
- Test: `examples/z98/z9gb/tests/tier_dmg.sh`, `tier_cgb.sh`, headless framebuffer goldens

**Interfaces:**
- Consumes: `bus.io[0x40..0x4B]`, `bus.lyc_dirty`, `ppuWrite`/`ppuRead`, `p.bg_lut`/`bus.cram_rgb`.
- Produces: `Emu` gains `ppu_io_shadow: [11]u8` + `ppu_shadow_valid: bool`; `ppuSyncIn` pushes only changed registers (plus always-fresh LCDC/STAT if the PPU requires it — decide from `ppuWrite` semantics); `renderBackground`/`renderWindow` write `fb[line*SCREEN_W + x]` directly and keep `shades[b]` only for sprite priority.

- [ ] **Step 1: Baseline** — headless frame goldens + fps from Phase 0.
- [ ] **Step 2: Implement dirty sync** — shadow compare per step; `lyc_dirty` path kept.
- [ ] **Step 3: Implement single-pass render** — fold the LUT conversion into the bg/window loops; keep the CGB palette/priority arrays for `renderSprites`.
- [ ] **Step 4: Verify** — `tier_dmg.sh`, `tier_cgb.sh`, `tier_audio.sh`, headless golden bytes identical, fps re-measured.
- [ ] **Step 5: Commit.**

---

## Phase 4 — z9edit

### Task 7: Cached line-start map

**Files:**
- Modify: `examples/z98/z9edit/buffer.zig:33-46` (`BufState` gains `edit_gen`), `:150-172` (`lineCountOf`/`lineStartOf`), `:187-215` (`bufLoad` bump), `:350-410` (`bufInsert`/`bufDelete` bump, `bufCopy` bulk), `:415-435` (`bufLineRange`)
- Modify: `examples/z98/z9edit/ui.zig:860,894,904` (use cached accessors)
- Test: extend `examples/z98/z9edit/tests/buffer_test.zig` (existing, run by `tier_edit.sh`) with the cached-vs-naive differential test

**Interfaces:**
- Consumes: `BufState { arena, buf, cap, gap_start, gap_end, len, uses_crlf, dirty }`, `bufByteAtState`, `MAX_BUF = 16 MiB`. `BufState` has only `dirty` (the unsaved-changes flag, `buffer.zig:36`) — no serial exists.
- Produces: `BufState` gains `edit_gen: u64`, bumped on every content mutation (insert, delete, load, and any undo/restore path), exposed as `pub fn bufEditGen(b: *GapBuffer) u64`; the line map is keyed by `edit_gen`. Public cached accessors: `pub fn bufLineCountCached(b: *GapBuffer) usize`, `pub fn bufLineStartCached(b: *GapBuffer, line: usize) usize`, `pub fn bufLineRangeCached(b: *GapBuffer, line: usize, start: *usize, len: *usize) void`; internal `LineMap { starts: [*]u32, count: usize, edit_gen: u64, valid: bool }` with `MAX_LINE_CACHE: usize = 131072` and fallback to the naive scan when the file has more lines.

- [ ] **Step 1: Write the failing differential test** — in `tests/buffer_test.zig`: random edit scripts (insert/delete, newlines, CRLF input, undo, load) applied to a buffer; assert cached count/starts/range equal the naive functions after every edit, and assert the generation increases on each mutation.
- [ ] **Step 2: Implement** — add `edit_gen` and bump it on every mutation (`bufLoad`, `bufInsert`, `bufDelete`, and the undo path, which mutates through those functions); build the map lazily on first use when `edit_gen` differs from the cached key; on insert/delete of a newline adjust count and shift starts after the edit point by the gap delta (`O(lines)`, not `O(bytes)`); `bufCopy` uses `copyU8`.
- [ ] **Step 3: Verify** — differential test 3×, `tier_edit.sh`, `tier_edit_gui.sh` (save bytes + screenshots unchanged).
- [ ] **Step 4: Commit.**

### Task 8: Dirty-driven paint, glyph runs, cached status scan

**Files:**
- Modify: `examples/z98/z9edit/ui.zig:750-775` (`paintTokens` runs), `:805-822` (`paintStatus` cached unbalance), `:840-916` (`uiPaint` dirty gate), `:845-847` (time-based ident rebuild), `uiStep` (set dirty on edits/keys/scroll/resize/theme/time-based ident rebuild)
- Modify: `examples/z98/z9edit/main.zig:227-234` (`paintFrame`: begin → conditional `uiPaint` → end), `:424-456` (`loop`: present when clean)
- Test: `tier_edit_gui.sh` (2× save-byte golden, three theme screenshots, F2 cycle, bad-config, idle repaint)

**Interfaces:**
- Consumes: `gfx.gfxDrawText(g, x, row, text, fg, bg)` accepts a slice; `UiState` gains `dirty: bool` (initial true) plus a cached-unbalance key `{ ub_gen: u64, ub_valid: bool, ub_ch, ub_line }`.
- Produces: `paintTokens` groups consecutive same-`(fg,bg)` cells into runs and draws each run once; `paintStatus` reuses the cached unbalanced result keyed by the buffer edit generation (`ub_gen`/`ub_valid`); `uiStep` sets `st.dirty = true` on every mutation, on scroll/resize, on theme/F2 changes, **and on the time-based ident rebuild** — `uiPaint` rebuilds declared identifiers when `now - last_edit_ms >= IDLE_MS` (`ui.zig:845-847`; state `ui.zig:61-62,193-194`), which is a visual change the dirty gate would otherwise freeze. The present path is `gfxBeginFrame → (uiPaint if dirty) → gfxEndFrame`; when clean, skip `uiPaint` but still present (begin+end, or an explicit present if available), and keep the dirty=true first frame so GPU smoke still sees frames.

- [ ] **Step 1: Baseline** — screenshot means/colors + save bytes from `tier_edit_gui.sh`.
- [ ] **Step 2: Implement runs + cached scan.**
- [ ] **Step 3: Implement the dirty gate** — full `uiPaint` only when dirty; on idle, present the existing back buffer. `uiPaint`'s 2 s ident rebuild must mark the frame dirty so the resulting visual change repaints.
- [ ] **Step 4: Verify** — `tier_edit_gui.sh` all screenshots/save bytes identical; `tier_edit.sh`; add an idle check that the 2 s ident rebuild produces a repaint.
- [ ] **Step 5: Commit.**

---

## Phase 5 — z9torr + z9git

### Task 9: z9torr idle sleep, single-pass scans, bulk copy

**Files:**
- Modify: `examples/z98/z9torr/main.zig:544-676` (pump loop)
- Modify: `examples/z98/z9torr/wire.zig:624-633` (bulk copy into scratch)
- Test: `tier1.sh`, `tier2.sh`, `tier3_encrypted.sh`, `tier4_wine.sh`, `tier_stall.sh`, `tier_fallback.sh`, `tier_safe.sh`

**Interfaces:**
- Consumes: `std.async.tick(&sched)`, `std.time.sleepMs`, `std_mem.copyU8`.
- Produces: pump loop sleeps `sleepMs(1)` when no task made progress in the iteration; the four `O(peers)` scans (retire/spawn/progress-sum/liveness) collapse into one pass that computes `progressed`, `live`, `dnow`; `wire.writeExtendedEnc` copies `payload[off..off+n]` with `copyU8`.

- [ ] **Step 1: Baseline** — idle CPU ~100%; record `tier_stall` timing.
- [ ] **Step 2: Implement** the single pass + `sleepMs(1)` at iteration end when `!progressed`.
- [ ] **Step 3: Implement** the bulk copy.
- [ ] **Step 4: Verify** — all listed tiers; `tier_stall` still <500 ms; idle CPU re-measured.
- [ ] **Step 5: Commit.**

### Task 10: z9git batched SHA-1 tail window + bulk copies

**Files:**
- Create: `examples/z98/z9git/packhash.zig` (pure, dependency-free hash-feed helper)
- Modify: `examples/z98/z9git/httpgit.zig:859-891` (`packWriteBytes`), `:1786-1790` (`packVerify` flush contract)
- Modify: `examples/z98/z9git/delta.zig:100-127`, `examples/z98/z9git/pack.zig:489-507`
- Test: `examples/z98/z9git/tests/packhash_test.zig` (new; compile+run wired into `examples/z98/z9git/tests/unit_store.sh` following its `store_test.zig` build lines 37-38)

**Interfaces:**
- Consumes: `crypto.sha1Update(&h, data: []const u8)`, `crypto.sha1Final`, the 20-byte git pack trailer rule (`hold_len == 20` at finalize excludes the trailer).
- Produces: `packhash.zig` exposes `pub const PackHash = struct { hasher: crypto.Sha1, pending: [4096]u8, pending_len: usize, tail: [20]u8, tail_len: usize, tail_pos: usize };`, `pub fn packHashInit() PackHash`, `pub fn packHashFeed(ph: *PackHash, data: []const u8) void` (hashes all but the final 20 bytes of the stream seen so far, in order), `pub fn packHashFinal(ph: *PackHash, digest: *[20]u8) bool` (false unless exactly 20 trailer bytes remain). `PackSink` (`httpgit.zig`) replaces `hold`/`hold_len`/`hold_pos` with a `PackHash`.

- [ ] **Step 1: Write the failing test** — `packhash_test.zig`: feed synthetic streams (lengths 0, 1, 19, 20, 21, 4095, 4096, 4097, 100000; odd chunk sizes) through `packHashFeed`; assert `packHashFinal` digest == `SHA1(stream[0..len-20])` and returns true only when exactly 20 bytes remain (false when fewer).
- [ ] **Step 2: Implement `packhash.zig`** — keep a 20-byte trailer window; move displaced bytes into `pending` and call `sha1Update` with `pending[0..pending_len]` when full (and once at `packHashFinal`); never hash a byte until it is >20 bytes from the current stream end. Then wire `httpgit.zig` `PackSink` to it and make `packVerify` call `packHashFinal`.
- [ ] **Step 3: Implement** `copyU8` in delta/pack window copies.
- [ ] **Step 4: Verify** — `sh examples/z98/z9git/tests/unit_store.sh` (new packhash entry), `sh examples/z98/z9git/tests/tier_git.sh`, `sh examples/z98/z9git/tests/profile_small.sh` before/after.
- [ ] **Step 5: Commit.**

---

## Phase 6 — Closeout

---
### Task 14: Sync `tier_stream` setup count (tier-only)

**Why:** Task 1 added the bitreader entry to `tier_setup` (21 → 22 checks); `tier_stream.sh:327` still expects `run_tier setup 21`, so Task 11's sweep fails deterministically. This is the same class as Task 13.

**Files:**
- Modify: `examples/z98/z9play/tests/tier_stream.sh` (`run_tier setup 21` → `22`; update any header/comment that names 21)
- Read: `examples/z98/z9play/tests/tier_setup.sh` (the new bitreader entry)

**Interfaces:**
- Consumes: Task 1's added `bitreader_test` entry (setup now reports `22 passed, 0 failed`).
- Produces: `tier_stream.sh` green (`19/0`) against the current `tier_setup` inventory. No program/compiler/test-content change.

- [ ] **Step 1: Reproduce.** `ZIG=/tmp/perf_seed/zig1_5_clean OUT=/tmp/t14_stream sh examples/z98/z9play/tests/tier_stream.sh`; capture the `setup ... 22 passed, 0 failed` line and the stale-check failure.
- [ ] **Step 2: Update** the expected setup count to `22` and any comment that states `21`. Keep every other check and count unchanged.
- [ ] **Step 3: Verify.** Run `tier_stream.sh` 2× (expect `19/0`; rerun once if the unrelated nested `tier_tui` first-frame flake appears, and record it) and `tier_setup.sh` once (`22/0`).
- [ ] **Step 4: Commit** `test(z9play): sync tier_stream setup count`.
---

---
### Task 15: z9play decode-cost attribution (investigation only)

> **Why:** Tasks 1-2 rewrote both bit readers correctly, but the `-fsafe/-O0` decode rate did not move (Vorbis 10.5x, FLAC 15.4x before and after). This task finds where the decode time actually goes so the operator can decide whether another change is justified. Verdicts only — no fixes, no source/plan edits, no commits.

**Files:**
- Read: `examples/z98/z9play/decode.zig`, `dsp.zig`, `vorbis_setup.zig`, `codebook.zig`, `residue.zig`, `flac.zig`, `stream.zig`, `ogg_stream.zig`, `player.zig`, `main.zig`, and the emitted C
- Create (scratch, **not committed**): `.superpowers/sdd/2026-11-17-example-performance-program/z9play-profile-report.md`
- Modify: none

**Interfaces:**
- Consumes: baseline §2 recipe and fixtures (`sine_stereo_44100.ogg`, generated `sine_stereo_44100.flac` sha1 `14be24c9…`), compiler `/tmp/perf_seed/zig1_5_clean`.
- Produces: wall/CPU attribution for both formats at `-fsafe/-O0` (and a `-ffast` comparison), a dominant-cost verdict, a statement whether the Task 1-2 reader changes can move the metric, and a recommended next experiment (or "not worth it"). No code change.

- [ ] **Step 1: Build current source** as baseline §2 into a scratch dir (`-fsafe -O0`); confirm 3× decode rates for both fixtures (2.000 s each).
- [ ] **Step 2: Profile both fixtures with `valgrind --tool=callgrind`** (available; output files in /tmp). Extract self/inclusive costs for: Vorbis reader (`brRead`, `brBitZero`, `decodeScalar`, `decodeScalarEop`), FLAC reader (`sReadBit`, `sReadBits`, `sReadUnary`, `sFill`, `sConsume`), DSP (`imdctFft`, window, overlapAdd, FFT), container (`oggCrcPage`, reassembly/copies), player/sink (`playerRingAppend`, `playerFlush`, `mixWrite`, `wav.write`), arena. Report percentages of total.
- [ ] **Step 3: Quantify bounds-check cost:** emit/build a `-ffast` variant into a scratch dir (same emitted link), measure 3× each and compare with `-fsafe`.
- [ ] **Step 4: If callgrind is inconclusive,** cross-check with `gprof` using a scratch copy of the emitted `build_target.sh` (never the repo); state any deviation. If neither tool can run, STOP with NEEDS_CONTEXT — do not guess.
- [ ] **Step 5: Verdict:** dominant cost, whether the reader change can plausibly move the decode rate, and one concrete recommended next experiment/change (or "not worth it"). Do not implement anything.
- [ ] **Step 6: STOP.** Write the report to the scratch path; no commit.
---

---
### Task 16: z9play shipping-config comparison (`-ffast` emit + `-O2` link) — historical measurement only

> **Historical.** D36 blocks real `-ffast` builds; current shipping/gates use `-osw` + `-fsafe`. Do not re-run this task or use its output as a current shipping claim.

**Files:**
- Create (scratch, **not committed**): `.superpowers/sdd/2026-11-17-example-performance-program/z9play-fast-o2-report.md`
- Modify (commit only this): `docs/superpowers/plans/2026-11-17-example-performance-baselines.md` — new "z9play shipping-config proxy" section; leave the `-fsafe` table intact
- Modify: none else

**Interfaces:**
- Consumes: pre source `4e91d9d1`, current HEAD; compiler `/tmp/perf_seed/zig1_5_clean`; fixtures from baseline §2.
- Produces: pre/post `-ffast` + `-O2` decode rates for OGG and FLAC, PCM parity evidence, and pre/post callgrind Ir attribution. No code change.

- [ ] **Step 1: Extract both trees read-only** with `git archive 4e91d9d1` and `git archive HEAD` into distinct `/tmp/t16_pre` and `/tmp/t16_post` dirs (no branches/worktrees; main tree untouched).
- [ ] **Step 2: Emit both with `-ffast`** (`/tmp/perf_seed/zig1_5_clean -ffast -o <dir> examples/z98/z9play/main.zig` from each tree, or `-o` into the tree's build dir; never emit from the main repo root).
- [ ] **Step 3: Link both at `-O2`** inside `/tmp`: copy each emitted `build_target.sh` in place and substitute `-O0`→`-O2` (the method `tier_perf.sh:560` uses), recording the substitution. Do not edit the repo script. (`EXTRA_CFLAGS` is not present in the v151 emitted Linux script.)
- [ ] **Step 4: Parity first.** Decode the committed OGG and the baseline FLAC fixture with both binaries; require the same goldens (`max_delta=1 rms_milli=36`; FLAC byte-exact sha1 `0e31277…`). If `-O2` changes output, STOP — timings are invalid.
- [ ] **Step 5: Measure 5× per fixture per tree** with `/usr/bin/time -v`; report wall/user/CPU, median and min/max, and decode rate (`2.000 s / wall`).
- [ ] **Step 6: Attribute with callgrind at `-ffast`** for both binaries (not the `-O2` builds): Ir% for Vorbis readers (`brRead`/`brBitZero`/`decodeScalar`/`decodeScalarEop`), FLAC readers (`sReadBit`/`sReadBits`/`sReadUnary`/`sFill`/`sConsume`), DSP (`imdctFft`/window/overlap), container/CRC/copies, player/sink. This isolates what Tasks 1–2 changed in the shipping configuration.
- [ ] **Step 7: Verdict.** Did the reader rewrite reduce shipping-proxy cost for OGG and/or FLAC, and by how much? State the gcc-vs-Watcom and host-vs-P4 limits; operator run remains authoritative.
- [ ] **Step 8: Commit** only the baseline-log section: `docs(perf): add z9play -ffast -O2 proxy comparison`.
---

---
### Task 17: z9torr idle-CPU attribution and backoff design (investigation only)

> **Why:** Task 9 cut idle CPU 99% → 55%. The remaining cost is per-wake work (coroutine resume, `acquirePiece`, zero-timeout `select`, keepalive/request bookkeeping), not the 1 ms sleep. This task quantifies it and specifies a capped idle backoff. **First half only:** verdicts and design — no fixes, no source/plan edits, no commits.

**Files:**
- Read: `examples/z98/z9torr/main.zig`, `peer.zig`, `wire.zig`, `scheduler.zig`, `sf/src/std_async.zig`, `sf/src/std_net.zig`
- Create (scratch, **not committed**): `.superpowers/sdd/2026-11-17-example-performance-program/z9torr-idle-report.md`
- Modify: none

**Interfaces:**
- Consumes: Task 9 report and the §4 10 s idle recipe (`docs/superpowers/plans/2026-11-17-example-performance-baselines.md`); compiler `/tmp/perf_seed/zig1_5_clean`.
- Produces: iteration/wake counts, user CPU per wake, per-function attribution of the remaining idle CPU, and a concrete capped-backoff design (intervals, reset rules, expected projection, risks). No code change.

- [ ] **Step 1: Reproduce** the §4 10 s idle scenario from a **separate /tmp tree** (emit/build there; never emit from the main repo root). Record wall/user/sys/CPU and voluntary context switches.
- [ ] **Step 2: Count wakes/iterations** with `strace -c -f` (count `nanosleep`/`select`/`recv` families) and, if needed, `strace -tt` on a short window; compute work-per-iteration and work-per-wake.
- [ ] **Step 3: Attribute** the user CPU with `valgrind --tool=callgrind` on a shortened idle run (e.g. `timeout 3`): report Ir% for `std.async.tick`, coroutine resume, `select`, `recv`, `acquirePiece`/scheduler, keepalive/request paths, logging, and "everything else". Map mangled names to source.
- [ ] **Step 4: Separate fixed per-wake cost from long single-tick stretches.** Task 9 observed ticks that run long stretches inside project coroutines; quantify how much of the 55% is repeatable per-wake work vs such stretches (the backoff helps the former only).
- [ ] **Step 5: Design the backoff:** propose capped exponential idle intervals (starting from 1 ms; candidate cap 50 ms), exact reset conditions (bytes/verified/retire/spawn/state changes), interaction with token refill, 1 Hz stats, keepalive, `STALL_MS`, and fallback retries; project idle CPU at 10/25/50 ms; list latency/risk (handshake/unchoke wakeup, stall timing) and the tests that must re-run (`tier_stall`, `tier_fallback`, `tier4_wine`, 10 s idle).
- [ ] **Step 6: STOP.** Write the report; no fixes, no commits.
---


### Task 18: z9gb playability investigation (Wine stats only)

> **Why:** z9gb is unplayable on the target while a 2004-era PC ran a GBA emulator at full speed. This is an implementation-overhead problem, not a hardware limit. Measure and rank the overhead using only the Wine builds/stats we already have. **No fixes, no source/plan edits, no era-hardware runs, no commits.**

**Files:**
- Read: `examples/z98/z9gb/KNOWN_GAPS.md` §3, `emu.zig`, `cpu.zig`, `mmu.zig`, `timer.zig`, `ppu.zig`, `apu.zig`, `dynarec/*.zig`, `tests/tier_perf.sh`, `tests/tier_win32.sh`
- Create (scratch, **not committed**): `.superpowers/sdd/2026-11-17-example-performance-program/z9gb-playability-report.md`
- Modify: none

**Interfaces:**
- Consumes: existing Win32 `-osw` build under Wine (`--dynarec`, `--dynarec-stats`, `--no-dynarec`), `tier_perf.sh` numbers/ROM discovery, KNOWN_GAPS measurements.
- Produces: measured throughput/fps tables for interpreter and dynarec, per-dispatch/coverage/rejection stats, a ranked structural-cost list with code refs and estimated gains, and a verdict on reaching **30 fps at scale 1 with audio** on era hardware. No code change.

- [ ] **Step 1: Build once under Wine** (`-osw` + mingw `-O2`, as `tier_win32.sh`/`tier_perf.sh` do) in a scratch dir; list the ROMs actually available (e.g. `testdata/synth/minimal.gb`, `/tmp/z9gb_roms/*`, tier harness ROM); record which are usable.
- [ ] **Step 2: Measure** interpreter and dynarec on the best available ROM: fps, wall, T-cycles/s, and `--dynarec-stats` (blocks, executed, `tinstr`, `minstr`, rejected, coverage‰, fallback). 3 runs each where practical.
- [ ] **Step 3: Cost model.** From the stats and code, quantify per-unit overhead: per-step `ppuSyncIn`/`ppuSyncOut` (11 writes + 2 reads, `emu.zig:215-237`), helper `syncPpuIn` per IO/VRAM access (`dynarec/helpers.zig`), `busTick` per memory access (`mmu.zig:705-712`: timer+serial+APU+DMA), 256-arm opcode switch (`cpu.zig:611-619`), block-ender policy and instructions/dispatch (`dynarec/block.zig`/`dynarec.zig`), rejected-translation retries, per-pixel render loops (`ppu.zig`), APU per-sample copies. Compare against the guest budget (~4.19 MHz, ~1M instr/s; a P4-class host has ~2–3k host cycles per guest instruction).
- [ ] **Step 4: Rank fix candidates** by expected factor with code refs (e.g. dirty PPU sync in helpers, PPU-read block enders, negative translation cache, longer blocks, batched peripherals) and state which combination plausibly reaches 30 fps; call out anything that needs a redesign.
- [ ] **Step 5: STOP.** Write the report; no fixes, no commits.
---

### Task 19: z9edit responsiveness investigation (Wine stats only)

> **Why:** typing in z9edit feels painfully slow on target, and undersanded uses the same `std_gfx`/`std_ddraw` stack — so this is the game's rendering path on trial. Measure under Wine only. **No fixes, no source/plan edits, no era-hardware runs, no commits.**

**Files:**
- Read: `examples/z98/z9edit/main.zig`, `ui.zig`, `buffer.zig`, `tests/tier_edit_gui.sh`, `sf/src/std_gfx.zig`, `sf/src/std_gfx_pal.zig` (or the bundled copy actually imported)
- Create (scratch, **not committed**): `.superpowers/sdd/2026-11-17-example-performance-program/z9edit-responsiveness-report.md`
- Modify: none

**Interfaces:**
- Consumes: the existing Wine/Xvfb GUI harness; a **normal** launch (`main.zig`, typing text — operator's run mode; not a test flag).
- Produces: backend identity (DDraw7 vs GDI fallback), per-frame cost breakdown (paint vs present vs input poll), console-output inventory for a normal session, and a ranked fix list for 30 fps game-loop viability. No code change.

- [ ] **Step 1: Reproduce a normal session under Wine/Xvfb** (launch the GUI binary normally, type text via the harness/input injection available in `tier_edit_gui.sh`). Capture stdout/stderr for the whole session and count every line: the source prints only `THEME`/`READY` at startup plus test-mode output — verify whether a normal run emits more, and whether the binary is console-subsystem (console window) or GUI-subsystem.
- [ ] **Step 2: Backend identity.** Determine whether the runtime loads DirectDraw7 or falls back to GDI on this Wine prefix; cite the probe/log evidence.
- [ ] **Step 3: Frame-cost breakdown.** Use a **scratch** instrumented copy of the app (build in `/tmp`, never edit/commit repo sources) to time `paintFrame` (clear + rows + runs), `gfxEndFrame`/present, event polling, and lex/status work for a typing sequence. Report per-frame ms and the split.
- [ ] **Step 4: Static cost check.** Count per-frame `gfxClear` cells, `gfxDrawText` calls/runs, full-buffer scans, and present surface size/format for an 80x25 window; state which items dominate at 30 fps.
- [ ] **Step 5: Rank fixes** for 30 fps viability (e.g. line-dirty repaint, avoid full clear when repainting all rows, present path/backend, console/subsystem fix) with expected gains and code refs; note what undersanded would inherit from the same stack.
- [ ] **Step 6: STOP.** Write the report; no fixes, no commits.
---

### Task 11: Truthful close (brief)

> **Operator ruling 2026-11-17:** no ceremony and no mandatory re-sweep. Close with the truth and the follow-ups. Tasks 16-19 are measurement/investigation only and were not sent through a separate review loop; their reports and /tmp artifacts are the evidence.

**Files:**
- Modify: `docs/superpowers/plans/2026-11-17-example-performance-baselines.md` (add a short "Closeout" section)
- Modify: `examples/z98/z9gb/KNOWN_GAPS.md` only if the Task 18 verdict belongs there
- Modify: none else

**Interfaces:**
- Consumes: recorded per-task gate results, operator target results, Task 16/17/18/19 reports.
- Produces: one honest summary + follow-up list; no code changes.

- [ ] **Step 1: Write the summary.** Achieved: z9play FLAC 28% → 11% and OGG 45% → 41–43% on target; z9gb dynarec fixed and faster than interpreter; timer/PPU host gains; z9edit host work ~10× down and idle 0; z9torr idle 99% → 55% (mostly one-time startup rehash). Unmet: z9gb playability, z9edit target responsiveness. Caveats: host `-O2` proxy not predictive of OWC; `tier_flac` count is 58; startup dropout pre-existing.
- [ ] **Step 2: Follow-ups list.** z9play 4 s track-aware prebuffer; z9edit line-dirty repaint; z9gb playability project (30 fps target); z9torr startup rehash/backoff; z9git target test; z9play f32/fixed-point DSP as future work; D22 deferred.
- [ ] **Step 3: Cite evidence** (task reports, baseline doc, operator numbers) rather than re-running everything; if a single quick gate is needed to avoid an unverified claim, run only that.
- [ ] **Step 4: Commit** `docs(perf): close example performance program with target results`.

---

## Phase 7 — UnderSanded paint/present tracking (measurement only)

> **Scope boundary:** This section tracks UnderSanded's **app-level** paint/present cost. It is deliberately separate from the `2026-12-01-z98-stdlib-paint-present-plan` (the stdlib `std_gfx`/px paint/present work). This program does **not** optimize UnderSanded, change stdlib behavior, or make app scheduling/composition/dirty-collection/paint-policy changes here. The only implementation-side artifact is the shared direct-consumer command `scripts/stdlib/run_gfx_consumers.sh` from that stdlib plan's Task 6; this section records baselines and operator measurements so a future app-performance plan can start from evidence.

### Task 20: UnderSanded paint/present baseline + operator metrics (tracking only)

**Files:**
- Read: `examples/z98/undersanded/perf.zig`, `frame_gfx.zig`, `loop_gfx.zig`, `render_art.zig`, `tests/perf_test.zig`, `tests/px_test.zig`, `tests/art_test.zig`
- Read: `scripts/stdlib/run_gfx_consumers.sh` (the shared direct-consumer command)
- Modify: none (evidence goes in task reports; no app source, no stdlib source, no plan/spec edit here)

**Interfaces:**
- Consumes: the landed stdlib paint/present call-site adoption and the frozen `perf.Perf` lines.
- Produces: baseline fields and operator-facing metrics for a later, separate app-performance plan. No implementation, no optimization.

**Baseline fields (host; `under.exe --perf` / native drivers).** Record from `perf.format`, `perf.formatIdle`, and `perf.formatSplit`:
- Frame time: `perf frames=N p50=Xms p95=Yms p99=Zms` (1024-sample cap).
- Idle/frame accounting: `perf idle_wakes=N frames=N`.
- Split cost: `perf split page_text=Nms art_paint=Nms dirty_present=Nms full_present=Nms`.
- Paint path counts: glyph `glyph_run_calls` / `glyph_run_cells` / `glyph_single_calls` from `art_test` (`2*N` with background, `N` without, single calls 0); present calls per frame (`gfxPxPresentRects` union vs `presentFullTimed`), dirty-rect counts, and full-repaint clears.
- px integrity (must stay pinned while only measuring): `px_test art_fight_checksum=0x8e103355` and `perf_shape=perf frames=4 p50=2ms p95=4ms p99=4ms`.
- Backend/present: DDraw-vs-GDI backend marker, surface format, and the 1:1 client present.

**Operator metrics (real Win98 hardware; not a gate).**
- `under.exe --perf` summary lines written to `errors.log` on exit (frame percentiles, idle wakes/frames, split totals).
- Frame-rate and typing/dock/nav responsiveness at 640x480, DDraw backend, 16bpp 565.
- Backend identity on the operator's 555/24/32 desktop (DD-first; GDI fallback only on real failure).
- Manual acceptance of paint ordering (shadow-then-foreground glyph runs, log band + dirty union present).

- [ ] **Step 1: Baseline** at the stdlib paint/present implemented HEAD: record the three `perf` lines, the `art_test` glyph-run counters, and `px_test` checksum/shape on the host.
- [ ] **Step 2: Operator run** with `under.exe --perf` on real Win98; copy the three `errors.log` perf lines and the backend identity into the separate app-performance plan/report.
- [ ] **Step 3: STOP.** No app optimization, no dirty-collection/paint-policy change, and no stdlib change in this plan.

---

## Phase 8 — P0 correctness and security

### Task 21: Allocator and buffer bounds

**Files:**
- Modify: `sf/src/std_arena.zig`, `sf/src/std_gpa.zig`, `sf/src/std_buf.zig`
- Test: `repro/mi_matrix/stdlib_arena_xmod/`, `stdlib_gpa_safe_xmod/`, `stdlib_buf_growth_xmod/`, `stdlib_buf_oom_xmod/`

**Interfaces:**
- Consumes: v177 stdlib.
- Produces: subtraction-safe arena capacity checks; validated GPA safe-mode free footers; overflow-safe buffer growth.

- [ ] **Step 1: Add failing bounds cases**
  - Arena: request where `size > capacity - used`; expect clean `OutOfMemory`, no OOB.
  - GPA: corrupt the previous block footer under safe checks; expect clean failure, no arbitrary write.
  - Buf: growth near `maxInt`; expect clean failure, not wrap/trap.
- [ ] **Step 2: Verify RED**
  - Run the `-fsafe` harness for the three non-GPA fixtures:
    `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_arena_xmod repro/mi_matrix/stdlib_buf_growth_xmod repro/mi_matrix/stdlib_buf_oom_xmod`
  - Run `bash scripts/stdlib/run_gpa_safe.sh "$ZIG"`.
  - Expected: the new cases fail on the old code. `run_fixtures.sh` is `-ffast` and is not a P0 safety gate.
- [ ] **Step 3: Fix the arithmetic/validation**
  - Arena: `used > capacity or size > capacity - used`.
  - GPA: validate `psz`, `prev`, alignment, and range before free-list surgery.
  - Buf: checked add/multiply and a documented failure path.
- [ ] **Step 4: Verify GREEN and safe gates**
  - `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_arena_xmod repro/mi_matrix/stdlib_buf_growth_xmod repro/mi_matrix/stdlib_buf_oom_xmod`
  - `bash scripts/stdlib/run_gpa_safe.sh "$ZIG"`
  - Expected: all PASS; no traps under `-fsafe`.
- [ ] **Step 5: Commit**
  ```bash
  git add sf/src/std_arena.zig sf/src/std_gpa.zig sf/src/std_buf.zig repro/mi_matrix/stdlib_arena_xmod repro/mi_matrix/stdlib_gpa_safe_xmod repro/mi_matrix/stdlib_buf_growth_xmod repro/mi_matrix/stdlib_buf_oom_xmod
  git commit -m "fix(std): harden allocator bounds"
  ```

### Task 22: Upload and crypto contracts

**Files:**
- Modify: `sf/src/std_upload.zig`, `sf/src/std_wireguard.zig`, `sf/src/std_crypto.zig`, `sf/src/std_cipher.zig`
- Modify: `examples/z98/demo/wireguard_demo/main.zig`, `repro/mi_matrix/stdlib_wg_transport_xmod/`, `stdlib_wg_handshake_xmod/`, `stdlib_wireguard_cross_xmod/`, `stdlib_crypto_prf_xmod/`
- Modify: `sf/docs/std_lib/wireguard.md`, `sf/docs/std_lib/crypto.md`
- Test: `repro/mi_matrix/stdlib_upload_xmod/`, new `repro/mi_matrix/stdlib_wireguard_rng_xmod/`, `stdlib_wg_transport_xmod`, `stdlib_wg_handshake_xmod`, `stdlib_wireguard_cross_xmod`, `stdlib_crypto_prf_xmod`
- Pin: modify `scripts/stdlib/expected_dirs.txt` (446 -> 447)

**Interfaces:**
- Consumes: Task 21.
- Produces: `wgInit(dev: *WgDevice, iface_priv: *const [WG_KEY_LEN]u8, seed: u64)`; fail-closed upload retries; accurate MAC naming; documented AES timing policy.

- [ ] **Step 1: Add failing cases**
  - Upload server repeats `308` with the same `Range`; expect a bounded retry/fail, not an infinite loop.
  - WireGuard init without a caller seed; expect an error or explicit nonzero seed contract, not silent `xoshiroInit(0)`.
  - Keyed BLAKE2s name test: the API must not claim HMAC if it is keyed BLAKE2s.
  - AES timing note: record the threat model and either document table-AES or plan bitslicing outside this task.
- [ ] **Step 2: Verify RED**
  - `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_upload_xmod repro/mi_matrix/stdlib_wireguard_rng_xmod`
  - Run the existing WireGuard/crypto safe fixture set.
  - Expected: new upload/RNG/name cases fail on the old code.
- [ ] **Step 3: Implement the contracts**
  - Upload: no-progress 308 cap; shared retry classifier; no `usize` truncation.
  - WireGuard: `wgInit(dev: *WgDevice, iface_priv: *const [WG_KEY_LEN]u8, seed: u64)` seeds `xoshiro` from the caller; update demo, handshake, transport, and cross callers; no silent zero seed.
  - Crypto: rename the keyed helper; update callers/tests/docs; keep KATs byte-identical.
  - AES: record the table-AES threat-model decision in `sf/docs/std_lib/crypto.md`; do not rewrite AES in this task.
- [ ] **Step 4: Verify GREEN**
  - Re-run upload, WireGuard, and crypto fixtures with `run_crypto_safe.sh` and the standard regression harness.
- [ ] **Step 5: Commit**
  ```bash
  git add sf/src/std_upload.zig sf/src/std_wireguard.zig sf/src/std_crypto.zig sf/src/std_cipher.zig examples/z98/demo/wireguard_demo/main.zig repro/mi_matrix/stdlib_wg_transport_xmod repro/mi_matrix/stdlib_wg_handshake_xmod repro/mi_matrix/stdlib_wireguard_cross_xmod repro/mi_matrix/stdlib_crypto_prf_xmod sf/docs/std_lib/wireguard.md sf/docs/std_lib/crypto.md repro/mi_matrix/stdlib_upload_xmod repro/mi_matrix/stdlib_wireguard_rng_xmod scripts/stdlib/expected_dirs.txt
  git commit -m "fix(std): harden upload and crypto contracts"
  ```

### Task 23: HTTP transport and redirect unification

**Files:**
- Modify: `sf/src/std_http.zig`, `sf/docs/std_lib/http.md`, `examples/z98/z9torr/tracker.zig`, `examples/z98/z9torr/tests/tier1.sh`, `examples/z98/z9torr/tests/tier_udp_tracker.sh`
- Test: `repro/mi_matrix/stdlib_http_transport_xmod/`, `stdlib_http_post_xmod/`, `stdlib_http_put_xmod/`, `stdlib_http_continue_xmod/`, new `stdlib_http_redirect_xmod/`
- Pin: modify `scripts/stdlib/expected_dirs.txt` (447 -> 448)

**Interfaces:**
- Consumes: Task 22.
- Produces: `pub fn plainFactory() TransportFactory`; `get(arena, url, timeout_ms, factory: *const TransportFactory)` and `post(arena, url, timeout_ms, headers, body, factory: *const TransportFactory)`; one redirect policy.
- z9torr/tracker uses `plainFactory()`; no TLS bypass remains in get/post.

- [ ] **Step 1: Add failing cases**
  - `get`/`post` over an HTTPS transport; expect TLS, not plain TCP.
  - Relative redirect, cross-host redirect, HTTPS downgrade, missing `Location`, and 301/302/303/307/308 mapping.
  - One-hop legacy behavior must not remain as a second policy.
- [ ] **Step 2: Verify RED**
  - `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_http_transport_xmod repro/mi_matrix/stdlib_http_post_xmod repro/mi_matrix/stdlib_http_put_xmod repro/mi_matrix/stdlib_http_continue_xmod repro/mi_matrix/stdlib_http_redirect_xmod`
  - Expected: new transport/redirect cases fail.
- [ ] **Step 3: Implement the unification**
  - Add `plainFactory()` and change `get`/`post` to take a `*const TransportFactory`.
  - Update `z9torr/tracker.zig` to `plainFactory()`.
  - One `resolveLocation` + policy follower; 303 becomes GET where required.
  - Preserve existing HTTP/1 headers and body semantics.
- [ ] **Step 4: Verify GREEN**
  - Re-run transport, POST, PUT, 100-continue, and redirect fixtures with `run_crypto_safe.sh`.
- [ ] **Step 5: Commit**
  ```bash
  git add sf/src/std_http.zig sf/docs/std_lib/http.md examples/z98/z9torr/tracker.zig examples/z98/z9torr/tests/tier1.sh examples/z98/z9torr/tests/tier_udp_tracker.sh repro/mi_matrix/stdlib_http_transport_xmod repro/mi_matrix/stdlib_http_post_xmod repro/mi_matrix/stdlib_http_put_xmod repro/mi_matrix/stdlib_http_redirect_xmod repro/mi_matrix/stdlib_http_continue_xmod scripts/stdlib/expected_dirs.txt
  git commit -m "fix(std): unify HTTP transport redirects"
  ```

### Task 24: Small core correctness

**Files:**
- Modify: `sf/src/std_qr.zig`, `sf/src/std_time.zig`, `examples/z98/json_parser/json.zig`, `examples/z98/json_parser/file.zig`, `examples/z98/json_parser/main.zig`, `examples/z98/json_parser/README.md`, `examples/z98/json_parser/NOTES.md`
- Delete: `examples/z98/json_parser/arena.zig`
- Create: `examples/z98/json_parser/tests/arena_test.zig`, `examples/z98/json_parser/tests/run_arena_test.sh`
- Test: `repro/mi_matrix/stdlib_qr_encode_xmod/`, new `stdlib_time_failure_xmod/`
- Pin: modify `scripts/stdlib/expected_dirs.txt` (448 -> 449)

**Interfaces:**
- Consumes: Task 23.
- Produces: safe zero-scale QR; `std_time.msFromTimeval(sec: i64, usec: i32, ok: bool) u32`; `readFile(arena: *std_arena.Arena, path: []const u8)` and `parseJson(arena: *std_arena.Arena, src: []const u8)`.

- [ ] **Step 1: Add failing cases**
  - `renderMono(scale=0)` must return cleanly, not divide by zero.
  - Extract a pure `std_time.msFromTimeval(sec, usec, ok)` and test `ok=false` returns 0; `ticksMs` passes the `gettimeofday` status into it.
  - JSON parser with two arenas must allocate only from the supplied arena; dead module-local arena removed.
- [ ] **Step 2: Verify RED**
  - `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_qr_encode_xmod repro/mi_matrix/stdlib_time_failure_xmod`
  - `bash examples/z98/json_parser/tests/run_arena_test.sh "$ZIG"`
  - Expected: new cases fail on the old code.
- [ ] **Step 3: Implement the fixes**
  - QR guard; time status/helper; pass an explicit arena through file/json and delete the dead arena module.
  - In `json_parser/main.zig`, import `std_arena.zig` and pass its `Arena` pointer to `readFile`/`parseJson`; remove the `*void` arena default and the stale `arena.zig` reference.
- [ ] **Step 4: Verify GREEN**
  - Re-run the QR/time safe fixtures and the JSON arena runner.
- [ ] **Step 5: Commit**
  ```bash
  git add sf/src/std_qr.zig sf/src/std_time.zig examples/z98/json_parser repro/mi_matrix/stdlib_qr_encode_xmod repro/mi_matrix/stdlib_time_failure_xmod scripts/stdlib/expected_dirs.txt
  git commit -m "fix(examples): correct small core defects"
  ```

### Task 25: P5-M4D safety residues

**Files:**
- Modify: `examples/z98/common/cred.zig`, `examples/z98/z98gem/main.zig`, `examples/z98/z98print/main.zig`, `examples/z98/z98print/format.zig`, `examples/z98/z98shot/main.zig`
- Test: `examples/z98/common/tests/tier_common.sh`, `tier_gem.sh`, `tier_print.sh`, `tier_shot.sh`
- Gate: `bash scripts/check_credential_hygiene.sh`

**Interfaces:**
- Consumes: Task 24.
- Produces: no credential residue/backup leak; bounded Gemini render; print no false success/60-line cap; shot stride guard.
- Mutable `std_state`/`std_upload` seams and `std_http1`/`std_rootca`/`std_os` test-only APIs move to P1 Task 30; they are not silently dropped.

- [ ] **Step 1: Revalidate and add failing cases**
  - Re-check each item on v177; keep only still-red cases and convert already-fixed cases to regression assertions.
  - Credential forget wipes registry/backup copies; long-path failure is not silent.
  - Gemini 513-line body and CHANGED-modal re-check if still red; keep the existing `u32`/render-overflow behavior as regression.
  - Print incomplete job must not exit 0; 61-line text must surface a limit.
  - Shot width 8193 with padded stride must reject, not OOB.
  - Do not change `cred.forget`'s public signature unless all callers are updated in this task.
- [ ] **Step 2: Verify RED**
  - `ZIG="$ZIG" bash examples/z98/common/tests/tier_common.sh` (includes `cred_test`)
  - `ZIG="$ZIG" bash examples/z98/z98gem/tests/tier_gem.sh`
  - `ZIG="$ZIG" bash examples/z98/z98print/tests/tier_print.sh`
  - `ZIG="$ZIG" bash examples/z98/z98shot/tests/tier_shot.sh`
- [ ] **Step 3: Implement the fixes**
  - Wipe/reset secrets; hard render bounds/truncation; exact job status; text-limit status; effective row-stride guard.
- [ ] **Step 4: Verify GREEN**
  - Re-run the four tiers/fixtures and `bash scripts/check_credential_hygiene.sh`.
- [ ] **Step 5: Commit**
  ```bash
  git add examples/z98/common/cred.zig examples/z98/z98gem/main.zig examples/z98/z98print/main.zig examples/z98/z98print/format.zig examples/z98/z98shot/main.zig examples/z98/common/tests examples/z98/z98gem/tests examples/z98/z98print/tests examples/z98/z98shot/tests
  git commit -m "fix(p5): close safety residues"
  ```

---

### Task STOP-P0: Mandatory operator review

**Files:** none.

- [ ] **Step 1: Stop**
  Present Task 21-25 reports, gate evidence, and any deferred minors. Do not start P1-P3 or rotate a seed until the operator decides:
  - whether P1-P3 proceed;
  - whether stdlib changes justify seed v178;
  - whether any P0 finding changes the refactor scope.

---

## Phase 9-11 — post-P0 roadmap (P1 authorized 2026-12-13; P2/P3 blocked)

P1 Tasks 26-30 are authorized. P2/TLS (Tasks 31-35, 35A, 35B) is blocked until the operator's post-P1 STOP; P3 (Tasks 36-41) requires its own later gate. Each task will be expanded into full TDD steps and pass its phase preflight before dispatch.

| Phase | Task | Scope | Primary files/tests |
|---|---|---|---|
| P1 | 26 | QR/BMP common writer | `examples/z98/common/qr_bmp.zig`; migrate drop/clip/res/arch/sky/up/qrtool; compare BMP bytes |
| P1 | 27 | LAN HTTP common server | `examples/z98/common/lan_http.zig`; drop/clip; token/query/state/pump tests |
| P1 | 28 | Boot/INI/CLI common | `common/app_boot.zig`, `common/ini.zig`, `common/cli.zig`; migrate apps with identical behavior |
| P1 | 29 | Image load/select + file helper + transport aliases | `common/image_load.zig`, `image_select.zig`, fixed-buffer file read; `std_http.TransportFactory` aliases |
| P1 | 30 | TOFU/TLS/test substrate | `common/tofu_pins.zig`, `common/tls_conn.zig`, shared tier harness; add `StateIo`/`UploadIo` seams and update z98arch; remove/relocate `std_http1` test constructors, `std_rootca.pqTestBundle/pqTestAnchorCount`, and `std_os.Z9DBG_CHILD_OUT` seam with consumer updates |
| P2 | 31 | HTTP/HTTP2 boundaries | head/body/redirect follower, transport close/pending seam, no TLS/net state in HTTP2 |
| P2 | 32A-32D | TLS remediation + X.509/TLS parser | 32A CertificateRequest + alerts; 32Ba interop batch (records/EMS/P-384/signatures/SAN/SNI/HelloRequest); 32Bb full P-521/ECDSA-SHA512 + conditional root refresh; 32C chain constraints/post-handshake/KeyUpdate; 32D one SPKI/key/sig/OID parser and offer table; preserve KATs/chains (Amendment 5) |
| P2 | 33 | Endian/line/state-upload frame | shared `std_endian`, `LineWindow`, CRC-framed state/upload |
| P2 | 34 | Crypto boundary cleanup | RSA split, SHA-384/512 dedupe, ML-KEM constants/SampleNTT |
| P2 | 35 | Font/QR/clipboard/GFX PAL/GDI split | `std_font8x16`, QR render helper, one clipboard helper, PAL function groups, GDI neutral/PAL split |
| P3 | 36 | z9git decomposition | transport/state/checkout/log/pack-index; adopt common transport |
| P3 | 37 | z9play decomposition | playback/WAV modules; one FLAC bit-source/residual path |
| P3 | 38 | z98res decomposition | config/menu/QR/ingest/supervision; promote z98shot core to a library |
| P3 | 39 | z9gb emitter state | move module globals into `Emit` |
| P3 | 40 | Test seams and z98 app split | z9torr/z9edit move self-tests; z98gem transport/render/UI split; z98irc transcript/replay only out of production (no telemetry symbol exists); z98print production/mock split, keep reject/exit-4 documented, record pre-split BSS and HARD STOP if it increases |
| P3 | 41 | Stale demos/docs/corpus | z9torr bencode helper; Game of Life/mud_server/LZW/demo harness/docs cleanup (exclude `docs/sf/manuals/**`); committed SHA-256 manifest over existing codec fixtures + small committed vectors, no external fetch |
| Final | 42 | Part B final gate | run full `run_fixtures.sh` regression sweep (pin updated by each new fixture; record exact P2/P3 count), `-fsafe` safety gates, crosscheck, emit, generated-C/import gates, all app tiers sequentially. Seed baseline **v179** after Task 35A. Canonical kit `prepare_p5_all_kit.sh`; inline its m2/m4 dependencies then delete tracked m2/m3/m4 kit scripts |

**Do-not-refactor:** preserve the existing performance plan’s do-not-refactor areas, all Z98 fixed-buffer/arena/function-pointer constraints, compiler PAL boundaries, generated root data, QR/ECC/font tables, DDraw COM vtables, and Win9x struct layouts. P1-P3 must not add compiler/emitter changes.

**Standalone completion rule:** P0 ends at STOP-P0. P1 Tasks 26-30 are authorized by the operator's post-P0 decision. P2 merged/TLS is authorized only after the post-P1 STOP and requires its preflight + full task expansion before dispatch; P3 requires its own later gate, preflight, and full task expansion.

---

## Notes / Open Decisions

- **Part B ordering:** Task 21 → 22 → 23 → 24 → 25 → STOP-P0. P1 Tasks 26-30 are operator-authorized. P2 merged/TLS requires the post-P1 STOP + preflight + full committed expansions (now written in Amendment 5 below). P3 requires its own later gate + preflight + full committed expansions (now written in Amendment 5 below). Part C manual tasks follow Task 42.
- **Historical Part A ordering:** z9play (Task 1-3) → z9gb dynarec (Task 4) → z9gb perf (5-6) → z9edit (7-8) → z9torr/z9git (9-10). Do not re-run completed tasks.
- **Historical (do not execute):** Task 12 diagnostic, Task 13 tier fix, Task 14/15 profiling, Task 16/17 measurements, Task 18/19 Wine investigations, and Task 11 closeout. These are Part A history only. Current work starts at Task 21.
- **Not in scope:** compiler/emitter codegen changes (e.g. automatic slice→`memcpy` lowering) — that would move `--dump-c89` pins. `std_mem.copyU8` already exists; the example tasks adopt it.
- **z9gb perf depth:** top-3 structural wins only (timer batching, dirty PPU sync, single-pass line render). KNOWN_GAPS §3.2 future work (dynarec block lengthening, negative cache, PPU-read block enders) stays out.
- **z9gb dynarec fallback:** if Task 4 cannot establish a safe fix within this program, the acceptable closeout is fail-closed dynarec on Win9x with a clear diagnostic and the interpreter as the default — documented in KNOWN_GAPS, with a follow-up defect for the ABI fix.
- **Future/separate (operator ruling C) — one DDraw-facing API.** A later, **separate** plan must converge usage on ONE DDraw-facing API so users are not confused between `std_gfx`'s internal DirectDraw and the public `std_ddraw`. Scope note for that future plan: either a shared/deduped DDraw binding or full `std_gfx`/`std_ddraw` convergence. Do **not** implement it here; no `std_ddraw` code changes in this plan. Current examples keep the existing stdlib split until that separate plan lands.

---

## Phase 9 — P1 app-common substrate (operator-authorized 2026-12-13)

Operator scope ruling: **P1 only (Tasks 26-30)**, then a new operator STOP before P2. Seed baseline v178. The controller writes each task's full TDD expansion before its dispatch; Tasks 27-30 are expanded just-in-time in this section.

### Task 26: QR/BMP common writer

**Files:**
- Create: `examples/z98/common/qr_bmp.zig`
- Create: `examples/z98/common/tests/qr_bmp_test.zig`
- Modify: `examples/z98/z98drop/main.zig` (`writeQrBmp`, `writeUrlBmp`, `writeQrFallback`)
- Modify: `examples/z98/z98clip/main.zig` (`writeQrBmp`, `writeUrlBmp`, `writeQrFallback`)
- Modify: `examples/z98/z98res/main.zig` (`writeQrBmp`)
- Modify: `examples/z98/z98arch/ia.zig` (`writeQrBmp`, `writeUrlBmp`, `writeQr`)
- Modify: `examples/z98/z98sky/atproto.zig` (`writeQrBmp`, `writeUrlBmp`, `writeQr`)
- Modify: `examples/z98/z98up/upload.zig` (`writeQrBmp`, `writeUrlBmp`, `writeQr`)
- Modify: `examples/z98/qrtool/main.zig` (`writeBmp`)
- Test: `examples/z98/qrtool/tests/tier_qr.sh`, `z98drop/tests/tier_drop.sh`, `z98clip/tests/tier_clip.sh`, `z98res/tests/tier_res.sh`, `z98arch/tests/tier_arch.sh`, `z98sky/tests/tier_sky.sh`, `z98up/tests/tier_up.sh`

**Interfaces:**
- Consumes: `std_qr.encodeBytes/renderCells/MAX_URL` (plus `QrCode`), `std_bmp.write1BitHeader/writeRow/finish`, `std_file.open/close/size/remove/readAll`, `std_image.GLYPHS`, `std_arena.Arena`.
- Produces (exact):
  - `pub const MAX_CELLS: usize = 2401;` `pub const MAX_DIM: usize = 196;` `pub const MAX_STRIDE: usize = 64;` `pub const MAX_URL_ROW: usize = 2048;`
  - `pub fn writeQr(arena: *arena_mod.Arena, path: []const u8, q: *const qr.QrCode) bool`
  - `pub fn writeQrSized(arena: *arena_mod.Arena, path: []const u8, q: *const qr.QrCode) ?i64`
  - `pub fn writeQrEncoded(arena: *arena_mod.Arena, path: []const u8, url: []const u8) bool`
  - `pub fn writeUrl(arena: *arena_mod.Arena, path: []const u8, url: []const u8, row_cap: usize) bool`
  - `pub fn writeQrOrUrl(arena: *arena_mod.Arena, path: []const u8, url: []const u8, row_cap: usize) bool`
- Pinned behavior: shared functions **never reset the arena** (callers keep their existing reset semantics). `writeQr`: `cells = q.size + 8`, `dim = cells*4`; reject `dim > MAX_DIM` or `stride > MAX_STRIDE`; `stride = ((dim+31)/32)*4`; rows bottom-up; bit set to 1 (white) when `renderCells` cell is 0; header/rows/finish via `std_bmp`; on any failure close, `remove(path) catch {}`, return false. `writeQrSized` is the same writer returning `?i64` file size (null on failure). `writeQrEncoded` encodes `url` then `writeQr`. `writeUrl`: `url.len == 0` false; `width = 8*url.len + 8`, `height = 16`, `stride = ((width+31)/32)*4`; reject `stride > row_cap`; rows prefill `0xFF`; 4-px right margin; `GLYPHS[code-32]` after mapping `<32`/`>126` to space; clear bits for glyph pixels; same cleanup. `writeQrOrUrl`: `url.len <= qr.MAX_URL` -> `writeQrEncoded`, else `writeUrl`.

- [ ] **Step 1: Capture pre-migration evidence**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t26_base && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/qrtool/main.zig
sh "$OUT/build_target.sh" linux "$OUT/qrtool"
"$OUT/qrtool" HELLO /tmp/t26_base/hello.bmp
md5sum /tmp/t26_base/hello.bmp
```
Record the md5 and byte size in the task report. Run the seven listed tiers once at baseline and record their PASS counts.

- [ ] **Step 2: Write the failing shared-writer test**

`examples/z98/common/tests/qr_bmp_test.zig` (local `ck`/exit pattern like `text_fold_test.zig`):

```zig
// qr_bmp_test.zig — native gate for the shared QR/BMP writer.
const std = @import("std");
const qr_bmp = @import("../qr_bmp.zig");
const qr = @import("std_qr.zig");
const file_mod = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");

var g_buf: [262144]u8 = undefined;
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn rd(a: *arena_mod.Arena, path: []const u8) []const u8 { return file_mod.readAll(a, path) catch return ""; }
fn u16le(b: []const u8, o: usize) usize { return @intCast(usize, b[o]) | (@intCast(usize, b[o + 1]) << @intCast(u6, 8)); }
fn u32le(b: []const u8, o: usize) usize { return u16le(b, o) | (u16le(b, o + 2) << @intCast(u6, 16)); }
fn bit(b: []const u8, off: usize, x: usize, y: usize, stride: usize) bool {
    const mask: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (x & 7));
    return (b[off + (y * stride) + (x >> 3)] & @intCast(u8, mask)) != 0;
}

fn run() void {
    var a = arena_mod.init(g_buf[0..]);
    var q: qr.QrCode = undefined;
    qr.encodeBytes("HELLO", &q) catch { ck("hello_encode", false); return; };
    ck("write_qr", qr_bmp.writeQr(&a, "/tmp/qr_bmp_hello.bmp", &q));
    const kb = rd(&a, "/tmp/qr_bmp_hello.bmp");
    ck("qr_len", kb.len >= 62);
    ck("qr_magic", kb[0] == 'B' and kb[1] == 'M');
    ck("qr_size", u32le(kb, 2) == kb.len);
    ck("qr_off", u32le(kb, 10) == 62);
    const w = u32le(kb, 18); const h = u32le(kb, 22);
    ck("qr_square", w == h and w == (@intCast(usize, q.size) + 8) * 4);
    ck("qr_hdr", u32le(kb, 14) == 40 and u16le(kb, 26) == 1 and u16le(kb, 28) == 1 and u32le(kb, 30) == 0);
    const stride = ((w + 31) / 32) * 4;
    ck("qr_image", u32le(kb, 34) == stride * h and kb.len == 62 + stride * h);
    ck("qr_palette", kb[54] == 0 and kb[55] == 0 and kb[56] == 0 and kb[57] == 0 and kb[58] == 255 and kb[59] == 255 and kb[60] == 255 and kb[61] == 0);
    ck("qr_quiet", bit(kb, 62, 0, 0, stride) and bit(kb, 62, w - 1, h - 1, stride));
    ck("qr_first_dark", !bit(kb, 62, 16, 16, stride)); // quiet zone 4 modules x scale 4
    if (qr_bmp.writeQrSized(&a, "/tmp/qr_bmp_sized.bmp", &q)) |n| {
        ck("qr_sized", n == @intCast(i64, kb.len));
    } else {
        ck("qr_sized", false);
    }

    const url = "https://example.com/z98";
    ck("write_url", qr_bmp.writeUrl(&a, "/tmp/qr_bmp_url.bmp", url, 256));
    const ub = rd(&a, "/tmp/qr_bmp_url.bmp");
    const uw = 8 * url.len + 8; const uh = 16; const ustride = ((uw + 31) / 32) * 4;
    ck("url_size", ub.len == 62 + ustride * uh and u32le(ub, 18) == uw and u32le(ub, 22) == uh);
    ck("url_margins", bit(ub, 62, 0, 0, ustride) and bit(ub, 62, uw - 1, uh - 1, ustride));
    ck("url_empty", !qr_bmp.writeUrl(&a, "/tmp/qr_bmp_empty.bmp", "", 256));

    var long: [300]u8 = undefined;
    var i: usize = 0;
    while (i < long.len) : (i += 1) { long[i] = 'a'; }
    ck("url_cap_reject", !qr_bmp.writeUrl(&a, "/tmp/qr_bmp_cap.bmp", long[0..], 256));
    ck("url_cap_512", qr_bmp.writeUrl(&a, "/tmp/qr_bmp_cap.bmp", long[0..], 512));
    ck("qr_or_url_short", qr_bmp.writeQrOrUrl(&a, "/tmp/qr_bmp_oru.bmp", "HELLO", 256));
    const ob = rd(&a, "/tmp/qr_bmp_oru.bmp");
    ck("oru_qr_shape", u32le(ob, 18) == u32le(ob, 22));
    ck("qr_or_url_long", qr_bmp.writeQrOrUrl(&a, "/tmp/qr_bmp_orl.bmp", long[0..], 512));
    const lb = rd(&a, "/tmp/qr_bmp_orl.bmp");
    ck("orl_text_shape", u32le(lb, 22) == 16);

    if (g_fail != 0) { std.io.write("qr_bmp_test FAIL\n"); std.os.exit(1); }
    std.io.write("qr_bmp_test ok\n");
}
pub fn main() void { run(); }
```

- [ ] **Step 3: Run the test to verify it fails**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t26_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/qr_bmp_test.zig
```
Expected: compile failure (`qr_bmp.zig` missing / unresolved `@import`).

- [ ] **Step 4: Implement `examples/z98/common/qr_bmp.zig`**

Implement the exact Produces API and pinned behavior above. Use `BmpWriter`, `write1BitHeader`, `writeRow`, `finish`; the QR path renders cells and emits pixel rows bottom-up; the URL path emits 16 text rows. All writes are caught; on failure close + remove + false/null. Header/comment style follows `common/cred.zig`.

- [ ] **Step 5: Run the test to verify it passes**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t26_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/qr_bmp_test.zig
sh "$OUT/build_target.sh" linux "$OUT/qr_bmp_test"
"$OUT/qr_bmp_test"
```
Expected: `qr_bmp_test ok`.

- [ ] **Step 6: Migrate z98drop and z98clip**

Delete the duplicated bodies; keep the local `arena_mod.init(g_qr_arena_buf[0..])` + `reset` in each wrapper, then call `qr_bmp.writeQrEncoded` / `qr_bmp.writeUrl(..., 256)` (drop) or `..., 512` (clip). `writeQrFallback` calls `qr_bmp.writeQrOrUrl` with the same cap. Keep the existing log lines and path construction unchanged.

- [ ] **Step 7: Migrate z98res, z98arch, z98sky, z98up**

- `z98res.writeQrBmp(arena, url, path)`: keep `arena_mod.reset(arena)` then `return qr_bmp.writeQrEncoded(arena, path, url);`.
- `z98arch.ia.writeQrBmp(path, q)`: init/reset its internal arena then `writeQr`; `writeUrlBmp`: internal arena + `writeUrl(..., 512)`; `writeQr`: internal arena + `writeQrOrUrl(..., 512)`, preserving all `out.*` field handling.
- `z98sky.atproto`: same with cap 2048.
- `z98up.upload`: same with cap 2048.
- Remove only imports/constants that become dead; keep constants still referenced elsewhere.

- [ ] **Step 8: Migrate qrtool**

`writeBmp(arena, path, q)` becomes `return qr_bmp.writeQrSized(arena, path, q);`. The shared writer reproduces the renderMono bytes via renderCells (verified in Step 5). Remove `g_mono`/`QR_MAX_MONO`/`BMP_BIT` only if they have no other references.

- [ ] **Step 9: Verify byte parity and all app gates**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t26_post && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/qrtool/main.zig
sh "$OUT/build_target.sh" linux "$OUT/qrtool"
"$OUT/qrtool" HELLO /tmp/t26_post/hello.bmp
md5sum /tmp/t26_post/hello.bmp   # MUST equal Step 1
for t in examples/z98/qrtool/tests/tier_qr.sh examples/z98/z98drop/tests/tier_drop.sh examples/z98/z98clip/tests/tier_clip.sh examples/z98/z98res/tests/tier_res.sh examples/z98/z98arch/tests/tier_arch.sh examples/z98/z98sky/tests/tier_sky.sh examples/z98/z98up/tests/tier_up.sh; do ZIG="$ZIG" sh "$t"; done
```
Expected: qrtool HELLO BMP md5 identical to Step 1; every tier reports 0 failures (record the counts). Run the tier scripts sequentially.

- [ ] **Step 10: Commit**

```bash
git add examples/z98/common/qr_bmp.zig examples/z98/common/tests/qr_bmp_test.zig examples/z98/z98drop/main.zig examples/z98/z98clip/main.zig examples/z98/z98res/main.zig examples/z98/z98arch/ia.zig examples/z98/z98sky/atproto.zig examples/z98/z98up/upload.zig examples/z98/qrtool/main.zig
git commit -m "refactor(common): share QR/BMP writer"
```

### Task 27: LAN HTTP common core (token/query/state/error)

Operator boundary ruling (2026-12-13): incremental core only. This task shares the identical pure helpers; Task 27B will share the buffered framing/pump. App `Conn`, accept loop, body handling, file streaming, logging, token persistence, and routes stay app-local.

**Files:**
- Create: `examples/z98/common/lan_http.zig`
- Create: `examples/z98/common/lan_http_pal.zig` (Windows `_pal` owner for the Crypt externs + guarded `<wincrypt.h>`; operator-sanctioned 2026-12-13)
- Create: `examples/z98/common/tests/lan_http_test.zig`
- Modify: `examples/z98/z98drop/drop.zig` (token/RNG/state-write/query/compare/error-reason helpers)
- Modify: `examples/z98/z98clip/clip.zig` (same helpers)
- Test: `examples/z98/z98drop/tests/tier_drop.sh`, `examples/z98/z98clip/tests/tier_clip.sh`

**Interfaces:**
- Consumes: `std_http1.HttpError`, `std_state.writeTextState/readTextState`, `std_time.highRes/ticksMs`, `std_win32_shell.GetCursorPos`, `std_parse.parseUint`, `std_arena.Arena`.
- Produces (exact):
  - `pub const HEADER_CAP: usize = 8192;` `pub const TOKEN_LEN: usize = 22;` `pub const HEADER_TIMEOUT_MS: u32 = 10000;` `pub const BODY_TIMEOUT_MS: u32 = 30000;` `pub const TOTAL_TIMEOUT_MS: u32 = 600000;`
  - `pub fn validToken(s: []const u8) bool`
  - `pub fn queryToken(query: []const u8) []const u8`
  - `pub fn tokenEqual(expected: []const u8, got: []const u8) bool`
  - `pub fn authorize(query: []const u8, token: []const u8) bool`
  - `pub fn b64url16(in: []const u8, out: []u8) usize`
  - `pub fn makeToken(out: *[TOKEN_LEN]u8) void`
  - `pub fn writeTokenState(path: []const u8, token: []const u8) bool`
  - `pub fn writeTokenCountersState(path: []const u8, token: []const u8, up: u32, down: u32) bool`
  - `pub fn statusForHttpError(err: http1.HttpError) u16`
  - `pub fn reasonForStatus(code: u16) []const u8`
- Pinned behavior (verbatim from the two current implementations): token alphabet `A-Za-z0-9-_`, 16 random bytes -> 22 chars no padding; `validToken` requires length 22 and every char in the alphabet; `queryToken` returns the first `&`-separated pair starting with `t=` to the next `&`, else empty; `tokenEqual` sets a diff on length mismatch, loops over `expected.len` XOR-accumulating `expected[i] ^ (got[i] or 0)`, no early exit; `authorize(query, token)` is `tokenEqual(token, queryToken(query))`. RNG: Win32 `CryptAcquireContextA`/`CryptGenRandom`/`CryptReleaseContext` then xorshift fallback seeded by `highRes`, `ticksMs`, PID, cursor (`std_win32_shell.GetCursorPos`), and `GlobalMemoryStatus`; `s == 0` becomes `0x9E3779B97F4A7C15`. State bodies: `token=<tok>\n` (clip) and `token=<tok>\nup=<u32>\ndown=<u32>\n` (drop), written via `std_state.writeTextState`; return false on write failure. Error mapping: 431/405/505/411/501/417 else 400; reasons exactly "Request Header Fields Too Large", "Method Not Allowed", "HTTP Version Not Supported", "Length Required", "Not Implemented", "Expectation Failed", else "Bad Request".

- [ ] **Step 1: Write the failing helper test**

`examples/z98/common/tests/lan_http_test.zig` (ck/exit pattern from `text_fold_test.zig`):

```zig
// lan_http_test.zig — native gate for the shared LAN HTTP helpers.
const std = @import("std");
const lan = @import("../lan_http.zig");
const state = @import("std_state.zig");
const http1 = @import("std_http1.zig");
const arena_mod = @import("std_arena.zig");

var g_buf: [65536]u8 = undefined;
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }

fn run() void {
    var raw: [16]u8 = undefined;
    var ri: usize = 0;
    while (ri < raw.len) : (ri += 1) { raw[ri] = @intCast(u8, ri); }
    var tok: [lan.TOKEN_LEN]u8 = undefined;
    const n = lan.b64url16(raw[0..], tok[0..]);
    ck("b64_len", n == 22);
    ck("b64_value", eq(tok[0..], "AAECAwQFBgcICQoLDA0ODw"));
    ck("valid_token", lan.validToken(tok[0..]));
    ck("valid_len21", !lan.validToken(tok[0..21]));
    ck("valid_pad", !lan.validToken("AAAAAAAAAAAAAAAAAAAAA="));

    ck("query_first", eq(lan.queryToken("t=abc&x=1"), "abc"));
    ck("query_later", eq(lan.queryToken("x=1&t=abc&z=2"), "abc"));
    ck("query_absent", eq(lan.queryToken("x=1"), ""));
    ck("token_equal", lan.tokenEqual("abc", "abc"));
    ck("token_diff", !lan.tokenEqual("abc", "abd"));
    ck("token_len", !lan.tokenEqual("abc", "ab"));
    ck("authorize_ok", lan.authorize("t=abc", "abc"));
    ck("authorize_bad", !lan.authorize("t=abd", "abc"));

    var t2: [lan.TOKEN_LEN]u8 = undefined;
    lan.makeToken(&t2);
    ck("make_token", lan.validToken(t2[0..]));

    var a = arena_mod.init(g_buf[0..]);
    ck("state_token", lan.writeTokenState("/tmp/lan_http_token.state", tok[0..]));
    const b1 = state.readTextState(&a, "/tmp/lan_http_token.state") catch "";
    ck("state_token_body", eq(b1, "token=AAECAwQFBgcICQoLDA0ODw\n"));

    ck("state_counters", lan.writeTokenCountersState("/tmp/lan_http_counters.state", "abc", 3, 4));
    const b2 = state.readTextState(&a, "/tmp/lan_http_counters.state") catch "";
    ck("state_counters_body", eq(b2, "token=abc\nup=3\ndown=4\n"));

    ck("status_431", lan.statusForHttpError(error.HeaderTooLarge) == 431);
    ck("status_405", lan.statusForHttpError(error.UnsupportedMethod) == 405);
    ck("status_400", lan.statusForHttpError(error.BadRequest) == 400);
    ck("reason_405", eq(lan.reasonForStatus(405), "Method Not Allowed"));
    ck("reason_431", eq(lan.reasonForStatus(431), "Request Header Fields Too Large"));
    ck("reason_default", eq(lan.reasonForStatus(404), "Bad Request"));

    if (g_fail != 0) { std.io.write("lan_http_test FAIL\n"); std.os.exit(1); }
    std.io.write("lan_http_test ok\n");
}
pub fn main() void { run(); }
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t27_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/lan_http_test.zig
```
Expected: compile failure (`lan_http.zig` missing).

- [ ] **Step 3: Implement `examples/z98/common/lan_http.zig`**

Implement the exact Produces API and pinned behavior. Move the crypto externs (`CryptAcquireContextA`, `CryptGenRandom`, `CryptReleaseContext`, `GetCurrentProcessId`, `GlobalMemoryStatus`), `Point`, `MemoryStatus`, and the local null-C-string helper into this module; use `std_win32_shell.GetCursorPos` for the cursor entropy. Keep `fillRandom` internal. Header/comment style follows `common/cred.zig`.

- [ ] **Step 4: Run the test to verify it passes**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t27_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/lan_http_test.zig
sh "$OUT/build_target.sh" linux "$OUT/lan_http_test"
"$OUT/lan_http_test"
```
Expected: `lan_http_test ok`.

- [ ] **Step 5: Migrate z98drop**

Delete the local `B64`, crypto externs/constants, `Point`, `MemoryStatus`, `nullCstr`, `validToken`, `b64url16`, `xsNext`, `fallbackSeed`, `xorshiftFill`, `fillRandom`, `makeToken`, `queryToken`, `tokenEqual`, `statusForHttpError`, `reasonForStatus`. Call `lan_http.makeToken(&e.token)`, set `e.token_len = lan_http.TOKEN_LEN`, use `lan_http.validToken` in `loadState`, `lan_http.authorize(c.req.query, e.token[0..e.token_len])` in `handleHeaders`, and replace `writeState`'s body with `lan_http.writeTokenCountersState(e.state_path[0..e.state_len], e.token[0..e.token_len], e.up, e.down)`. Keep `up`/`down` parsing in `loadState` unchanged.

- [ ] **Step 6: Migrate z98clip**

Delete the same local helpers plus the local `GetCursorPos` extern if it becomes unused. Use `lan_http.makeToken(&e.token)` + `lan_http.TOKEN_LEN`, `lan_http.authorize`, and `lan_http.writeTokenState` for `writeState`. Keep TTL/config/body/routes unchanged.

- [ ] **Step 7: Verify helpers, no duplicates, and both tiers**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t27_post && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/lan_http_test.zig
sh "$OUT/build_target.sh" linux "$OUT/lan_http_test" && "$OUT/lan_http_test"
grep -n "fn validToken\|fn b64url16\|fn tokenEqual\|fn statusForHttpError\|fn reasonForStatus" examples/z98/z98drop/drop.zig examples/z98/z98clip/clip.zig   # expect no hits
ZIG="$ZIG" sh examples/z98/z98drop/tests/tier_drop.sh
ZIG="$ZIG" sh examples/z98/z98clip/tests/tier_clip.sh
```
Expected: `lan_http_test ok`; grep finds no duplicate local helpers; both tiers report 0 failures (record counts). Run sequentially.

- [ ] **Step 8: Commit**

```bash
git add examples/z98/common/lan_http.zig examples/z98/common/lan_http_pal.zig examples/z98/common/tests/lan_http_test.zig examples/z98/z98drop/drop.zig examples/z98/z98clip/clip.zig
git commit -m "refactor(common): share LAN HTTP helpers"
```

### Task 27B: LAN HTTP buffered framing/pump core

Operator-approved split (2026-12-13): share the identical reset/drain/framing/buffered-pump primitives. App `Conn`, accept loop, body handling, file streaming, `sendBodyResponse` wrappers, routes, logging, and close/cleanup order stay app-local.

**Files:**
- Modify: `examples/z98/common/lan_http.zig` (add pump API)
- Create: `examples/z98/common/tests/lan_http_pump_test.zig`
- Modify: `examples/z98/z98drop/drop.zig` (`resetW`, `drain`, `pumpResponse`, `beginResponse` head writes, `sendError`)
- Modify: `examples/z98/z98clip/clip.zig` (same)
- Test: `examples/z98/z98drop/tests/tier_drop.sh`, `examples/z98/z98clip/tests/tier_clip.sh`

**Interfaces:**
- Consumes: `std_http1.Conn/writeStatus/writeHeader/endHeaders/writeBody/flush/connWithSend/connMemory`, `std_net.Socket`.
- Produces (exact):
  - `pub const Drain = enum { done, would_block, failed };`
  - `pub fn resetW(c: *http1.Conn, fd: net.Socket, resp_buf: []u8) void` — `c.* = http1.connSocket(fd, resp_buf)`.
  - `pub fn drain(c: *http1.Conn) Drain` — `while (c.sent < c.used) flush`; `WouldBlock -> .would_block`, other error -> `.failed`, else `.done`. It never closes.
  - `pub fn writeHead(c: *http1.Conn, code: u16, reason: []const u8, ctype: []const u8, length: u64) bool` — `writeStatus` then `Content-Type`, `Content-Length` (`utoa64`), `Connection: close`, `endHeaders`; false on any error.
  - `pub const Pump = enum { more, done, failed };`
  - `pub fn pumpBuffered(c: *http1.Conn, body: []const u8, sent: *usize, headers_done: *bool) Pump` — drain headers if not done; then loop `writeBody` in `c.out.len` chunks with a drain before each; `WouldBlock -> .more`, other write error -> `.failed`; final drain; `.done`/`.more`/`.failed`. It never closes.
  - `pub fn errorBody(reason: []const u8, out: []u8) []const u8` — append bounded `reason` then `\n`; returns the written slice.

- [ ] **Step 1: Write the failing pump test**

`examples/z98/common/tests/lan_http_pump_test.zig`:

```zig
// lan_http_pump_test.zig — byte/drain gate for the shared LAN HTTP pump.
const std = @import("std");
const lan = @import("../lan_http.zig");
const http1 = @import("std_http1.zig");

var g_cap: [8192]u8 = undefined;
var g_cap_len: usize = 0;
var g_block = false;
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }
fn capSend(w: *http1.Conn, data: []const u8) http1.HttpError!usize {
    _ = w;
    var i: usize = 0;
    while (i < data.len and g_cap_len < g_cap.len) : (i += 1) {
        g_cap[g_cap_len] = data[i];
        g_cap_len += 1;
    }
    return data.len;
}
fn blockOnceSend(w: *http1.Conn, data: []const u8) http1.HttpError!usize {
    if (!g_block) {
        g_block = true;
        return error.WouldBlock;
    }
    return capSend(w, data);
}

fn run() void {
    var work: [4096]u8 = undefined;
    g_cap_len = 0;

    var w = http1.connWithSend(work[0..], capSend);
    ck("write_head", lan.writeHead(&w, 200, "OK", "text/plain", 5));
    var sent: usize = 0;
    var hdone: bool = false;
    ck("pump_done", lan.pumpBuffered(&w, "HELLO", &sent, &hdone) == lan.Pump.done);
    ck("pump_hdone", hdone and sent == 5);
    ck("wire_bytes", eq(g_cap[0..g_cap_len],
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5\r\nConnection: close\r\n\r\nHELLO"));

    g_cap_len = 0;
    g_block = false;
    var w2 = http1.connWithSend(work[0..], blockOnceSend);
    ck("write_head2", lan.writeHead(&w2, 200, "OK", "text/plain", 5));
    var sent2: usize = 0;
    var hdone2: bool = false;
    ck("pump_more", lan.pumpBuffered(&w2, "HELLO", &sent2, &hdone2) == lan.Pump.more);
    ck("pump_done2", lan.pumpBuffered(&w2, "HELLO", &sent2, &hdone2) == lan.Pump.done);
    ck("wire_bytes2", eq(g_cap[0..g_cap_len],
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5\r\nConnection: close\r\n\r\nHELLO"));

    var eb: [32]u8 = undefined;
    ck("error_body", eq(lan.errorBody("Not Found", eb[0..]), "Not Found\n"));
    var tiny: [4]u8 = undefined;
    const tb = lan.errorBody("Not Found", tiny[0..]);
    ck("error_body_bounded", tb.len <= tiny.len);

    var mem: [64]u8 = undefined;
    var w3 = http1.connMemory(mem[0..]);
    lan.resetW(&w3, -1, mem[0..]);
    ck("reset_w", w3.used == 0 and w3.sent == 0);

    if (g_fail != 0) { std.io.write("lan_http_pump_test FAIL\n"); std.os.exit(1); }
    std.io.write("lan_http_pump_test ok\n");
}
pub fn main() void { run(); }
```

- [ ] **Step 2: Run it to verify it fails**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t27b_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/lan_http_pump_test.zig
```
Expected: compile failure (missing pump API).

- [ ] **Step 3: Implement the pump API in `lan_http.zig`**

Implement the exact Produces block. `writeHead` uses the same header order and `utoa64` spelling as the apps; `pumpBuffered` mirrors the buffered branches: drain before headers, chunk `body` by `c.out.len`, drain before each `writeBody`, final drain. Never close.

- [ ] **Step 4: Run the pump test to verify it passes**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t27b_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/lan_http_pump_test.zig
sh "$OUT/build_target.sh" linux "$OUT/lan_http_pump_test"
"$OUT/lan_http_pump_test"
```
Expected: `lan_http_pump_test ok`.

- [ ] **Step 5: Migrate z98drop**

`resetW(c)` -> `lan_http.resetW(&c.w, c.fd, c.resp_buf[0..])`. `drain(c)` becomes a thin wrapper: `.done -> true`, `.would_block -> false`, `.failed -> closeConn(c); false` (switch needs `else`). In `pumpResponse`, keep the `RespKind.file` branch unchanged; replace the buffered/none tail with `switch (lan_http.pumpBuffered(&c.w, c.body_buf[0..c.resp_body_len], &c.resp_body_sent, &c.resp_headers_done))`: `.more -> return`, `.done`/`.failed`/`else -> closeConn(c)`. In `beginResponse`, replace the status/header/endHeaders block with `if (!lan_http.writeHead(...)) { closeConn(c); return; }` (keep `resetW`/`resetResponse`/kind/file-field handling and the final `pumpResponse`). `sendError` builds its body via `lan_http.errorBody(reason, body[0..])`.

- [ ] **Step 6: Migrate z98clip**

Same `resetW`/`drain` wrappers; `pumpResponse` becomes the shared switch; `beginResponse` replaces the head-write block with `writeHead`; `sendError` uses `errorBody`. Keep `send_len`/phase/resetResponse behavior.

- [ ] **Step 7: Verify pump bytes, helpers, and both tiers**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t27b_post && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/lan_http_pump_test.zig
sh "$OUT/build_target.sh" linux "$OUT/lan_http_pump_test" && "$OUT/lan_http_pump_test"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/lan_http_test.zig
sh "$OUT/build_target.sh" linux "$OUT/lan_http_test" && "$OUT/lan_http_test"
ZIG="$ZIG" sh examples/z98/z98drop/tests/tier_drop.sh
ZIG="$ZIG" sh examples/z98/z98clip/tests/tier_clip.sh
```
Expected: both native tests ok; both tiers report the same pass/fail/PENDING counts as Task 27 (41/0/3 and 39/0/4). Run sequentially.

- [ ] **Step 8: Commit**

```bash
git add examples/z98/common/lan_http.zig examples/z98/common/tests/lan_http_pump_test.zig examples/z98/z98drop/drop.zig examples/z98/z98clip/clip.zig
git commit -m "refactor(common): share LAN HTTP buffered pump"
```

### Task 28: CLI and INI common helpers

Operator-approved split (2026-12-13): Task 28 covers `common/cli.zig` + `common/ini.zig` and their migrations; Task 28B (expanded after this review) covers `common/app_boot.zig`. Only byte/behavior-identical helpers move; section dispatch, coercion, caps, path policy, usage text, exit codes, and CLI loops stay app-local.

**Files:**
- Create: `examples/z98/common/cli.zig`
- Create: `examples/z98/common/ini.zig`
- Create: `examples/z98/common/tests/cli_test.zig`
- Create: `examples/z98/common/tests/ini_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh` (wire both tests)
- Modify: `examples/z98/z9gb/main.zig` (`eq`, `argAt`; keep the 1e9 `parseU32`)
- Modify: `examples/z98/z9play/cli.zig` (`eq`, `argAt`; keep `parseU64`/usage)
- Modify: `examples/z98/z9torr/cli.zig` (`eq`, `argAt`, full-u32 `parseU32`)
- Modify: `examples/z98/z9git/cli.zig` (`eq`, full-u32 `parseU32`)
- Modify: `examples/z98/z9zstddecomp/main.zig` (`eq`)
- Modify: `examples/z98/z9edit/main.zig` (`strEq` -> `common_cli.eq`; keep its `i32 argAt`)
- Modify: `examples/z98/qrtool/main.zig` (`eq`)
- Modify: `examples/z98/z98res/main.zig`, `z98clip/clip.zig`, `z98drop/drop.zig`, `z98shot/main.zig`, `z98wall/cache.zig`, `z98time/main.zig` (INI line iterator + key/value splitter only)

**Interfaces:**
- Consumes: `std.str.trim/findChar/eql`, `std.os.argv` (test), `std_parse` (callers keep their own numeric coercion).
- Produces (exact):
  - `pub fn eq(a: []const u8, b: []const u8) bool` — length check then byte loop.
  - `pub fn argAt(argv: [*][*]u8, i: usize) []const u8` — NUL scan from `argv[i]`.
  - `pub fn parseU32(s: []const u8) ?u32` — empty/non-digit reject; accumulate u64; reject `> 4294967295`; cast.
  - `pub const KeyValue = struct { key: []const u8, value: []const u8 };`
  - `pub fn nextLine(body: []const u8, pos: *usize) ?[]const u8` — replicate the current scanners: process from `pos` to `\n` (final line included), advance `pos` past the newline (or past the end on the final line), trim, skip empty and whole-line `#`/`;`, return the trimmed line.
  - `pub fn splitKeyValue(line: []const u8) ?KeyValue` — first `=`, trim both sides; null if no `=`.
  - `pub fn sectionName(line: []const u8) ?[]const u8` — requires `line[0] == '['` and a `]`; returns the trimmed text between; null otherwise.

- [ ] **Step 1: Write the failing CLI test**

`examples/z98/common/tests/cli_test.zig`:

```zig
// cli_test.zig — native gate for the shared CLI primitives.
const std = @import("std");
const cli = @import("../cli.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn run() void {
    ck("eq_same", cli.eq("abc", "abc"));
    ck("eq_diff", !cli.eq("abc", "abd"));
    ck("eq_len", !cli.eq("abc", "ab"));
    ck("arg1", cli.eq(cli.argAt(std.os.argv, 1), "alpha"));
    ck("arg2", cli.eq(cli.argAt(std.os.argv, 2), "beta"));
    ck("u32_zero", cli.parseU32("0") == 0);
    ck("u32_max", cli.parseU32("4294967295") == 4294967295);
    ck("u32_over", cli.parseU32("4294967296") == null);
    ck("u32_plus", cli.parseU32("+1") == null);
    ck("u32_space", cli.parseU32(" 1") == null);
    ck("u32_empty", cli.parseU32("") == null);
    if (g_fail != 0) { std.io.write("cli_test FAIL\n"); std.os.exit(1); }
    std.io.write("cli_test ok\n");
}
pub fn main() void { run(); }
```

- [ ] **Step 2: Write the failing INI test**

`examples/z98/common/tests/ini_test.zig`:

```zig
// ini_test.zig — native gate for the shared INI line/key helpers.
const std = @import("std");
const ini = @import("../ini.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }
fn nextIs(body: []const u8, pos: *usize, want: []const u8) bool {
    if (ini.nextLine(body, pos)) |l| return eq(l, want);
    return false;
}
fn run() void {
    const body = " \r\n# c\n[time]\r\n k = v \n;x\nlast=1";
    var pos: usize = 0;
    ck("line_section", nextIs(body, &pos, "[time]"));
    ck("line_kv", nextIs(body, &pos, "k = v"));
    ck("line_last", nextIs(body, &pos, "last=1"));
    ck("line_end", ini.nextLine(body, &pos) == null);

    if (ini.splitKeyValue(" k = v ")) |kv| {
        ck("kv_key", eq(kv.key, "k"));
        ck("kv_val", eq(kv.value, "v"));
    } else { ck("kv_key", false); ck("kv_val", false); }
    if (ini.splitKeyValue("=v")) |kv| { ck("kv_empty_key", eq(kv.key, "")); ck("kv_empty_val", eq(kv.value, "v")); }
    else { ck("kv_empty_key", false); ck("kv_empty_val", false); }
    if (ini.splitKeyValue("k=")) |kv| { ck("kv_blank_val", eq(kv.value, "")); }
    else { ck("kv_blank_val", false); }
    ck("kv_none", ini.splitKeyValue("noeq") == null);

    if (ini.sectionName("[time]")) |s| { ck("section_name", eq(s, "time")); } else { ck("section_name", false); }
    ck("section_missing", ini.sectionName("[time") == null);
    ck("section_plain", ini.sectionName("time]") == null);

    if (g_fail != 0) { std.io.write("ini_test FAIL\n"); std.os.exit(1); }
    std.io.write("ini_test ok\n");
}
pub fn main() void { run(); }
```

- [ ] **Step 3: Run both tests to verify they fail**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t28_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/cli_test.zig
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/ini_test.zig
```
Expected: compile failures (both modules missing).

- [ ] **Step 4: Implement `common/cli.zig` and `common/ini.zig`**

Implement the exact Produces block. `nextLine` must keep the scanners' `while pos <= body.len` behavior: the final line is processed, then null; CRLF is handled by `trim`; comment/blank lines are skipped inside `nextLine`.

- [ ] **Step 5: Run both tests to verify they pass**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t28_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/cli_test.zig
sh "$OUT/build_target.sh" linux "$OUT/cli_test"
"$OUT/cli_test" alpha beta
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/ini_test.zig
sh "$OUT/build_target.sh" linux "$OUT/ini_test"
"$OUT/ini_test"
```
Expected: `cli_test ok` and `ini_test ok`.

- [ ] **Step 6: Migrate the CLI helpers**

In each listed app add `const common_cli = @import("../common/cli.zig");` (use an alias that cannot collide with an existing local `cli` import). Delete only the local helpers being replaced and update their call sites:
- `z9gb`: `eq`, `argAt`; keep local `parseU32` (1e9 cap).
- `z9play/cli.zig`: `eq`, `argAt`; keep `parseU64`/usage.
- `z9torr/cli.zig`: `eq`, `argAt`, `parseU32`.
- `z9git/cli.zig`: `eq`, `parseU32`.
- `z9zstddecomp`: `eq`.
- `z9edit`: rename `strEq` call sites to `common_cli.eq`; keep `argAt`.
- `qrtool`: `eq`; keep usage/exit codes.

- [ ] **Step 7: Migrate the INI scanners**

For `z98res` (`parseTimeBody`, `parseResidentBody`), `z98clip` (`loadConfig`), `z98drop` (`loadConfig`), `z98shot` (`parseConfig`), `z98wall` (`parseConfig`), `z98time` (`parseConfig`): replace the manual line loop with `nextLine`, and the first-`=` split with `splitKeyValue`; use `sectionName` only where the current code already has section logic. Keep every section name check, bool coercion, numeric clamp, duplicate/empty-value policy, relative-path policy, and `lan_ip` validation exactly as-is. `z98wall` remains sectionless (its section-looking lines yield no `=` and are ignored); remove only its redundant trailing-`\r` strip.

- [ ] **Step 8: Wire the tests into `tier_common.sh`**

Add `cli_test` and `ini_test` build/run blocks following the existing test pattern; run `cli_test` with the two args `alpha beta`. Update its header comment list. Do not change any other check.

- [ ] **Step 9: Verify helpers and affected gates**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # expect 8/0
ZIG="$ZIG" sh examples/z98/z9play/tests/tier_cli.sh
ZIG="$ZIG" sh examples/z98/z9torr/tests/tier1_cli.sh
ZIG="$ZIG" sh examples/z98/z9git/tests/tier_git.sh
ZIG="$ZIG" sh examples/z98/z9zstddecomp/tests/tier_zstddecomp.sh
ZIG="$ZIG" sh examples/z98/qrtool/tests/tier_qr.sh
ZIG="$ZIG" sh examples/z98/z9edit/tests/tier_edit.sh
ZIG="$ZIG" sh examples/z98/z98res/tests/tier_res.sh
ZIG="$ZIG" sh examples/z98/z98res/tests/tier_res_launch.sh
ZIG="$ZIG" sh examples/z98/z98clip/tests/tier_clip.sh
ZIG="$ZIG" sh examples/z98/z98drop/tests/tier_drop.sh
ZIG="$ZIG" sh examples/z98/z98shot/tests/tier_shot.sh
ZIG="$ZIG" sh examples/z98/z98time/tests/tier_time.sh
```
Expected: tier_common `8 passed, 0 failed`; every other listed tier reports 0 failures and its pre-existing PENDING count unchanged. Run sequentially; record counts.

- [ ] **Step 10: Commit**

```bash
git add examples/z98/common/cli.zig examples/z98/common/ini.zig examples/z98/common/tests/cli_test.zig examples/z98/common/tests/ini_test.zig examples/z98/common/tests/tier_common.sh examples/z98/z9gb/main.zig examples/z98/z9play/cli.zig examples/z98/z9torr/cli.zig examples/z98/z9git/cli.zig examples/z98/z9zstddecomp/main.zig examples/z98/z9edit/main.zig examples/z98/qrtool/main.zig examples/z98/z98res/main.zig examples/z98/z98clip/clip.zig examples/z98/z98drop/drop.zig examples/z98/z98shot/main.zig examples/z98/z98wall/cache.zig examples/z98/z98time/main.zig
git commit -m "refactor(common): share CLI and INI helpers"
```

### Task 28B: app boot/path/crash common helpers

Operator-approved split (2026-12-13). Only behavior-identical helpers move. Windows-only backslash joins, writable-dir/base policy, shot/time/irc crash-path policy, and all app-specific joins stay local. `eq`/`copyTo` are shared (eq lives in `common/cli.zig`).

**Files:**
- Create: `examples/z98/common/app_boot.zig`
- Create: `examples/z98/common/tests/app_boot_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh` (wire app_boot_test)
- Modify: `examples/z98/z98arch/main.zig`, `z98sky/main.zig`, `z98up/main.zig`, `z98res/main.zig`, `z98irc/main.zig`, `z98shot/main.zig`, `z98clip/main.zig`, `z98clip/clip.zig`, `z98drop/main.zig`, `z98drop/drop.zig`, `z98wall/cache.zig`, `z98time/main.zig`

**Interfaces:**
- Consumes: `std.debug.TrapContext/backtraceLimited/writeCoreDump/setTrapHandler`, `std.buf.Buf/init/slice`, `std.arena.Arena/init`, `std_file.writeAll`, `std_os.modulePath`, `common/cred.zig` (`hasSecrets`, `redactCrashState`), `common/cli.zig` (`eq`).
- Produces (exact):
  - `pub const CRASH_BUF: usize = 4096;` `pub const MAX_FRAMES: usize = 32;`
  - `pub fn copyTo(dst: []u8, src: []const u8) usize`
  - `pub fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8` — platform separator (`'\\'` on Windows, `'/'` otherwise), add only when `dir` is non-empty and does not already end in a separator; null when the needed length exceeds `out.len`.
  - `pub fn dirOf(path: []const u8) []const u8` — text before the last `/` or `\`; empty slice when none; no root special case.
  - `pub fn moduleBase(out: []u8, scratch: []u8) []const u8` — `os.modulePath(scratch)` then `copyTo(out, dirOf(mp))`; on null write `'.'` and return `out[0..1]`. Do not turn an empty `dirOf` into `"."`.
  - `pub fn setCrashPaths(base: []const u8, dmp_buf: []u8, dmp_len: *usize, log_buf: []u8, log_len: *usize) void` — join `"crash.dmp"`/`"crash.log"` into the destination buffers; assign a length only when the join succeeds (failure leaves the prior length).
  - `pub fn crashHandler(ctx: *std.debug.TrapContext, crash_buf: []u8, dmp_path: []const u8, log_path: []const u8) void` — if `!cred.hasSecrets()` write the core dump (errors swallowed); `arena.init(crash_buf)`, `buf.init`, `backtraceLimited(..., MAX_FRAMES)`, `redactCrashState`, `file_mod.writeAll(log_path, text)` (all errors swallowed).

- [ ] **Step 1: Write the failing app_boot test**

`examples/z98/common/tests/app_boot_test.zig`:

```zig
// app_boot_test.zig — native gate for the shared boot/path helpers.
const std = @import("std");
const boot = @import("../app_boot.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }
fn endsWith(a: []const u8, suffix: []const u8) bool {
    if (suffix.len > a.len) return false;
    return eq(a[a.len - suffix.len ..], suffix);
}
fn run() void {
    var dst: [4]u8 = undefined;
    ck("copy_clamp", boot.copyTo(dst[0..], "abcdef") == 4 and eq(dst[0..], "abcd"));
    ck("copy_short", boot.copyTo(dst[0..], "ab") == 2 and eq(dst[0..2], "ab"));

    var p: [32]u8 = undefined;
    const joined = boot.joinPath("dir", "name", p[0..]) orelse "";
    if (@isWindows()) { ck("join_win", eq(joined, "dir\\name")); } else { ck("join_posix", eq(joined, "dir/name")); }
    const trailing = boot.joinPath("dir/", "name", p[0..]) orelse "";
    if (@isWindows()) { ck("join_trail_win", eq(trailing, "dir/name")); } else { ck("join_trail_posix", eq(trailing, "dir/name")); }
    ck("join_empty_dir", boot.joinPath("", "name", p[0..]) != null and eq(boot.joinPath("", "name", p[0..]).?, "name"));
    ck("join_overflow", boot.joinPath("longer-dir", "name", p[0..4]) == null);

    ck("dir_none", eq(boot.dirOf("abc"), ""));
    ck("dir_slash", eq(boot.dirOf("/a/b"), "/a"));
    ck("dir_trail", eq(boot.dirOf("a/"), "a"));

    var base: [32]u8 = undefined;
    var scratch: [512]u8 = undefined;
    const mb = boot.moduleBase(base[0..], scratch[0..]);
    if (!@isWindows()) { ck("module_base_posix", eq(mb, ".")); } else { ck("module_base_win", mb.len > 0); }

    var dmp: [32]u8 = undefined; var logb: [32]u8 = undefined;
    var dmp_len: usize = 0; var log_len: usize = 0;
    boot.setCrashPaths(".", dmp[0..], &dmp_len, logb[0..], &log_len);
    ck("crash_dmp", dmp_len > 0);
    ck("crash_log", log_len > 0);
    if (@isWindows()) { ck("crash_dmp_suffix", endsWith(dmp[0..dmp_len], "crash.dmp")); ck("crash_log_suffix", endsWith(logb[0..log_len], "crash.log")); }
    else { ck("crash_dmp_suffix", endsWith(dmp[0..dmp_len], "crash.dmp")); ck("crash_log_suffix", endsWith(logb[0..log_len], "crash.log")); }
    var dmp2: [4]u8 = undefined; var log2: [4]u8 = undefined;
    var dl2: usize = 7; var ll2: usize = 9;
    boot.setCrashPaths("./a-long-directory", dmp2[0..], &dl2, log2[0..], &ll2);
    ck("crash_overflow_keep", dl2 == 7 and ll2 == 9);

    if (g_fail != 0) { std.io.write("app_boot_test FAIL\n"); std.os.exit(1); }
    std.io.write("app_boot_test ok\n");
}
pub fn main() void { run(); }
```

- [ ] **Step 2: Run it to verify it fails**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t28b_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/app_boot_test.zig
```
Expected: compile failure (`app_boot.zig` missing).

- [ ] **Step 3: Implement `examples/z98/common/app_boot.zig`**

Implement the exact Produces block. `crashHandler` uses `@import("cred.zig")` and the std_debug/std_buf/std_arena/std_file APIs; no header includes.

- [ ] **Step 4: Run the test to verify it passes**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t28b_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/app_boot_test.zig
sh "$OUT/build_target.sh" linux "$OUT/app_boot_test"
"$OUT/app_boot_test"
```
Expected: `app_boot_test ok`.

- [ ] **Step 5: Migrate arch/sky/up**

Add `common_boot`/`common_cli` imports. Delete local `eq`, `copyTo`, platform `joinPath`, `dirOf`, `setCrashPaths`, `crashHandler`. `setBase` discovery becomes `g_base_len = common_boot.moduleBase(g_base_buf[0..], tmp[0..]).len;` then keep each app's own joins and QR-base logic. `setCrashPaths` becomes `common_boot.setCrashPaths(g_base_buf[0..g_base_len], g_crash_dmp[0..], &g_crash_dmp_len, g_crash_log[0..], &g_crash_log_len)`. Keep a one-line local `crashHandler(ctx)` trampoline that calls `common_boot.crashHandler(ctx, g_crash_buf[0..], g_crash_dmp[0..g_crash_dmp_len], g_crash_log[0..g_crash_log_len])` so `setTrapHandler` still takes `fn(*TrapContext) void`. Replace `eq` calls with `common_cli.eq`.

- [ ] **Step 6: Migrate res and irc**

- `z98res`: delete `eq`, `copyTo`, `setCrashPaths`, `crashHandler`; keep the Windows-only `joinPath` and its base/writable policy. Use `common_cli.eq`, `common_boot.copyTo`, `common_boot.setCrashPaths(baseSlice(), ...)`, and a `crashHandler` trampoline. Preserve `startApp` install order.
- `z98irc`: delete `eq`, `copyInto`; keep its relative-literal `setCrashPaths`. Use `common_cli.eq`, `common_boot.copyTo`; replace its handler body with a trampoline to `common_boot.crashHandler` (its 256-byte path buffers and 4096 scratch are passed through; shared MAX_FRAMES is 32, matching the current literal).
- Keep `cred.installCrashRedaction()` install calls unchanged.

- [ ] **Step 7: Migrate shot/wall/time/clip/drop**

- `z98shot`: delete local `eq` and platform `join`; use `common_cli.eq`/`common_boot.joinPath`. Keep its own `setCrashPaths` (literal fallback) and its no-redaction crash handler.
- `z98wall/cache.zig`: keep `pub fn join` as a wrapper that calls `common_boot.joinPath`; do not change its public API or callers.
- `z98time`: delete local `join` and use `common_boot.joinPath`; keep `resolveExeDir`, its writable policy, and its literal-path crash handler.
- `z98clip/main.zig`, `z98clip/clip.zig`, `z98drop/main.zig`, `z98drop/drop.zig`: delete all four local `copyTo`s and use `common_boot.copyTo`; keep the Windows-only backslash `joinPath` and writable-base policy local. Replace local `eq` with `common_cli.eq` where present.

- [ ] **Step 8: Wire app_boot_test into `tier_common.sh`**

Add an `app_boot_test` build/run block following the existing pattern and update the header list; summary becomes 9/0.

- [ ] **Step 9: Verify helpers and affected gates**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # expect 9/0
ZIG="$ZIG" sh examples/z98/z98arch/tests/tier_arch.sh
ZIG="$ZIG" sh examples/z98/z98sky/tests/tier_sky.sh
ZIG="$ZIG" sh examples/z98/z98up/tests/tier_up.sh
ZIG="$ZIG" sh examples/z98/z98res/tests/tier_res.sh
ZIG="$ZIG" sh examples/z98/z98res/tests/tier_res_launch.sh
ZIG="$ZIG" sh examples/z98/z98irc/tests/tier_irc.sh
ZIG="$ZIG" sh examples/z98/z98shot/tests/tier_shot.sh
ZIG="$ZIG" sh examples/z98/z98clip/tests/tier_clip.sh
ZIG="$ZIG" sh examples/z98/z98drop/tests/tier_drop.sh
ZIG="$ZIG" sh examples/z98/z98time/tests/tier_time.sh
```
Expected: tier_common `9 passed, 0 failed`; every listed tier 0 failures with its pre-existing PENDING count unchanged (retry a Wine close flake once and record it). Run sequentially.

- [ ] **Step 10: Commit**

```bash
git add examples/z98/common/app_boot.zig examples/z98/common/tests/app_boot_test.zig examples/z98/common/tests/tier_common.sh examples/z98/z98arch/main.zig examples/z98/z98sky/main.zig examples/z98/z98up/main.zig examples/z98/z98res/main.zig examples/z98/z98irc/main.zig examples/z98/z98shot/main.zig examples/z98/z98clip/main.zig examples/z98/z98clip/clip.zig examples/z98/z98drop/main.zig examples/z98/z98drop/drop.zig examples/z98/z98wall/cache.zig examples/z98/z98time/main.zig
git commit -m "refactor(common): share app boot and crash helpers"
```

### Task 29A: image load + selection common core (view/wall)

Operator-approved split (2026-12-13): Task 29 is three slices. 29A shares only the identical view/wall decode matrix and pure selection arithmetic; `chooseJpeg`/`choosePng` policy, caps, logs, failure text, sky/print, and all constants stay local.

**Files:**
- Create: `examples/z98/common/image_load.zig`
- Create: `examples/z98/common/image_select.zig`
- Create: `examples/z98/common/tests/image_common_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh` (wire image_common_test)
- Modify: `examples/z98/z98view/main.zig` (decode dispatch, dims, scaledDims/compose/jpegMaxPixelsOk)
- Modify: `examples/z98/z98wall/main.zig`, `z98wall/wall.zig` (same)

**Interfaces:**
- Consumes: `std_image.sniff/SniffFormat/Image/Dim`, `std_png{pngDimensions,decode,decodeScaled}`, `std_jpeg{jpegDimensions,decode,decodeScaled,JpegScale}`, `std_gif.decode`, `std_bmp.read`, `std_tga.decode`, `std_pnm.decode`.
- Produces:
  - `image_load.zig`: `pub const DecodeStatus = enum { ok, too_large, oom, unsupported, corrupt };` `pub fn decodeAll(src: []const u8, arena: *arena.Arena, scratch: *arena.Arena, max_px: i32, out: *std_image.Image) DecodeStatus` (six-format switch; maps `TooLarge/OutOfMemory/Unsupported/else`); `pub fn dims(src: []const u8, out: *std_image.Dim) DecodeStatus` (PNG/JPEG dimensions; others unsupported/corrupt).
  - `image_select.zig`: `pub fn scaledDims(src_w: i32, src_h: i32, denom: i32) std_image.Dim` (ceil division); `pub fn composeScratchBytes(src_w: i32, src_h: i32, dw: i32, dh: i32, fit_mode: bool) i64` (the exact view FIT/wall FILL branches); `pub fn jpegMaxPixelsOk(src_w: i32, src_h: i32, denom: i32, max_px: i32) bool`.
- Pinned math: `scaledDims = ((src+denom-1)/denom)` per axis. `composeScratchBytes`: `lhs=src_w*dh`, `rhs=src_h*dw`; FIT: if lhs>rhs `{nw=dw, nh=src_h*dw/src_w}` else `{nh=dh, nw=src_w*dh/src_h}`, clamp min 1; FILL: if lhs>rhs `{nh=dh, nw=src_w*dh/src_h}` else `{nw=dw, nh=src_h*dw/src_w}`, clamp to at least dw/dh; if `nw==src_w and nh==src_h` return 0 else `nw*src_h*4`. `jpegMaxPixelsOk` compares `scaledDims` product to `max_px`.

- [ ] **Step 1: Write the failing image test**

`examples/z98/common/tests/image_common_test.zig`:

```zig
// image_common_test.zig — native gate for shared image load/select helpers.
const std = @import("std");
const load = @import("../image_load.zig");
const sel = @import("../image_select.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn run() void {
    ck("scale_even", sel.scaledDims(100, 50, 2).w == 50 and sel.scaledDims(100, 50, 2).h == 25);
    ck("scale_ceil", sel.scaledDims(101, 51, 2).w == 51 and sel.scaledDims(101, 51, 2).h == 26);
    ck("jpeg_ok", sel.jpegMaxPixelsOk(3000, 2000, 2, 2000000));
    ck("jpeg_no", !sel.jpegMaxPixelsOk(4000, 3000, 2, 2000000));
    ck("jpeg_over", !sel.jpegMaxPixelsOk(4000, 3000, 1, 2000000));
    ck("compose_fill", sel.composeScratchBytes(4000, 3000, 800, 600, false) == 9600000);
    ck("compose_fit", sel.composeScratchBytes(4000, 3000, 800, 600, true) == 9600000);
    ck("compose_fill2", sel.composeScratchBytes(4000, 2000, 800, 800, false) == 12800000);
    ck("compose_fit2", sel.composeScratchBytes(4000, 2000, 800, 800, true) == 6400000);
    ck("compose_copy", sel.composeScratchBytes(10, 10, 10, 10, false) == 0);

    const p5 = [_]u8{ 'P','5','\n','1',' ','1','\n','2','5','5','\n', 0 };
    var a_buf: [65536]u8 = undefined;
    var s_buf: [65536]u8 = undefined;
    var a = std.arena.init(a_buf[0..]);
    var s = std.arena.init(s_buf[0..]);
    var img: std.image.Image = undefined;
    ck("decode_pnm", load.decodeAll(p5[0..], &a, &s, 1000000, &img) == load.DecodeStatus.ok and img.w == 1 and img.h == 1);
    const bad = [_]u8{ 'N','O','P','E' };
    ck("decode_unknown", load.decodeAll(bad[0..], &a, &s, 1000000, &img) == load.DecodeStatus.corrupt);
    if (g_fail != 0) { std.io.write("image_common_test FAIL\n"); std.os.exit(1); }
    std.io.write("image_common_test ok\n");
}
pub fn main() void { run(); }
```

- [ ] **Step 2: Run it to verify it fails**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t29a_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/image_common_test.zig
```
Expected: compile failure (modules missing).

- [ ] **Step 3: Implement both modules**

Implement the exact Interfaces block. `decodeAll` reproduces the view/wall six-format call matrix and status mapping; `dims` wraps PNG/JPEG dimension calls. `image_select` reproduces the pinned arithmetic exactly and allocates nothing.

- [ ] **Step 4: Run the test to verify it passes**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t29a_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/image_common_test.zig
sh "$OUT/build_target.sh" linux "$OUT/image_common_test"
"$OUT/image_common_test"
```
Expected: `image_common_test ok`.

- [ ] **Step 5: Migrate z98view**

Replace the local `decode` six-format body with `load.decodeAll` + the existing `failImage` mapping; remove its unused `fmt` parameter at call sites. Replace `std_jpeg.jpegDimensions`/`std_png.pngDimensions` calls with `load.dims` + the existing `failDim` mapping. Delete local `scaledDims`/`composeScratchBytes`/`jpegMaxPixelsOk` and call `sel.*`. Keep `targetDims`, `chooseJpeg`, `choosePng`, `jpegCandidateValid`, all caps/constants, messages, logs, and `fitCrop` calls unchanged.

- [ ] **Step 6: Migrate z98wall**

`main.decode` calls `load.decodeAll` and maps `DecodeStatus` to the existing `DEC_*`/`classify` results. `decodeForScreen` dims use `load.dims`. In `wall.zig`, delete `scaledDims`/`composeScratchBytes`/`jpegMaxPixelsOk` bodies and call `sel.*`; keep `chooseJpegScale`/`choosePngScale`/`jpegCandidateValid` and the FILL-only compose-gate policy in `wall.zig` so `compose_test.zig` keeps calling them by name. Keep all wall constants in `main.zig` (tier_ingest greps the exact literals) and keep the `tls_http` token.

- [ ] **Step 7: Wire and verify**

Add `image_common_test` to `tier_common.sh`; expected summary 10/0.

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # 10/0
ZIG="$ZIG" sh examples/z98/z98view/tests/tier_view.sh
ZIG="$ZIG" sh examples/z98/z98wall/tests/tier_wall.sh
ZIG="$ZIG" sh examples/z98/z98res/tests/tier_ingest.sh
```
Expected: 0 failures; view/wall log/geometry/budget/compose checks unchanged; tier_ingest source greps unchanged. Run sequentially.

- [ ] **Step 8: Commit**

```bash
git add examples/z98/common/image_load.zig examples/z98/common/image_select.zig examples/z98/common/tests/image_common_test.zig examples/z98/common/tests/tier_common.sh examples/z98/z98view/main.zig examples/z98/z98wall/main.zig examples/z98/z98wall/wall.zig
git commit -m "refactor(common): share image load and selection"
```

### Task 29B: fixed-buffer file read helper

**Files:**
- Create: `examples/z98/common/file_read.zig`
- Create: `examples/z98/common/tests/file_read_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh` (wire file_read_test)
- Modify: `examples/z98/z98print/main.zig` (`readWhole`, `readSourceExact`)
- Modify: `examples/z98/z98print/ipp_client.zig` (`readWhole`)

**Interfaces:**
- Produces: `pub fn readWhole(path: []const u8, dst: []u8) usize` — open/read loop, truncate at `dst.len`, close, 0 on open failure. `pub fn readExact(path: []const u8, dst: []u8, len: *usize) u8` — 0 exact, 1 open/read failure, 2 file exceeds `dst` by one extra byte; writes the bytes read into `len` (exact body from print main).

- [ ] **Step 1: Write the failing test**

`common/tests/file_read_test.zig`: use `std_file.writeAll` to create `/tmp/file_read_a.txt` = "abcde", then assert `readWhole` with a 4-byte dst returns 4/"abcd"; `readExact` exact (3-byte file, 8-byte dst) returns 0 with len 3; oversized (5-byte file, 4-byte dst) returns 2 with len 4; missing returns 1. Print `file_read_test ok`/FAIL.

- [ ] **Step 2: Run it to verify it fails** (module missing).

- [ ] **Step 3: Implement `file_read.zig`** with the exact interfaces/bodies.

- [ ] **Step 4: Run it to verify it passes.**

- [ ] **Step 5: Migrate z98print**

`main.readWhole`/`readSourceExact` become calls to `file_read.*` (keep all call-site status handling); delete the local bodies. In `ipp_client.zig`, `readWhole` becomes a call; delete the duplicate. Keep `DOC_MAX`, reject text, and all print policy unchanged.

- [ ] **Step 6: Wire and verify**

Add `file_read_test` to `tier_common.sh`; expected summary 11/0. Run:
```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # 11/0
ZIG="$ZIG" sh examples/z98/z98print/tests/tier_print.sh
```
Expected 0 failures; print dispatch/`doc_bytes`/truncated-PNG/trailing-bytes checks unchanged.

- [ ] **Step 7: Commit**

```bash
git add examples/z98/common/file_read.zig examples/z98/common/tests/file_read_test.zig examples/z98/common/tests/tier_common.sh examples/z98/z98print/main.zig examples/z98/z98print/ipp_client.zig
git commit -m "refactor(common): share fixed-buffer file reader"
```

### Task 29C: TransportFactory canonical aliases

Operator-approved split (2026-12-13). Share the canonical `std_http.TransportFactory`; map non-OOM open errors to `ConnectFailed` exactly as the app adapters do. z98print's private plain/TLS transport, gem/irc raw TLS, and z9git's own factory stay local.

**Files:**
- Modify: `examples/z98/common/tls_http.zig` (alias canonical; `openReal` returns `http.HttpError`)
- Modify: `examples/z98/common/mock_http.zig` (canonical factory; adapter error map)
- Modify: `examples/z98/z98arch/main.zig`, `z98sky/main.zig`, `z98up/main.zig`, `z98wall/main.zig` (delete `openRealAdapter`/`openTlsAdapter`; use `rf.factory`)
- Modify: `examples/z98/z98wall/fetch.zig` (`OpenError = http.HttpError`; update catches)
- Test: `examples/z98/common/tests/tls_http_test.zig`, arch/sky/up/fetch/ingest tests/tiers

**Interfaces:**
- `pub const TransportFactory = http.TransportFactory;` in both common modules; `openReal(state,url) http.HttpError!http.HttpTransport` and `mock_http.openAdapter(...) http.HttpError!http.HttpTransport`, each mapping `OutOfMemory -> OutOfMemory`, every other error -> `ConnectFailed`.
- No change to `TransportFactory` field layout, `HttpTransport` callbacks, or transmission bytes.

- [ ] **Step 1: Add/extend the type check** in `tls_http_test.zig`: assert `@sizeOf(mock_http.TransportFactory) == @sizeOf(http.TransportFactory)` and that `mock_http.factory(...).open_fn` returns the canonical type (compile-time assignment).
- [ ] **Step 2: Verify RED** (the canonical assignment fails before the alias).
- [ ] **Step 3: Implement the aliases/error maps; delete the four app adapters** and construct `rf.factory` directly. In `fetch.zig`, set `OpenError = http.HttpError` and replace `error.Transport` catches with `error.ConnectFailed`; keep `tls_http` text in `z98wall/main.zig` (tier_ingest greps it).
- [ ] **Step 4: Verify GREEN**
```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh          # 11/0
ZIG="$ZIG" sh examples/z98/z98arch/tests/tier_arch.sh
ZIG="$ZIG" sh examples/z98/z98sky/tests/tier_sky.sh
ZIG="$ZIG" sh examples/z98/z98up/tests/tier_up.sh
ZIG="$ZIG" sh examples/z98/z98wall/tests/tier_wall.sh
ZIG="$ZIG" sh examples/z98/z98wall/tests/tier_wall_fetch.sh
ZIG="$ZIG" sh examples/z98/z98res/tests/tier_ingest.sh
```
Expected: 0 failures; no adapter remains; behavior/bytes unchanged.
- [ ] **Step 5: Commit**
```bash
git add examples/z98/common/tls_http.zig examples/z98/common/mock_http.zig examples/z98/common/tests/tls_http_test.zig examples/z98/z98arch/main.zig examples/z98/z98sky/main.zig examples/z98/z98up/main.zig examples/z98/z98wall/main.zig examples/z98/z98wall/fetch.zig
git commit -m "refactor(common): alias canonical transport factory"
```

### Task 30A: TOFU pin store helper

Operator rulings 2026-12-14: Task 30 proceeds with seam removal if low risk; do not rotate the seed yet; wire new tests only (no tier-harness refactor). Split Task 30 into 30A-30D. Gates run against `/tmp/p5post_v178/zig1_5_clean`; after any `sf/src/std*.zig` edit, sync the edited std files into `/tmp/p5post_v178/lib/` before gating (compiler binary unchanged). All build/Wine/Xvfb runs are sequential.

**Files:**
- Create: `examples/z98/common/tofu_pins.zig`
- Create: `examples/z98/common/tests/tofu_pins_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh` (wire tofu_pins_test)
- Modify: `examples/z98/z98gem/main.zig`, `examples/z98/z98print/main.zig`
- Delete: `examples/z98/z98gem/known.zig`, `examples/z98/z98print/known.zig`

**Interfaces:**
- Consumes: `std.str.eql`, `std.io.fileOpen/fileRead/fileWrite/fileClose`, `std_parse.parseUint/parseInt64/itoa64/utoa`.
- Produces (exact public API; existing bodies move verbatim except caller-supplied banner and added `shaEquals`):
  - `pub const HOST_MAX: usize = 256;`, `pub const MAX_HOSTS: usize = 64;`
  - `pub const KnownHost = struct { host: [HOST_MAX]u8, port: u16, sha256: [32]u8, first_seen: i64, not_after: i64 };`
  - `pub const Store = struct { entries: [MAX_HOSTS]KnownHost, count: usize };`
  - `pub fn init(store: *Store) void`
  - `pub fn hostSlice(entry: *const KnownHost) []const u8`
  - `pub fn find(store: *const Store, host: []const u8, port: u16) ?usize`
  - `pub fn shaEquals(entry: *const KnownHost, sha256: []const u8) bool` (false when `sha256.len < 32`, else byte-compare 32)
  - `pub fn add(store: *Store, host: []const u8, port: u16, sha256: []const u8, first_seen: i64, not_after: i64) bool`
  - `pub fn load(store: *Store, path: []const u8) void`
  - `pub fn save(store: *const Store, path: []const u8, banner: []const u8) bool`
- Banner is caller-supplied verbatim and must preserve exact existing bytes: gem `"# z98gem known_hosts v1\n"`, print `"# z98print known_hosts v1\n"`. Parser/store/saver bodies are otherwise byte-identical to gem `known.zig` (including 16 KiB buffers, five-field line requirement, 64-entry cap, uppercase hex acceptance, silent malformed-line ignore).
- Policy stays app-local: gem always modal first/expired/CHANGED; print CLI auto-pins/auto-renews while UI is modal; print sets/re-verifies expected pins.

- [ ] **Step 1: Write the failing test**

`examples/z98/common/tests/tofu_pins_test.zig`: import `../tofu_pins.zig`, `std_file.zig`, `std_arena.zig`. Use `/tmp/tofu_pins_test_a.ini` and `/tmp/tofu_pins_test_b.ini`, removing them before/after. Assert:
- `init` count 0; `add("pq.test",1965,sha[0..],1800000000,1900000000)` true where `sha[i]=i`; `find` returns index 0; `hostSlice` = `"pq.test"`; `shaEquals(...,sha[0..])` true, `shaEquals(...,sha[0..31])` false, wrong byte false.
- `add` rejects empty host and 256-byte host; adding 64 entries succeeds and the 65th fails.
- `save` with banner `"# test known_hosts v1\n"` returns true; read raw file equals exactly:
  `"# test known_hosts v1\nhost=pq.test port=1965 sha256=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f first_seen=1800000000 not_after=1900000000\n"`.
- load into a fresh store from that file yields count 1, find 0, port 1965, `shaEquals`, and both timestamps; loading a malformed-line file (`host=x port=0 ...`) yields count 0.
- output `tofu_pins_test ok\n` (or FAIL + exit 1); `ck` prints `<name> 1/0` lines.

- [ ] **Step 2: Verify RED**

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
OUT=/tmp/t30a_test && rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/common/tests/tofu_pins_test.zig
```
Expected: compile failure (module missing).

- [ ] **Step 3: Implement `common/tofu_pins.zig`**

Copy the shared store/parser/saver bodies verbatim from gem `known.zig`, add `shaEquals` for print, and thread `banner` into `save`. Do not change storage semantics or add short-SHA guards to `add`.

- [ ] **Step 4: Verify the new test passes**

Build/link with the emitted `build_target.sh linux`, run, expect `tofu_pins_test ok`.

- [ ] **Step 5: Migrate z98gem and z98print; delete app-local known.zig**

Change imports to `const known = @import("../common/tofu_pins.zig");`; pass the exact banner at each `known.save` call. In print `prepareTofu` and `classifyTofuUi`, replace the inline 32-byte SHA comparisons with `known.shaEquals(k, sha[0..])`. Delete both app-local `known.zig` files. Keep all TOFU decision code and messages unchanged.

- [ ] **Step 6: Wire and verify**

Add `tofu_pins_test` to `tier_common.sh` (header comment + build/run block); summary becomes `12 passed, 0 failed`.

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # 12/0
ZIG="$ZIG" sh examples/z98/z98gem/tests/tier_gem.sh
ZIG="$ZIG" sh examples/z98/z98print/tests/tier_print.sh
```
Expected: 0 failures; gem/print `known_hosts.ini` fixtures byte-identical and every TOFU check unchanged. Run sequentially (Wine/Xvfb one at a time). Retry a documented Wine close flake once.

- [ ] **Step 7: Commit**

```bash
git add examples/z98/common/tofu_pins.zig examples/z98/common/tests/tofu_pins_test.zig examples/z98/common/tests/tier_common.sh examples/z98/z98gem/main.zig examples/z98/z98print/main.zig examples/z98/z98gem/known.zig examples/z98/z98print/known.zig
git commit -m "refactor(common): share TOFU pin store"
```

### Task 30B: shared raw TLS connector

**Files:**
- Create: `examples/z98/common/tls_conn.zig`
- Create: `examples/z98/common/tests/tls_conn_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh` (wire tls_conn_test)
- Modify: `examples/z98/z98gem/main.zig`, `examples/z98/z98irc/main.zig`

**Interfaces:**
- Consumes: `std_net`, `std_tls`, `std_tls_io`, `std_rand`, `std_time`.
- Produces:
  - `pub const CONNECT_TIMEOUT_MS: u32 = 15000;`
  - `pub const IO_TIMEOUT_MS: u32 = 15000;`
  - `pub const Conn = struct { io: tls_io.TlsIo, connected: bool };`
  - `pub fn deriveSeed(now_unix: i64, high_res: u64, sock: net.Socket) u64` = `@intCast(u64, now_unix) ^ high_res ^ @intCast(u64, sock)`.
  - `pub fn waitIo(io: *tls_io.TlsIo, timeout_ms: u32) bool` (exact existing select loop: pending ? writefds : readfds; `net.select(fd+1,...,timeout_ms) > 0`).
  - `pub fn open(conn: *Conn, host: []const u8, port: u16, session: *tls.TlsSession, rng: *rand.Xoshiro256, cfg: *tls.TlsConfig) bool`
  - `pub fn close(conn: *Conn) void` (no-op unless `conn.connected`; then `tls_io.tlsIoCloseForce(&conn.io)` and `connected=false`).
- `open` behavior exactly reproduces both live app connectors: `conn.connected=false`; module-once `net.init`; `resolve`; `tcpSocket`; `connectToIp(...,CONNECT_TIMEOUT_MS)`; close socket on connect/nonblocking failure; `seed=deriveSeed(cfg.now_unix,time.highRes(),sock)`; `rng.*=rand.xoshiroInit(seed)`; `cfg.hostname=host`; `cfg.rng=rng`; `tls.tlsInit(session,cfg)`; `tlsIoInit(&conn.io,session,sock)`; handshake pump with `IO_TIMEOUT_MS` wait on WouldBlock and guard 100000; force-close on any failure; set `connected=true` only on success. No heap/arena; caller owns Conn/session/rng/config.
- App protocol/replay stays local: gem test replay/TOFU/TLS1.2-1.3; irc TLS1.3 CA/nonblocking `srcRead`/`PushSource`/line framing/CRLF send.

- [ ] **Step 1: Write the failing test**

`examples/z98/common/tests/tls_conn_test.zig`: import `../tls_conn.zig`; assert `CONNECT_TIMEOUT_MS == 15000`, `IO_TIMEOUT_MS == 15000`, `deriveSeed(0x1122334455667788,0x0102030405060708,9) == 0x1020304050607089`, `deriveSeed(0,0,0) == 0`; output `tls_conn_test ok\n` / FAIL+exit 1.

- [ ] **Step 2: Verify RED** (module missing; compile with `-fsafe`).

- [ ] **Step 3: Implement `common/tls_conn.zig`** with the exact Interfaces block and bodies above.

- [ ] **Step 4: Verify the new test passes** (`tls_conn_test ok`).

- [ ] **Step 5: Migrate z98gem**

- Import `tls_conn`; replace globals `g_io`, `g_sock`, `g_connected`, `g_net_inited` with `var g_conn: tls_conn.Conn = undefined;`; initialize `g_conn.connected = false;` at start of `main`.
- Delete local `CONNECT_TIMEOUT_MS`, `IO_TIMEOUT_MS`, `ensureNet`, `waitIo`.
- Split existing `initTls`: add `fn makeTlsConfig(host: []const u8) tls.TlsConfig` returning the exact existing `.store=&g_empty_store`, `.rng=&g_tls_rng`, `.now_unix=g_now`, TLS1.2-1.3, `.tofu`, and false ALPN/chacha/aes256/pq fields; keep `initTls(host,seed)` for replay/test (`g_tls_rng = rand.xoshiroInit(seed); var cfg = makeTlsConfig(host); tls.tlsInit(&g_tls_session,&cfg);`).
- `openConnection`: test branch preserves replay and sets `g_conn.connected=true`; live branch builds `var cfg=makeTlsConfig(host)` and returns `tls_conn.open(&g_conn,host,port,&g_tls_session,&g_tls_rng,&cfg)`.
- `closeConnection`: return if `!g_conn.connected`; if `!g_test_mode` call `tls_conn.close(&g_conn)`; set `g_conn.connected=false`.
- Replace `.io = &g_io` with `.io = &g_conn.io`; use `tls_conn.waitIo(...,tls_conn.IO_TIMEOUT_MS)` in `srcRead`. Remove the now-unused `net` import; keep `tls_io` type use.

- [ ] **Step 6: Migrate z98irc**

- Import `tls_conn`; same `g_conn` replacement and `g_conn.connected=false` initialization in `main`; delete local timeouts/`ensureNet`/`waitIo`.
- Change `makeTlsConfig(host: []const u8)` to stop resetting `g_tls_rng`; delete `initTls`; `openConnection` builds `g_tls_cfg=makeTlsConfig(host)` and returns `tls_conn.open(&g_conn,host,port,&g_tls_session,&g_tls_rng,&g_tls_cfg)`. In `testBootstrap`, preserve the previous RNG/config setup explicitly: `g_tls_rng = rand.xoshiroInit(0x5A17C0DE); g_tls_cfg = makeTlsConfig("pq.test");`.
- `closeConnection` calls `tls_conn.close(&g_conn)`.
- Replace all `g_io` uses with `g_conn.io` (`Src`, `runSession`, `testBootstrap`, `irc.setSend` context); replace `g_connected = true` with `g_conn.connected = true`; use `tls_conn.waitIo(...,tls_conn.IO_TIMEOUT_MS)` in `srcRead`, `pushPeekWait`, `tlsSend`. Remove unused `net` import.

- [ ] **Step 7: Wire and verify**

Wire `tls_conn_test` into `tier_common.sh`; summary becomes `13 passed, 0 failed`.

```bash
ZIG=/tmp/p5post_v178/zig1_5_clean
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # 13/0
ZIG="$ZIG" sh examples/z98/z98gem/tests/tier_gem.sh
ZIG="$ZIG" sh examples/z98/z98irc/tests/tier_irc.sh
```
Expected: 0 failures; gem/irc fixtures byte-identical; no live network. Run sequentially; retry a documented Wine close flake once.

- [ ] **Step 8: Commit**

```bash
git add examples/z98/common/tls_conn.zig examples/z98/common/tests/tls_conn_test.zig examples/z98/common/tests/tier_common.sh examples/z98/z98gem/main.zig examples/z98/z98irc/main.zig
git commit -m "refactor(common): share raw TLS connector"
```

### Task 30C: explicit StateIo/UploadIo seams and z98arch migration

**Files:**
- Modify: `sf/src/std_state.zig`, `sf/src/std_upload.zig`
- Modify: `repro/mi_matrix/stdlib_state_rollback_xmod/main.zig`, `repro/mi_matrix/stdlib_upload_xmod/main.zig` (+ `NOTES.md` wording)
- Modify: `examples/z98/z98arch/ia.zig`, `examples/z98/z98arch/tests/arch_test.zig`
- Modify: `examples/z98/z98up/tests/up_test.zig` (remove removed-seam assignment only)

**Interfaces:**
- `std_state` removes `pub var fs_write/fs_remove/fs_rename` and adds:
  - `pub const StateIo = struct { write_fn: fn([]const u8, []const u8) file.FileError!void, remove_fn: fn([]const u8) file.FileError!void, rename_fn: fn([]const u8, []const u8) file.FileError!void };`
  - `pub fn stateIoDefault() StateIo` returning `file.writeAll/file.remove/file.rename`.
  - `pub fn writeTextState(path: []const u8, body: []const u8) StateError!void` remains a wrapper (`var io=stateIoDefault(); return writeTextStateWith(&io,path,body);`).
  - `pub fn writeTextStateWith(io: *const StateIo, path: []const u8, body: []const u8) StateError!void` = existing body using `io.write_fn/remove_fn/rename_fn`.
- `std_upload` removes `pub var sleep_fn` and adds:
  - `pub const UploadIo = struct { sleep_fn: fn (u32) void };`
  - `pub fn uploadIoDefault() UploadIo` returning `time_mod.sleepMs`.
  - `pub fn uploadStream(t,method,url,headers,content_type,source,state,chunk_size,arena,out) UploadError!void` remains wrapper (`var io=uploadIoDefault(); return uploadStreamWith(&io, ...);`).
  - `pub fn uploadStreamWith(io: *const UploadIo, t,method,url,headers,content_type,source,state,chunk_size,arena,out) UploadError!void` = existing body; private `sleepBackoff(io,state)` calls `io.sleep_fn`.
- `z98arch` adds `pub fn publishSourceWithIo(io: *const up.UploadIo, factory: *http.TransportFactory, key: []const u8, filename: []const u8, now_unix: i64, source: *up.UploadSource, work_arena: *arena_mod.Arena, out: *PublishResult) IaError!void` (existing body with `io.sleep_fn(ustate.next_delay_ms)`); `publishSource(...)` remains a wrapper using `var io=up.uploadIoDefault(); return publishSourceWithIo(&io,...)`; `publishFile` unchanged.

- [ ] **Step 1: Update consumers to the explicit seams first (RED)**

- `stdlib_state_rollback_xmod`: `commitRenameFailed` builds `var io=state.stateIoDefault(); io.rename_fn=failCommitRename;` and calls `state.writeTextStateWith(&io,PATH,body)`; remove the `state.fs_rename = ...` / restore lines and update comments.
- `stdlib_upload_xmod`: add `var g_upload_io: up.UploadIo = undefined;`; in `main` set `g_upload_io = up.uploadIoDefault(); g_upload_io.sleep_fn = recordSleep;`; change all 13 `up.uploadStream(` calls to `up.uploadStreamWith(&g_upload_io,`.
- `arch_test.zig`: add `var g_up_io: up.UploadIo = undefined;`; in `run` set `g_up_io = up.uploadIoDefault(); g_up_io.sleep_fn = recordSleep;`; replace all six `ia.publishSource(&fac,...` calls with `ia.publishSourceWithIo(&g_up_io, &fac,...`; remove `up.sleep_fn = recordSleep;`.
- Run the updated fixtures/arch_test compile to verify RED (missing `StateIo`/`UploadIo`/`*With` APIs): `run_fixtures.sh` reports emit failure; `tier_arch` compile fails.

- [ ] **Step 2: Implement the std seams and z98arch API**

Edit `std_state.zig`, `std_upload.zig`, `ia.zig` per Interfaces. In `z98up/up_test.zig` delete `up.sleep_fn = upSleep;` (std seam removed; no assertion depends on it). Update fixture comments/NOTES to name the explicit seams.

- [ ] **Step 3: Sync edited std files and verify GREEN**

```bash
cp sf/src/std_state.zig sf/src/std_upload.zig /tmp/p5post_v178/lib/
ZIG=/tmp/p5post_v178/zig1_5_clean
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_state_rollback_xmod repro/mi_matrix/stdlib_upload_xmod repro/mi_matrix/stdlib_time_sync_gate_xmod
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # 13/0
ZIG="$ZIG" sh examples/z98/z98arch/tests/tier_arch.sh
ZIG="$ZIG" sh examples/z98/z98up/tests/tier_up.sh
```
Expected: all fixtures/gates 0 failures; default wrappers unchanged; injected rename/sleep still observed; no mutable std seam remains.

- [ ] **Step 4: Commit**

```bash
git add sf/src/std_state.zig sf/src/std_upload.zig repro/mi_matrix/stdlib_state_rollback_xmod/main.zig repro/mi_matrix/stdlib_upload_xmod/main.zig repro/mi_matrix/stdlib_upload_xmod/NOTES.md examples/z98/z98arch/ia.zig examples/z98/z98arch/tests/arch_test.zig examples/z98/z98up/tests/up_test.zig
git commit -m "refactor(std): add explicit state and upload seams"
```

### Task 30D: remove/relocate stdlib test-only seams

**Files:**
- Modify: `sf/src/std_http1.zig` (delete `sendMemory`, `connMemory`, `connWithSend`; keep `connSocket`)
- Modify: `examples/z98/common/tests/lan_http_pump_test.zig`
- Modify: `repro/mi_matrix/stdlib_http1_parse_xmod/main.zig`
- Modify: `sf/src/std_rootca.zig` (remove `pq_test` import and `pqTestBundle`/`pqTestAnchorCount`)
- Modify: `repro/mi_matrix/stdlib_pq_roots_xmod/main.zig`, `NOTES.md`
- Modify: `sf/src/std_os.zig` (`debuggeeStdio(out_path: ?[]const u8) void`; remove env lookup and `Z9DBG_CHILD_OUT` comment)
- Modify: `examples/z98/z9dbg/backend_linux.zig`

**Interfaces:**
- `std_http1.Conn` fields remain public; tests/fixtures construct `Conn{ .fd=-1, .out=out, .used=0, .sent=0, .want_write=false, .closed=false, .send=sendFn }` locally. `SendFn` remains public.
- `std_rootca` public surface is only `RootCaError`, `bundle()`, `anchorCount()`, `loadStore()`, `timeGate()`; PQ test accessors live only in `std_pq_test` (fixture imports `pq = @import("std_pq_test.zig")` directly).
- `std_os.debuggeeStdio(out_path: ?[]const u8)` still always redirects fd 0 to `/dev/null`; when `out_path` is non-null and `<4096` bytes it opens/truncates that path and dup2s stdout/stderr; z9dbg supplies `os.env("Z9DBG_CHILD_OUT")` at the fork/exec child site. Env name is absent from `std_os`.

- [ ] **Step 1: Relocate consumers locally**

- In `lan_http_pump_test.zig` and `stdlib_http1_parse_xmod/main.zig`, add local `memSend(w:*Conn,data) HttpError!usize` (returns data.len) and a local `makeConn(out,send)` returning the `http1.Conn` literal above; replace `http1.connMemory`/`http1.connWithSend` calls (pump test: two connWithSend + one connMemory; HTTP1 fixture: two connMemory + four connWithSend).
- In `stdlib_pq_roots_xmod/main.zig`, replace `rootca.pqTestBundle()`/`rootca.pqTestAnchorCount()` with `pq.pqTestBundle()`/`pq.pqTestAnchorCount()` at all three uses (keep classical `rootca.bundle()/anchorCount()` checks and output bytes); update header/NOTES wording to direct `std_pq_test` ownership.
- In `z9dbg/backend_linux.zig`, call `os.debuggeeStdio(os.env("Z9DBG_CHILD_OUT"));`. Verify RED for the new signature when compiled against old `std_os` (too many arguments).

- [ ] **Step 2: Remove the std seams**

Edit `std_http1.zig` to delete the three test constructors/helper; edit `std_rootca.zig` to delete the `std_pq_test` import and two forwarders; edit `std_os.zig` to take `out_path: ?[]const u8` and remove `env("Z9DBG_CHILD_OUT")` while preserving stdin `/dev/null`, length guard, open flags, and dup2 behavior. Keep classical rootca/TLS/HTTP production paths unchanged.

- [ ] **Step 3: Sync edited std files and verify GREEN**

```bash
cp sf/src/std_http1.zig sf/src/std_rootca.zig sf/src/std_os.zig /tmp/p5post_v178/lib/
ZIG=/tmp/p5post_v178/zig1_5_clean
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_http1_parse_xmod repro/mi_matrix/stdlib_pq_roots_xmod repro/mi_matrix/stdlib_rootca_store_xmod
ZIG="$ZIG" sh examples/z98/common/tests/tier_common.sh     # 13/0
ZIG="$ZIG" sh examples/z98/z9dbg/tests/tier_dbg.sh
```
Also verify `sf/src/std_http1.zig` has no `connMemory`/`connWithSend`/`sendMemory`, `sf/src/std_rootca.zig` has no `pq_test`/`pqTest*`, and `sf/src/std_os.zig` has no `Z9DBG_CHILD_OUT`; fixture outputs and debugger goldens remain byte-identical.

- [ ] **Step 4: Commit**

```bash
git add sf/src/std_http1.zig sf/src/std_rootca.zig sf/src/std_os.zig examples/z98/common/tests/lan_http_pump_test.zig repro/mi_matrix/stdlib_http1_parse_xmod/main.zig repro/mi_matrix/stdlib_pq_roots_xmod/main.zig repro/mi_matrix/stdlib_pq_roots_xmod/NOTES.md examples/z98/z9dbg/backend_linux.zig
git commit -m "refactor(std): remove test-only production seams"
```

---

## Amendment 5 — TLS remediation merged into P2/v179; manual refinement Part C after P3

Operator rulings 2026-12-14 (initial + corrections):
- The operator-authored TLS remediation spec is tracked as `docs/superpowers/specs/2026-12-14-tls-handshake-remediation-design.md` (raw copy `examples/tls_issue_plan.txt`, audit `examples/tls_issue.md`). It is merged into existing P2 Tasks 31-35, with one **v179** seed freeze at Task 35A covering TLS plus P2 stdlib changes. App policy/probe/live validation follows the freeze at Task 35B. P2/TLS remains blocked until the operator's post-P1 STOP approves P2; this amendment defines scope/preflight/expansions only.
- Corrections: implement full RFC 7627 EMS derivation (not extension-only); implement full P-521 (P-521 keygen/ECDH group, certificate SPKI, ECDSA-SHA512 scheme; split Task 32B into **32Ba** interop/P-384/EMS/etc and **32Bb** P-521 + root store); existing TLS fixtures/flights/goldens may be re-recorded for protocol-correct wire changes (preserve KAT/secret invariants where algorithms unchanged); X.509 chain policy is strict (trusted-root exemption, required intermediate CA=true, pathLen, KU when present, EKU when present/serverAuth-or-any, absent KU/EKU unconstrained; `nameConstraints` explicitly unenforced); root-store update is verification-first and conditional on proof that the post-fix live chain lacks its terminating root; Task 35A may re-baseline the documented 8-pin seed-freeze table like v178; no compiler/emitter changes.
- The operator-authored manual refinement spec is tracked as `docs/superpowers/specs/2026-12-14-manual-presentation-refinement-design.md` (raw copy `examples/manuals_style_refinement.txt`). It is a separate Part C after P3/Final Task 42 (Tasks 43-48).
- Manual ruling: target **IE 4.01 / NN4 baseline with safe IE5/Win98SE progressive enhancement**, not standard-label purity. Keep the existing binding HTML/CSS restrictions (HTML 4.0 Transitional, ISO-8859-1, no `<div>`, CSS1 only, no `page-break`, `@page`, `overflow`, `max-width`, no `display` except `none`; report to the operator if any exception is truly needed). Use tables/`<br>` instead of `display:block`; use `<center>`/table alignment instead of `<div align="center">`; fixed 760px/170px/590px table with window scroll at 640x480. Adopt generator + includes (`pages/` body sources + `inc/` chrome -> `dist/`); amend only the old "no source-to-HTML generator" rule. The refinement's HTML 4.01, UTF-8, `<div>` patterns, CSS2/overflow/page-break suggestions, and translated-manual shipping claims are adapted to these restrictions, not implemented as written.
- Operator-authorized plan corrections from the independent P2/P3 review are incorporated below. Before dispatch of any new/merged phase task, its preflight below must be checked and recorded in the ledger; incompatible shared-file edits are ordered serially or HARD STOPPED. All implementation/review remains operator-authority/plan-only, edit/fastedit only, RED-first, no side fixes.

### Phase 10 preflight — merged P2/TLS (Tasks 31-35, 32Ba/32Bb, 35A, 35B)

Run this preflight before Task 31 is dispatched (only after the operator's post-P1 STOP approves P2) and re-check the affected row before each P2 task. Tasks 31, 32Ba/32Bb, 32D, 33, 34, 35 now have committed expansions below.

| Pair / task | Shared file or interface | Producer -> consumer | Finding / required ordering |
|---|---|---|---|
| Task 30B -> 32A-32D | `examples/z98/common/tls_conn.zig` `Conn`, `std_tls.TlsConfig/TlsSession`, `std_tls_io` | 30B produces `common/tls_conn.zig`; 32A-D change TLS internals | Task 30B complete; `tier_common`/`tier_gem`/`tier_irc` must pass before P2. Re-run `tier_common`, `tier_gem`, `tier_irc` after every 32 task; no app-specific TLS policy in stdlib. |
| Task 30C -> 33 | `std_state`/`std_upload` APIs | 30C adds explicit `StateIo`/`UploadIo` wrappers; 33 adds shared framing/endian helpers | 33 builds on the explicit seam APIs; must not reintroduce mutable std globals or change default wrapper semantics. |
| Task 30D -> 32Ba/32Bb | `sf/src/std_rootca.zig` and `std_rootca_data.zig` | 30D removed `pq_test` import/test forwarders; 32Bb conditionally refreshes root anchors/data | 30D complete; preserve classical `bundle()/anchorCount()/loadStore()/timeGate()` surface and rootca fixtures unless the authorized conditional refresh proves a change is required. |
| 32A -> 32Ba -> 32Bb -> 32C -> 32D | `sf/src/std_tls.zig`, `sf/src/std_x509.zig`, `sf/src/std_ecc.zig`, `sf/src/std_rootca_data.zig` | 32A CR/alerts; 32Ba interop/EMS/P-384/signatures/records; 32Bb P-521/root; 32C chain constraints/KeyUpdate; 32D parser/offer-table refactor | Strictly sequential, no parallel implementers. Each task commits only after its RED/GREEN fixtures and existing TLS/x509/rootca fixtures pass (re-recorded fixtures use the migration list in its expansion). 32D runs last; no silent rework of earlier semantics. |
| 31 vs 32A-32D | `sf/src/std_http2.zig` imports `std_tls`/`std_tls_io`/`std_net` (`http2OpenTls`, `http2OpenTcp`, `http2Fd`, `tlsAlpnSelected`); `std_http1` vs `std_tls` | 31 moves TLS/net out of HTTP2 to `sf/src/std_http2_io.zig`; 32 changes `std_tls` internals | Use the exact API in Task 31 expansion; update `stdlib_http2_tls_xmod`, `stdlib_http2_h2c_xmod`, `stdlib_http2_state_xmod`, `stdlib_http2_body_xmod` and docs/counts. If an unexpected TLS adapter signature conflict appears, HARD STOP before 32A. Require `stdlib_http2_tls_xmod` + `scripts/stdlib/run_http2.sh` green in both tasks. |
| 31 -> transport consumers / Task 30C / P3 36 | `sf/src/std_http.HttpTransport`/`TransportFactory` and every literal/callback (32 typed + 1 untyped `HttpTransport` literals, 16 typed `TransportFactory` literals, all close callbacks in source/tests/fixtures), `common/tls_http.zig`, `common/mock_http.zig`, `common/tests/tls_http_test.zig`, `z98arch/ia.zig`, `z98sky/atproto.zig`, `z98up/upload.zig`, `z98up/oauth.zig`, `z98wall/fetch.zig`, `z98wall/ingest.zig`, `z98print/ipp_client.zig`, `z9git/httpgit.zig` + `z9git/tests/mock_http.zig`, `z9torr/tracker.zig`, `demo/tls_demo/main.zig`, P3 z9git adoption | 31 changes close seam (`HttpTransport.close_fn(state,bool) -> CloseStatus`); all factories/transport consumers plus Task 30C `publishSourceWithIo` and P3 Task 36 consume it | Task 31 expansion enumerates every literal/callback; preserve two-field `TransportFactory` shape. Update all listed fixtures/demos/tests; gates `tier_common`, `tier_arch`/`sky`/`up`/`wall`, `wall_fetch`, `tier_ingest`, `tier_print`, `tier_git`, `emit_httpgit.sh`, z9torr tier1, targeted `run_fixtures`. Any unexpected consumer or incompatible signature = HARD STOP + preflight update. P3 Task 36 builds on the final seam. |
| Task 30A/30B -> 35B | `examples/z98/z98gem/main.zig`, `examples/z98/z98irc/main.zig`; `common/tofu_pins.zig`, `common/tls_conn.zig` contracts | 30A/30B modify both mains and shared contracts; 35B edits app policy/probe/IRC/tests/fixtures | 30A/30B complete with `tier_common`/`tier_gem`/`tier_irc` green before 35B; 35B changes only app policy/config/probe/CLI/IRC/test fixtures and must not alter `tofu_pins.zig`/`tls_conn.zig` contracts. |
| 32C -> `TlsConfig` initializers -> 35B | `std_x509.X509Policy`; `TlsConfig.x509_policy`; 23 existing initializer files / 26 `TlsConfig{}` sites (`common/tls_http.zig`, `common/tests/tls_http_test.zig`, `demo/tls_demo/main.zig`, `z98gem/main.zig` + `gem_test.zig`, `z98irc/main.zig` + `irc_test.zig`, `z98print/ipp_client.zig`, `z98tls/main.zig`, `z9git/httpgit.zig`, `stdlib_http2_tls_xmod`, all 12 `stdlib_tls*` fixtures) + 32A/32Ba/32Bb/32C fixtures; 13 `x509VerifyChain` call sites | 32C mechanically updates all initializers/call sites; 35B rebases app policy on post-32C files | 32C must update every initializer/site explicitly and compile/gate all listed fixtures/tiers before commit; 35B rebases after 32C and changes only app policy/probe/IRC, not policy defaults; no parallel edits to these files. |
| 32A-32D -> 34 | `std_tls`/`std_x509` import `std_crypto`/`std_ecc` (RSA/SHA/HKDF/ECC) | 32A transcripts/alerts; 32Ba SHA-512/PKCS1/P-384/EMS; 32Bb P-521; 32C KeyUpdate/X.509 constraints; 34 reorganizes crypto boundaries | Task 34 must run after all of 32A-32D; 34 must not change signatures/verified behavior relied on by TLS. Re-run all TLS/x509/rootca/HTTP2 fixtures after 34. |
| 33/35 vs 32A-32D | `std_endian`/`std_upload`/`std_state`/`std_stream`, `std_font8x16`/`std_qr`/`std_shell_clip`/`std_gfx`/`std_gdi_capture` | Independent stdlib areas | No shared files except metadata; Task 33 excludes `std_x509` (owned by 32). If a task needs `std_tls`/`std_x509`/`std_rootca`, HARD STOP and update preflight/order before edit. |
| Metadata collisions | `scripts/stdlib/expected_dirs.txt`, `scripts/stdlib/check_win32_bindings.sh:388-405`, README/QUICK_REF current counts, `/tmp/p5post_v178/lib/` sync list | Every P2 task adds fixtures/modules and updates pins/counts | Serialize commits; each task updates its fixture pin (`449+N`) and binding counts for new `std_*.zig` modules before commit; sync edited/new std files into `/tmp/p5post_v178/lib/` before every gate. |
| 35A -> 35B -> Task 42 | seed archive/bin/pin tables vs app policy (`z98gem`, `z98irc`, `z98tls`) | 35A must be the last P2 stdlib/seed change; 35B changes apps only | 35A freezes v179 and updates pin tables/QUICK_REF/binding counts/gate_lower_depth/CHANGELOG; 35B must not touch `sf/src/**`, compiler/emitter, or seed files. Task 42 runs after v179 with exact recorded fixture pin count. |
| P2 fixture pin | `scripts/stdlib/expected_dirs.txt` | Every new `stdlib_*_xmod` fixture adds one sorted entry; there is no separate pin in `run_fixtures.sh` | Each task updates `expected_dirs.txt` and the fixture's `expected.txt`/`expected.rc`; full discovery pin must pass before commit. Baseline 449 + P2/TLS additions; record exact count in Task 42. |

### Phase 10 merged task expansions

Until Task 35A, gates use `/tmp/p5post_v178/zig1_5_clean`; after each `sf/src/std*.zig` edit/new module, sync all edited/new std files into `/tmp/p5post_v178/lib/` before gating (compiler binary unchanged). Existing TLS/x509/rootca fixtures (`stdlib_tls12_handshake_xmod`, `stdlib_tls13_handshake_xmod`, `stdlib_tls13_auth_xmod`, `stdlib_tls13_aes256_xmod`, `stdlib_tls13_fallback_xmod`, `stdlib_tls_alpn_xmod`, `stdlib_tls_hrr_xmod`, `stdlib_tls_record_xmod`, `stdlib_tls_tofu_xmod`, `stdlib_tls_pq_handshake_xmod`, `stdlib_tls_pq_fallback_xmod`, `stdlib_tls_large_chain_xmod`, `stdlib_tls_io_xmod`, `stdlib_tls_line_xmod`, `stdlib_tls12_hello_request`/new names below, `stdlib_x509_*`, `stdlib_http2_tls_xmod`) and runners `scripts/stdlib/run_tls_alpn.sh`, `scripts/stdlib/run_http2.sh` must remain green or be re-recorded only where this amendment explicitly authorizes wire-correct changes. New fixtures named below are added to `repro/mi_matrix/`, `expected_dirs.txt` (sorted), and each fixture's `expected.txt`/`expected.rc`.

- **Task 31 — HTTP/HTTP2 boundaries and transport close seam (expanded):**
  - **Files:** Create `sf/src/std_http2_io.zig`; modify `sf/src/std_http.zig`, `sf/src/std_http2.zig`, `examples/z98/common/tls_http.zig`, `examples/z98/common/mock_http.zig`, `examples/z98/common/tests/tls_http_test.zig`, `examples/z98/z98print/ipp_client.zig`, `examples/z98/z98up/upload.zig`, `examples/z98/z9git/httpgit.zig`, `examples/z98/z9git/tests/mock_http.zig`, `examples/z98/demo/tls_demo/main.zig`, all 32 typed + 1 untyped `HttpTransport` literals, 16 typed `TransportFactory` literals, and close callback sites listed in the preflight (including the anonymous `z98up/upload.zig` literal), `examples/z98/z98arch/tests/arch_test.zig`, `examples/z98/z98sky/tests/sky_test.zig`, `examples/z98/z98up/tests/up_test.zig`, `examples/z98/z98wall/tests/{fetch_test,ingest_test}.zig`, `repro/mi_matrix/stdlib_http_continue_xmod/main.zig` (8 literals), `stdlib_http_post_stream_xmod/main.zig` (2), `stdlib_http_post_xmod/main.zig` (4), `stdlib_http_put_xmod/main.zig` (6 + factory), `stdlib_http_redirect_xmod/main.zig` (1 + factory), `stdlib_http_transport_xmod/main.zig` (2), `stdlib_upload_xmod/main.zig` (1 + 3 factories), `stdlib_http2_tls_xmod/main.zig`, `stdlib_http2_h2c_xmod/main.zig`, `stdlib_http2_state_xmod/main.zig`, `stdlib_http2_body_xmod/main.zig`; docs `sf/docs/std_lib/http.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `docs/superpowers/specs/2026-11-07-phase33-http2-design.md`; `scripts/stdlib/check_win32_bindings.sh` counts (new std file) and README/QUICK_REF counts.
  - **Interfaces:** In `std_http`: `pub const CloseStatus = enum(u8) { closed, pending };`; `HttpTransport.close_fn: fn (*void, bool) CloseStatus` (bool = force); existing `TransportFactory` remains two fields `{state, open_fn}`. In `std_http2`: remove imports `std_tls`/`std_tls_io`/`std_net`, `Http2Conn.fd`/`tls_io`, `INVALID_FD`, `http2Fd`, `http2MapTlsError`, and TLS/TCP adapters; alias `pub const CloseStatus = http.CloseStatus;`; change `Transport.close_fn` to `fn (*void, bool) http.CloseStatus`; `http2Close` calls `close_fn(state,false)` and honors `.pending`/`.closed`; `http2CloseForce` calls `close_fn(state,true)` once. New `std_http2_io`: `http2OpenTls(arena, io: *tls_io.TlsIo, cfg: h2.Http2Config) h2.Http2Error!*h2.Http2Conn`, `http2OpenTcp(arena, sock: net.Socket, cfg) h2.Http2Error!*h2.Http2Conn`, `http2MapTlsError(e: tls_io.TlsIoError) h2.Http2Error`, `http2TlsClose(io: *tls_io.TlsIo, force: bool) h2.CloseStatus`; preserve ALPN check and graceful TLS close/pending order exactly.
  - **Steps:** (1) Update consumers/fixtures to new signatures while old std modules still exist -> RED compile errors; (2) implement `std_http` `CloseStatus` and `std_http2_io`; remove TLS/net state from `std_http2`; update `http2Close/CloseForce`; (3) update all literals/callbacks; in `stdlib_http2_state_xmod` replace direct `Http2Conn.tls_io` mutations at lines 1372/1449/1503 and direct TLS-close simulation with `std_http2_io.http2TlsClose`/new close callbacks, and in `stdlib_http2_tls_xmod`/`stdlib_http2_h2c_xmod` import `std_http2_io` and call `http2OpenTls`/`http2OpenTcp`; preserve stdout/goldens; (4) update docs/counts and sync lib.
  - **Gates:** targeted `run_fixtures` 18 dirs using exact `repro/mi_matrix/` paths: `stdlib_http1_parse_xmod`, `stdlib_http2_{body,frames,h2c,state,tls}_xmod`, `stdlib_http_badurl_xmod`, `stdlib_http_continue_xmod`, `stdlib_http_parseresponse_chunked_reject_xmod`, `stdlib_http_parseresponse_xmod`, `stdlib_http_parseurl_xmod`, `stdlib_http_percentencode_xmod`, `stdlib_http_post_stream_xmod`, `stdlib_http_post_xmod`, `stdlib_http_put_xmod`, `stdlib_http_redirect_xmod`, `stdlib_http_transport_xmod`, `stdlib_upload_xmod`; explicit `run_phase33_safe.sh "$ZIG" repro/mi_matrix/stdlib_http2_state_xmod repro/mi_matrix/stdlib_http2_body_xmod repro/mi_matrix/stdlib_http2_frames_xmod` expecting 3/0, `run_http2.sh` (Node>=18 6/0; SKIP only if Node absent), `run_tls_alpn.sh` 7/0; `tier_common` 13/0, `tier_arch` 9/0, `tier_sky` 8/0, `tier_up` 11/0, `tier_wall` 30/0, `tier_wall_fetch` 10/0, `tier_ingest` 36/0 (2 pending), `tier_print` 51/0, `tier_git` 205/0, `emit_httpgit.sh` PASS, z9torr tier1 21/0; expected goldens byte-identical.
- **Task 32A — TLS `CertificateRequest` + alert diagnostics (P0, expanded):**
  - **Files:** `sf/src/std_tls.zig`; new fixtures `stdlib_tls_cr_empty_xmod`, `stdlib_tls_cr_context_xmod`, `stdlib_tls_cr_reject_xmod`, `stdlib_tls12_cr_xmod`, `stdlib_tls_alert_xmod`.
  - **Interfaces/behavior:** Add `TlsSession` fields `client_auth_requested: bool`, `cert_req_ctx: [256]u8`, `cert_req_ctx_len: u8`, `cr_seen_in_state: bool`, `last_reason: TlsReason`, `last_alert: TlsAlert`; reset all in `tlsInit`. `TlsReason = enum(u8){none, cr_after_certificate, duplicate_cr, post_handshake_cr, certificate_required}`; `tlsLastReason`. `TlsAlert {seen,level,code,flight}`; `tlsLastAlert`, `tlsAlertText` with module-level name table; no new `TlsError` variants. Handle type 13 in TLS 1.3 `RecvCertificate`: `drainHandshake` already updates the transcript before dispatch, so the handler only parses/stores `cert_req_ctx` and stays in state (no second `transcriptUpdate`); handle TLS 1.2 CR in `RecvServerHelloDone` (parse/store, emit empty `Certificate` before ClientKeyExchange); in TLS 1.3 `Established` drain handle post-handshake CR by recording `post_handshake_cr` and rejecting clearly. Alerts: existing TLS1.3 inner/encrypted, TLS1.2 encrypted, and pre-key plaintext type 21 paths must parse and record level/code/flight (do not add duplicate path); map `certificate_required(116)` and named codes; update stale `handleCertificate` comment. TLS1.3 empty client Certificate exact bytes `0B 00 00 04 00 00 00 00`, non-empty context `abcd` -> `0B 00 00 08 04 61 62 63 64 00 00 00`; TLS1.2 -> `0B 00 00 03 00 00 00` before CKE.
  - **Steps/gates:** RED missing fields/bytes; implement; tests assert transcript inclusion, context echo, bytes, all reason states, encrypted `certificate_required` recorded, KATs byte-identical; pre-freeze fixture-only for encrypted certificate_required; local `-Verify 0/1` operator evidence in 35B. Run new fixtures + all existing TLS/x509/rootca/HTTP2 fixtures.
- **Task 32Ba — TLS/X.509 interop batch (P1, expanded):**
  - **Files:** `sf/src/std_tls.zig`, `sf/src/std_x509.zig`, `sf/src/std_ecc.zig`; new fixtures `stdlib_tls_padded_record_xmod`, `stdlib_tls_record_split_xmod`, `stdlib_tls_hrr_p256_ccs_xmod`, `stdlib_tls_p384_xmod`, `stdlib_tls_sni_ip_xmod`, `stdlib_tls_sig512_xmod`, `stdlib_x509_san_cn_xmod`, `stdlib_x509_ip_san_xmod`, `stdlib_x509_san_cap_xmod`, `stdlib_tls12_ems_scsv_xmod`, `stdlib_tls12_hello_request_xmod`; migrate existing `stdlib_x509_parse_xmod` SAN-cap fixture; re-record affected existing replay fixtures/flights/goldens listed below.
  - **Interfaces/behavior:** Record wire max `16408 -> 16640` (`2^14+256`), strip padding zeros after AEAD open, resize `unprotectRecord13`/`handleRecord` plaintext buffers for padded near-16640 records; split/coalesced-record reassembly tests; HRR cookie/P-256/CCS fixture; add P-384 keygen/ECDH/serialization in `std_ecc`, add P-384 to supported_groups/key_share/HRR; support P-384 ECDH in both TLS 1.3 and TLS 1.2 (resize `TlsSession.pre_master` to `[66]u8`, TLS1.2 ClientKeyExchange point buffer up to 133 bytes, PRF secret hashing for 32/48/66-byte premasters, SKE/CKE group handling) plus P-384 signature verification/offering; implement full RFC 7627 EMS state, session-hash master-secret derivation, extension offering, and SCSV/renegotiation_info in TLS 1.2 ClientHello; TLS 1.2 HelloRequest clean rejection; omit SNI for IP-literal hosts with `stdlib_tls_sni_ip_xmod`; `SAN_MAX` 32 -> 128 with distinct `TooManySans` (never truncate); CN fallback only without SAN; IP SAN matching; add RSA-PSS SHA-512, RSA-PKCS1 SHA-384/512 verification where valid (TLS1.2 SKE/x509; TLS1.3 CertificateVerify must keep rejecting PKCS#1), and ECDSA cert-signature SHA-512 support (done on existing P-256/P-384 certs; 32Bb owns P-521 itself). Do not change app `offer_aes256` here.
  - **Fixture migration:** explicitly re-record updates to `stdlib_tls12_handshake_xmod`, `stdlib_tls13_handshake_xmod`, `stdlib_tls13_auth_xmod`, `stdlib_tls13_aes256_xmod`, `stdlib_tls13_fallback_xmod`, `stdlib_tls_hrr_xmod`, `stdlib_tls_record_xmod` (new 16640 boundary/header assertions; old 16409 expectation moves to 16641 rejection), `stdlib_tls_tofu_xmod`, `stdlib_tls_pq_*`, `stdlib_tls_large_chain_xmod`, `stdlib_tls_alpn_xmod`, `stdlib_x509_parse_xmod` (33-SAN overcap fixture updated for new `TooManySans`/128 threshold), `stdlib_http2_tls_xmod`, and captured flights in `z98gem`/`z98irc`/`z98tls` tests; preserve KAT/secret invariants where algorithms unchanged.
  - **Gates:** new fixtures + all re-recorded TLS/x509 fixtures (including `stdlib_tls_sni_ip_xmod`, `stdlib_x509_parse_xmod`); `run_tls_alpn.sh`, `run_http2.sh`, targeted `run_crypto_safe.sh`; `tier_common`, `tier_gem`, `tier_irc`; RED/GREEN with `-fsafe`; no old 16408/ClientHello bytes claimed unchanged.
- **Task 32Bb — Full P-521/ECDSA-SHA512 + conditional root store (P1, expanded):**
  - **Files:** `sf/src/std_ecc.zig`, `sf/src/std_x509.zig`, `sf/src/std_tls.zig`, `sf/src/std_rootca_data.zig`; modify `examples/z98/demo/tls_demo/ca_store.bin` and root generator only if live post-fix chain verification proves an anchor is missing; new fixtures `stdlib_tls_p521_xmod`, `stdlib_x509_p521_xmod`, `stdlib_ecc_p521_xmod` (sorted into pin).
  - **Interfaces/behavior:** Generalize `std_ecc` fixed `[48]`/`[97]` engine buffers to P-521 sizes (I31_LEN 19 suffices); add P-521 constants `P521_P/R2/B/N/G`, `CURVE_P521`, `p521Generate` (66-byte priv/133-byte pub), `p521Ecdh` (66-byte shared), `p521EcdsaVerify` (SHA-512 64-byte hash); add secp521r1 OID, `ec_p521`, ECDSA-SHA512 OID, SPKI parse and X.509 certificate verification; add TLS `group_secp521r1=0x0019` to supported_groups/key_share/HRR and to TLS 1.2 SKE/CKE handling (same `[66]u8` premaster/large CKE/PRF sizing as 32Ba), `sig_ecdsa_sha512=0x0603` handling in SKE/CertificateVerify, `PeerKey.p521_pub[133]`, enlarge SHA-512 verify content buffer to `[64+33+1+64]`; KAT vectors for generate/ECDH/verify and TLS/X.509 fixtures in both TLS1.2 and TLS1.3. Root store: dump post-32Ba live/probe Libera chain; if terminating root is present in existing bundle, record evidence and leave `ca_store.bin`/`anchorCount`/`stdlib_rootca_store_xmod` bytes unchanged; if missing, update canonical `ca_store.bin`, regenerate `std_rootca_data.zig` via existing caconv procedure, update `anchorCount`, docs, and re-baseline `stdlib_rootca_store_xmod`, `stdlib_truststore_xmod`, `stdlib_pq_roots_xmod` outputs and hardcoded `stdlib_pq_roots_xmod` anchor assertions with operator-visible evidence. Do not broaden trust anchors without proof.
  - **Steps/gates:** RED missing P-521 symbols/fixture; implement ECC then X.509 then TLS; update all `TlsConfig` initializers if new fields; re-record affected captured flights/goldens for both TLS1.2/1.3 P-521 wire changes (`stdlib_tls13_*`, `stdlib_tls12_*`, `stdlib_tls_p521_xmod`, `z98gem`/`z98irc`/`z98tls` tests as affected); run `run_ecc_safe.sh` (new P-521 fixtures), all TLS/x509/rootca/HTTP2 fixtures, `run_tls_alpn.sh`, `run_http2.sh`, `tier_common`/`gem`/`irc`; strict X509 policy interaction checked in 32C.
- **Task 32C — X.509 chain constraints + post-handshake/KeyUpdate (P1-security/P2, expanded):**
  - **Files:** `sf/src/std_x509.zig`, `sf/src/std_tls.zig`; new fixtures `stdlib_x509_chain_constraints_xmod`, `stdlib_tls_key_update_xmod`, `stdlib_tls_post_cr_xmod`; mechanical `.x509_policy` updates at all 23 existing initializer files / 26 `TlsConfig{}` sites listed in preflight (plus 32A/32Ba/32Bb/32C fixtures) and 13 `x509VerifyChain` call sites; update synthetic cert generators/fixtures that lack extensions (`stdlib_tls_hrr_xmod/fixture.zig`, `stdlib_tls_large_chain_xmod`, `stdlib_tls_pq_handshake_xmod/pq_fixture.zig`, `stdlib_x509_pss_xmod`, etc.) to carry valid CA/KU/EKU/SAN as needed.
  - **Interfaces/semantics:** Define `X509Policy = {require_ca, enforce_path_len, enforce_key_usage, enforce_eku, enforce_name_constraints}` in `std_x509`; add `x509VerifyChainPolicy(...)` (or equivalent explicit policy API) and default strict wrapper; `TlsConfig.x509_policy` type `x509.X509Policy` initialized explicitly `{true,true,true,true,false}`. Strict rules: trusted roots exempt from CA check; intermediates require `BasicConstraints CA=true`; enforce `pathLenConstraint`; if KU present intermediate needs `keyCertSign`, leaf needs `digitalSignature`; if EKU present leaf needs `serverAuth` or anyExtendedKeyUsage; absent KU/EKU = unconstrained; `nameConstraints` policy field false and explicitly documented unenforced. Policy error mapping: existing `X509VerifyError.BadSignature` for CA/pathLen/KU/EKU policy failures, `UnsupportedAlgorithm` for unsupported alg/curve, `Corrupt` for parse errors; no new error variant unless operator approves. Enforce post-handshake CR reason `post_handshake_cr`; KeyUpdate receive/send per spec §5.3 (`update_requested`: rekey read, send `update_not_requested`, rekey write; `update_not_requested`: rekey read only, no reply); safely skip unknown `CertificateEntry` extensions. Re-record affected synthetic-cert/rootca captured fixtures (including `stdlib_x509_pss_xmod`, `stdlib_tls_hrr_xmod`, `stdlib_tls_large_chain_xmod`, `stdlib_tls_pq_handshake_xmod`, `z98gem`/`z98irc`/`z98tls`/demo captured flights/trust files if bytes change). Keep all prior valid chains/KATs green after fixture cert updates.
  - **Gates:** new fixtures, all existing x509/TLS/rootca/HTTP2 fixtures, `tier_common`/`gem`/`irc`, `demo/tls_demo/tests/tier_tls.sh`, `z98tls/tests/tier_tls_probe.sh` where applicable, targeted `-fsafe`; verify exact mapped rejection errors and policy flags.
- **Task 32D — X.509/TLS shared parser/offer table (expanded):**
  - **Files:** `sf/src/std_x509.zig`, `sf/src/std_tls.zig`; add focused fixture/reference check `stdlib_tls_offer_table_xmod` (or existing fixture assertions) capturing exact offer/parser behavior before/after; no new behavior.
  - **Steps/gates:** RED fixture asserts pre-refactor parser/OID/sig/group offer table snapshot; consolidate parser/offer table; run all TLS/x509/rootca/HTTP2/ECC fixtures + `run_tls_alpn.sh`/`run_http2.sh`; KATs/chains byte-identical.
- **Task 33 — Endian/LineWindow/CRC-framed state-upload (expanded):**
  - **Files:** Create `sf/src/std_endian.zig`, new fixtures `stdlib_endian_xmod`, `stdlib_state_frame_xmod` (pin +2); modify `sf/src/std_state.zig`, `sf/src/std_upload.zig`, `sf/src/std_stream.zig`, `sf/src/std_buf.zig`, `sf/src/std_file.zig`, `sf/src/std_wireguard.zig`; exclude `std_x509` (owned by 32). Update `scripts/stdlib/check_win32_bindings.sh` counts, README/QUICK_REF counts, expected pin.
  - **Interfaces/behavior:** `std_endian`: get/put U16/U32/U64 LE/BE, `eqBytes`, `hex8`, strict lowercase hex parser; preserve unchecked-offset caller discipline. `std_state`: exact text frame encode/parse helpers and binary CRC frame seal/check; preserve `StateIo`/`stateIoDefault`/`writeTextStateWith` and exact rollback/format; do not change error taxonomy. `std_upload`: remove local endian helpers, use `std_endian`/state frame helpers; preserve `UploadState`/`UploadIo`/`uploadStream`/`uploadStreamWith` and 18-byte layout/trailing-byte behavior. `std_stream`: shared `LineWindow` **pure decision helpers only** behind unchanged File/Socket/TLS readers/field layouts; preserve sync/async split, would-block, return aliasing, and leave the `std_stream` async-frame workaround functions untouched (explicit narrow carve-out from the do-not-refactor list). `std_buf`/`std_file`/`std_wireguard` wrappers keep public names/bytes.
  - **Steps/gates:** RED new fixture missing `std_endian`; implement and migrate; run targeted `run_fixtures` (`stdlib_buf_endian_xmod`, `stdlib_state_rollback_xmod`, `stdlib_upload_xmod`, `stdlib_time_sync_gate_xmod`, all `stdlib_stream_*_xmod`, `stdlib_tls_line_xmod`, `stdlib_endian_xmod`, `stdlib_state_frame_xmod`), `run_crypto_safe` targeted, `tier_common` 13/0, `tier_up` 11/0, `tier_arch` 9/0, `tier_time` 15/0 (3 pending), `tier_wall` 30/0; full `verify_stdlib` with updated binding counts and pin. Exact outputs unchanged; stream/TLS line goldens byte-identical.
- **Task 34 — Crypto boundary cleanup (expanded):**
  - **Files:** Create `sf/src/std_rsa.zig`; modify `sf/src/std_crypto.zig`, `sf/src/std_tls.zig`, `sf/src/std_x509.zig`, `sf/src/std_mlkem.zig`, `sf/src/std_pq_hybrid.zig`, `repro/mi_matrix/stdlib_rsa_verify_xmod/main.zig`; docs `sf/docs/std_lib/crypto.md`; binding counts/README/QUICK_REF. No cycle: `std_rsa` imports `std_crypto` for SHA; `std_crypto` must not import/re-export `std_rsa`.
  - **Interfaces/behavior:** Move `HashAlg`, hashData, big-int helpers, `rsaVerifyPkcs1v15`, `rsaVerifyPss` verbatim to `std_rsa` with identical signatures/errors/scratch/no alloc; update TLS/X509/fixture imports. Deduplicate SHA-384/512 state/update/pad core while preserving public names/layout/IV/final lengths and leaving `sha512Block`/`Sha512K` unchanged. Factor ML-KEM `parse`/`sampleNtt` rejection loop into one private helper preserving `ParseResult`, consumption order, trailing-byte carry, 168-byte squeeze. Derive `pq_hybrid` length constants from `mlkem` params preserving public lengths/arrays.
  - **Steps/gates:** RED move `stdlib_rsa_verify_xmod` import to `std_rsa` (missing module) + RED structural/compile probe for SHA/SampleNTT dedupe; implement; run targeted `run_fixtures` + `run_crypto_safe` (rsa, hash, mlkem core/kat, pq_hybrid, x509 pss/parse/verify/pq + all TLS/HTTP2), `run_tls_alpn.sh`, `run_http2.sh`, `tier_common`/`gem`/`irc`, full `verify_stdlib` with updated counts/pin. Expected outputs/KATs byte-identical.
- **Task 35 — Font/QR/clipboard/GFX PAL/GDI split (expanded):**
  - **Files:** Create `sf/src/std_font8x16.zig`, `sf/src/std_gfx_core_pal.zig`, `sf/src/std_gfx_px_pal.zig`, `sf/src/std_gfx_text_pal.zig`, `sf/src/std_gfx_clip_pal.zig`, `sf/src/std_clipboard_pal.zig`, `sf/src/std_gdi_capture_pal.zig`; modify `std_image.zig`, `std_resident.zig`, `std_resident_pal.zig`, `std_qr.zig`, `std_shell_clip.zig`, `std_shell_pal.zig`, `std_gfx_pal.zig`, `std_gdi_capture.zig`, `examples/z98/common/qr_bmp.zig`, `examples/z98/z98wall/wall.zig`, `examples/z98/undersanded/{render_art.zig,tests/art_test.zig,tests/px_core_test.zig}`; delete `examples/z98/undersanded/font8x16.zig`; create new fixtures `repro/mi_matrix/stdlib_font8x16_xmod`, `repro/mi_matrix/stdlib_qr_helpers_xmod`, `repro/mi_matrix/stdlib_clipboard_crlf_xmod`, `repro/mi_matrix/stdlib_gdi_capture_neutral_xmod` (each `main.zig`, `expected.txt`, `expected.rc` rc `0`), then update `scripts/stdlib/expected_dirs.txt` sorted (474 -> 478); update `scripts/stdlib/check_win32_bindings.sh` counts (+1 neutral `std_font8x16`, +6 `_pal` modules) and path classification/README/QUICK_REF. Keep the `CreateWindowExA` gfx declaration row owned by `std_gfx_pal.zig` facade (delegate implementations to leaf `_pal` modules) so Check 3 and the frozen binding-owner contract remain valid; if a declaration moves, update `check_win32_bindings.sh:283-289` and `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-design.md` in the same task. Update `scripts/stdlib/run_gfx_consumers.sh` lib refresh to copy all new/modified modules (`sf/src/std_gfx*.zig`, `std_font8x16.zig`, `std_clipboard_pal.zig`, `std_gdi_capture_pal.zig`, and any `std_shell_pal.zig`/related deps).
  - **Interfaces/behavior:** `std_font8x16.{GLYPH_COUNT,GLYPHS,drawText8x16}` exact bytes/behavior with `std_image` re-exports; `std_qr.cellDim(q: *const QrCode) usize` and `std_qr.moduleAt(q: *const QrCode, cx: usize, cy: usize) u8` (quiet-zone-aware cell coords) preserving `renderCells/renderMono`/zero-scale; `std_shell_clip.expandLfToCrlf(src: []const u8, out: []u8) ?usize` plus one Win32 helper in `std_clipboard_pal.zig` preserving owner/retry/cap/CRLF/filter differences; GFX PAL split into leaf core + px/text/clip `_pal` groups with `std_gfx_pal` facade re-exporting all public names and preserving `pal.State`/COM/vtable/Win9x layouts and no neutral Windows headers; GDI capture neutral API in `std_gdi_capture.zig` with Windows-only `std_gdi_capture_pal.zig`, no `@cInclude("<windows.h>")` in neutral module; exact owner declarations remain in `std_win32_shell`/`std_win32_gdi`.
  - **Steps/gates:** Write the four new fixtures first and confirm RED (missing `std_font8x16` module, missing `std_qr.cellDim`/`moduleAt`, missing `std_shell_clip.expandLfToCrlf`, neutral `std_gdi_capture` import/compile failure without Windows); fixture contracts: `stdlib_font8x16_xmod` imports `std_font8x16` directly, asserts `GLYPH_COUNT == 95`, FNV-1a over all 95x16 `GLYPHS` bytes `== 0xc64527e1`, direct `drawText8x16` RGBA output, and `std_image` re-export table/draw parity; `stdlib_qr_helpers_xmod` asserts `cellDim` v1 21->29 and v6 41->49, `moduleAt` every in-range cell matches `q.modules` interior with 4-cell zero quiet zone, and `renderCells` matches `moduleAt`; `stdlib_clipboard_crlf_xmod` asserts `expandLfToCrlf` empty/plain/leading/lone/consecutive LF/existing CRLF preserved/lone CR preserved/mixed input/exact-size output/one-byte-short `null`; `stdlib_gdi_capture_neutral_xmod` compiles/runs on Linux without `<windows.h>` and asserts `screen`/`screenMetrics` return `ScreenFailed`, `drawCursor` returns `CursorFailed`, and `release` clears fields. Then implement/migrate; run targeted `run_fixtures` (image font/resize, Qr encode/large/dib/ui order, clipboard filter, all four new fixtures), targeted `run_crypto_safe` on the four new fixtures, `run_gfx_consumers.sh` 7/7, `tier_common` 13/0, `tier_qr` 11/0 (3 pending), `tier_ui_gfx`, `tier_gfx`, `tier_edit`, `tier_edit_gui`, undersanded `tier_m9_px` 67/0, `tier_m10_assets` 77/0, `tier_m14_assets` if touched; app tiers shot/view/wall/clip/drop/res/ingest/gem/irc; Windows cross fixtures + `check_win9x_imports.sh <exe> 9x`; full `verify_stdlib` expecting pin `478/0`, crosscheck `10/10`, binding counts `122/121/17/104 = 86 public + 17 PAL + 1 data`; preserve asset ledger `F font8x16 95 16` and art/UI goldens.
- **Task 35A — freeze seed v179 (expanded):** after all P2/TLS stdlib tasks 31-35 pass focused/full gates, run v178 rotation procedure exactly: fresh `bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5post_v179`, archive/zip/lib-manifest checksums recorded, fixed point expected unchanged, update `release/seed/CHANGELOG.md` via exact archive invocation `bash scripts/seed/archive_seed.sh /tmp/p5post_v179/zig1_5_clean /tmp/p5post_v179/gen release/seed/zig1-seed.tgz --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip` (same positional form as v178, with generated paths verified), re-baseline 8-pin `--dump-c89` table in `docs/sf/QUICK_REF.md` and `scripts/compiler/gate_lower_depth.sh`, update seed/pin/lib-file counts and plan baseline to v179, verify clean rebuild closure hop1==hop2 and `gate_lower_depth.sh /tmp/p5post_v179/zig1_5_clean` OK; record exact fixture pin count and new std module/binding counts. No app source changes in 35A.
- **Task 35B — TLS app policy/probe/live validation (post-freeze, no stdlib edits; expanded):**
  - **Files:** `examples/z98/z98gem/main.zig`, `examples/z98/z98gem/tests/gem_test.zig`, `examples/z98/z98gem/tests/fixtures/server.bin` + any affected `known_hosts.ini` pins, `examples/z98/z98gem/tests/tier_gem.sh`, new status-60 response fixture `examples/z98/z98gem/tests/fixtures/status60.gmi`; `examples/z98/z98irc/{main,profile,client}.zig` + tests/tier, `examples/z98/z98tls/main.zig` + `tests/tier_tls_probe.sh`, `examples/z98/demo/tls_demo/tests/tier_tls.sh` (exact path; no `tier_tls` alias), docs `sf/docs/std_lib/tls.md`, `sf/docs/std_lib/x509.md`, app READMEs.
  - **Behavior/tests:** Set `offer_aes256=true` in gem/irc configs; update `gem_test.zig` recorder config to `offer_aes256=true` and deterministically re-record `tests/fixtures/server.bin` (and any affected TOFU pins) so app replay matches the new ClientHello; verify `tier_gem` baseline count after re-record. Keep `z98print`, `z9git`, `common/tls_http` at false unless operator expands scope (document). Implement `z98tls --probe --trust=ca|tofu` (default ca) printing `tlsLastAlert` diagnostics; handle Gemini status 60 distinctly and add focused gem test using `status60.gmi`; preserve TOFU host+port pins/hard block. IRC: concrete CAP LS 302 accumulation before CAP END, SASL PLAIN/free-nick, `--set-password`, remove silent `#z98` default in `profile.zig` in favor of `--join <#channel>` or explicit validated profile channel; tests for taken nick without password and missing-join rejection. Operator gates: local `openssl s_server -Verify 0` optional client cert accepted; `openssl s_server -Verify 1` required -> named `certificate_required`; live Libera/Gemini runs are operator evidence only. Gates: `tier_common`, `tier_gem`, `tier_irc`, `tier_tls_probe.sh` (set ZIG to v179 compiler), `demo/tls_demo/tests/tier_tls.sh`, targeted `run_tls_alpn.sh`/TLS fixtures; no `sf/src/**` edits. If live/post-freeze validation exposes a stdlib/TLS defect requiring `sf/src/**` edits, HARD STOP and ask operator v180 contingency or defer.

Task 42 final gate is amended accordingly: seed baseline is **v179** after Task 35A; P3 expansions and exact gates are below. Part C manual tasks follow Task 42.

### Phase 11 preflight — P3 (Tasks 36-41, Task 42, after P2/TLS and Task 36 gate)

Run before dispatching any P3 task (after the operator's own P3 gate; P2 completion/35B and Task 31 final seam are prerequisites). All tasks are expanded below; incompatible shared edits stop.

| Pair / task | Shared file or interface | Producer -> consumer | Finding / required ordering |
|---|---|---|---|
| Task 31 -> 36 | `std_http.HttpTransport/TransportFactory/CloseStatus`, `common/tls_http.zig`, `common/plain_http.zig` (new), `z9git/httpgit.zig`, `z9git/tests/mock_http.zig`, `tier_git.sh`, `emit_httpgit.sh` | 31 freezes close/pending seam; 36 consumes canonical factory plus Task 36's shared plain/TLS transport wrappers and removes local TLS/net state | Task 31 complete and all Task 31 transport gates green first; Task 36 updates z9git tests/mock (scripted mock retained, canonical factory type); any seam mismatch = HARD STOP/preflight update. |
| Task 35B -> P3 apps 36/40 | `z98gem/main.zig`, `z98irc/{main,profile,client}.zig`, `z98tls/main.zig`, app tests/tiers; z9git TLS policy | 35B runs post-v179; P3 apps rebase after 35B and must not rewrite 35B policy | Preserve `offer_aes256=true` gem/irc, `false` print/z9git/common; 35B no stdlib/seed edits; run tier_common/gem/irc/tls probe before/after. |
| Task 38 shot promotion -> z98res / consumers | `examples/z98/z98shot/shot.zig` core (`writeShot`, `writeShotPnm`, constants/errors/ShotConfig), `z98shot/main.zig`, `z98res/main.zig` + split modules, source-grep tiers `tier_res.sh`, `tier_res_launch.sh`, `tier_ingest.sh`, `tier_clip.sh` | Promote core + gate shot first; then split z98res and update imports/greps in same task | `tier_shot` 13/0 (2 pending), `tier_res` 12/0 (6 pending), `tier_res_launch` PASS, `tier_ingest` 36/0 (2 pending), `tier_clip` 39/0 (4 pending); keep assertions non-weakened. |
| Task 39 internal | `z9gb/dynarec/x86.zig` `Emit`, `dynarec.zig`, `tests/dynarec_test.zig`, dynarec smokes | All Emit literal sites updated together | `tier_dynarec`, `tier_dmg --gates`, `tier_smoke`, `tier_cgb --all`, `tier_win32`; no cross-task producer. |
| Task 40D z98irc | production `main.zig`/`client.zig`/`profile.zig` vs `tests/` transcript/replay harness; `server.bin`/`events.txt`/`profile.ini` | Transcript/replay only out of production; operator ruled no telemetry symbol exists | `tier_irc` baseline 35/0 after Task 35B (previously 30/0), credential hygiene; fixture recorder byte-stable; do not invent telemetry API. |
| Task 40E z98print | production `ipp_client.zig`/`main.zig` vs mock/replay harness; Task 31 transport seam; README exit table; no-CRT PE BSS | Split production/mock; keep reject/exit-4 documented; record pre-split static PE `.bss` and HARD STOP if post-split increases | `tier_print` baseline 51/0 (reconcile after harness split); pre/post `size`/`.bss` recorded; no numeric cap; any increase = HARD STOP to operator. |
| Task 40A -> Task 41 | `examples/z98/z9torr/{dht,pex}.zig` self-test extraction vs shared bencode helper refactor; `examples/z98/z9torr/tools/mock_peer.zig` test double | 40A runs first and removes production test code; 41 rebases bencode helper refactor onto self-test-extracted files; no parallel edits | Run `tier_dht` 4/0, `tier_pex` 11/0, `tier1_unit`, `tier1` 21/0, `tier1_cli` 16/0 after 40A and 41; shared-file overlap requires serial order. |
| Task 41 vs Part C | `docs/sf/manuals/**` (214 files), manual phase0 spec vs Task 41 docs cleanup | Task 41 MUST NOT edit `docs/sf/manuals/**` or the manual spec; codec manifest before Task 42; Part C only after Task 42 | `docs/sf/manuals/check.sh` stays green; manifest gate passes; no fixture pin move from Part C. |
| Task 42 ordering | v179 seed, final `expected_dirs.txt`, all P2/P3 fixtures, canonical kit script | 42 runs after P2/TLS + P3 + 35B; Task 35A owns last stdlib/seed change | Require v179; record actual pin/corpus/seed counts; HARD STOP if v179 missing/mismatched; update current docs/kit refs. |

### Phase 11 P3 task expansions

- **Task 36 — z9git decomposition (expanded):**
  - **Files:** Create `examples/z98/common/plain_http.zig` (shared app-level plain HTTP transport factory with caller-owned state; no stdlib/seed edits) and `examples/z98/z9git/{transport,state,checkout,log,pack_index}.zig`; modify `httpgit.zig`, `repo.zig`, `pack.zig`, `main.zig`, `tests/mock_http.zig`; update `README.md` dump md5 if changed (update `NOTES.md` only if present); keep `tier_git.sh`, `unit_store.sh`, `emit_httpgit.sh` assertions green.
  - **Interfaces:** `examples/z98/common/plain_http.zig` owns canonical `http.TransportFactory`/`HttpTransport` (Task 31 shape) plain-TCP open with caller-owned `PlainState { arena, timeout_ms, net_inited }`, explicit `init(state, arena, timeout_ms)`/`factory(state)`, and connect/read/write timeout semantics using z9git's existing `CONNECT_TIMEOUT_MS=15000`/`IO_TIMEOUT_MS=15000` (OOM preserved; net failures mapped consistently, no module-global timeout, no stdlib edit). `examples/z98/z9git/transport.zig` owns a composite per-URL dispatcher: `http://` -> `common/plain_http` factory, `https://` -> `common/tls_http.RealFactory` with the existing `ca_store.bin` search-path result preloaded via `x509.trustStoreLoad` into `rf.store` and `rf.store_loaded=true` (do not switch z9git to bundled `rootca.loadStore`), so redirects re-dispatch by scheme; remove local z9git `TransportFactory` duplicate and local TCP/TLS handshake/trust glue while preserving plain HTTP E2E and local `ca_store.bin` HTTPS semantics. `state.zig` owns State load/save/raw/have/complete/discovery/ref lists/request building; `checkout.zig` tree parse/preflight/materialize/remove/checkoutHead*/checkoutRefWith; `log.zig` author/date/printCommit/logRef; `pack_index.zig` idx parse/find/load/external-memory writer/sort/idxSynthesize/prefixFinalize/cache. Keep `repo.zig`/`httpgit.zig` facades preserving public entry names until all callers migrate. Update `tests/mock_http.zig` to canonical `http.TransportFactory`/`http.HttpError` `open_fn` (OOM preserved, other errors -> `ConnectFailed`) and canonical `CloseStatus`, while retaining its scripted mock server behavior (7-byte reads, chunked/abort/post_status/modes/request log/reuse); do not replace it with the generic `common/mock_http` mock.
  - **Steps/gates:** record baseline dumps; RED module/import + transport seam compile including plain `http://` timeout behavior and mock canonical factory type; split in order pack-index -> log -> checkout -> state -> transport; add shared `common/plain_http.zig` and composite dispatcher; update mock/tests; run `unit_store.sh`, `tier_git.sh` twice incl. Wine (baseline 205/0, including plain `http://` and local `ca_store.bin` HTTPS cases), `emit_httpgit.sh`, `tier_common` 13/0; sequential only.
- **Task 37 — z9play decomposition (expanded):**
  - **Files:** Create `examples/z98/z9play/playback.zig`, `wav.zig`; modify `main.zig`, `ui.zig`, `decoder.zig`, `flac.zig`, `tests/flac_test.zig`, `tests/setup_test.zig`/`bitreader_test.zig` as needed.
  - **Interfaces/behavior:** `playback.zig` owns shared mix/discard wrappers, volume/start/loop setup, backend selection/`Z9PLAY_WAV_OUT`, open/close/drain wrappers used by main/ui; `wav.zig` single `writeWavHeader`/open/write/drain/close/output path replacing duplicate `main.zig`/`platform/audio_wavfile.zig`; FLAC single bit-source seam + one residual/subframe/blockSize implementation; production `StreamBitReader` prefetch/recording semantics preserved; byte-slice `open/decode` remains test-only oracle (no production use) if Z98 constraints prevent full unification. Preserve `error.Truncated`/`error.BadFrame`, CRC-8 header recording, 5 OGG PCM/meta/setup goldens.
  - **Steps/gates:** RED duplicate/import checks; refactor; run `tier_info` 20/0, `tier_setup` 22/0, `tier_cli` 27/0, `tier_console` 11/0, `tier_math` 8/0, `tier_decode` 25/0 (PCM md5 `e7f24870ec03b924be1b8e55a1962fb3` size 352844), `tier_flac` 58/0 3x exact, `tier_audio` 27/0, `tier_tui` 39/0, `tier_stream` 19/0, `tier_win9x` 16/0; sequential; verify these exact current-tree counts before dispatch and record if unchanged.
- **Task 38 — z98res decomposition + z98shot core library (expanded):**
  - **Files:** Create `examples/z98/z98shot/shot.zig` core; thin `z98shot/main.zig`; create `examples/z98/z98res/{config,menu,qr,ingest,supervision}.zig`; thin `z98res/main.zig`; update `tier_res.sh`, `tier_res_launch.sh`, `tier_ingest.sh`, and `examples/z98/z98clip/tests/tier_clip.sh` source-grep module sets without weakening assertions; update README/NOTES.
  - **Interfaces/behavior:** `shot.zig` exports exact `SHOT_NAME`, `DEFAULT_OUTDIR`, `MAX_DELAY_MS`, `ShotError`, `ShotConfig`, `writeShot`, `writeShotPnm` using `std_file`/pixel-source (`pixel_source.zig`, `pixel_source_win.zig`)/`std_gdi_capture`/BMP/path83/shell deps only; z98res imports `shot.zig`, not main.zig. Split config/menu/QR/ingest/supervision keeping exact log strings/IDs/timer values (`WALL_TIMER_MS=21600000`, `INGEST_TIMER_MS=5000`, `INGEST_TIMER_ID=4`, menu/ingest/capture output) and DLL/res constraints.
  - **Steps/gates:** promote shot core -> gate shot -> split res -> update greps; run `tier_shot` 13/0 (2 pending), `tier_res` 12/0 (6 pending), `tier_res_launch` PASS, `tier_ingest` 36/0 (2 pending), `tier_clip` 39/0 (4 pending).
- **Task 39 — z9gb emitter state (expanded):**
  - **Files:** `examples/z98/z9gb/dynarec/x86.zig`, `dynarec.zig`, `tests/dynarec_test.zig`; update all `Emit` constructor sites in production/tests to use the `x86.emitInit` initializer.
  - **Interfaces/behavior:** Keep `Label` private; add `pub fn emitInit(code: [*]u8, cap: usize) Emit` in `x86.zig` (or equivalent public initializer) that returns `Emit` with `code`, `len=0`, `cap`, `epilogue: Label{ .at = undefined, .n = 0 }`, `helper_called=false`, `cur_pc=0`. Extend `Emit` (`x86.zig:30`) with `epilogue: Label`, `helper_called: bool`, `cur_pc: u16`; replace module globals `g_epilogue`/`g_helper_called`/`g_cur_pc` (`:85-87`) with `e.*`; `emitBlock` initializes/resets all fields including `epilogue` at entry; no cross-block state; keep code-cache separate from BSS and existing buffer-overflow/error reset behavior.
  - **Steps/gates:** RED interleaved two-emit/reentrant independence test; implement; update all constructors; run `tier_dynarec`, `tier_dmg --gates`, `tier_smoke`, `tier_cgb --all`, `tier_win32`; dynarec on/off parity/headless goldens unchanged.
- **Task 40 — Test seams and z98 app split (expanded):**
  - **40A z9torr:** Operator ruling: move test-only modes out of production binaries into separate harness executables; use protocol-level E2E PEX testing (no production test hook). Move `dht.zig:667-828` self-test + 256 KiB test BSS and `pex.zig:310-482` self-test + 2 MiB test BSS/hashes (`g_test_buf`/`g_hashes` at `pex.zig:320-321`; `pexInjectPeer` definition at `pex.zig:310-316`) to `examples/z98/z9torr/tests/{dht_selftest,pex_selftest}.zig`; remove `Z9TORR_PEX_INJECT`/`pexInjectPeer` from production `peer.zig` (`peer.zig:894-902`) and self-test env dispatch from production `main.zig`. Extend `examples/z98/z9torr/tools/mock_peer.zig` with a test-only `--pex-peer ip:port` option that sets the BEP10 extension bit `0x10` in `reserved[5]`, advertises `ut_pex` in its BEP10 extended handshake (`d1:md6:ut_pexi1eee`), and sends a canonical `ut_pex` extended message (message id 20, negotiated ext id, `d5:added6:<4-byte IPv4+2-byte big-endian port>e`) naming the second peer after handshake/bitfield/unchoke, exercising production PEX wire decode and dynamic spawn with no env/test branch in production. Update `tier_pex.sh` to build/run the separate `pex_selftest`/`dht_selftest` harnesses for Part A/self-test, and run production binary plus `mock_peer` for Part B1 control and Part B2 with `--pex-peer 127.0.0.1:$P_PEER_B` (remove `Z9TORR_PEX_INJECT`); update `tier_dht.sh`/`tier_pex.sh`/`tier1_unit.sh`/`tier1.sh`/`tier1_cli.sh`; gates `tier_dht` 4/0, `tier_pex` 11/0, `tier1_unit`, `tier1` 21/0, `tier1_cli` 16/0.
  - **40B z9edit:** Sound design: extract production editor state/UI/buffer/theme/save/event-step entry points into importable production module(s) under `examples/z98/z9edit/*.zig` so production `main.zig` is thin platform/window/CLI bootstrap; move `runSmoke/runLiveSmoke/runWheelTest/runKeyTest/runCtrlTest/runClipTest/runThemeTest/runThemePaint/runIdleTest` and all test flag dispatch/usage to `examples/z98/z9edit/tests/z9edit_harness.zig` importing those production modules; production `main.zig` removes test flags/usage and keeps real edit/window paths; update `tier_edit_gui.sh` to build/run production `main.zig` and the separate harness executable under Wine/Xvfb plus production import/RSS checks; preserve `WHEELTEST/CLIPTEST/KEYTEST/CTRLTEST/THEMETEST OK`, `READY`, save md5 `974243c97df614039f01da3b86c67b3c`; gates `tier_edit` 38/0, `tier_edit_gui` 69/0.
  - **40C z98gem:** Sound design: create importable production `transport.zig` (Addr/makeTlsConfig/initTls/open-close/srcRead/readResponse/fetch/redirect/TOFU hooks; no test replay/flags), `render.zig` (Line/Link/render/fold/token), `ui.zig` (widgets/modal/history/bookmarks/production events/theme) + thin `main.zig`; remove dead `testClientHello` export. Move replay/emit/test path into `examples/z98/z98gem/tests/gem_replay.zig` harness importing production modules; harness owns `g_test_mode`, `--test-events`, `replayEvents`, test emit/final/dump helpers, and `server.bin` replay; production drops `--test-events`/replay flags and branches; `gem_test.zig` remains fixture recorder; update `examples/z98/z98gem/tests/tier_gem.sh` to build/run harness for replay cases and production for normal paths; keep committed fixture bytes stable per Task 35B; gate `tier_gem` 30/0 baseline (reconcile after harness split), `tier_common` 13/0.
  - **40D z98irc:** Operator ruling: separate harness, transcript/replay only; no telemetry symbol exists and do not invent one. Sound design: production `profile.zig` removes test `scenario` field/parser; production `main.zig` removes `g_test_mode`/`--test-events`/test send/replay/emit branches and retains normal profile/TLS/UI; `client.zig`/`profile.zig` expose only production protocol entry points needed by harness. `examples/z98/z98irc/tests/z98irc_replay.zig` owns `testSend`, `selectSection`, `testBootstrap`, `replayEvents`, `emitSends/emitRingEdge/emitIsupport/emitFinal`, test profile scenario parsing (default `full`), and event/send output, importing production protocol modules; `tier_irc.sh` builds/runs harness and recorder; preserve `IRC ...` lines, `tier_irc` 35/0 baseline (previously 30/0), committed fixture bytes, and credential hygiene.
  - **40E z98print:** Operator ruling: separate harness, keep reject/exit-4 documented, BSS hard stop. Sound design: `ipp_client.zig` defines explicit caller-owned `TransportProvider` seam (state + open-by-scheme, IPPS peer fingerprint/not-after, continue-wait factory) replacing `test_mode`/mock fields; production provider wraps real `openPlain`/`openTls` + `tls_http` fingerprint/not-after/continue-wait/plain wait; harness provider wraps `common/mock_http` + fixed test fingerprint/not-after + testWait. Extract production UI/app command/event/render/session entry points into importable production module(s) under `examples/z98/z98print/` as needed so production `main.zig` is thin bootstrap and harness exercises the same production code; remove `common/mock_http.zig` import and `test_mode/script_buf/exchanges/mock`, `beginTestScript`, `testWait`, `selftestContinueTimeout`, test branches/commands/events from production; move mock/replay/self-tests/test events/emit to separate harness executable `examples/z98/z98print/tests/z98print_harness.zig` importing production `ipp_client.zig`/format/UI modules; update `tier_print.sh` to build/run harness for recorded cases and production for normal path/import/BSS. Keep no pagination; preserve text >60-line, PS-only image, truncated/trailing image, oversized file rejects at exit 4 and timeout/cancel exit 1; update `README.md` exit table. Record pre-split production no-CRT PE `.bss` via `cross_nocrt.sh` build + `i686-w64-mingw32-size`/`objdump -h .bss` (source has ~34.7 MB static arrays); after split rebuild production PE and compare; **any increase = HARD STOP to operator** (no numeric cap). Gates `tier_print` 51/0 baseline (reconcile after harness split), import gates.
  - Note: 40C/40D must preserve Task 35B TLS policy and fixture recorder bytes; 40E uses Task 31 seam; all production binaries drop test-only flags/self-test env hooks and harnesses are separate executables.
- **Task 41 — Stale demos/docs/corpus (expanded):**
  - **Files/behavior:** Create `examples/z98/z9torr/bencode_util.zig` exporting shared bencode/dict find/resume/canonical helpers; replace duplicates in `dht.zig`, `pex.zig`, `resume.zig`, `tracker.zig`, `torrent.zig` (no `sf/src/std_bencode.zig`). Game of Life: extract `examples/z98/game_of_life/life.zig`, thin `main.zig`/`main_lin.zig`, update NOTES/README recipe/md5. mud_server: drain all complete lines before suspend in `main.zig:244-277`; update NOTES/README/demo README; keep canonical demo session outputs. LZW: centralize completion path, move `defer` registration to start, remove double errdefer report, update `NOTES.md` (BANANA expectation there) and README; its stale `run.sh` is removed/rewritten through the shared runner replacement rather than edited standalone. Demo harness/docs: replace/delete 10 stale `examples/z98/*/run.sh` + `examples/run_all_examples.sh` with one shared seed-zig1 smoke runner; update current docs (bootstrap manual paths, AGENTS seed, QUICK_REF refs); **exclude `docs/sf/manuals/**` and the manual phase0 spec** (Part C ownership); do not rewrite frozen audit/spec history. Codec corpus: create committed sorted SHA-256 manifest `scripts/fixtures/codec_corpus.sha256` over existing tracked fixture files under `examples/z98/z9play/testdata/`, `examples/z98/z9torr/testdata/`, `examples/z98/z9zstddecomp/`, `repro/mi_matrix/stdlib_zstd_{basic,cross,dict_basic,dict_entropy,dict_hist,dict_mismatch,dict_raw}_xmod/`, `repro/mi_matrix/stdlib_lz4_{basic,cross}_xmod/`, `repro/mi_matrix/stdlib_deflate_{corrupt,dynamic,gzip,multiblock,raw,toosmall,used,zlib_basic}_xmod/`, `examples/z98/z98view/tests/fixtures/`, `examples/z98/z98shot/tests/fixtures/` plus small committed reference vectors in `scripts/fixtures/codec_corpus/` (compressed bytes + expected decoded output); add `scripts/check_codec_corpus.sh` to verify hashes and deterministic decode via existing fixture/tier commands; **no external fetch**, no new `stdlib_*` fixture dir/expected pin change.
  - **Gates:** `tier1_unit`, `tier1`, `tier_dht` 4/0, `tier_pex` 11/0, z9torr/z9play/z9zstddecomp tiers unchanged; Game of Life both roots; mud session canonical outputs; LZW round-trip; `bash scripts/check_codec_corpus.sh`; `docs/sf/manuals/check.sh` green; credential hygiene.
- **Task 42 — Part B final gate (expanded):**
  - **Precondition/files:** Run only after P2/TLS (31-35/35A/35B) and P3 (36-41) complete and operator has approved; seed must be v179 built at `/tmp/p5post_v179/zig1_5_clean` (or operator-approved path) from `release/seed/zig1-seed.tgz`; exact fixture pin count updated by P2/P3 tasks; canonical kit `scripts/win32_cross/prepare_p5_all_kit.sh` updated to v179 and its m2/m4 dependencies inlined; delete tracked `scripts/win32_cross/prepare_p5_m2_kit.sh`, `prepare_p5_m3_kit.sh`, `prepare_p5_m4_kit.sh` (operator ruling; first update current refs in QUICK_REF/tech docs/lin_bin/NOTES; historical plans/specs/SDD files remain frozen).
  - **Exact gates (sequential):** build v179 via `bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5post_v179`; verify archive/zip/lib checksums, fixed point, kit/seed docs; `bash scripts/stdlib/verify_stdlib.sh "$ZIG"` (run_fixtures full discovery pin equality + crosscheck 10/10 + updated `check_win32_bindings.sh`); `bash scripts/stdlib/run_crypto_safe.sh "$ZIG"`, `run_gpa_safe.sh "$ZIG"` (9/9), `run_ecc_safe.sh "$ZIG"`, `run_phase33_safe.sh "$ZIG"` (explicit 3-dir invocation from Task31), `run_tls_alpn.sh "$ZIG"`, `run_http2.sh "$ZIG"`, `run_async_io.sh "$ZIG" net` and `tlsio`; `bash scripts/check_emit_support.sh "$ZIG"` (9/9), `bash scripts/compiler/check_owc_generated_c.sh "$ZIG" --out /tmp/p5_owc --limit 65535`, `bash scripts/compiler/check_c_string_literal_len.sh --limit 4096 /tmp/p5_owc`, `bash scripts/compiler/check_shellapi_order.sh "$ZIG"`, `sh scripts/compiler/gate_strict_c89.sh "$ZIG" repro/mi_matrix/main_errunion_init_xmod/main.zig`, `bash scripts/compiler/gate_warn_clean.sh "$ZIG"`, `bash scripts/compiler/gate_owc_conventions.sh "$ZIG"`, `bash scripts/compiler/gate_lower_depth.sh "$ZIG"` OK; use `scripts/corpus/classify "$ZIG" /tmp/corpus.txt` and `scripts/corpus/w3000_census.sh` as available; run all relevant app tiers sequentially (`tier_common`, `tier_arch`, `tier_sky`, `tier_up`, `tier_res`, `tier_res_launch`, `tier_ingest`, `tier_shot`, `tier_view`, `tier_wall`, `tier_wall_fetch`, `tier_clip`, `tier_drop`, `tier_time`, `tier_qr`, `tier_gem`, `tier_irc`, `tier_print`, `tier_edit`, `tier_edit_gui`, `tier_gfx`, `tier_ui_gfx`, `tier_git`, z9play tiers, z9torr tiers, z9gb tiers, z9dbg, etc. with exact recorded baseline/pass counts and truthful PENDING/SKIP); `bash scripts/check_codec_corpus.sh`; update `prepare_p5_all_kit.sh` v177 strings to v179 and make it report/assert exact wrapper count (v177 reference 102; re-baseline for v179 module set) and generated-C/H count; run canonical `prepare_p5_all_kit.sh`; then assert exact kit counts: 17 apps/17 prebuilt/17 source, wrapper count equal to newly recorded v179 count, generated-C/H count equal to newly recorded post-P2/P3 count (do not hardcode old v177 1452; record the new count after all module splits), and `scripts/win32_cross/check_win9x_imports.sh` passes 17/17 built executables; record final seed/pin/corpus/module counts, kit checksums, and any truthful pending items. Task 42 makes no Part C manual edits.

### Phase 12/Part C preflight — manual presentation refinement (Tasks 43-48, after Task 42)

Manual tasks touch only `docs/sf/manuals/**` and `docs/superpowers/specs/2026-09-20-z98-manual-phase0-design.md` (Task 43 only); no `sf/src/**`, `scripts/**`, `repro/**`, `release/seed/**` edits. Every task runs the manual build/check gates below and must not edit `dist/` by hand (generated, gitignored). Target baseline: IE 4.01/NN4 compatibility; IE5/Win98SE-safe progressive enhancement only if it cannot degrade older engines. Preflight before Task 43 and re-check affected rows before each manual task:

| Pair / task | Shared file or interface | Producer -> consumer | Finding / required ordering |
|---|---|---|---|
| 43 -> 44-48 | `docs/superpowers/specs/2026-09-20-z98-manual-phase0-design.md`, `docs/sf/manuals/README.md`; style guide `pages/en/vol4-24-html-style.html` owned by 44/46 | 43 defines amended contract; 44-48 implement it | 43 first; contract states old HTML 4.0/ISO-8859-1/no-div/CSS1 restrictions (incl. no `display` except `none`, no `page-break`/`@page`/`overflow`/`max-width`, no `display:block`, use table/`<br>`, no `<div>`, use `<center>`/table alignment) + generator/includes exception + fixed 760/170/590 two-column table layout + table-based equivalents + IE4/NN4 baseline; 44 updates README; no task may reinterpret into HTML4.01/UTF-8/div/CSS2. If an exception is truly needed, HARD STOP and ask operator. |
| 44 -> 45-48 | `docs/sf/manuals/pages/en/**`, `pages/root/**`, `inc/**`, `build.sh`, `check.sh`, `check.py`, `en/` static assets | 44 owns generator/includes/skeleton/source migration; later tasks edit page bodies/CSS/JS/checker | 44 migrates 113 `en/*.html` to `pages/en/*.html` and 3 root pages to `pages/root/{index,readme,todo-figures-list}.html`; old `en/*.html` and root HTML sources removed/moved; builder emits `dist/en/*.html` + `dist/*.html` and substitutes `{{BASE}}` (`""` for en, `"en/"` for root) so both URL prefixes resolve; 45-47 edit `pages/en/*.html`/`pages/root/*.html`, not `en/*.html` or `dist/`; `build.sh` output contract stable after 44. |
| 44/45/46/47/48 -> `check.py`/`check.sh` | checker scans generated `dist/` and source rules | 44 adds generator/build/source checks; 46 adds apparatus checks; 47 adds code/callout/figure checks; 48 finalizes JS/search/print/robustness checks | All edits strictly sequential; each task runs `build.sh` + `check.sh` green before commit; no relaxing old restrictions. Task 44/45 add negative checker tests/tokens for `@page`, `overflow`, `max-width`, `page-break*`, `display` other than `none` (including `display:block`), plus existing forbidden tokens. |
| 45 -> 46/47 | `en/z98.css`, `en/z98-print.css` class contract (table-based classes, `.cur`, label bars, callouts, `.fig`, `.ext`, `.extmark`) | 45 defines CSS selectors; 46/47 use only those classes on table/td/tr markup | 45 before 46/47; no `<div>`/CSS2/overflow/page-break replacements and no `display:block` (use table cells/`<br>`); print provenance (breadcrumb/seed) visible through CSS1 only; fixed 760/170/590 table scrolls at 640x480. |
| 46 -> 47 | `pages/en/*.html`, `pages/root/*.html` page bodies | 46 structural/apparatus wave; 47 code/callout/reference/figure wave | Strictly sequential on same page files; 47 rebases after 46; no parallel implementers; both gates run `build.sh`+`check.sh`. |
| 48 -> final | `en/doc.js`, generated `dist/en/search-data.js`, print CSS, build/check | 48 verifies/fixes JS/search/robustness and runs final manual gate | Task 48 makes NO `pages/en/*.html` or `pages/root/*.html` edits; if a check fails, HARD STOP and route follow-up to Task 46/47. Seed banner data file emits v179 identity and is one update point for future rotations. |

### Phase 12/Part C manual adaptation and task scopes

Adaptation rules (binding; where the refinement conflicts, these win):
- Keep `<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.0 Transitional//EN">`, `<meta http-equiv="Content-Type" content="text/html; charset=iso-8859-1">`, `lang="en"`, no `<div>` anywhere, no inline `<style>`, CSS1-only external stylesheets, no `page-break*`, `@page`, `@media`, `position`, `overflow`, `max-width`, `display` other than `none`, `rgba?(` or other forbidden tokens in `check.py`; keep English-only language bar/site. Target IE 4.01/NN4 compatibility; allow IE5/Win98SE progressive enhancement only when ignored harmlessly by older engines; do not follow CSS standard labels blindly at the cost of era-browser compatibility. All layout/apparatus markup is tables/rows/cells or HTML presentational attributes (e.g. `<center><table width="760" border="0" cellpadding="0" cellspacing="0">`, 170px sidebar + 590px body cells with `gfx/spacer.gif`; 640x480 scrolls window rather than adding a 640 variant); no `<div>`; no `display:block`; use tables/`<br>` for label bars/steps/provenance; use `<center>`/table alignment. Amend old design spec layout rule to this 760/170/590 two-column frame.
- Adopt palette, 6pt rhythm, label-bar code blocks, table-based callouts/reference structures, figure captions/alt/name+id, breadcrumb/seed/step-nav/heading ids, print provenance, robustness matrix, deterministic generator; adapt CSS2 print/page-break/overflow/display:block suggestions to omitted rules, CSS1 equivalents, table cells, or `<br>`. Do not add exceptions without operator ruling.
- Generator/includes architecture: `pages/en/<name>.html` holds 113 English page bodies and `pages/root/{index,readme,todo-figures-list}.html` holds 3 root entry bodies; `en/vol4-24-html-style.html` moves to `pages/en/vol4-24-html-style.html`; `inc/{lang,nav,nav-v1,...nav-v5,foot}.html` holds shared chrome; `build.sh` splices includes + skeleton, substitutes `{{BASE}}` (`""` for `pages/en`, `"en/"` for `pages/root`), sets per-page current marker, builds generated `dist/en/search-data.js` with `<`, `>`, `&`, `\`, `"` escaping, emits `dist/en/*.html` + `dist/*.html` (plus static assets cp from `en/`); removes old `en/*.html`, old tracked `en/search-data.js`, and root HTML sources; `check.py` validates built `dist/` pages/source-template rules and 116-page bijection. README updated by Task 44.
- `doc.js` stays one hand-authored <=2048-byte file with four existing functions; verify `getElementById("toc")`, `all["q"]`, `all["results"]`, `onload="preload()"`, both `name` and `id` on rollover buttons, escaped search data; no browser sniffing/external calls.

- **Task 43 — manual presentation contract amendment:** modify `docs/superpowers/specs/2026-09-20-z98-manual-phase0-design.md` (amendment section retaining old restrictions including no `display` except `none`, no page-break/overflow/display:block/div + generator exception + 760/170/590 fixed table layout + IE4/NN4 baseline + table equivalents), `docs/sf/manuals/README.md`; gate `bash docs/sf/manuals/check.sh` still OK; commit `docs(manual): amend presentation contract`.
- **Task 44 — manual source tree, includes, builder and checker:** create `pages/en/`, `pages/root/`, `inc/`, `en/gfx/spacer.gif`; migrate 113 `en/*.html` to `pages/en/*.html` and `index.html`/`readme.html`/`todo-figures-list.html` to `pages/root/`; remove old HTML source files; rewrite `build.sh` to splice skeleton/includes with `{{BASE}}` prefix substitution (`""` en, `"en/"` root), set current marker, remove old tracked `en/search-data.js`, build generated `dist/en/search-data.js`, emit `dist/en/*.html` + `dist/*.html` deterministically and copy static assets; update `check.sh`/`check.py` to validate built `dist/` under old restrictions + frame/source/current-marker/116-page bijection rules, adding forbidden tokens `@page`/`overflow`/`max-width`/`page-break*`/non-`none` `display` (including `display:block`) with negative self-tests; update README and `pages/en/vol4-24-html-style.html` for table/center/`<br>` patterns; remove/untrack the currently tracked generated artifact `docs/sf/manuals/dist/en/vol4-21-diagnostics.html` so `git ls-files docs/sf/manuals/dist` is empty and `dist/` remains generated/gitignored; gate build twice deterministic + check OK + `git ls-files docs/sf/manuals/dist` empty; commit `build(manual): generate pages from includes`.
- **Task 45 — manual CSS pair adaptation:** modify `en/z98.css`, `en/z98-print.css` for adapted palette/typography/6pt rhythm/label-bar/table callouts/reference/figure/ext classes and CSS1 print provenance; no `<div>`/CSS2 forbidden tokens/page-break/overflow/display:block; use table cells/`<br>`; add negative CSS token check coverage with Task 44 checker tokens; gate build/check OK; commit `style(manual): adopt refinement CSS within CSS1`.
- **Task 46 — manual structure/apparatus wave:** edit `pages/en/*.html` and `pages/root/*.html` for breadcrumb, seed identity banner (one data file; v179 values), heading ids, in-page step nav, top+bottom nav, current-page marker generated by builder, callouts table classes (`note/warn/stop/divergence/planned`), external link mark; extend checker; gate build/check OK; commit `docs(manual): add manual apparatus`.
- **Task 47 — code/callout/reference/figure wave:** edit `pages/en/*.html` and `pages/root/*.html` to use label-bar table code blocks (COMMAND/OUTPUT/path/RESULT; `$ ` prompt preserved; output never re-wrapped), table-based reference `<dl>`/data tables/signature blocks, figure caption/alt/name+id rules, nav button `name`+`id`; extend checker; gate build/check OK; commit `docs(manual): add code and reference presentation`.
- **Task 48 — manual JS/search/print/robustness verification and final gate:** verify/fix `en/doc.js` (four functions, <=2048 bytes, identifiers/preload/swap/search), search escaping in generated `dist/en/search-data.js`, print provenance, and static `check.py`/`check.sh` checks for CSS-off/JS-off/images-off structure, all 116 pages present in `dist/` with identical frame, both URL prefixes resolving, and no forbidden tokens; mark 16-colour/NN4/640-800-1024-1440 visual rendering rows as operator/browser evidence (PENDING, not claimed from static checker). Task 48 does not edit `pages/en/*.html` or `pages/root/*.html`; any failure there is HARD STOP routed to Task 46/47 follow-up. Run `build.sh` twice byte-deterministic + `check.sh` OK; commit `docs(manual): finalize refinement verification`.

