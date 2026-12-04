# Z98 P5-M1 Trusted Base Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the M1 trusted base: UTC clock rescue over SNTP, rollback-safe time state, a classical root trust store, QR encoding, BMP export, and the `z98time`/`qrtool` tools.

**Architecture:** Stdlib work lands first: `std_time` extensions, `std_sntp`, `std_state`, `std_time_sync`, `std_rootca`, `std_qr`, and `std_bmp`, each with a focused fixture. After the last stdlib change, run the full stdlib gate once, rotate seed v157, then build the apps against that seed. App work cannot change stdlib; a stdlib defect reopens the stdlib phase.

**Tech Stack:** Z98 C89, existing `std_net` UDP/resolve, `std_x509.TrustStore`, `std_crypto.crc32`, `std_file`, no-CRT Win9x PE32, MinGW cross-build, existing seed/test/archive scripts.

**Spec:** `docs/superpowers/specs/2026-12-04-z98-p5-m1-trusted-base-design.md`

## Global Constraints

- **Self-contained:** this plan and its spec are the authority. No external roadmap/milestone text file is required.
- **Stdlib first:** no app work until the stdlib freeze and seed v157 rotation.
- **Focused testing:** during stdlib work run only the changed library's fixture(s). Do not run the full stdlib gate after each module.
- **Full gate once:** after all M1 stdlib changes are frozen, run `scripts/stdlib/verify_stdlib.sh` once, then rotate the seed.
- **App order:** apps build against seed v157. If app work changes stdlib, return to the stdlib freeze, rerun focused + full gate, and rotate a new seed.
- **No external committed tooling:** external generators/oracles may be used transiently; commit only Z98 tests, goldens, and stdlib data. Record tool/version/command in `sf/docs/tech_docs/14_p5_tool_suite.md` or M1 notes.
- **Root CA:** use the full 118-anchor / 55,710 B existing bundle; refresh only if validity/coverage requires it.
- **No CRT:** shipped PE32 tools must not import `MSVCRT.DLL`; `check_win9x_imports.sh ... 9x` must pass.
- **Hardware signoff:** after implementation, full gates, seed rotation, and docs, STOP for operator Win98 signoff. No merge or push before it.
- **No destructive git.**
- **No app-level game work.** M1 is the tool suite only.
- **TDD:** stdlib tasks write the failing focused fixture first, implement minimally, run focused GREEN, and commit. App tasks add their focused tier in the same task before commit; they may implement the app surface first because no app exists yet.

## Review Focus

- **SNTP clock rescue:** an invalid 1998 clock must still produce a correct server sample; era-2036, KoD, bad mode, bad stratum, and bad originate must reject deterministically.
- **No host-clock mutation in CI:** civil/classify tests must not call the real setter; Win9x hardware proves the actual `SetSystemTime`.
- **Rollback safety:** injected rename/write failures must leave the old state intact and restore `.bk`.
- **QR correctness:** the committed matrix golden must come from an independent reference; 53 bytes must encode, 54 must fail with no partial BMP.
- **BMP byte layout:** 1-bit MSB-first and 24-bit BGR rows must have exact headers, bottom-up order, and 4-byte padding.
- **Seed freeze:** the full stdlib gate and seed rotation run once after the last stdlib change; app work must not silently rotate or rerun it.
- **Windows-only `--show`:** `qrtool --show` is a Windows path; native CI must test QR/BMP core without `std_gfx`.

---

### Task 0: Preflight and baseline

**Files:**
- Create: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Read: `sf/src/std_time.zig`, `sf/src/std_time_pal.zig`, `sf/src/std_net.zig`, `sf/src/std_file.zig`, `sf/src/std_crypto.zig`, `sf/src/std_x509.zig`, `sf/src/std_tls.zig`
- Read: `examples/z98/demo/tls_demo/ca_store.bin`, `examples/z98/demo/tls_demo/caconv/README.md`

**Interfaces:**
- Produces: baseline compiler path/md5, current seed facts, CA bundle provenance, and the external-oracle policy note used by later tasks.

