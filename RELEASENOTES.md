# Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" Release Notes

> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

Released **2026-12-20 (UTC)**. This release supersedes 0.21.2 and rolls up the
v135-v183 seed rotations, the retired `zig0` bootstrap archive and repository
tidy, and the fresh v183 release artifacts. The compiler fixed point moves to
seed **v183** (`f6f7fc8adecc6c38802e2acfa04000aa`). Z98 0.30.0 ships
**Linux/C/source/seed/kit artifacts only**; Windows/Win9x compiler binaries are
excluded by an operator-signed waiver dated 2026-12-20 and no Win9x/Windows
compiler binary artifact is staged, shipped, or claimed.

## 🚀 Timeline

- **2026-11-04** — Z98 0.21.2 "Terephthalic Acid" release boundary commit
  `a7f0d6eff` (seed **v135**, fixed point
  `cf68f192900e7f6618c11e1712b74b3a`, 51 std `lib/*.zig` files; seed rotation
  commit `af8cb0a96`).
- **2026-11-04 -> 2026-12-19** — 49 seed rotations **v135 -> v183** grow `lib/`
  from 51 to 130 std files: v135-v141 Phase 3 missing libraries/stdlib/app work
  (`cf68f192...`, 51-52 lib files); v142-v145 general-purpose allocator and
  HTTP/2 client (`cd8d283b...`, 56-59 lib files); v146-v149 Phase 3.5 fixes and
  `z9gb` (`de5e99b6...` -> `73c75a65...`, 59-65 lib files); v150-v156 Win9x
  emission, paint/present, and compiler critical-defect fixes F1-F11
  (`0f72ce60...` -> `9b0f17fb...`, 65-69 lib files); v157-v176 P5 M1 through
  M4A/M4B and M4C/M4D (`9b0f17fb...` -> `1a42993a...`, 76-112 lib files);
  v177-v179 post-M4D OWC/UI repair, TLS/X.509/PQ hardening, and refactors
  (`0e78817e...`, 112-122 lib files); v180-v183 no-CRT CRT shims, hardware/OWC
  fixes, P5M5 stdlib batch, PE1/FPE fixes, and A-series completion
  (`d29feed8...` -> `f6f7fc8a...`, 122 -> 130 lib files; v183 rotated
  2026-12-19 from packaging base `f8d45462`).
- **2026-12-20** — Audit, fresh measurements, and staged artifacts (Tasks 9-11);
  **Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"** released with seed
  **v183**. The audited range since the 0.21.2 boundary
  `a7f0d6eff..2d9879c58` is **1,245 commits** (1,223 non-merge + 22 merges)
  over 46 days. Tasks 1-8 archived 888 tracked bootstrap-era files and tidied
  active docs/scripts/gates.

## ✨ Headline Capabilities

**Seed v183 baseline**
- Fixed point / seed binary md5 `f6f7fc8adecc6c38802e2acfa04000aa`; archive
  md5 `87cc316158d6f5c59240387a04c43cda`; Win9x companion zip md5
  `d458c3babcb71ae0869765dd2f075811`; canonical `gen/` 48 `.c` + 49 `.h`
  (13,488,153 bytes); `lib/` 130 std `.zig` files with manifest md5
  `c4d2cc2d2b3cbc662dd9f3d033cb75f0`; fixture pin 532 directories.
- Win9x companion `build_target_crt.bat`/`build_owc_crt.bat` builds are
  static-CRT (no `msvcrt.dll`) and the compiler source is `-fsafe`-clean;
  no-CRT `zig1` remains deferred to `asm_x86` (emitted programs still default to
  no-CRT).

**P5M5 stdlib, apps, and A-series**
- `std_xml` resumable pull parser, `std_flow` reader layout/pagination,
  `std_html` subset parser, `std_ui` progress/table/tree/pager widgets plus
  shared key constants, `std_dav`, `std_ws`, `std_rss`, `std_epub`, `std_http`
  auth/status/redirect/417 helpers with fixed 32 KiB transport buffer, and
  `std_time` RFC1123/RFC3339 parsers, with gates/fuzz/perf fixtures.
- A0 `z9gem` live Gemini request send fix and A0b real-site live Gemini
  navigation verification; A1 `z98dav` CLI/WebDAV client with credential
  redaction and A2 dual-pane commander; A3 `z98feed` store/refresh service and
  A4 list/preview reader UI; A5 `z98epub` EPUB import/library store and A6
  library/paginated reader UI; A7 20-app kit/docs/final verification.
- PE1 audit triage of 27 findings and FPE1-FPE3 fixes across stdlib,
  `std_epub`, app/common code, credential/work-arena wipes, and production-sized
  perf gate; SF1/SF2 fixture fixes.

**Earlier v135-v183 work in this release**
- Phase 3 missing libraries (`std_zstd`, `std_deflate`, `std_http` POST/streaming,
  crypto/checksum performance, `z9zstddecomp`, `z9git`, `tls_demo`, `z9torr`);
  Phase 3.1 general-purpose allocator (`std.pool`); Phase 3.3 HTTP/2 client;
  Phase 3.5 compiler/analyzer fixes; Phase 4 `z9gb` emulator (DMG/CGB cores,
  SM83 x86 dynarec with interpreter fallback, Win32 backend with GDI/waveOut
  fallbacks, compatibility fixes); Undersanded M1-M15 plus partial M16 (no
  complete M16 hardware signoff claimed).
- Stdlib paint/present and graphics path work; compiler critical-defect fixes
  F1-F11; P5 M1 trusted base, M2 bytes-in/out, M3 codecs/pixels, M4A/M4B
  scaling/PQ TLS, M4C/M4D publish/upload/UI/app integration; post-M4D OWC/UI
  repair and TLS/X.509/PQ hardening; hardware/OWC and IRC/Gemini/print fixes
  with G1/G2 zeroing fixes and no-CRT CRT shims; compiler R/I/F defect closures.
- Documentation/lifecycle truth-ups, manual presentation refresh, and app/kit
  README/WIN98/handoff updates.