- [ ] **Step 1: Record repository state.** Record `zig1_start` HEAD, seed version, fixed point, and clean/dirty status.
- [ ] **Step 2: Build the work compiler.**

```sh
rm -rf /tmp/p5m1_work
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m1_work
ZIG=/tmp/p5m1_work/zig1_5_clean
md5sum "$ZIG"
```

- [ ] **Step 3: Verify existing UDP/time/trust surfaces.** Record the exact existing functions and signatures listed in spec §5. Do not add a second UDP or DER-root layer.
- [ ] **Step 4: Record the CA bundle.** Record `ca_store.bin` size and anchor count from `caconv/README.md`; record that the bundle is 118 anchors / 55,710 B and 55,710 <= 64 KB.
- [ ] **Step 5: Write the external-oracle policy.** In `sf/docs/tech_docs/14_p5_tool_suite.md`, state that external tools are allowed only for oracle generation/verification, are never committed, and that only Z98 tests/goldens/data are committed.
- [ ] **Step 6: Commit docs only.**

```bash
git add sf/docs/tech_docs/14_p5_tool_suite.md \
  docs/superpowers/specs/2026-12-04-z98-p5-m1-trusted-base-design.md \
  docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md
git commit -m "docs(p5m1): add M1 tooling and oracle policy"
```

---

### Task 1: `std_time` UTC setter, civil conversion, validity

**Files:**
- Modify: `sf/src/std_time.zig`
- Modify: `sf/src/std_time_pal.zig`
- Create: `repro/mi_matrix/stdlib_time_civil_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_time_civil_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_time_civil_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: existing `std_time` read clocks and `std_time_pal`.
- Produces: spec §8.1 `TimeError`, `SystemTime`, `setWallClockUnix`, `unixToSystemTime`, `systemTimeToUnix`, `isPlausible`, `daysFromCivil`, `civilFromDays`, `weekday`, plus the `WinSystemTime` marshalling struct.

- [ ] **Step 1: Write the failing fixture.** Emit exactly:

```text
0 1970-01-01 4
946684800 2000-01-01 6
1767225600 2026-01-01 4
2082758400 2036-01-01 2
2147483647 2038-01-19 2
roundtrip=ok
```

Also reject month 13/day 32/hour 24. Expected stdout is literal; expected rc is 0. Do not call `setWallClockUnix` in the fixture. Before RED, add `repro/mi_matrix/stdlib_time_civil_xmod` to `scripts/stdlib/expected_dirs.txt`; the harness rejects unpinned fixture dirs even in explicit mode.

- [ ] **Step 2: Run focused RED.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_time_civil_xmod
```

Expected: FAIL because the new API is absent.

- [ ] **Step 3: Implement the API.** Use Hinnant `days_from_civil`/`civil_from_days`. Bound Unix to `0..2147483647`. Validate calendar fields before conversion. In `std_time_pal.zig`, declare the exact Win32 layout `WinSystemTime` (eight `u16` fields: year, month, day_of_week, day, hour, minute, second, millis) and `pub extern "stdcall" fn SetSystemTime(lpSystemTime: *const void) i32;`; add POSIX `settimeofday` as `extern "c"`. In `setWallClockUnix`, marshal the portable `SystemTime` into `WinSystemTime` and pass `@ptrCast(*const void, &wst)` so the C `void*` conversion is warning-clean; never cast the portable struct directly. Do not edit `std_time_prelude.h` or `emit_support.zig`: `windows.h` and `sys/time.h` already declare the OS calls, and the prelude is emitted from `sf/src/emit_support.zig`. Keep `highRes` read-only and untouched.

- [ ] **Step 4: Run focused GREEN.** Same command; expected PASS and exact stdout.

- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_time.zig sf/src/std_time_pal.zig \
  repro/mi_matrix/stdlib_time_civil_xmod scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add UTC time setter and civil conversion"
```

---

### Task 2: `std_sntp` on existing UDP

**Files:**
- Create: `sf/src/std_sntp.zig`
- Create: `repro/mi_matrix/stdlib_sntp_parse_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_sntp_parse_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_sntp_parse_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_net.init`, `std_net.udpBind`, `std_net.udpSetTimeout`, `std_net.resolve`, `std_net.udpSendTo`, `std_net.udpRecvFrom`, `std_net.close`; `std_time.highRes`/`highResFreq`/`wallClockUnix`.
- Produces: spec §8.2 `SntpError`, `SntpSample`, `queryOnce`, `queryBest`, `selectBest`, `parseResponse`.

- [ ] **Step 1: Write fixed packet vectors.** Use a 48-byte request whose transmit is the NTP encoding of `unix=1767225600` (2026-01-01). Build:
  - valid era-0 response: LI=0, VN=4, Mode=4, Stratum=2, originate = request transmit, transmit = `unix=1767225600`, fraction 0; expect accept with `unix=1767225600`;
  - valid era-1 response: `ntp_sec=0x00000000` (2036-02-07), fraction `0x00000001` so the transmit timestamp is nonzero; same fields; expect accept;
  - stratum 0 KoD: same but Stratum=0; expect `KissOfDeath`;
  - bad mode (3), bad stratum (16), zero transmit, zero originate, mismatched originate, and `ntp_sec` outside 1970-2038; expect the documented errors.
No live network. Before RED, add `repro/mi_matrix/stdlib_sntp_parse_xmod` to `scripts/stdlib/expected_dirs.txt`; the harness rejects unpinned fixture dirs even in explicit mode. Add a pure `selectBest` case with unix 10, 12, 14 and assert 12; with 1700000000, 1767225600, 1767225601, 1767225602 assert 1767225600 is discarded and the result is 1767225601. (Without outlier removal the lower median is 1767225600, so the test discriminates.)

- [ ] **Step 2: Run focused RED.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_sntp_parse_xmod
```

- [ ] **Step 3: Implement.** Build the 48-byte request; convert local wall time to NTP; call `std_net.init` once per query path and `defer std_net.cleanup()`, including error exits; resolve via `std_net.resolve` and convert the low-byte-first `u32` exactly as `a = v & 0xff, b = (v >> 8) & 0xff, c = (v >> 16) & 0xff, d = (v >> 24) & 0xff` (a unit case: `127.0.0.1` -> `0x0100007F`); send to port 123; receive with timeout; validate; compute `rtt_ms` from `highRes`; compute `unix` from server transmit + half RTT; implement era pivot, five-minute outlier rejection, and median selection in `queryBest`.

- [ ] **Step 4: Run focused GREEN.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_sntp_parse_xmod
```

- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_sntp.zig repro/mi_matrix/stdlib_sntp_parse_xmod \
  scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add SNTPv4 client"
```

---

### Task 3: `std_state` CRC rollback writer

**Files:**
- Create: `sf/src/std_state.zig`
- Create: `repro/mi_matrix/stdlib_state_rollback_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_state_rollback_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_state_rollback_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_crypto.crc32`, `std_file.writeAll/readAll/exists/remove/rename`.
- Produces: spec §8.3 `StateError`, `writeTextState`, `readTextState`, `crc32`.

- [ ] **Step 1: Write the failing fixture.** Use a temp directory. Cases: write/read round-trip; corrupt CRC returns `CrcMismatch`; inject failure only on the commit rename (the `.tp` sibling -> `path`) so the `.bk` rollback rename succeeds; missing file returns `ReadFailed`. Use the `std_state.zig` fault-injection seam (`fs_write`/`fs_remove`/`fs_rename`, spec §8.3), not a test-local copy. Before RED, add `repro/mi_matrix/stdlib_state_rollback_xmod` to `scripts/stdlib/expected_dirs.txt`.