**Archive and repository tidy**
- Bootstrap-era `zig0` material archived byte-unchanged under tracked
  `archive/zig0/` (888 files, provenance README/MANIFEST/checksums;
  `docs/reference/Caveats_and_Workarounds.md` split with current self-host
  sections kept active); tracked `scripts/release/check_repo_hygiene.sh` gate
  with self-tests; active script defaults require explicit compiler paths;
  active references rewritten to current or `archive/zig0/...` targets; canonical
  disclaimer added to 685 active docs (671 files touched); AGENTS/QUICK_REF
  amended to post-bootstrap v183 truth. See
  [Archive pointer](#-archive-pointer) below.

**Win9x compiler binary waiver**
- Operator-signed `W32_WAIVER.md` (2026-12-20) excludes `zig1_w32.exe` (OWC 1.9
  static-CLIB canonical), `zig1_w32_msvc.exe` (MSVC 6 `/MT`), and optional
  `z98_mingw_crt_w32.exe` (MinGW CRT). No Windows/Win9x compiler binary is
  staged, shipped, or claimed.

## 🛠️ Build Machine & Toolchain

The staged artifacts were built and verified on the Linux staging host with
**gcc 12.2.0**, **i686-w64-mingw32-gcc 12-win32**, **Wine 8.0**, **Python
3.11.2**, **GNU tar 1.34**, and `gcc -m32` available, with **no MSVC/OpenWatcom
locally**. The build machine statement recorded in Task 11 `MANIFEST.txt` is:
**AMD Ryzen 7 7700X 8-core/16-thread up to ~5.58 GHz, 32 GB RAM, Debian
GNU/Linux 12 (bookworm); gcc 12.2.0; i686-w64-mingw32-gcc 12-win32; Wine 8.0;
gcc -m32 available; no MSVC/OpenWatcom locally**. Task 10 measurements ran on
2026-12-20 UTC on an AMD Ryzen 7 7700X (16 logical CPUs), Debian, gcc 12.2.0,
with GNU time.

## 💾 Minimum Requirements — Fresh v183 / 0.30.0 Measurements

**Label: seed v183 / Z98 0.30.0 — Task 10 fresh measurements (2026-12-20).**
Built from committed seed v183 via
`FIXED_POINT_MD5=f6f7fc8adecc6c38802e2acfa04000aa bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/rel030_build`:
two-hop closure
`hop1 == hop2 == f6f7fc8adecc6c38802e2acfa04000aa`, recorded fixed point OK,
ELF 32-bit LSB pie Intel 80386, canonical 48 `.c` + 49 `.h` (raw 52 `.c` + 51
`.h`), `lib/` 130 files. All rows are medians of 3 runs with rc=0 and zero
`error[` lines.

| Row | Median wall (s) | Median max RSS (kB) | Notes |
|---|---:|---:|---|
| D-safe (`-s0`, default `-fsafe`) | 11.43 | 22,188 | emission-set md5 `1d2d244b366b0d1b78bba624dd0b6acb` (3/3 identical) |
| D-fast (`-s0 -ffast`) | 11.16 | 21,584 | emission-set md5 `94cce78edc2e83cee16aab1431e41424` (3/3 identical) |
| Row E (gcc `-m32` compile+link of D-fast C) | 10.74 | 187,172 | peak RSS ≈ 183.0 MiB; `zig1_next` md5 `148fd66e61072cf7607f37f33bac09c2` identical 3/3 |

Spill ladder (`-s0`..`-s6`, `-ffast --markers --track-memory`; medians of 3):

| Level | Median wall (s) | Median peak RSS (kB) | `pool` (K) | `total` (K) |
|---|---:|---:|---:|---:|
| `-s0` | 12.13 | 21,684 | 19,519 | 2,898 |
| `-s1` | 13.29 | 48,760 | 52,340 | 18,269 |
| `-s2` (`-mm128`) | 13.71 | 100,660 | 120,916 | 18,272 |
| `-s3` (`-mm128`) | 13.71 | 100,456 | 120,916 | 18,272 |
| `-s4` (`-mm128`) | 13.74 | 103,308 | 123,988 | 18,272 |
| `-s5` (`-mm128`) | 13.76 | 105,744 | 127,060 | 18,272 |
| `-s6` (`-mm160`) | 13.81 | 108,252 | 131,156 | 18,272 |

All 21 completed ladder emissions (`-s0`..`-s6`, 3 runs each) were
byte-identical (emission-set md5 `5dcdd48e83f5e659dafbdf6319917638`); RSS rose
from `-s0` ~21.7 MB to `-s6` ~108.3 MB peak and `pool` from 19,519K to
131,156K.

**Spill-ladder `-s6` operator ruling and `-mm128` OOM provenance:** the first
`-s6 -mm128` attempt exited rc=3 with 0 `.c`, 0 `.h`, wall `0:06.69`, RSS
`102,424` kB, and stderr `memory limit exceeded: pool limit=131072K
pool=131156K` / `ICE: out of memory at allocator.zig:28`. Raw logs are
preserved under `measurements/ladder6/mm128_oom/`. The operator ruled on
2026-12-20 to use `-mm160` for `-s6` only (consistent with the 0.21.2
`CHANGELOG.md` `-s6` pool note), keeping `-s0`..`-s5` as measured above.

Deep-input evidence at `ulimit -s 1024` (3 runs each, rc=0, 0 `error[`): the
120-term `+` chain ran wall `0.13 s` (all 3), RSS `10,368-10,424 kB`, module
`.c` md5 `3c54d399e82a599dfd463fb61c3914e2`; the 300-deep block fixture ran wall
`0.00 s` (all 3 at 0.01 s resolution), RSS `4,652-4,800 kB`, module `.c` md5
`33fbc305af00aade1cfd4696e5f9722f`.

**Release verification gates (Task 10 Step 3, all PASS, rc 0):**

| Gate | Result |
|---|---|
| `scripts/stdlib/verify_stdlib.sh` | PASS: `run_fixtures: 532 PASS / 0 FAIL over 532 dirs`; `run_crosscheck: 10 PASS / 0 FAIL over 10 modules`; binding gate 130 std files (112 by-path = 94 public/core + 17 PAL + 1 data); `STDLIB GATE OK` |
| `scripts/check_emit_support.sh` | PASS: 9/9 support files byte-identical to canonical (6 core + 3 conditional preludes) |
| `scripts/release/check_repo_hygiene.sh` | PASS: 685 active docs contain canonical disclaimer; 0 bootstrap-ref violations across 6,676 active files |
| `scripts/win32_cross/prepare_p5_all_kit.sh` | PASS: 20 apps, 20 prebuilt EXEs, two trees (120 wrappers, 2,238 generated C/H) |
| app-kit import gate (`check_win9x_imports.sh <exe> 9x`) | PASS: 20/20 PASS, 0 FAIL |

## ⏱️ PII/PIII Time Estimates

Engineering **estimates — not measurements**, clock-scaled from the Task 10
v183 medians via `T_p = T_m × f_m / f_p × k` (`k = 1.0`, clock-only lower bound;
`f_m = 4.0 GHz` conservative single-core figure for the reference AMD Ryzen 7
7700X; PII 300-450 MHz, PIII 700-1000 MHz).

| Row | Median `T_m` (s) | PII 300-450 MHz (s) | PIII 700-1000 MHz (s) |
|---|---:|---:|---:|
| D-safe | 11.43 | 101.6 - 152.4 | 45.7 - 65.3 |
| D-fast | 11.16 | 99.2 - 148.8 | 44.6 - 63.8 |
| E (gcc compile+link) | 10.74 | 95.5 - 143.2 | 43.0 - 61.4 |

Row E is the memory-bound row (~183 MB peak RSS) and carries the 1.5-3x
memory-bound-band caveat: roughly up to ~430 s on PII and ~184 s on PIII at the
worst end. D-safe/D-fast peak at only ~22 MB and track the clock ratio more
closely. Verify on the operator's real VM; these are not measured hardware
timings.

## 📦 Release Artifacts

Z98 0.30.0 ships **Linux/C/source/seed/kit artifacts only** (git-ignored
`release/staging/0.30.0/`). Exact sizes/hashes from Task 11 `MANIFEST.txt`:

| File | Size (B) | md5 | sha256 | Notes |
|---|---:|---|---|---|
| `zig1_linux32` | 3,891,748 | `f6f7fc8adecc6c38802e2acfa04000aa` | `9f7d7ee010368d3be9b3f29c8f5f2801804e84a68a43f0e38b0930204b434f20` | v183 seed zig1 binary; ELF 32-bit i386; equals fixed point |
| `src_c_zig1_linux.tgz` | 2,225,361 | `55f1bec2f96c48db160d7401387bd647` | `dd0d1c3c8e022bec1457da5b204e704eef9c76ce978efffb23f88017f55b9613` | fresh `-osl -ffast` emitted C89 set (52 `.c` + 51 `.h`) |
| `src_c_zig1_w32.zip` | 2,253,852 | `e55114f5edd0e89b87c46c613b41fc49` | `dad6597ff5b5db6ed117b333e8c9b6f2193729182d965c76490e0d47c822d254` | fresh `-osw -ffast` C source set (52 `.c` + 51 `.h`); C source, not a compiled Windows binary |
| `zig1_src.tgz` | 3,146,951 | `660752cbdc250455af536a9ddab4103c` | `e14ce0dda50857bcc553fc6a7d5419fe07ef3eafe21fd68f3b474661f5f1fcb8` | self-hosted source tree tgz (388 files: `sf/src` + `lib` + `RELEASE_README` + provenance pointers) |
| `zig1_src.zip` | 3,285,751 | `6b9b20f6fa2f1a910e308bde8db901b7` | `85dae39776c02168c1c078f3a0b185a1f72a8bd76d9c86a011ec3792bccb4fb9` | same tree, zip; prefix `zig1_src_tree/` |
| `zig1-seed.tgz` | 4,953,913 | `87cc316158d6f5c59240387a04c43cda` | `fbc2cee377965268137af4dae1e73c2f3517e53a9a47dd34cc540679dd63a073` | v183 bootstrap seed archive |
| `zig1_seed_w9.zip` | 3,771,048 | `d458c3babcb71ae0869765dd2f075811` | `22ab1501ce591e8676460ed811a2130a1f45a499f55fcca00db7cf11f318825b` | v183 Win9x companion seed (C source/scripts, not a compiler binary) |
| `z98-0.30.0-p5-kit.zip` | 24,087,473 | `e243009d84c2288cadc929309349b5db` | `d2c5a8a52383c211200469d224927932785d6b1eaeeeb2b4cd8b0ff2d76f479f` | 20-app v183 P5 kit package (3,049 files excluding `.build`; 20 prebuilt EXEs, 120 wrappers, 2,238 C/H) |
| `W32_WAIVER.md` | 2,557 | `2ad5d8669a219ac7c38a7dfbae83e344` | `9e0de9cbcf9f744a04eaabfa6d545ceb703204655ac60442c5500371fdf21d23` | operator-signed 2026-12-20 waiver excluding Win9x compiler binaries |
| `MANIFEST.txt` | 34,205 | `bf66ab2b73b7c6cb3ded2b17a9ff6ea2` | `1415b6490656728a95732e89cfcc3d039760971bda9ed9e9b77f48289bad8743` | staged artifact manifest |

The shipped `lib/` payload is **131 files = 130 std `.zig` + `manifest.md5`**
(`manifest.md5` 6,322 B, md5 `c4d2cc2d2b3cbc662dd9f3d033cb75f0`, sha256
`0633a9409ad0fbfde5366566060d971150c16240e51a4a58a6063bb65bddd3c4`,
`md5sum -c` 130/130 OK); `zig1_src_tree/` has 388 files (251 `sf/src` + 131
`lib/` + `RELEASE_README.txt` + 5 provenance pointers, with no duplicated
archived source tree beyond `archive/zig0/README.md` and
`archive/zig0/MANIFEST.md`). Both C archives have 52 `.c` + 51 `.h`
byte-identical members with aggregate md5
`94cce78edc2e83cee16aab1431e41424`; from-C and source-archive rebuilds both
reproduce `f6f7fc8adecc6c38802e2acfa04000aa`. The hello smoke with staged
`zig1_linux32` + `lib/` printed `Hello, world!` (hello md5
`18055cf36d243be3e92b6a4ccef6ebbc`, 31,044 B). Staging also retains the original
blocker record as **resolved provenance only** (4,977 B; md5
`c4734aa2eed38e3e6075d0d08420ef73`; sha256
`fe3b472b86e3a60fee918a717d2e57ee4e14d13c73365e3671e4661b1f6079e9`); no
unresolved Windows binary request remains.

**Waived/excluded Windows slots (NOT staged, NOT shipped):**

| Slot | Toolchain | Status |
|---|---|---|
| `zig1_w32.exe` | OpenWatcom 1.9 static-CLIB canonical (required slot) | **EXCLUDED / WAIVED** per `W32_WAIVER.md`; no hash/claim |
| `zig1_w32_msvc.exe` | MSVC 6 `/MT` (required slot) | **EXCLUDED / WAIVED** per `W32_WAIVER.md`; no hash/claim |
| `z98_mingw_crt_w32.exe` | MinGW gcc CRT (optional slot; requires `msvcrt.dll`) | **EXCLUDED / WAIVED** per `W32_WAIVER.md`; no hash/claim |

No Windows/Win9x compiler binaries are staged or shipped for 0.30.0, and no
hashes, build claims, import-gate claims, Wine-smoke claims, or hardware claims
are made for those excluded slots. Old v135 binaries from prior releases are not
part of 0.30.0. `src_c_zig1_w32.zip` and `zig1_seed_w9.zip` are C source/scripts,
not compiled Windows binaries.

## ⚠️ Known Issues

- **D21 ledger/check-script discrepancy (no closure claimed):**
  `examples/compiler_defects.md` currently lists `Open: **D21**` at line 10 and
  §D21 still says `Status: OPEN (documentation debt)` with stale `0.15.2`
  references; however the current
  `repro/compiler_defects/D21_oracle_ref_staleness/check.sh` returns
  `stale 0.15.2 references: 0` / `result: PASS` (rc 0), the current scoped grep
  count is 0, and commit `0179e5f6f` landed the stale-reference cleanup while
  the defect-fix plan excluded `examples/compiler_defects.md`. D21 is not
  claimed closed or still active here; operator/ledger resolution is required.
- **D19 accepted residual:** the fixed 8-parenthesis cap in
  `semanticAnalyzerExprIsTypeValue` can let named type values in 8+ parenthesis
  pairs bypass detection and emit invalid C (documented follow-up).
- **Caveats** (`docs/reference/Caveats_and_Workarounds.md`): `try` on a
  non-error-union value is still silently typed `void`; `undefined` poison fill
  under `-fsafe` keeps the documented `array_type` struct/union literal-field
  exception; pointer captures in `if`/`while`/`switch` conditions/prongs remain
  rejected (only `for` mutable captures are supported).
- **EPUB residual bound** (`examples/z98/z98epub/README.md`): a fixed open
  workspace requires retained listing/metadata plus the largest single resource
  to fit `MAX_OPEN_ARENA_BYTES` (2,375 KiB); fixtures pass, but a valid archive
  combining near-cap retained metadata with a near-2 MiB container/OPF/nav
  resource could still return `OutOfMemory` within caps.
- **Win9x companion seed:** no-CRT `zig1` is deferred to `asm_x86`; emitted
  programs still default to no-CRT.
- **External conformance suites:** `run_external_conformance.sh` prints
  `SKIP <suite>: corpus not present` for xmltest/autobahn/litmus when corpora
  are absent; the operator gate requires all three corpora present and passing.
- **Operator-only hardware/live validation (not claimed):** real Win98/Win9x
  hardware, OWC 1.9, and MSVC 6; P5 kit app-tier hardware items (qrtool 3,
  z98time 3, z98res 6, z98ingest 2, z98drop 3, z98shot 2, z98wall_resident 1,
  z98clip 4); P5 M1-M3 hardware clock/tray/QR/upload/download/screenshot/power/
  pixel/OWC/MSVC checks; and live NAS/WebDAV, feed/TLS, IRC, CUPS/printer, and
  publish-service behavior. Live Gemini was verified under Wine/Xvfb with real
  network/TLS (`09dca2323`, A7 report), but Wine/Xvfb/MinGW evidence is not
  hardware proof.

## 🔧 Breaking Changes / Upgrade Notes

- **D16:** mixed statement switches (`switch (v) { 0 => 1, else => true }`) now
  reject with level-0 `error[3000]`; retained items 1, 3, 4, 5 are documented
  Z98 divergences.
- **D19:** module-scope `var` of module type and address-of-module reject
  `error[3000]`; direct `_ = <module member>` accepts with `warning[3023]`
  (documented Z98 divergence from Zig 0.17.1).
- **D29:** `export`/`extern` names beginning `Z98_` reject `error[3000]`; the
  hidden array-result parameter was renamed `Z98_array_result`.
- **D34:** consumed non-void `catch` with valueless continuing fallback rejects
  `error[3000]` (Option B).
- **Stdlib/P5M5 contract tightening:** HTTP transport buffer fixed at 32 KiB;
  `std_xml` XML declaration whitespace/version strictness plus exact-output
  entity allocation; `std_html` decoded raw href >1024 returns `TextTooLong` and
  hidden `<base>` is ignored; `std_ws` stops after close and leaves `key_out`
  unchanged on `OutputTooSmall`; `std_rss` allocation reuse preserves caps/
  semantics; `std_http.basicAuthValue` wipes transient credentials and
  `percentEncode` guards overflow; `std_dav` maps `RedirectDenied` to
  `DavError.RedirectDenied` and documents decoded logical request paths;
  `std_ui` invalid flags are `uiAdd` false / `uiInit` panic; `std_flow` bit7 is
  documented as public `FLAG_LOGICAL_WRAP_SPACE`; `std_epub` adds
  `openScratch`/`openIndexed`/`extractChapterRawIndexed` with legacy APIs
  preserved.
- **Release artifact scope:** Z98 0.30.0 ships no Windows/Win9x compiler
  binaries (waived/excluded per `W32_WAIVER.md`); `src_c_zig1_w32.zip` is C
  source for building with a Windows C toolchain, not a prebuilt compiler
  binary.

## 🗂️ Archive Pointer

Retired C++98 `zig0` bootstrap material (bootstrap era 2025-12-07 -> 2026-04-27)
is preserved under tracked `archive/zig0/` and is not an active build/test
input. See:

- [archive/zig0/README.md](archive/zig0/README.md)
- [archive/zig0/MANIFEST.md](archive/zig0/MANIFEST.md)
- [docs/development/bootstrap-archive-audit.md](docs/development/bootstrap-archive-audit.md)

The original bootstrap `Caveats_and_Workarounds.md` bytes are preserved at
`archive/zig0/docs/reference/Caveats_and_Workarounds.md`; the active
`docs/reference/Caveats_and_Workarounds.md` contains only current self-hosted
sections.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Zni005 (DeepseekV4+Opencode)*

---

# Z98 0.21.2 "Terephthalic Acid" Release Notes

This release supersedes the 0.21.1 staging and is the first that ships the
**Windows 9x/NT compiler binaries** together with the Linux artifacts. It rolls
up the v133-v135 work: the z9play/z9torr optimizations and example idiom
modernization, plus the switch, negative-case, and enum emission fixes. The
compiler fixed point moves to seed **v135**
(`cf68f192900e7f6618c11e1712b74b3a`).

## 🚀 Timeline

- **2026-11-03** — Z98 0.21.1 "Terephthalic Acid" (hotfix), seed **v132**.
- **2026-11-04** — seed **v133** (`std_fft` + z9play/z9torr optimizations +
  example idioms); seed **v134** (64-bit switch lowering, negative integer case
  items, signed enum backings); seed **v135** (33-63-bit carrier switches,
  parenthesized/bool case items, portable wide enum macros, enum storage
  limits).
- **2026-11-05** — This release: **Z98 0.21.2 "Terephthalic Acid"**, seed
  **v135**, with the operator-built Windows compilers.

## ✨ Headline Capabilities

**Portable switch / case emission**
- `switch` conditions whose C carrier is 64-bit (including 33-63-bit arbitrary
  integers and enums backed by them) lower to a portable `if`/`else if`/`else`
  chain instead of a 64-bit C `switch` (OpenWatcom `E1078`). 32-bit switches are
  byte-identical to the previous release.
- Negative integer case items match: literals, module-level constants, range
  endpoints, and parenthesized forms. A negative item on an unsigned condition
  is a level-0 `error[3062]`; bool items follow the documented rules.

**Enums**
- Signed integer backings and negative discriminants are accepted; labels and
  macros follow the backing's signedness.
- Wide enum macros are portable C89 (`Z98_I64_C`/`Z98_U64_C`, `Z98_I64_MIN`,
  `(-2147483647 - 1)`); `enum_value_table` no longer truncates values above
  `u32`.
- An implicit successor past the i64 storage maximum rejects instead of
  silently duplicating a member; `enum(u64)` above i64 max rejects with a clear
  `error[3000]` (documented limitation D13).

**Performance**
- z9play's Ogg Vorbis IMDCT uses a split-radix FFT with cached window/slope
  tables: about **170x faster** on the 2 s fixture (5.35 s -> 0.031 s); FLAC is
  unchanged (O(n)).
- z9torr uses O(1) piece/block accounting (no per-block rescans; download output
  SHA-1 unchanged).

**Examples**
- Example code uses `for` captures, `defer`/`errdefer`, labeled flow, `switch`
  and tag prongs, and `std.fold`; behavior and outputs are unchanged. 471
  source `= undefined` sites were replaced with explicit or zero initialization,
  and rotating seed-md5 pins were dropped from the tiers.

**Windows binaries**
- `zig1_w32.exe` — OpenWatcom 1.9 static CLIB, canonical Win9x compiler;
  imports KERNEL32 + USER32 only, no `msvcrt.dll`; passes the 9x import gate.
- `zig1_w32_msvc.exe` — MSVC 6 `/MT`, no `msvcrt.dll`; passes the 9x gate.
- `z98_mingw_crt_w32.exe` — MinGW CRT build; requires `msvcrt.dll`; optional
  fallback, not the Win9x static-CRT binary.
- `z98-0.21.2-win9x-binaries.zip` bundles the three binaries and their hashes.
- All three were built on the operator's Windows 98 machine from the v135 seed
  zip and emit C byte-identical to the v135 Linux reference build.

## 🛠️ Build Machine & Toolchain

The Linux release artifacts were built and measured on an **AMD Ryzen 7 7700X
8-core/16-thread up to ~5.58 GHz, 32 GB RAM, Debian GNU/Linux 12 (bookworm)**
machine with **gcc 12.2.0**, **i686-w64-mingw32-gcc 12-win32**, **Wine 8.0**, and
`gcc -m32` available. The Windows binaries were built and manually tested on the
operator's Windows 98 machine with **MSVC 6**, **OpenWatcom 1.9**, and
**MinGW gcc 3.4.5**; the emitted C from the examples was cross-built with both
MSVC 6 and OpenWatcom 1.9.

## 💾 Minimum Requirements

At v135, RUN is **~20 MB** peak RSS at `-s0`: D-safe **6.91 s / 20,716 kB**,
D-fast **6.73 s / 20,100 kB** (medians of 3). BUILD from source is dominated by
the gcc backend: Row E measured **9.56 s / 181,564 kB** (~177 MB). The Windows
runtime is **not measured**; Wine and the operator's VM are evidence only.

Measured spill ladder at v135 (`-ffast --markers --track-memory`; medians of 3):

| Level | Peak RSS (KiB) | Pool (K) |
|---|---:|---:|
| `-s0` | 20,284 | 18,677 |
| `-s1` | 45,900 | 50,421 |
| `-s2` (`-mm128`) | 95,532 | 119,477 |
| `-s3` (`-mm128`) | 95,180 | 119,477 |
| `-s4` (`-mm128`) | 99,368 | 123,573 |
| `-s5` (`-mm128`) | 101,336 | 126,645 |
| `-s6` (`-mm160`) | 104,080 | 131,765 |

**`-s6` now needs `-mm160`:** the v135 pool peak is 131,765K, above the 128 MB
limit used in earlier ladders (a `-mm128` run ICEs with rc 3).

Optional deep-input evidence at a 1 MB stack: the 120-term `+` chain ran
**0.05 s / 7,112-7,256 kB**; the 300-deep block fixture ran **0.00 s /
4,264-4,516 kB**.

## ⏱️ PII/PIII Time Estimates

Engineering estimates — **not measurements**. Clock-scaled from the v135
medians via `T_p = T_m × f_m/f_p × k` (`k = 1.0`; `f_m` = 4.0 GHz conservative
single-core figure for the 7700X; PII 300-450 MHz, PIII 700-1000 MHz).

| Row | Median `T_m` (s) | PII 300-450 MHz (s) | PIII 700-1000 MHz (s) |
|---|---:|---:|---:|
| D-safe | 6.91 | 61.4 - 92.1 | 27.6 - 39.5 |
| D-fast | 6.73 | 59.8 - 89.7 | 26.9 - 38.5 |
| E (gcc compile+link) | 9.56 | 85.0 - 127.5 | 38.2 - 54.6 |

Row E is the memory-bound row (~177 MB peak RSS) and carries the 1.5-3x
memory-band caveat: roughly up to ~382 s on PII and ~164 s on PIII at the worst
end. D-safe/D-fast peak at ~20 MB and track the clock ratio more closely.

## 📦 Release Artifacts

The staged 0.21.2 set is **zig1 + seed + three Windows compilers, no zig0**
(git-ignored `release/staging/0.21.2/`):

| File | Size (B) | md5 | Notes |
|---|---:|---|---|
| `zig1_linux32` | 3,614,976 | `cf68f192900e7f6618c11e1712b74b3a` | v135 seed binary; ELF 32-bit i386; equals the fixed point |
| `src_c_zig1_linux.tgz` | 2,059,825 | `6012f66a134236bf201ac910ae9b97a1` | self-emission C89 archive (52 `.c` + 51 `.h` raw; 48 + 49 canonical) |
| `src_c_zig1_w32.zip` | 2,084,208 | `b30b85ddacb3f9f85bb9fa6d79bb7fea` | same C/H set, zip; byte-identical members |
| `zig1_src.tgz` | 1,123,054 | `c374b266a3a096d363b3c29f19cf48c5` | `sf/src` + 52-file `lib/` + `RELEASE_README.txt` (224 files) |
| `zig1_src.zip` | 1,194,171 | `6f114e150addbfda6ca6298d9fcbd230` | identical tree, zip format |
| `zig1-seed.tgz` | 3,737,713 | `c01a8261aa9b9d84f2d414724011b3db` | v135 seed archive |
| `zig1_seed_w9.zip` | 2,622,216 | `49242d99702f0521ac5d06a29c2d96c3` | v135 Win9x companion seed (sources + build scripts; no prebuilt exe) |
| `zig1_w32.exe` | 1,712,128 | `3e944a2c4d4842422ff9108d534a9f42` | OpenWatcom static CLIB Win9x compiler (canonical; no msvcrt) |
| `zig1_w32_msvc.exe` | 1,764,352 | `1141ecbf15e720da955b0434eeb8624d` | MSVC 6 `/MT` Win9x compiler (no msvcrt) |
| `z98_mingw_crt_w32.exe` | 2,750,720 | `f08ddae7fc7924e7a372174c437ed380` | MinGW CRT compiler (requires msvcrt.dll; optional) |
| `z98-0.21.2-win9x-binaries.zip` | 2,742,990 | `5c0bded892f12465a391e13b46fab34c` | bundle of the three Windows compilers + hashes README |
| `W32_BUILDS.md` | 3,592 | `2dc197ce14f32897f152f0a393b64e64` | Windows build provenance, recipes, imports, gate results |

The shipped `lib/` payload is **51** std files (`std.zig` + 50 `std_*.zig`);
`lib/manifest.md5` md5 is `62008632c1f057c42b04bf5883f6da5d`. `zig1_src` ships
224 files (171 `sf/src` + 52 `lib/` + `RELEASE_README.txt`; `lib/` includes
`manifest.md5`). `zig1_w32.exe` is the canonical Win9x static-CRT compiler;
`zig1_w32_msvc.exe` is the MSVC variant; the MinGW build is the optional CRT
fallback that requires `msvcrt.dll`.

## ⚠️ Known Issues

Open-only entries (no fixed defect is listed):

- **D3** — conditional `@import` still parse-loads a sema-dead arm outside the parse probe; false reject only.
- **D4** — static-analyzer cluster (dead-arm parity, unseeded params/returns, capture aliases, provenance lookup, test drift); false diagnostics possible on complex code.
- **D5** — an `extern fn` with a body is accepted then emitted as a declaration only; non-cdecl callbacks cannot be defined.
- **D7.3** — a nested write through `arr[i].field[0..]` can target a by-value temporary; the store is silently lost.
- **D8** — stdout is split between C stdio builtins and PAL `std.fmt`; mixed writes can reorder or lose buffered output on abnormal exit (mitigated in `z9play` only).
- **D10** — no first-class calling conventions; Win32 `WNDPROC`/callbacks need a C trampoline.
- **D12** — a module-scope untyped array literal (`pub var arr: [3]u32 = .{...}`) emits an invalid array-to-array C assignment.
- **D13** — `enum(u64)` discriminants above the i64 storage maximum are unsupported (clean `error[3000]`; no wrong code).

## 🔧 Breaking Changes / Upgrade Notes

- A negative integer case item on an **unsigned** switch condition is now a
  level-0 `error[3062]` (previously accepted with incorrect behavior).
- An enum discriminant, explicit or implicit, beyond the i64 storage maximum is
  now rejected (`error[3000]`); `enum(u64)` above i64 max remains unsupported
  (D13).
- The canonical Win9x compiler is the OpenWatcom static-CLIB build; the MinGW
  CRT build is a separate optional artifact requiring `msvcrt.dll`.
- Programs built with an older 0.21.1 emitted build script should be re-emitted
  with 0.21.2 to pick up the current runtime and link lines.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Zni005 (DeepseekV4+Opencode)*

---

# Z98 0.21.1 "Terephthalic Acid" (hotfix) Release Notes

This is a **hotfix** for **0.21.0 "Terephthalic Acid"**. It fixes programs built
for, or cross-built for, Windows 9x: MinGW chunked links no longer embed CRT
startup, GUI programs no longer depend on a C `WndProc` trampoline or a static
`DDRAW.DLL`, and `z9play` console output is live. There is **no new language
feature and no breaking change**; the compiler fixed point moves to seed
**v132** (`108fed5c1d143d0d905fdb3e2fd120e9`).

## 🚀 Timeline

- **2026-10-29** — Z98 **0.21.0 "Terephthalic Acid"** released (seed v129).
- **2026-11-02** — Win9x emission fixes rotate the seed v130 → v131 (emitted
  scripts self-sufficient, stdout-only logging); they are included here.
- **2026-11-03** — This hotfix: **Z98 0.21.1 "Terephthalic Acid" (hotfix)**,
  seed **v132**; the Win9x link/GUI/console defects from 0.21.0 are fixed.

## ✨ Headline Capabilities

**Win9x link correctness**
- Emitted MinGW partial/chunk links use `-nostdlib`; only the final link keeps
  startup. The no-CRT final link adds `-lwinmm` for the waveOut path.

**no-CRT runtime hardening**
- `strlen`/`memcpy`/`memset`/`strncmp` shims are opaque to `-O2` idiom
  conversion (no self-call recursion), covered by a static self-call gate and a
  Wine `-O2` smoke.

**GUI without the trampoline**
- `std_gfx_pal` registers `DefWindowProcA` and polls `IsWindow`/`GetClientRect`
  for close/minimize/resize; the deleted C `WndProc` shim is no longer shipped
  or required.
- DirectDraw is loaded dynamically (`LoadLibraryA("ddraw.dll")` +
  `GetProcAddress`) with the 16-color GDI fallback; GUI executables import no
  `DDRAW.DLL`. MSVC/MinGW GUI link lines add `user32`/`gdi32`.

**z9play live output**
- Console metadata/status/errors/final output flush immediately, including long
  `--wav` decodes (start + periodic progress lines); the default no-CRT link
  gets a no-op `fflush` shim.

**Examples**
- Every `examples/z98/*/README.md` documents working Linux and Windows zig1
  build recipes.

## 🛠️ Build Machine & Toolchain

Unchanged from 0.21.0. The Linux release artifacts were built and measured on an
**AMD Ryzen 7 7700X 8-core/16-thread up to ~5.58 GHz, 32 GB RAM, Debian
GNU/Linux 12 (bookworm)** machine with **gcc 12.2.0**,
**i686-w64-mingw32-gcc 12-win32**, **Wine 8.0**, and `gcc -m32` available. No
MSVC or OpenWatcom is available locally; the Win9x `zig1_w32.exe` is the
operator-built static-CRT binary. Linux artifacts are `gcc -m32` builds;
Windows archives are built in the `-osw` target flavour.

## 💾 Minimum Requirements

**Unchanged from 0.21.0.** At v132, RUN is **~20 MB** peak RSS at `-s0`: D-safe
**6.85 s / 20,300 kB**, D-fast **6.66 s / 19,920 kB** (medians of 3). BUILD from
source is dominated by the gcc backend: Row E measured **9.28 s / 181,432 kB**
(~177 MB). The Windows runtime is **not measured**; Wine is evidence only.

Measured spill ladder at v132 (`-ffast --markers --track-memory`; medians of 3):

| Level | Peak RSS (KiB) | Pool (K) |
|---|---:|---:|
| `-s0` | 19,844 | 18,645 |
| `-s1` | 45,648 | 50,402 |
| `-s2` (`-mm128`) | 95,152 | 119,394 |
| `-s3` (`-mm128`) | 95,188 | 119,394 |
| `-s4` (`-mm128`) | 98,748 | 123,490 |
| `-s5` (`-mm128`) | 101,272 | 126,562 |
| `-s6` (`-mm128`) | 103,108 | 130,658 |

Optional deep-input evidence at a 1 MB stack: the 120-term `+` chain ran
**0.05 s / 7,064 kB**; the 300-deep block fixture ran **0.00 s / 4,636 kB**.

## ⏱️ PII/PIII Time Estimates

Engineering estimates — **not measurements**. Clock-scaled from the v132
medians via `T_p = T_m × f_m/f_p × k` (`k = 1.0`; `f_m` = 4.0 GHz conservative
single-core figure for the 7700X; PII 300–450 MHz, PIII 700–1000 MHz).

| Row | Median `T_m` (s) | PII 300–450 MHz (s) | PIII 700–1000 MHz (s) |
|---|---:|---:|---:|
| D-safe | 6.85 | 60.9 – 91.3 | 27.4 – 39.1 |
| D-fast | 6.66 | 59.2 – 88.8 | 26.6 – 38.1 |
| E (gcc compile+link) | 9.28 | 82.5 – 123.7 | 37.1 – 53.0 |

Row E is the memory-bound row (~177 MB peak RSS) and carries the 1.5–3×
memory-band caveat: roughly up to ~371 s on PII and ~159 s on PIII at the worst
end. D-safe/D-fast peak at ~20 MB and track the clock ratio more closely.
Verify on the operator's real VM.

## 📦 Release Artifacts

The staged 0.21.1 set is **zig1 + seed, no zig0** (git-ignored
`release/staging/0.21.1/`):

| File | Size (B) | md5 | Notes |
|---|---:|---|---|
| `zig1_linux32` | 3,585,348 | `108fed5c1d143d0d905fdb3e2fd120e9` | v132 seed binary; ELF 32-bit i386; equals the fixed point |
| `src_c_zig1_linux.tgz` | 2,040,283 | `3bbd81a92df14d3a6eff6b2d42e5efe6` | self-emission C89 archive (52 `.c` + 51 `.h` raw; 48 + 49 canonical) |
| `src_c_zig1_w32.zip` | 2,068,392 | `d41f945c4bee2f5206826408311cb6a6` | `-osw` self-emission; byte-identical members to the linux flavour |
| `zig1_src.tgz` | 1,101,827 | `d178e3c0c48939a3fa1cec4672cace05` | `sf/src` + 50-file `lib/` + `RELEASE_README.txt` |
| `zig1_src.zip` | 1,181,078 | `16e848832097c8b18cf451f73d746863` | identical tree, zip format |
| `zig1-seed.tgz` | 3,702,406 | `9244ae831cb41ee9b71b1187a9f23820` | v132 seed archive |
| `zig1_seed_w9.zip` | 2,596,656 | `2cfd893244ff3a7fbc317bb4221babdf` | v132 Win9x companion seed (sources + build scripts; no prebuilt exe) |
| `zig1_w32.exe` | PENDING | operator-built static-CRT; hash to be recorded in MANIFEST.txt after the operator build | PE32 i386 Win9x-class compiler; pending operator build |

The shipped `lib/` payload is **50** std files (`std.zig` + 49 `std_*.zig`);
`lib/manifest.md5` md5 is `a7ada3edfa99ba091a5ef1096550b908` (changed because
`std_gfx_pal.zig` is part of `lib/`). `zig1_w32.exe` is the **operator-built
static-CRT** compiler (MSVC `/MT` or OpenWatcom static CLIB): it embeds the C
runtime, has **no `msvcrt.dll` dependency**, and is verified with the `9x`
import gate when it arrives. The MinGW CRT build is a **separate optional
artifact** that **does require `msvcrt.dll`**; it is not the Win9x binary.
`zig1_src` ships 222 files (170 `sf/src` + 51 `lib/` + `RELEASE_README.txt`):
the obsolete `sf/src/include/zig_gfx_wndproc.c` shim is deleted, so the count is
one lower than 0.21.0's 223.

## ⚠️ Known Issues

Open-only entries after Phase 2.5 (no fixed defect is listed):

- **D3** — conditional `@import` still parse-loads a sema-dead arm outside the parse probe; false reject only.
- **D4** — static-analyzer cluster (dead-arm parity, unseeded params/returns, capture aliases, provenance lookup, test drift); false diagnostics possible on complex code.
- **D5** — an `extern fn` with a body is accepted then emitted as a declaration only; non-cdecl callbacks cannot be defined.
- **D7.3** — a nested write through `arr[i].field[0..]` can target a by-value temporary; the store is silently lost.
- **D8** — stdout is split between C stdio builtins and PAL `std.fmt`; mixed writes can reorder or lose buffered output on abnormal exit. **Mitigated in `z9play` only** (0.21.1 adds explicit flushes); no compiler-level change.
- **D10** — no first-class calling conventions; Win32 `WNDPROC`/callbacks need a C trampoline. 0.21.1 removes the `std_gfx` shim by polling instead, but the language limitation remains.
- **D12** — a module-scope untyped array literal (`pub var arr: [3]u32 = .{...}`) emits an invalid array-to-array C assignment.

## 🔧 Breaking Changes / Upgrade Notes

**None.** Commands, flags, diagnostics, the language surface, and the 50-file
`lib/` set are unchanged from 0.21.0. Programs built with an older 0.21.0
emitted build script should be re-emitted with 0.21.1 to pick up the MinGW/GUI
link fixes.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Zni005 (DeepseekV4+Opencode)*

---

# Z98 0.21.0 "Terephthalic Acid" Release Notes

We are proud to announce the release of Z98 version **0.21.0**, codenamed **"Terephthalic Acid"** — the first release after **0.20.0 "Oxalic Acid"** and a release built entirely from the committed seed. It covers **1,864 commits** from the 0.20.0 finalize commit (`ab49e167`) to the release content freeze (`d609186c`), plus the Win9x truth hotfix (`cdec5098`, `1e7b303a`): the seed/self-hosting migration with **zig0 retired**, mutable `for` captures and sema-only `--check`, stricter Zig fidelity, continuation-stack lowering, the full secure-networking standard library, the `z9dbg` debugger, the `std_gfx` GUI layer and `z9edit` editor, and the Win9x conformance work. The release ships **zig1 + seed, no zig0**.

## 🚀 Timeline

- **2026-09-06** — Z98 0.20.0 "Oxalic Acid" released: the first fully self-hosted release. There is **no 0.20.0 tag**; provenance is the finalize commit `ab49e167`.
- **2026-09-06 → 2026-10-29** — 0.21.0 development window: **53 days (~7.6 weeks)**, **1,864 commits** from `ab49e167` to the release content freeze `d609186c`, with no merges; the Win9x truth hotfix rounds (`cdec5098`, `1e7b303a`) and seed v129 rotation (`b5580232`) follow the freeze.
- **2026-10-29** — This release: **Z98 0.21.0 "Terephthalic Acid"**.

## ✨ Headline Capabilities

**Self-hosting and seed**
- Rebuild Z98 from the committed **v129** seed with only `gcc`; fixed point `c1bb4c0e7cbb3d9f4a808491f1a5772d`, two-hop closure `hop1 == hop2`; `lib/` now ships **50** std files (`std.zig` + 49 `std_*.zig`).
- `zig0` is retired from the build path; the seed model (`scripts/seed/build_from_seed.sh`) is authoritative.
- Win9x companion seed zip (`zig1_seed_w9.zip`) with static-CRT/MSVC and OpenWatcom build scripts.

**Language and compiler**
- Mutable `for` captures `|*item|`, `|*item, index|`, `|*_|` bind a pointer into the iterable.
- Sema-only `--check` (rc 0/2, all diagnostics) plus `error[3077]` for semantic-analysis depth and `error[3078]` for unsupported mutable captures.
- Stricter Zig fidelity: string literals typed `*const [N]u8`, implicit enum→int rejected without `@enumToInt`, invalid coercions hard `error[3000]`.
- Continuation-stack lowering removes deep-expression C-stack failures; D11 declarations-before-statements, CRLF Windows files, warning-clean emission, and MinGW fallback build scripts.

**Standard library**
- Full Phase 1 secure-networking stack: `std_net`, `std_tcpip`, `std_crypto`, `std_cipher`, `std_ecc`, `std_asn1`, `std_x509`, `std_tls`, `std_http`, `std_wireguard`.
- Codecs and algorithms: `std_noise`, `std_lz4`, `std_zstd`, `std_num`, `std_pathfind`, `std_physics`, `std_hpa`, `std_fold` (re-exported as `std.fold`), plus `std_async` and `std_stream`.

**Debugger**
- `-d`/`--debug` sidecar map emission (`--output-dir` required) and `z9dbg` with Linux ptrace/DWARF and Win98/Win9x COFF/DWARF-in-PE backends.

**GUI and editor**
- `std_gfx`/`std_gfx_pal` windowed DirectDraw7 cell layer with a 16-color GDI fallback, plus `gfx_demo`.
- `z9edit` single-file editor: gap buffer, syntax/declared-identifier colors, bracket matching, undo, clipboard, themes (white/solarized/dark), `z9edit.ini`/`.cfg` config, and F2 switching.

**Win9x conformance**
- 16-color GDI fallback, visible error dialogs, CRLF batch files, `/Za` `/WX` `/za` `/we` removed from generated scripts, warning-clean emission, MinGW CRT/no-CRT fallback scripts, and the Win9x import gate.
- **Win9x truth hotfix**: source identifiers reserved by MSVC 6 / OpenWatcom (`cdecl`, `near`, `far`, `stdcall`, …) and the emitted `Z98_*`/`zig_*`/`pal_*`/`zT_*`/`zF_*`/`zG_*` namespaces are escaped in the raw-mint path; the emitted `.bat` files are `command.com`-safe, stop on `if errorlevel`, never print `Built:` after a failure, and link gcc via `@z98_link.rsp`.

**Async**
- Multi-module `__Z98Step_<f>` emission, pointer-based `std.async` task handles, and suspending `export fn` synchronous drivers.

**Examples**
- `z9play`, `z9torr`, `z9dbg`, `gfx_demo`, `z9edit`, `wireguard_demo`, and the TLS demo.

## 🛠️ Build Machine & Toolchain

The Linux release artifacts were built and measured on an **AMD Ryzen 7 7700X 8-core/16-thread up to ~5.58 GHz, 32 GB RAM, Debian GNU/Linux 12 (bookworm)** machine with **gcc 12.2.0**, **i686-w64-mingw32-gcc 12-win32**, **Wine 8.0**, and `gcc -m32` available. No MSVC or OpenWatcom is available locally; the Win9x `zig1_w32.exe` is the operator-built static-CRT binary. Linux artifacts are `gcc -m32` builds; Windows archives are built in the `-osw` target flavour. Linux-facing archives are `.tgz`; win-facing archives are `.zip` so they unpack directly on win9x-era targets.

## 💾 Minimum Requirements

**Running** `zig1` measured **~20 MB** peak RSS at `-s0` on v129: D-safe (`-s0`, default `-fsafe`) is **6.82 s / 20,336 kB** (~19.9 MB), and D-fast (`-s0 -ffast`) is **6.68 s / 19,696 kB** (~19.2 MB). The old **~16 MB** RUN claim no longer holds at v129; use the measured ~20 MB figure. **Building** the compiler from source is dominated by the gcc backend: Row E (`sh build_target.sh linux zig1_next`, gcc `-m32` compile+link of the D-fast output) measured **9.57 s / 180,328 kB** (~176 MB). The Row E binary `6d64c270…` is a build-recipe binary, not the fixed point. Windows runtime memory was not measured; Wine is evidence only.

Measured spill ladder at v129 (`-ffast --markers --track-memory`, RSS median / `pool`):

| Level | Peak RSS (KiB) | Pool (K) |
|---|---:|---:|
| `-s0` | 19,740 | 18,633 |
| `-s1` | 46,368 | 51,414 |
| `-s2` (`-mm128`) | 95,868 | 120,406 |
| `-s3` (`-mm128`) | 95,732 | 120,406 |
| `-s4` (`-mm128`) | 99,420 | 124,502 |
| `-s5` (`-mm128`) | 100,988 | 126,550 |
| `-s6` (`-mm128`) | 103,008 | 130,646 |

Optional deep-input evidence at a 1 MB stack: the 120-term `+` chain ran **0.05 s / 7,040 kB**; the 300-deep block fixture ran **0.00 s / 4,496 kB**. All numbers are medians of 3 at v129; see `measurements.md` for the raw logs.

## ⏱️ PII/PIII Time Estimates

Engineering estimates — **not measurements**. Clock-scaled from the v129 medians via `T_p = T_m × f_m/f_p × k` (`k = 1.0` clock-only lower bound; `f_m` = 4.0 GHz conservative single-core figure for the 7700X; PII 300–450 MHz, PIII 700–1000 MHz). Memory-bound phases scale worse by the stated 1.5–3× upper rationale.

| Row | Median `T_m` (s) | PII 300–450 MHz (s) | PIII 700–1000 MHz (s) |
|---|---:|---:|---:|
| D-safe | 6.82 | 60.6 – 90.9 | 27.3 – 39.0 |
| D-fast | 6.68 | 59.4 – 89.1 | 26.7 – 38.2 |
| E (gcc compile+link) | 9.57 | 85.1 – 127.6 | 38.3 – 54.7 |

Row E is the memory-bound row (~176 MB peak RSS) and carries the 1.5–3× memory-band caveat; D-safe/D-fast peak at only ~20 MB and track the clock ratio more closely. Verify on the operator's real VM.

## 📦 Release Artifacts

The staged 0.21.0 set is **zig1 + seed, no zig0** (git-ignored `release/staging/0.21.0/`):

| File | Size (B) | md5 | Notes |
|---|---:|---|---|
| `zig1_linux32` | 3,560,024 | `c1bb4c0e7cbb3d9f4a808491f1a5772d` | v129 seed binary; ELF 32-bit i386; equals the fixed point |
| `src_c_zig1_linux.tgz` | 2,028,819 | `98e38b070fb7b02f2352a98c9b09beab` | self-emission C89 archive (52 `.c` + 51 `.h` raw; 48 + 49 canonical) |
| `src_c_zig1_w32.zip` | 2,056,674 | `48c229b674343deddf2a7f7dda69bdd9` | `-osw` self-emission; byte-identical members to the linux flavour |
| `zig1_src.tgz` | 1,099,651 | `edeca691a0740ed8e4f32eacf9690e29` | `sf/src` + 50-file `lib/` + `RELEASE_README.txt` |
| `zig1_src.zip` | 1,179,334 | `fa8d63da5759039407248c34a60b5f3c` | identical tree, zip format |
| `zig1-seed.tgz` | 3,681,168 | `af4a480f16e833a26f29210fec9a30b5` | v129 seed archive |
| `zig1_seed_w9.zip` | 2,581,045 | `f6aa60cb05e7533b9f24afa1040ad0d3` | v129 Win9x companion seed (sources + build scripts; no prebuilt exe) |
| `zig1_w32.exe` | PENDING | operator-built static-CRT; hash to be recorded in MANIFEST.txt after the operator build | PE32 i386 Win9x-class compiler; pending operator build |

The shipped `lib/` payload is **50** std files (`std.zig` + 49 `std_*.zig`); `lib/manifest.md5` md5 is `8b78593a7dabb86f9f01cd9e7994ab9f`. `zig1_w32.exe` is the **operator-built static-CRT** compiler (MSVC `/MT` or OpenWatcom static CLIB): it embeds the C runtime, has **no `msvcrt.dll` dependency**, and is verified with the `9x` import gate when it arrives. The MinGW CRT build is a **separate optional artifact** that **does require `msvcrt.dll`**; it is not the Win9x binary and is not shipped as one. A future packaging task will offer OWC/MSVC/MinGW variants for users to choose.

## ⚠️ Known Issues

Open-only entries after Phase 2.5 (no fixed defect is listed):

- **D3** — conditional `@import` still parse-loads a sema-dead arm outside the parse probe; false reject only.
- **D4** — static-analyzer cluster (dead-arm parity, unseeded params/returns, capture aliases, provenance lookup, test drift); false diagnostics possible on complex code.
- **D5** — an `extern fn` with a body is accepted then emitted as a declaration only; non-cdecl callbacks (e.g. Win32 `stdcall`) cannot be defined.
- **D7.3** — a nested write through `arr[i].field[0..]` can target a by-value temporary; the store is silently lost.
- **D8** — stdout is split between C stdio builtins and PAL `std.fmt`; mixed writes can reorder or lose buffered output on abnormal exit.
- **D10** — no first-class calling conventions; Win32 `WNDPROC`/callbacks need a C trampoline.
- **D12** — a module-scope untyped array literal (`pub var arr: [3]u32 = .{...}`) emits an invalid array-to-array C assignment.

## 🔧 Breaking Changes / Upgrade Notes

- **Implicit `enum`→`int`** now requires `@enumToInt`; other previously tolerated invalid coercions are now `error[3000]`.
- **String literals** are typed `*const [N]u8`; code depending on the old bare pointer type may need an annotation or coercion.
- **`-d`/`--debug`** requires `--output-dir`.
- **`zig0` is retired**; the shipped seed archive is the supported rebuild path (there is no zig0 in the release).
- **Generated Windows scripts** no longer pass `/Za`, `/WX`, `/za`, or `/we`.
- **Additional verified strictness**: two-argument `@ptrFromInt` is rejected; assignment used as an expression is rejected; type values in value position, `[_]T` outside inferred-length positions, and `anytype` in signatures are rejected.
- **Tooling note**: depth-limit trips are now `error[3077]` (limit class), not the old `error[3043]` ICE classification.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Zni005 (DeepseekV4+Opencode)*

---

# Z98 0.20.0 "Oxalic Acid" Release Notes

We are proud to announce the release of Z98 version **0.20.0**, codenamed **"Oxalic Acid"** — a **major** release and the first fully self-hosted release of Z98. The self-hosted `zig1` compiler — written in Z98 itself and running from the ANSI C89 it emits — now builds itself, deterministically. The 0.20.0 binaries in this release are produced entirely by the self-hosted chain (Z98 source emitted to C89, compiled with `gcc`); the C++98 bootstrap compiler (`zig0`) is no longer part of building the compiler.

## 🚀 Timeline

- **2025-12-07** — repository created and the bootstrap (`zig0`) era begins (`b1ad10be` "Initial commit").
- **2026-04-27** — bootstrap era ends and zig1 development begins: the `zig1_start` branch is created from `main` (the last `main` commit is the same day), and the first self-hosted commit `cb11d5c6` ("Self hosting initial milestone0 commit") lands.
- **2026-09-06** — today: **1500** commits on `zig1_start` since `main`.

Elapsed: the project overall spans 2025-12-07 → 2026-09-06 (~9 months). The bootstrap era ran ~4.7 months (2025-12-07 → 2026-04-27). The self-hosted / 0.20.0 development window ran ~4.3 months (2026-04-27 → 2026-09-06).

## ✨ Headline Capabilities

- **Deterministic self-hosting**: `zig1` self-compiles to a byte-identical fixed point. The 4-program dump gate (game_of_life, lisp_interpreter_curr, json_parser, mud_server) is byte-stable, the goldens are 9/9 and the target matrix 21/21, and the corpus (428 repros, `-s0`) stands at OK=406 / FAIL=13 / GREEN=9 (EXPECTED_FAIL v70). The emission chain gen-0 → zig1 → self-emission → fixed point (`9c1d956a` → `e791ffd2` → `c0102983` → `10f0ca2b`) is byte-identical at every hop.
- **Language builtins**: `@offsetOf` / `@bitSizeOf` / `@bitOffsetOf`, `@intFromPtr` / `@ptrFromInt` / `@fieldParentPtr`, `@bitCast`; `export fn` / `export var`; cross-module `pub var` stores; `switch` case ranges; clean diagnostics.
- **Target model**: `-osl` (linux) / `-osw` (windows) with the `--target linux|windows` alias select the compile target; `@isWindows()` is target-aware.
- **std_net**: rewritten as target-selected extern `wsock32` (windows) / libc (POSIX) bindings with `WSAStartup` initialisation, `createTcpClient`, and `htonsManual` / `htonlManual`; the 11 `@socket*` builtins were removed from the compiler, so networking programs now use the std library.
- **Upgraded showcase examples**: `lisp_interpreter_upgraded` and `rogue_mud_upgraded` (with committed canonical and demo goldens) plus a net demo client and the `verify_upgraded.sh` closeout harness.

## 🛠️ Build Machine & Toolchain

The 0.20.0 binaries were built on an **AMD Ryzen 7 7700X 8-core/16-thread up to ~5.58 GHz, 32 GB RAM, Debian** box with **gcc/g++ 12.2.0** and **i686-w64-mingw32-gcc 12-win32**. Linux artifacts are `gcc -m32` builds; Windows artifacts are cross-built with `i686-w64-mingw32-gcc` in the `-osw` target flavour. Linux-facing archives are `.tgz`; the win-facing archives are `.zip` so they unpack directly on the win9x-era targets.

## 💾 Minimum Requirements

Running `zig1` fits within ~16 MB at `-s0`: the self-compile pool measures ≈14.5 MB and the measured peak RSS is ~13 MB. Building the compiler from source is dominated by the gcc backend, which needs ~80 MB when compiling and linking the emitted C89 (~85 MB measured peak for the gen-0 hop; the g++ bootstrap step measures ~182 MB). The next-generation (`zig1_5`) hop — gcc over zig1's own self-emitted C89, a ~2.3× larger C set — measures **~166 MB peak at 3.46 s** and is the figure that applies to every self-host next-generation build. A 16 MB machine can run `zig1`, but it cannot build the compiler from source.

Wall-clock and peak RAM were re-measured on the build machine (median of 3 under `/usr/bin/time -v`):

| Build step | Wall (s) | Peak RAM |
|---|---|---|
| g++ → zig0 (bootstrap) | 1.52 | ~182 MB |
| zig0 → emitted C89 | 3.10 | ~46 MB |
| gcc compile+link → zig1 | 1.87 | ~85 MB |
| zig1 `-s0` self-compile | 1.12 | ~13 MB |
| gcc compile+link of zig1's self-emitted C89 → zig1_5 | 3.46 | ~166 MB |

Clock-scaled engineering estimates for period hardware (PII ~300–450 MHz, PIII ~700–1000 MHz; method as in the README) put the whole battery at ~1.1–1.7 min on a PII and ~30–44 s on a PIII at the clock-only lower bound, with the memory-bound phases (gcc, g++) scaling worse (1.5–3×). These are estimates for the operator's real VM, not measurements.

## 📦 Release Artifacts

Eight artifacts plus MANIFEST.txt are staged for this release (git-ignored `release/staging/`):

- `zig0_linux32`, `zig0_w32.exe` — the C++98 bootstrap, retained for the bootstrap-era build path.
- `zig1_linux32` — the self-hosted compiler; its md5 `10f0ca2b…` reproduces the recorded self-compile fixed point byte-for-byte.
- `zig1_w32.exe` — the self-hosted compiler, Windows (`-osw`) flavour.
- `src_c_zig1_linux.tgz`, `src_c_zig1_w32.zip` — the fixed-point self-emission C89 set (83 files; byte-identical across both target flavours).
- `zig1_src.tgz`, `zig1_src.zip` — the Z98 source tree (`sf/src/*.zig` + `sf/src/include/`) plus `RELEASE_README.txt`; both formats carry identical content.

Win-facing artifacts are `.zip` (win9x-unpackable). There is no `zig0` source archive in this release: `zig1_src` is compiled with a `zig0_linux32` / `zig0_w32.exe` bootstrap binary from the same release (exact steps in the archive's `RELEASE_README.txt`), observing the gcc ~80 MB memory caveat above.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Zni005 (DeepseekV4+Opencode)*

---

# Z98 0.13.0 “2-Propanol” Release Notes

We are proud to announce the release of Z98 version **0.13.0**, codenamed **“2-Propanol”**.

Version 0.13.0 represents the most stable and robust version of the Z98 bootstrap compiler to date. This release focuses on "Hardening" the core semantic engine and implementing critical memory optimizations, ensuring stable multi-module compilation for large-scale projects like the stage 1 Zig compiler.

## 🚀 Memory Optimization Excellence

Version 0.13.0 brings several critical memory optimizations that further solidify Z98's ability to run on 16MB-64MB Pentium I/II hardware.
- **Token Arena Reset**: The token arena is now reset immediately after parsing all modules. This frees approximately **1MB** of memory that is no longer needed during semantic analysis.
- **Shared Emitter Buffer**: We've refactored the `C89Emitter` to use a single shared buffer across all generated files. This eliminates the 128KB-per-file static overhead, saving up to **2.8MB** in large projects.
- **AST Block Reuse**: The `ControlFlowLifter` now reuses existing block nodes instead of cloning them during expression-to-statement transformation, reducing peak memory usage by approximately **0.5MB**.
- **Chunk Size Tuning**: The default arena chunk size has been tuned to 256KB to minimize internal fragmentation and improve memory granularity.

## 🛡️ Systemic Symbol Table Hardening

We have resolved a critical class of bugs related to "Symbol Corruption" that occurred during complex cross-module imports.
- **Preserved Type Metadata**: `Scope::insert` is now hardened to preserve existing type metadata. If an incoming symbol lacks type information, the existing resolved type is maintained, ensuring that once a type is resolved, it remains stable.
- **Pre-Insertion Strategy**: Local variables are now inserted into the symbol table *before* their initializers are resolved. This ensures the variable's name is known even if the initializer contains an error, preventing confusing "undeclared identifier" cascades.
- **Forced Resolution Pass**: At the end of every block, the compiler performs a second pass on any variables that still have an undefined type, ensuring every local variable has a concrete type before static analysis.

## 🏗️ Production-Grade Module Identity

We have overhauled how the compiler tracks and identifies modules to ensure 100% reliable type deduplication across complex import graphs.
- **Canonical Module Identity**: The `TypeRegistry` now uses **Canonical Module Paths** (absolute, normalized, and case-insensitive) as unique keys for type lookups, ensuring that `std.zig` is always `std.zig`, regardless of how it was imported.

## 🛠️ Robust Alias & Placeholder Resolution

The resolution of transitive type aliases and mutually recursive structures has been significantly strengthened.
- **Fixed-Point Placeholder Resolution**: Phase 0.5 now utilizes a **Fixed-Point Iteration** strategy, iterating until convergence to handle even the deepest chains of cross-module type aliases.
- **Deep Alias Unwrapping**: The compiler now deeply unwraps `TYPE_TYPE` chains during type constant resolution, allowing the `TypeChecker` to see through alias layers immediately.

## 📦 Hardening C89 Compatibility

### 📦 Aggregate Initializer Lifting
The `ControlFlowLifter` now automatically identifies aggregate literals (structs, unions, tuples) in non-constant expression contexts and "lifts" them into uniquely named temporary variables. These are then decomposed into field-by-field assignments, ensuring 100% ANSI C89 compliance.

### 🏷️ Enhanced Tagged Union Coercion
Z98 now supports distributed coercion for tagged unions within control-flow expressions. You can return "naked" tag literals (e.g., `.Alive`) from branches of an `if` or `switch`, provided the expected result type is a tagged union.

## 🔍 Static Analyzer Decoupling

The `LifetimeAnalyzer` and `NullPointerAnalyzer` have been decoupled from the lexical scoping system to improve reliability.
- **Post-Check Safety**: Analyzers now rely on the `getRootSymbol` utility, which extracts variable identity directly from AST metadata, ensuring stability even after lexical scopes are discarded.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Jules (AI-Agent)*

---

# Z98 0.12.0 “Isophthalic acid” Release Notes

We are proud to announce the release of Z98 version **0.12.0**, codenamed **“Isophthalic acid”**.

**Isophthalic acid** marks a monumental milestone in the Z98 project. This release represents the final feature-set for our C++ bootstrap compiler (`zig0`) and the official commencement of our journey toward a self-hosted Zig compiler. This release introduces fundamental language features like Tuples, a robust Networking PAL, and a significant evolution in our static analysis capabilities.

## 🛡️ Double-Free Analyzer 2.0

Stability and memory safety are paramount when targeting resource-constrained legacy systems. In this release, the `DoubleFreeAnalyzer` has undergone a major upgrade (Phases 5-8), transforming it from a basic check into a sophisticated static analysis tool:

- **Composite Tracking**: The analyzer now tracks lifetimes across complex aggregate members (e.g., `s.ptr`) and nested structures (arrays, tuples).
- **Transfer History Diagnostics**: Error messages now include a complete transfer history, showing exactly where ownership was originally established and through which assignments it was transferred before a violation occurred.
- **Path-Aware `errdefer`**: The analyzer now correctly understands that `errdefer` blocks only execute on error paths, eliminating false positives in complex cleanup logic.
- **Arena Leak Detection**: Introducing the `-Warena-leak` flag, which helps developers identify memory that was allocated in an arena but never properly managed, ensuring peak efficiency.

## 🏗️ Expanding the Language: Tuples & Networking

### 🧊 Full Tuple Support
Z98 now supports **Tuples**. This includes tuple types (`struct { i32, f32 }`), literals (`.{ 42, 3.14 }`), and zero-indexed member access (`t.0`). In the C89 backend, tuples are lowered into specialized structs with indexed fields, providing a seamless and efficient mapping to the target hardware.

### 🌐 Networking PAL & Socket API
To support the next generation of Z98 applications, we have introduced a minimal **Socket API** to our Platform Abstraction Layer (PAL). This API provides a cross-platform interface for TCP server creation, non-blocking I/O via `select()`, and standard `send`/`recv` operations. It is fully compatible with both Winsock 1.1 on Windows 95/98 and standard POSIX sockets.

## 🔌 Compatibility & Tooling

### 🛠️ OpenWatcom 1.9 Support
Continuing our commitment to legacy toolchains, the bootstrap compiler and its generated code are now fully compatible with the **OpenWatcom 1.9** compiler suite. We have included optimized build scripts (`build_openw.bat`) and standardized PAL headers to ensure a smooth development experience on native 90s hardware.

### 📜 100% Test Stability
The Z98 test suite now comprises **82 batches** of tests, all of which are passing with 100% stability. This includes rigorous verification of the new Tuple support, Networking PAL, and advanced static analysis rules.

## 🚀 The Road to Self-Hosting
With the completion of Milestone 11, we are freezing the feature set of the bootstrap compiler. Our focus now shifts to the **Self-Hosting Phase**. We have already drafted comprehensive design documents for the self-hosted compiler, covering the new LIR-based architecture, advanced type system, and modular design. These documents can be found in `docs/sf/`.

## 📂 New & Updated Examples
- **[MUD Server](examples/mud_server/)**: A minimal telnet Multi-User Dungeon server demonstrating the new Networking PAL and Tuple support.
- **[Game of Life](examples/game_of_life/)**: Enhanced with patterns and optimized C89 lowering.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Jules (AI-Agent)*

---

# Z98 0.11.0 “para-Cresol” Release Notes

We are proud to announce the release of Z98 version **0.11.0**, codenamed **“para-Cresol”**.

Following the foundational work of "Xylene", **para-Cresol** represents a phase of refinement and aromatic enhancement. Just as para-cresol is an essential precursor in the creation of fine fragrances and antioxidants, this release focuses on smoothing out the remaining rough edges of the bootstrap compiler and introducing the final set of language features required for the next stage of our journey: the self-hosted Zig compiler.

This release completes Milestone 11, bringing a suite of quality-of-life improvements and robustness fixes that make the Z98 subset feel more expressive and reliable.

## ✨ Milestone 11: The Refinement Phase

### 🎨 Expressive Control Flow
Z98 now supports **Braceless Control Flow**. For simple `if`, `while`, `for`, and `defer` statements, braces are now optional, allowing for more concise and idiomatic Zig code. The compiler's lifting pass has been updated to handle these cases seamlessly, ensuring they are correctly transformed into safe C89 blocks.

### 🔢 Switch Enhancements
We have introduced support for **Switch Ranges**. You can now use inclusive (`...`) and exclusive (`..`) ranges within switch prongs, significantly simplifying logic for character classes and numeric intervals.

### 🎣 Robust Payload Captures
Payload captures are now fully supported in both `while` loops and `switch` expressions. This allows for safe and elegant unwrapping of Optional types and Tagged Unions, with the compiler ensuring that captures are correctly scoped and initialized even in complex nested loops.

### 🖨️ Print Lowering
A major architectural addition in this release is **Print Lowering**. Calls to `std.debug.print` are now automatically decomposed by the compiler into a series of efficient, direct runtime calls (`__bootstrap_print`, `__bootstrap_print_int`). This eliminates the need for a complex `printf` implementation in the bootstrap runtime and improves reliability on legacy systems.

## 🛠️ Stabilization & Compatibility

### 🏗️ C89 Compliance: Block-Top Declarations
To adhere to the strictest C89 standards (and ensure compatibility with MSVC 6.0), the `C89Emitter` now guarantees that all compiler-generated temporary variables—such as those used for loop indices or expression lifting—are declared at the absolute top of their respective C blocks.

### 🔄 Recursion & Type Resolution
This release fully resolves several deep-seated issues related to recursion. The Lisp interpreter example now runs flawlessly thanks to a "mutable slot" strategy for recursive definitions and a more robust `TYPE_ANONYMOUS_INIT` resolution system for nested aggregate initializers.

### 🔌 Standardized Runtime API
We have standardized the signatures of our core runtime IO functions. `__bootstrap_print`, `__bootstrap_write`, and `__bootstrap_panic` now consistently use `const char*` signatures, resolving signedness warnings and improving interop with standard C libraries.

## 📂 New & Updated Examples
- **[Mandelbrot](examples/mandelbrot/)**: A new example demonstrating floating-point performance and the new braceless syntax.
- **[Lisp Interpreter](examples/lisp_interpreter_curr/)**: Now fully functional with recursive `define` and improved 32-bit alignment.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Jules (AI-Agent)*

---
**Note:** Z98 is an independent project and is not affiliated with the official Zig project. It continues to serve as a bridge between the modern world of Zig and the classic hardware of the late 90s.

***

# Z98 0.10.0 “Xylene” Release Notes

We are pleased to announce the first official release of the Z98 compiler, version **0.10.0**, codenamed **“Xylene”**.

Z98 is an independent, self‑hosting subset of the Zig language, designed to target 1998‑era hardware and software (Windows 95/98/ME). By generating clean, portable ANSI C89 code, Z98 brings a selection of modern language features—error unions, `defer`, slices—to legacy systems with extreme resource constraints.

The name **Xylene** (pronounced *ZY-leen*) was chosen because, like the chemical compound, this release serves as a fundamental building block for the Z98 ecosystem—a stable, essential foundation upon which future stages will be built. Xylene is also a solvent used to dissolve complex substances; similarly, this release aims to dissolve the complexity of bringing modern language concepts to older platforms.

## 🚀 Hero Milestone: Cross‑Compiler Stability
The primary goal of this release is to establish a rock‑solid bootstrap compiler. We have focused on making `zig0` itself compile and run reliably across a variety of environments, verifying that:

- It builds with **G++**, **Clang++**, and **MinGW‑w64** (with minor identifier adjustments to avoid collisions with Windows headers).
- The generated C89 code compiles cleanly with **`gcc -m32`**, **`musl‑gcc`**, and is designed to be compatible with **MSVC 6.0**.
- Peak memory usage stays well below **16 MB**, making it viable for actual Pentium‑class hardware with limited RAM.

We consider this the most important achievement of the release: a compiler that can be built and run on the systems it targets, and whose output is portable C89.

For detailed test results, see [Cross-Compatibility Tests](archive/zig0/docs/reference/cross_compatibility_tests.md).

## ✨ Key Features

### 📦 Separate Compilation & Multi‑Module Support
The compiler now fully supports multiple modules. It resolves `@import` dependencies, emits each module as its own `.c` and `.h` file, and automatically generates `build_target.sh` / `build_target.bat` scripts to build the final executable. This reflects the way real‑world C projects are structured and paves the way for larger applications.

### 🛠️ AST Lifting (Expression‑to‑Statement Transformation)
Zig’s expression‑oriented syntax doesn’t always map directly to C89’s statement‑based nature. We implemented an **AST Lifting** pass that transforms expression‑form `if`, `switch`, `try`, `catch`, and `orelse` into safe, statement‑based blocks with temporary variables. This allows these constructs to be used in complex contexts while keeping the generated C code simple and C89‑compliant.

### ⚠️ Advanced Error Handling
The compiler now supports error unions (`!T`), `try`, `catch`, and full `defer` / `errdefer` semantics. These features are not just parsed; they are correctly lowered to C89 code that runs on the target platforms. `errdefer` execution is conditional on error returns, which is handled by a per‑function error flag.

### 🧬 Rich Type System
- **Slices (`[]T`)**: First‑class support for pointer+length pairs, with slicing syntax `arr[start..end]` and automatic array‑to‑slice coercion.
- **Tagged Unions (`union(enum)`)**: Safe unions with payload captures in `switch` statements.
- **Optional Types (`?T`)**: Type‑safe nullability with the `orelse` operator.
- **Recursive Types**: Complex, mutually recursive structures are handled via a two‑phase placeholder resolution system.

## 📚 Documentation
- [Z98 Language Specification](docs/reference/Language_Spec_Z98.md)
- [C89 Emission Reference](archive/zig0/docs/reference/c89_emission.md)
- [Building Z98](archive/zig0/docs/Building.md)
- [Z98 Design Philosophy](archive/zig0/docs/design/DESIGN.md)

## 📂 Featured Examples
- **[Hello World](examples/hello/)**: The classic starting point.
- **[Prime Sieve](examples/prime/)**: Basic arithmetic and loops.
- **[Heapsort](examples/heapsort/)**: In‑place sorting with arrays.
- **[Quicksort](examples/quicksort/)**: Function pointers and recursion.
- **[Lisp Interpreter](examples/lisp_interpreter_curr/)**: A non‑trivial application that exercises the type system, error handling, and memory management.

## 👥 Contributors
Z98 is made possible by the dedicated work of its contributors.

*@melkyr-Andres Hernandez*
*Jules (AI-Agent used to help out)*

---
**Note:** Z98 is an independent project and is not affiliated with the official Zig project. It does not aim to replace Zig or C89, but rather to offer a compatible subset that can run on extremely limited hardware. This release is the first step in that journey; we expect it to have limitations and welcome feedback.