- [ ] **Step 2: Run focused RED.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_state_rollback_xmod
```

- [ ] **Step 3: Implement** the exact 7-step write sequence in spec §8.3. Use lowercase 8-hex CRC in `hash=0x........`. Use extension-replacing `.tp`/`.bk` siblings (8.3-safe). Re-read and verify `.tp` before any rename. Remove stale `.bk`; rollback on commit failure.

- [ ] **Step 4: Run focused GREEN.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_state_rollback_xmod
```

- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_state.zig repro/mi_matrix/stdlib_state_rollback_xmod \
  scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add rollback-safe text state"
```

---

### Task 4: `std_time_sync` policy and gate

**Files:**
- Create: `sf/src/std_time_sync.zig`
- Create: `repro/mi_matrix/stdlib_time_sync_gate_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_time_sync_gate_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_time_sync_gate_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_time` (read/set/civil), `std_sntp`, `std_state`.
- Produces: spec §8.4 types and functions, including pure `timeClassify`, arena-taking `timeStatus`, and `timeStateRead`.

- [ ] **Step 1: Write the failing fixture.** Test pure `timeClassify`: 1998 invalid; plausible ready; regressed below `last_good - slack` invalid. Test `timeStatus` for manual/last-good approximate. Test `timeEnsure` returns `approximate` only after an SNTP failure with `allow_approximate=true` and a manual/last_good state (no live network; use the early/manual path). Also test `timeStatus`/`timeStateRead` read a state file through an arena. Do not test the SNTP-success path or the real host clock. Before RED, add `repro/mi_matrix/stdlib_time_sync_gate_xmod` to `scripts/stdlib/expected_dirs.txt`.

- [ ] **Step 2: Run focused RED.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_time_sync_gate_xmod
```

- [ ] **Step 3: Implement.** `timeStatus(arena,cfg)` and `timeStateRead(arena,cfg,out)` read RTC + state. `timeClassify` is pure. `timeEnsure` reads state/classifies; if `ready`, returns ready; otherwise it queries `std_sntp.queryBest`, and on success calls `std_time.setWallClockUnix`, writes state, and returns ready. On SNTP failure it returns `approximate` only when `cfg.allow_approximate` and a manual/last_good state exists; otherwise invalid. `timeSetManual` validates, calls `std_time.setWallClockUnix`, then writes `source=manual`; a setter failure returns `SetTimeFailed`. `timeStatus` reports manual as `approximate`. A missing/corrupt state is ignored; a state write failure returns `StateWriteFailed`.

- [ ] **Step 4: Run focused GREEN.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_time_sync_gate_xmod
```

- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_time_sync.zig repro/mi_matrix/stdlib_time_sync_gate_xmod \
  scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add time-sync gate and state"
```

---

### Task 5: `std_rootca` bundle and time gate

**Files:**
- Create: `sf/src/std_rootca.zig`
- Create: `sf/src/std_rootca_data.zig`
- Create: `repro/mi_matrix/stdlib_rootca_store_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_rootca_store_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_rootca_store_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`
- Modify: `repro/mi_matrix/stdlib_x509_verify_xmod/main.zig`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: `std_x509.trustStoreLoad`, `examples/z98/demo/tls_demo/ca_store.bin`.
- Produces: spec §8.5 `RootCaError`, `bundle`, `anchorCount`, `loadStore`, `timeGate`.

- [ ] **Step 1: Generate the data module transiently.** Convert `examples/z98/demo/tls_demo/ca_store.bin` byte-for-byte into `sf/src/std_rootca_data.zig` as a `pub const bytes = [55710]u8{...};`. Use a transient uncommitted tool or shell pipeline; do not commit the generator. Record the exact tool/version/command in `14_p5_tool_suite.md`. If refreshing the CA bundle, use the committed Z98 `caconv` and update the expected size/count. Before proceeding, compile a tiny `std_rootca_data` smoke program to prove the 55,710-element literal is supported; if not, STOP and choose a split data-module design.

- [ ] **Step 2: Write the failing fixture.** Use a 512 KiB arena for the 118 `TrustAnchor` records and copied subject/SPKI bytes. Assert `bundle().len == 55710`; magic `Z98CA100`; `anchorCount() == 118`; `loadStore` succeeds and `store.anchors.len == 118`; every anchor is valid at `1767225600` (`not_before <= 1767225600 < not_after`); `timeGate(1767225600)` true, `timeGate(1767225599)` false, `timeGate(2147483647)` true, `timeGate(2147483648)` false. Also assert CRC-32 of `bundle()` equals a recorded constant. Record the earliest `not_after` and the count still valid at 2038 in `14_p5_tool_suite.md`; refresh the bundle if any anchor is invalid at 2026. Before RED, add `repro/mi_matrix/stdlib_rootca_store_xmod` to `scripts/stdlib/expected_dirs.txt`.

- [ ] **Step 3: Run focused RED.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_rootca_store_xmod
```

- [ ] **Step 4: Implement** `std_rootca` over `std_rootca_data.bytes` and `std_x509.trustStoreLoad`. Do not add a DER-root list. Record bundle provenance/date/hash in `14_p5_tool_suite.md`.

- [ ] **Step 5: Run focused GREEN.** Add a `now_unix=1767225600` (2026-01-01) valid case to the existing `stdlib_x509_verify_xmod` fixture, then run both fixtures. The rootca fixture owns `timeGate` boundaries; the X.509 fixture owns certificate not-before/not-after validity:

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_rootca_store_xmod
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_x509_verify_xmod
```

- [ ] **Step 6: Commit.**

```bash
git add sf/src/std_rootca.zig sf/src/std_rootca_data.zig \
  repro/mi_matrix/stdlib_rootca_store_xmod \
  repro/mi_matrix/stdlib_x509_verify_xmod/main.zig scripts/stdlib/expected_dirs.txt \
  sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "feat(std): add classical root trust store"
```

---

### Task 6: `std_qr` encoder

**Files:**
- Create: `sf/src/std_qr.zig`
- Create: `repro/mi_matrix/stdlib_qr_encode_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_qr_encode_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_qr_encode_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: pure Z98 arrays only.
- Produces: spec §8.6 `QrError`, `QrCode`, `encodeBytes`, `penaltyScore`, `renderCells`, `renderMono`.

- [ ] **Step 1: Acquire independent QR goldens.** Use a transient external reference (`qrencode` or Python `qrcode`) to generate matrix goldens for `HELLO`, `http://example/`, and at least one additional payload whose reference chosen mask differs; verify with a scanner (`zbarimg`) if available. If the host lacks them, acquire the tool transiently (for example a temporary package install under `/tmp`) and record the exact command; never commit it or its output except the matrix literals. embed the goldens as literals in `main.zig` or in `expected.txt`; fixtures run from a scratch CWD, so do not read repo-relative golden paths at runtime. Record tool/version/command in `14_p5_tool_suite.md`. If no external tool can be obtained, STOP and report; do not invent a self-referential golden.

- [ ] **Step 2: Write the failing fixture.** Assert exact matrix, version/size, the chosen `mask` from the golden, all 8 `mask_scores` entries are populated, the chosen mask is the minimum score, known format bits, 53-byte accept, 54-byte `TooLong`. Add direct `penaltyScore` cases for rules 1-4 on synthetic 21x21 matrices. No `std_gfx`. Before RED, add `repro/mi_matrix/stdlib_qr_encode_xmod` to `scripts/stdlib/expected_dirs.txt`.

- [ ] **Step 3: Run focused RED.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_qr_encode_xmod
```

- [ ] **Step 4: Implement** byte mode, GF(256) RS, placement, format info, masks/penalty, and renderers.

- [ ] **Step 5: Run focused GREEN.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_qr_encode_xmod
```

- [ ] **Step 6: Commit.**

```bash
git add sf/src/std_qr.zig repro/mi_matrix/stdlib_qr_encode_xmod \
  scripts/stdlib/expected_dirs.txt sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "feat(std): add QR Model 2 encoder"
```

---

### Task 7: `std_bmp` streaming writer

**Files:**
- Create: `sf/src/std_bmp.zig`
- Create: `repro/mi_matrix/stdlib_bmp_write_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_bmp_write_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_bmp_write_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_file.File`, `std_file.write/flush`.
- Produces: spec §8.7 `BmpError`, `BmpWriter`, `write1BitHeader`, `write24Header`, `writeRow`, `finish`.

- [ ] **Step 1: Write the failing fixture.** Write a 3x2 1-bit image and a 2x2 24-bit image to temp files. Compare bytes to exact expected headers/rows. Literal header fields to assert: `bfType="BM"`, `bfOffBits=62` for 1-bit and `bfOffBits=54` for 24-bit, `biSize=40`, `biPlanes=1`, `biBitCount=1`/`24`, `biCompression=0`, `biWidth=3`/`2`, `biHeight=2`; 1-bit row stride 4 and image size 8; 24-bit row stride 8 and image size 16. Include a non-multiple-of-8 width for 1-bit MSB-first and require the caller contract in spec §8.7. Before RED, add `repro/mi_matrix/stdlib_bmp_write_xmod` to `scripts/stdlib/expected_dirs.txt`.

- [ ] **Step 2: Run focused RED.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_bmp_write_xmod
```

- [ ] **Step 3: Implement** the two headers and streaming row writer; validate dimensions, `row.len == row_stride`, and `rows_written == height` at `finish`; write little-endian; bottom-up.

- [ ] **Step 4: Run focused GREEN.**

```sh
ZIG=/tmp/p5m1_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m1_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_bmp_write_xmod
```

- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_bmp.zig repro/mi_matrix/stdlib_bmp_write_xmod \
  scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add streaming BMP writer"
```

---

### Task 8: Stdlib freeze, full gate, seed v157

**Files:**
- Verify: all M1 stdlib files and fixtures
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`, `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`
- Modify: `scripts/stdlib/expected_dirs.txt` if any fixture was not added
- Modify: `scripts/seed/archive_seed.sh` (current lib count comment only)
- Modify: `scripts/seed/build_from_seed.sh` (current std count comments only)

**Interfaces:**
- Consumes: Tasks 1-7.
- Produces: one full stdlib gate, seed v157, archive/zip/manifest records.

- [ ] **Step 1: Freeze stdlib.** No further `sf/src/std_*.zig` change after this step without reopening Task 8.
- [ ] **Step 2: Build the gate compiler and refresh its lib.**

```sh
rm -rf /tmp/p5m1_std
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m1_std
ZIG=/tmp/p5m1_std/zig1_5_clean
GEN=/tmp/p5m1_std/gen
cp sf/src/std*.zig /tmp/p5m1_std/lib/
```

- [ ] **Step 3: Run the full stdlib gate once.**

```sh
bash scripts/stdlib/verify_stdlib.sh "$ZIG"
```

Expected: `STDLIB GATE OK` and all new fixtures pass.

- [ ] **Step 4: Rotate seed v157.**

```sh
bash scripts/seed/archive_seed.sh "$ZIG" "$GEN" release/seed/zig1-seed.tgz \
  --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip
```

- [ ] **Step 5: Verify the archive.** Confirm archive/zip `lib/` contains 76 std files (`std.zig` + 75 `std_*.zig`), manifest matches, and the archive binary md5 is the gate compiler. Record the new fixed point, archive/zip/manifest md5s, and `gen/` counts. M1 is stdlib-only, so the compiler fixed point MUST remain v156 `9b0f17fb245692bd4a93bc8008d4ef7c`; if it moves, STOP and investigate before continuing.
- [ ] **Step 6: Update current-seed records.** README/QUICK_REF/CHANGELOG: 76 files, 75 `std_*.zig`, by-path 58 (48 public/core + 9 `*_pal` companions + 1 internal `std_rootca_data` data module). Update `archive_seed.sh` current-lib comment 69 -> 76; in `build_from_seed.sh`, add a v157 current-count note without rewriting the historical v152 “69” text. Historical counts stay historical.
- [ ] **Step 7: Commit.**

```bash
git add README.md docs/sf/QUICK_REF.md release/seed/CHANGELOG.md \
  scripts/seed/archive_seed.sh scripts/seed/build_from_seed.sh \
  scripts/stdlib/expected_dirs.txt release/seed/zig1-seed.tgz release/seed/zig1_seed_w9.zip
git commit -m "chore(seed): rotate M1 trusted-base stdlib"
```

---

### Task 9: `z98time` application

**Files:**
- Create: `examples/z98/z98time/main.zig`
- Create: `examples/z98/z98time/README.md`
- Create: `examples/z98/z98time/tests/tier_time.sh`
- Modify: `scripts/win32_cross/check_win9x_imports.sh` (add `SetSystemTime` to the 9x KERNEL32 whitelist)
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: seed v157; `std_time_sync`, `std_sntp`, `std_state`, `std_os`, `std_debug`, `std_file`.
- Produces: `z98time.exe` modes and focused tier.

- [ ] **Step 1: Write the app against seed v157.** Implement `--ensure`, `--status`, `--query`, `--set-manual`; `z98time.ini` config parser with defaults (`floor=1767225600`, `slack=86400`, `timeout_ms=1500`, `servers=pool.ntp.org,time.windows.com`, `state`, `allow_approximate=false`); resolve exe dir with `std_os.modulePath`, probe writable dir with create+delete, then use state path or `std_os.env("TEMP")` or `C:\WINDOWS\TEMP`, filename `z98time.st` (no fallback subdirectory); call `std.os.initArgs`; `--status` prints RTC/last-good/source via `timeStateRead` and `timeStatus`; exit codes; `setTrapHandler` with `crash.dmp` registers and `crash.log` backtrace. `--ensure` exits 0 only for `ready`; `approximate` exits 5; invalid/network exits 1.
- [ ] **Step 2: Write focused tier cases.** Build/run on Linux: `--status` on a missing/valid state; invalid args; state write/read; `--query` with no server/invalid args; `--set-manual` with malformed and out-of-range dates (reject, no clock set); approximate exit code 5 with `allow_approximate=true`; a read-only exe-dir simulation with `TEMP` redirected and state read/write succeeding via the fallback; no live network and no host clock set. Record Win98 live-network cases as PENDING.
- [ ] **Step 3: Run focused tier.**

```sh
ZIG=/tmp/p5m1_std/zig1_5_clean OUT=/tmp/p5m1_time \
  sh examples/z98/z98time/tests/tier_time.sh
```

- [ ] **Step 4: Cross-build no-CRT and gate imports.**

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std/zig1_5_clean examples/z98/z98time/main.zig /tmp/p5m1_time/win /tmp/p5m1_time/z98time.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_time/z98time.exe 9x
```

- [ ] **Step 5: Commit.**

```bash
git add examples/z98/z98time scripts/win32_cross/check_win9x_imports.sh \
  sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "example(p5m1): add z98time clock rescue"
```

---

### Task 10: `qrtool` application

**Files:**
- Create: `examples/z98/qrtool/main.zig`
- Create: `examples/z98/qrtool/README.md`
- Create: `examples/z98/qrtool/tests/tier_qr.sh`
- Create: `examples/z98/qrtool/tests/qr_core_test.zig`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: seed v157; `std_qr`, `std_bmp`, `std_file`, `std_os`; Windows-only `std_gfx` for `--show`.
- Produces: `qrtool.exe` default BMP, `--capacity`, and Windows-only `--show`.

- [ ] **Step 1: Implement headless core.** Default writes 1-bit BMP with 4 px/module and quiet zone; `--capacity` prints the version table; payload >53 bytes returns an error with no partial file.
- [ ] **Step 2: Implement Windows `--show`.** 80x40 `std_gfx` cell grid, two characters per module, quiet zone. Keep it out of the native core test.
- [ ] **Step 3: Write focused tier.** Native core: capacity, BMP golden/parse, 53/54 boundary; Windows cross/Wine: `--show` smoke is evidence only.
- [ ] **Step 4: Run focused tier and cross build.**

```sh
ZIG=/tmp/p5m1_std/zig1_5_clean OUT=/tmp/p5m1_qr \
  sh examples/z98/qrtool/tests/tier_qr.sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std/zig1_5_clean examples/z98/qrtool/main.zig /tmp/p5m1_qr/win /tmp/p5m1_qr/qrtool.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_qr/qrtool.exe 9x
```

- [ ] **Step 5: Commit.**

```bash
git add examples/z98/qrtool sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "example(p5m1): add qrtool QR BMP export"
```

---

### Task 11: Win9x integration, docs, and operator checklist

**Files:**
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `sf/docs/tech_docs/14_p5_tool_suite.md`
- Create: `examples/z98/z98time/WIN98.md`
- Create: `examples/z98/qrtool/WIN98.md`
- Modify: app tiers if gaps found

**Interfaces:**
- Consumes: Tasks 9-10.
- Produces: build/run notes, dead-CMOS recipe, QR capacity note, state format note, operator smoke checklist.

- [ ] **Step 1: Write the operator checklist.** Dead CMOS -> `z98time --ensure` -> QR scan on phone -> BMP opens in Paint; also run a valid `--set-manual` on a scratch/non-critical clock and confirm `timeStatus` source/validity; run `--query` and confirm the printed sample without setting the clock; run once from a read-only exe directory with `TEMP` set and confirm fallback state; record exact expected outputs and PENDING status.
- [ ] **Step 2: Run the example matrix and update counts.** README/QUICK_REF currently say 29/29. `qrtool` imports `std_gfx` and is Windows-only, so it joins `gfx_demo`/`undersanded`/`z9dbg`/`z9edit` as a non-matrix entry. After adding the native `z98time`, the current matrix is **30/30**. Run the documented per-entry matrix recipe (no aggregate runner exists), update the current count, and record the result. Historical counts stay historical.
- [ ] **Step 2a: Verify no-CRT imports.** Re-run both import gates; confirm no `MSVCRT.DLL` and only allowed DLLs/imports.
- [ ] **Step 2b: Update stdlib fixture counts.** New stdlib fixtures make the current stdlib pin **384** (377 + 7, one per stdlib task), i.e. 374 `repro/mi_matrix` + 10 `stdlib_test`; update README/QUICK_REF current counts. The `expected_dirs.txt` pin entries were already added by Tasks 1-7.
- [ ] **Step 3: Wine smoke.** Run `z98time --status` and `qrtool --capacity`/BMP under Wine; `qrtool --show` optional under Xvfb; record as evidence only.
- [ ] **Step 4: Run final focused app gates.** Re-run both app tiers against seed v157.
- [ ] **Step 5: Commit docs.**

```bash
git add README.md docs/sf/QUICK_REF.md sf/docs/tech_docs/14_p5_tool_suite.md \
  examples/z98/z98time/WIN98.md examples/z98/qrtool/WIN98.md
git commit -m "docs(p5m1): add Win9x M1 operator notes"
```

---

### Task 12: Final review and hardware STOP

**Files:**
- Read: all M1 changes
- Modify: only review fixes if required
- Hardware: operator Win98

**Interfaces:**
- Consumes: Tasks 1-11.
- Produces: final review verdict, operator signoff record, merge decision.

- [ ] **Step 1: Run the final focused app gates and the recorded full stdlib/seed evidence.** Do not rerun the full stdlib gate unless stdlib changed; if it changed, return to Task 8.
- [ ] **Step 2: Dispatch the SDD-style final reviewer.** Review the spec, plans, stdlib changes, apps, seed records, and hardware checklist. No self-approval.
- [ ] **Step 3: Fix Critical/Important findings only.** Any stdlib fix reopens Task 8 and rotates a new seed.
- [ ] **Step 4: STOP for operator hardware.** Record `PENDING` until the operator tests on real Win98.
- [ ] **Step 5: Merge only after signoff.** No push.
