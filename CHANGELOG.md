> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

## [0.30.0] - "Ethylenediaminetetraacetic Acid (EDTA)"

Released 2026-12-20 (UTC). This release supersedes 0.21.2 and rolls up seed
rotations v135-v183 (49 rotations, 2026-11-04 through 2026-12-19), the retired
`zig0` bootstrap archive and repository tidy, and the v183 release artifacts.
The audited range since the 0.21.2 boundary (`a7f0d6eff`, 2026-11-04) contains
1,245 commits (1,223 non-merge + 22 merges) over 46 days. The compiler fixed
point moves to seed **v183**
(`f6f7fc8adecc6c38802e2acfa04000aa`). Z98 0.30.0 ships Linux/C/source/seed/kit
artifacts only; Windows/Win9x compiler binaries are excluded by an
operator-signed waiver dated 2026-12-20.

### Added
- **Seed v183 (P5M5 post-audit stdlib batch)** committed: rotation date
  2026-12-19, packaging base `f8d45462`; fixed point / seed binary md5
  `f6f7fc8adecc6c38802e2acfa04000aa`; archive md5
  `87cc316158d6f5c59240387a04c43cda`; Win9x companion zip md5
  `d458c3babcb71ae0869765dd2f075811`; `gen/` 48 canonical `.c` + 49 canonical
  `.h` (13,488,153 bytes); `lib/` 130 std `.zig` files with manifest md5
  `c4d2cc2d2b3cbc662dd9f3d033cb75f0`; fixture pin 532 directories. The v135 ->
  v183 rotations grew `lib/` from 51 to 130 std files. The Win9x companion
  `build_target_crt.bat`/`build_owc_crt.bat` builds are static-CRT (no
  `msvcrt.dll`) and the compiler source is `-fsafe`-clean; no-CRT `zig1` remains
  deferred to `asm_x86` (emitted programs still default to no-CRT).
- **P5M5 stdlib batch**: `std_xml` resumable pull parser; `std_flow` reader
  layout/pagination; `std_html` subset parser; `std_ui` progress/table/tree/pager
  widgets plus shared key constants; `std_dav`, `std_ws`, `std_rss`, and
  `std_epub`; `std_http` auth/status/redirect/417 helpers and fixed 32 KiB
  transport buffer; `std_time` RFC1123/RFC3339 parsers; plus gates, fuzz, and
  perf fixtures.
- **P5M5 apps and A-series completion**: A0 `z9gem` live Gemini request send
  fix and A0b real-site live Gemini navigation verification; A1 `z98dav`
  CLI/WebDAV client with credential redaction and A2 dual-pane commander; A3
  `z98feed` store/refresh service and A4 list/preview reader UI; A5 `z98epub`
  EPUB import/library store and A6 library/paginated reader UI; A7 20-app kit,
  docs, and final verification. The v183 kit has 20 apps, 20 prebuilt EXEs, 120
  wrappers, and 2,238 generated C/H files (`z98-0.30.0-p5-kit.zip`, 3,049 files
  excluding `.build`).
- **Phase 3 missing libraries and stdlib/app work (v136-v141)**: `std_zstd`
  dictionaries and frame content-size helper; `std_deflate` zlib/deflate
  inflate; `std_http` POST/streaming sink/GET/body helpers/EOF flush;
  crypto/checksum performance work (GHASH, SHA-1, SHA-256/512, BLAKE2s, MD5,
  ChaCha20, CRC32, deflate, adler32); `z9zstddecomp`; `z9git` object store,
  smart HTTP, resumable clone, and bounded memory; `tls_demo` HTTPS POST; and
  `z9torr` scheduler/verification improvements.
- **Phase 3.1 general-purpose allocator**: portable page allocator, TLSF small
  tier, medium page free lists, large objects/profiles/stats/resize, safe
  checks/decommit, `std.pool`, limited GPA-aware analyzer, integration/docs, and
  gates.
- **Phase 3.3 HTTP/2 client**: TLS ALPN negotiation, HPACK codec, HTTP/2 frame
  codec, connection/streams/flow control, body API, local h2 integration
  coverage, and graceful/force close hardening.
- **Phase 4 `z9gb` Game Boy emulator**: headless deterministic platform, DMG
  core/PPU/APU/MMU/MBC/timer/saves, CGB banking/palettes/double-speed/HDMA/APU,
  SM83 x86 dynarec with interpreter fallback, Win32 backend with GDI/waveOut
  fallbacks, and compatibility fixes (VBlank/joypad IRQ, MBC7, MBC5 rumble,
  coverage stats, configurable keymap, explicit `--frames`).
- **Undersanded game example M1-M15 plus partial M16**: content/data/save/UI/
  economy/combat/audio/options/assets/boss/score/balance milestones plus partial
  Win9x hardware UX/perf work; complete M16 hardware signoff is not claimed.
- **P5 M1 trusted base (v157-v158)**: `std_time` UTC/civil, `std_sntp`,
  `std_state` CRC rollback writer, `std_time_sync`, `std_rootca` bundle/time
  gate, `std_qr` encoder, `std_bmp` writer, `z98time` clock rescue, and
  `qrtool`.
- **P5 M2 bytes-in/out (v159-v160)**: `std_http1`, `std_multipart`, `std_path83`,
  `std_shell`, `std_resident`, `std_wsa_async`/`std_net` TCP extension,
  `std_gdi_capture`, Win32 binding ownership, `z98shot`, `z98drop`, and
  `z98res`.
- **P5 M3 codecs/pixels (v162-v166)**: `std_json` parser, `std_image`/font,
  gzip/`std_zip`, `std_bmp` read, `std_png`/`std_pngenc`, `std_gif`,
  `std_tga`/`std_pnm`, baseline JPEG decoder, `z98view`, `z98wall`
  (composition/collection/cache/HTTPS/resident/calendar), and optional `z98zip`.
- **P5 M4A/M4B (v167-v170)**: scaled JPEG/PNG decode/downscale, resident
  launcher/LAN address, metadata-first fetch, worker/resident wall; PQ TLS
  (`SHAKE`/Keccak, ML-KEM, ML-DSA, SLH-DSA, AES-256-GCM/SHA-384, PQ X.509 OIDs,
  RSA-PSS, hybrid PQ TLS/HRR), `z98tls --probe`, and PQ Win9x kit.
- **P5 M4C/M4D (v171-v177)**: publish/upload substrate (`std_jsonw`, PNG enc,
  larger QR, uploads/redirects/credentials/clipboard), `z98arch`, `z98sky`,
  `z98up`, `z98clip`, photo ingest; M4D `std_ui` contracts/dock/diff/scroll/
  widgets/modals, `std_gfx` scroll, TLS TOFU/line reader, 100-continue/IPP,
  `std_gemini`/`std_irc`/`std_ipp`/`std_ps`/`std_pwg`, app-common UI/
  PixelSource, and `z98gem`/`z98irc`/`z98print`/`z98shot` integration.
- **Hardware/OWC and IRC/Gemini/print fixes (v180-v181)**: no-CRT CRT shims
  (`fix(emit): add no-CRT CRT shims`, seed v180); G1 declaration-order
  struct-field array zeroing; G2-a/b/c aggregate zero-init; G2-d tagged-union
  array payload zeroing; strict-C89/OWC generated-C gate extension; authorized
  F1 fast depth pin rebaseline; IRC local echo/help/`/list`; Gemini TOFU/status/
  help; `z98print` F1 help; and v181 kit regeneration.

### Changed
- **Bootstrap archive and repository tidy (Tasks 1-8)**: complete bootstrap
  classification, disclaimer, and dependency audit; 888 tracked bootstrap-era
  files moved byte-unchanged to `archive/zig0/` with
  `archive/zig0/README.md`, `archive/zig0/MANIFEST.md`, and checksums
  (`docs/reference/Caveats_and_Workarounds.md` split: original bytes archived,
  current self-host sections kept active); tracked
  `scripts/release/check_repo_hygiene.sh` gate with self-tests; active script
  defaults require explicit compiler paths; active references rewritten to
  current or `archive/zig0/...` targets; canonical disclaimer added to 685
  active docs (671 files touched); `docs/sf/AGENTS.md` and
  `docs/sf/QUICK_REF.md` amended to post-bootstrap v183 truth.
- **Release preparation (Tasks 9-11)**: evidence audit of post-0.21.2 commits
  through audit HEAD `2d9879c58`; fresh v183 measurements and release gates
  under `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/`; staged
  Linux/C/source/seed/kit artifacts plus manifest and waiver under git-ignored
  `release/staging/0.30.0/`.
- **stdlib paint/present and graphics path**: px row/span fill/blit, cell
  present/clear fast path, run-based cell text, px glyph runs/present policy,
  direct-consumer runner/app perf tracking, and non-565 GDI present fix.
- **Documentation/lifecycle truth-ups**: Phase 3.5 language-spec/tech-doc/
  manual refresh; manual presentation/structure refinement (fixed CSS1/table
  frame, generated includes, source-label audit, palette/sidebar fixes); and
  app/kit README/WIN98 and handoff docs.

### Fixed
- **PE1 audit and FPE1-FPE3 fixes**: 27 PE1 findings triaged; FPE1 stdlib
  non-EPUB fixes (XML alloc/declaration/caps, HTML raw href/hidden handling, WS
  post-close/`key_out`, RSS allocation reuse, HTTP auth wipe/overflow guard, DAV
  redirect mapping/docs, UI flags contract, cleanup); FPE2 `std_epub`
  transient/reusable scratch, validated listing/index reuse, O(n) duplicate
  check, additive `openScratch`/`openIndexed`/`extractChapterRawIndexed`, and
  named guard constant; FPE3 app/common fixes (bounded TLS connection lifetime,
  post-resolve deadline recheck/docs, feed rollback/overflow, EPUB library
  bounded summaries/transactional remove/cap-before-cast, auth/work-arena
  wipes, production-sized perf gate).
- **P5M5 final verification/fixture closeout**: SF1 safe-mode expectations for
  three legacy fixtures and generic safe-golden override; SF2 D34-invalid catch
  fallbacks repaired in three app fixtures. Recorded pre-release A7 evidence
  (not substituted for fresh Task 10 release measurements) includes
  `verify_stdlib` 532/0, crosscheck 10/10, fuzz 5x10000, perf 6/6, 20/20 Win9x
  import gate, and live Gemini under Wine/Xvfb.
- **Phase 3.5 compiler/analyzer fixes**: D3 import dead-arm selection; D4
  analyzer upgrade (real null/double-free/lifetime/provenance plus iterative
  stack); D5/D10 extern conventions; D7.3 array fields/slices; D8 PAL
  stdout/stderr/getchar routing; D12 declared array literal typing; D13 full
  `enum(u64)` discriminant range; D14 async tail-return EU ABI; D15 switch
  value-prong expected-type rules; and documentation truth-up.
- **Compiler critical-defect fixes F1-F11 (v154-v156)**: D17/D25 array-by-value
  transport, D18 nested/indexed-base array lvalues, D24 untyped nested array
  fields, D26 cross-module/submodule function aliases, D28 zero-length array
  initializers, D22 explicit cdecl on bare function pointers, D23 header-aware
  Win32 extern calls, D31 array-copy sink family, F9 array-value generalization,
  and quality remediation.
- **Post-M4D OWC/UI repair, hardening, and refactors (v177-v179)**: OWC literal
  chunking and generated-C gate; `std_pq_test` startup hardening; gfx geometry/
  full-surface clear; UI frames/lists/scrollbars/modals/replay/theme adapters;
  `z98gem`/`z98irc`/`z98print` UI completion; TLS/X.509 interop, P-521/
  ECDSA-SHA512, chain policy/KeyUpdate, PQ TLS hardening; shared app/common/std
  helpers and HTTP/2 seam refactor.
- **Compiler R/I/F defect closures (D16, D19, D20, D29, D30, D32-D38; D21
  cleanup commit)**: mixed statement switch rejection, module/type value
  diagnostics/binding rules, iterative initializer mark search, reserved `Z98_`
  array-result name, string-literal slice coercion, typed aggregate `undefined`
  return, typed undefined struct/union literal fields, D34 consumed catch Option
  B, LBPE lexical-binding family, and stale oracle-reference cleanup commit
  `0179e5f6f` (D21 ledger/script discrepancy is noted in Notes below).

### Breaking changes
- **D16**: mixed statement switches (`switch (v) { 0 => 1, else => true }`) now
  reject with level-0 `error[3000]`; retained items 1, 3, 4, 5 are documented
  Z98 divergences.
- **D19**: module-scope `var` of module type and address-of-module reject
  `error[3000]`; direct `_ = <module member>` accepts with `warning[3023]`
  (documented Z98 divergence from Zig 0.17.1).
- **D29**: `export`/`extern` names beginning `Z98_` reject `error[3000]`; the
  hidden array-result parameter was renamed `Z98_array_result`.
- **D34**: consumed non-void `catch` with valueless continuing fallback rejects
  `error[3000]` (Option B).
- **Stdlib/P5M5 contract tightening**: HTTP transport buffer fixed at 32 KiB;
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

### Notes
- **Fresh v183 measurements and release gates (Task 10)**: two-hop closure
  `hop1 == hop2 == f6f7fc8adecc6c38802e2acfa04000aa`, canonical 48 `.c` + 49
  `.h`; medians of 3: D-safe `11.43 s / 22,188 kB`, D-fast `11.16 s /
  21,584 kB`, Row E gcc compile+link `10.74 s / 187,172 kB` (~183.0 MiB).
  Spill ladder `-s0`..`-s6` all passed (all 21 emissions byte-identical);
  `-s6` uses `-mm160` per the 2026-12-20 operator ruling after the recorded
  `-s6 -mm128` OOM (`pool limit=131072K pool=131156K`, rc=3, 0 C/H). Gates
  PASS: `verify_stdlib` 532 PASS / 0 FAIL over 532 dirs, crosscheck 10/10,
  binding gate 130 std files, `check_emit_support` 9/9, repo hygiene 685 active
  docs / 6,676 active files, kit smoke 20 apps / 20 prebuilt EXEs / 120
  wrappers / 2,238 C/H, and 20/20 app-kit Win9x import gate.
- **Staged artifacts (exact hashes from Task 11 `MANIFEST.txt`)**: all under
  git-ignored `release/staging/0.30.0/`.

  | Artifact | Size (B) | md5 | sha256 |
  |---|---:|---|---|
  | `zig1_linux32` | 3,891,748 | `f6f7fc8adecc6c38802e2acfa04000aa` | `9f7d7ee010368d3be9b3f29c8f5f2801804e84a68a43f0e38b0930204b434f20` |
  | `src_c_zig1_linux.tgz` | 2,225,361 | `55f1bec2f96c48db160d7401387bd647` | `dd0d1c3c8e022bec1457da5b204e704eef9c76ce978efffb23f88017f55b9613` |
  | `src_c_zig1_w32.zip` | 2,253,852 | `e55114f5edd0e89b87c46c613b41fc49` | `dad6597ff5b5db6ed117b333e8c9b6f2193729182d965c76490e0d47c822d254` |
  | `zig1_src.tgz` | 3,146,951 | `660752cbdc250455af536a9ddab4103c` | `e14ce0dda50857bcc553fc6a7d5419fe07ef3eafe21fd68f3b474661f5f1fcb8` |
  | `zig1_src.zip` | 3,285,751 | `6b9b20f6fa2f1a910e308bde8db901b7` | `85dae39776c02168c1c078f3a0b185a1f72a8bd76d9c86a011ec3792bccb4fb9` |
  | `zig1-seed.tgz` | 4,953,913 | `87cc316158d6f5c59240387a04c43cda` | `fbc2cee377965268137af4dae1e73c2f3517e53a9a47dd34cc540679dd63a073` |
  | `zig1_seed_w9.zip` | 3,771,048 | `d458c3babcb71ae0869765dd2f075811` | `22ab1501ce591e8676460ed811a2130a1f45a499f55fcca00db7cf11f318825b` |
  | `z98-0.30.0-p5-kit.zip` | 24,087,473 | `e243009d84c2288cadc929309349b5db` | `d2c5a8a52383c211200469d224927932785d6b1eaeeeb2b4cd8b0ff2d76f479f` |
  | `W32_WAIVER.md` | 2,557 | `2ad5d8669a219ac7c38a7dfbae83e344` | `9e0de9cbcf9f744a04eaabfa6d545ceb703204655ac60442c5500371fdf21d23` |

  `lib/` has 131 files (130 std `.zig` + `manifest.md5`, 6,322 B, md5
  `c4d2cc2d2b3cbc662dd9f3d033cb75f0`, sha256
  `0633a9409ad0fbfde5366566060d971150c16240e51a4a58a6063bb65bddd3c4`);
  `zig1_src_tree/` has 388 files. `src_c_zig1_w32.zip` is C source, not a
  compiled Windows binary.
- **Win9x/Windows compiler binary waiver/exclusion**: operator-signed
  `W32_WAIVER.md` (2026-12-20) excludes `zig1_w32.exe` (OpenWatcom 1.9
  static-CLIB canonical slot), `zig1_w32_msvc.exe` (MSVC 6 `/MT`), and optional
  `z98_mingw_crt_w32.exe` (MinGW CRT). They are not staged, not shipped, and no
  Win9x/Windows compiler binary artifact, hash, import-gate, Wine-smoke, or
  hardware claim is made for 0.30.0; old v135 binaries were not used. 0.30.0
  ships Linux/C/source/seed/kit artifacts only. The original blocker record is
  retained in staging as resolved provenance only.
- **Known issues and limitations**:
  - **D21 ledger/check-script discrepancy (no closure claimed):**
    `examples/compiler_defects.md` still lists `Open: **D21**` and §D21 says
    `Status: OPEN (documentation debt)` with stale `0.15.2` references, while
    `repro/compiler_defects/D21_oracle_ref_staleness/check.sh` returns
    `stale 0.15.2 references: 0` / `result: PASS` (rc 0), scoped grep count is
    0, and commit `0179e5f6f` landed the cleanup. D21 status is not claimed
    closed or active here and needs operator/ledger resolution.
  - **D19 accepted residual:** the fixed 8-parenthesis cap in
    `semanticAnalyzerExprIsTypeValue` can let named type values in 8+
    parenthesis pairs bypass detection and emit invalid C (documented
    follow-up).
  - **Caveats:** `try` on a non-error-union value is still silently typed
    `void`; `undefined` poison fill under `-fsafe` keeps the documented
    `array_type` struct/union literal-field exception; pointer captures in
    `if`/`while`/`switch` conditions/prongs remain rejected (only `for` mutable
    captures are supported).
  - **EPUB residual bound:** `z98epub` open workspace requires retained
    listing/metadata plus the largest single resource within
    `MAX_OPEN_ARENA_BYTES` (2,375 KiB); a valid archive combining near-cap
    retained metadata with a near-2 MiB container/OPF/nav resource could still
    return `OutOfMemory` within caps.
  - **Win9x companion seed:** no-CRT `zig1` is deferred to `asm_x86`; emitted
    programs still default to no-CRT.
  - **External conformance suites:** `run_external_conformance.sh` prints
    `SKIP <suite>: corpus not present` for xmltest/autobahn/litmus when corpora
    are absent; the operator gate requires all three corpora present and
    passing.
  - **Operator-only hardware/live validation (not claimed):** real Win98/Win9x
    hardware, OWC 1.9, and MSVC 6 evidence; P5 kit app-tier hardware items
    (qrtool 3, z98time 3, z98res 6, z98ingest 2, z98drop 3, z98shot 2,
    z98wall_resident 1, z98clip 4); P5 M1-M3 hardware clock/tray/QR/upload/
    download/screenshot/power/pixel/OWC/MSVC checks; and live NAS/WebDAV,
    feed/TLS, IRC, CUPS/printer, and publish-service behavior. Live Gemini was
    verified under Wine/Xvfb with real network/TLS, but Wine/Xvfb/MinGW
    evidence is not hardware proof.

## [0.21.2] - "Terephthalic Acid"

The first release that ships the self-hosted compiler's Windows 9x/NT binaries
and the v135 seed. It rolls up the v133-v135 work (example optimizations,
idiom modernization, and the switch/negative/enum emission fixes) and
supersedes the 0.21.1 staging. The compiler fixed point moves to seed **v135**
(`cf68f192900e7f6618c11e1712b74b3a`).

### Added
- **Three operator-built, Win98-tested Windows compilers:** `zig1_w32.exe`
  (OpenWatcom 1.9 static CLIB, canonical, no `msvcrt.dll`), `zig1_w32_msvc.exe`
  (MSVC 6 `/MT`, no `msvcrt.dll`), and `z98_mingw_crt_w32.exe` (MinGW CRT;
  requires `msvcrt.dll`; optional fallback), plus
  `z98-0.21.2-win9x-binaries.zip` with the three binaries and their hashes.
- `std_fft` (split-radix complex FFT, direct import) used by z9play's Ogg
  IMDCT; example idiom notes for the modernized examples.

### Changed
- **z9play Ogg Vorbis decode** uses an FFT IMDCT with cached window/slope
  tables (about 170x faster on the 2 s fixture; FLAC unchanged at O(n)).
- **z9torr** uses O(1) piece/block accounting (no per-block rescans; output
  SHA-1 unchanged).
- **Examples** use `for` captures, `defer`/`errdefer`, labeled flow,
  `switch`/tag prongs, and `std.fold` idioms; behavior and outputs are
  unchanged. 471 source `= undefined` sites were replaced with explicit or
  zero initialization; rotating seed-md5 pins were removed from the tiers.
- **Switch emission:** 64-bit and 33-63-bit carrier conditions lower to a
  portable `if`/`else if`/`else` chain (OpenWatcom E1078); 32-bit switches stay
  byte-identical. Negative integer case items (literals, module constants,
  range endpoints, parenthesized) match on signed conditions; bool case items
  follow the documented rules.
- **Enums:** signed integer backings and negative discriminants are accepted;
  wide-enum macros are portable C89 (`Z98_I64_C`/`Z98_U64_C`, `Z98_I64_MIN`,
  `(-2147483647 - 1)`).
- **Win9x gate:** the 9x import whitelist accepts the static-CRT startup
  imports used by the MSVC/OpenWatcom builds.

### Fixed
- Negative case items on signed conditions previously fell through to `else`;
  they now match (including `(-1)`).
- `enum_value_table` no longer truncates unsigned enum values above `u32`; an
  implicit successor past the i64 storage maximum rejects instead of silently
  duplicating a member.
- `enum(u64)` discriminants above `9223372036854775807` reject with a clear
  `error[3000]` instead of producing a wrong value (documented limitation D13).
- A signed-enum safe-mode overflow on `enum(i64)` at the i64 maximum.
- `gate_const_rodata.sh` now asserts the external-linkage `const` definition
  instead of the obsolete `static` form.

### Breaking changes
- A negative integer case item on an **unsigned** switch condition is now a
  level-0 `error[3062]` (previously accepted with incorrect behavior).
- An enum discriminant, explicit or implicit, beyond the i64 storage maximum is
  now rejected (`error[3000]`); `enum(u64)` above i64 max remains unsupported
  (D13).
- The canonical Win9x compiler is now the OpenWatcom static-CLIB build; the
  MinGW CRT build is a separate optional artifact that requires `msvcrt.dll`.

### Notes
- Seed v135: archive md5 `c01a8261aa9b9d84f2d414724011b3db`; Win9x zip md5
  `49242d99702f0521ac5d06a29c2d96c3`; `lib/` 51 std `.zig`; manifest md5
  `62008632c1f057c42b04bf5883f6da5d`.
- `-s6` now needs `-mm160`: the v135 pool peak is 131,765K, above the 128 MB
  limit used by the earlier ladder.
- Known open defects: D3, D4, D5, D7.3, D8, D10, D12, D13.

## [0.21.1] - "Terephthalic Acid" (hotfix)

Win9x hotfix on 0.21.0. No language, CLI, or breaking change; the compiler fixed
point moves to seed **v132** (`108fed5c1d143d0d905fdb3e2fd120e9`).

### Fixed
- **MinGW chunked link**: emitted partial links now use `-nostdlib` so CRT startup
  is not embedded in each chunk; the no-CRT final link adds `-lwinmm` for the
  Win9x waveOut path (`c195be9d`, `73bec393`, `93616fa6`).
- **no-CRT runtime shims**: `strlen`/`memcpy`/`memset`/`strncmp` use volatile
  pointers so `-O2` cannot rewrite the loops into self-calls; gated by a static
  self-call check and a Wine `-O2` smoke (`d4f663ea`, `530806c9`).
- **GUI / Win9x**: removed the C `WndProc` shim (`zig_gfx_wndproc.c`); the window
  procedure is `DefWindowProcA` and close/minimize/resize are polled via
  `IsWindow`/`GetClientRect`. DirectDraw is now loaded dynamically with
  `LoadLibraryA("ddraw.dll")` + `GetProcAddress`, with the 16-color GDI fallback;
  GUI programs no longer import `DDRAW.DLL` statically. MSVC/MinGW GUI link lines
  add `user32`/`gdi32` (`40cd8018`).
- **z9play console output**: flush after metadata/status/errors/final output via a
  direct `fflush(NULL)` (plus a no-CRT `fflush` shim so the default Win9x link is
  clean); `--wav` prints a start line and periodic `pos` progress (`66b488ba`,
  `5a6c0289`).
- **z9dbg fixture**: re-baselined the z9play debug session line references after
  the flush change; no behavior change (`8f2269c3`).

### Changed
- **Examples**: every `examples/z98/*/README.md` now documents Linux and Windows
  zig1 build recipes (`8dd8a8be`, `d9373bac`).
- **Seed**: rotated to **v132** (archive md5 `9244ae831cb41ee9b71b1187a9f23820`,
  Win9x zip md5 `2cfd893244ff3a7fbc317bb4221babdf`, 50-file `lib/`, manifest md5
  `a7ada3edfa99ba091a5ef1096550b908`). The manifest pin moved because
  `std_gfx_pal.zig` is part of `lib/`.

### Notes
- **Breaking changes: none.** CLI flags, diagnostics, and the language surface are
  unchanged from 0.21.0.

## [0.21.0] - "Terephthalic Acid"

### Added
- **Mutable `for` capture**: `|*item|`, `|*item, index|`, `|*_|` bind a pointer into the iterable; writes through `item.*` / `item.field` mutate in place (`d893379c`, `c45a7514`).
- **Sema-only `--check`**: runs import resolution, sema, static analyzers, and const-init; prints all diagnostics; rc 0/2 (`d893379c`, `0673563e`).
- **New diagnostics**: `error[3077]` for semantic-analysis depth (limit 130) and `error[3078]` for unsupported mutable captures (`56350635`, `d893379c`).
- **Debugger**: `-d`/`--debug` sidecar map emission plus `z9dbg` with Linux ptrace/DWARF and Win98 COFF/DWARF-in-PE backends (`4df9a753`, `566f65ce`, `7cd7e26f`).
- **GUI layer**: `std_gfx` / `std_gfx_pal` windowed DirectDraw7 cell layer, `gfx_demo`, and a 16-color GDI fallback (`b83df7e9`, `571445b9`).
- **Editor**: `z9edit` single-file editor with gap buffer, syntax/declared-identifier colors, bracket matching, undo, clipboard, and CRLF/LF preservation (`0065371b`, `629dc9b1`).
- **Themes**: `std_gfx.Theme` white/solarized/dark; `z9edit.ini`/`z9edit.cfg` config and F2 cycling (`be8d4f96`, `21dbc320`).
- **Networking/crypto std**: `std_net` extensions, `std_tcpip`, `std_crypto`, `std_cipher`, `std_ecc`, `std_asn1`, `std_x509`, `std_tls`, `std_wireguard`, `std_http` (`349b3de3`, `6e14ce78`, `2a2dc138`, `fe2c74d2`, `8af805dc`, `4858de78`, `3b98ebb3`, `ed1fcd7b`, `00ef28ea`, `7cc9f072`).
- **Algorithm std**: `std_noise`, `std_lz4`, `std_zstd`, `std_num`, `std_pathfind`, `std_physics`, `std_hpa`, `std_fold` (`10fd69c0`, `e48278ef`, `c9af1fa8`, `0231ddc9`, `abbc7ce2`, `453efcc0`, `e89acce2`, `a3abb204`).
- **Async**: `std.async` scheduler fixes, multi-module `__Z98Step_<f>`, suspending `export fn` drivers, and async/coroutine documentation (spec §4/§4.1, builtins, README, `sf/docs/tech_docs/12_async_coroutines.md`) (`b8ffe1bb`, `af2d7080`, `66446667`, `aaf6374b`, `d3bace14`, `5967496d`, `84b73b12`).
- **Examples**: `z9play`, `z9torr`, `z9dbg`, `gfx_demo`, `z9edit`, `wireguard_demo`, and TLS/HTTPS demos (`07d92393`, `37484cb6`, `566f65ce`, `b83df7e9`, `629dc9b1`, `65c20b1c`, `b9fb17bd`).
- **Seed**: committed rotating bootstrap seed; **v129** fixed point `c1bb4c0e7cbb3d9f4a808491f1a5772d` with 50-file `lib/`; Win9x companion seed zip (`53eb190d`, `a886be61`, `4a0f34ea`, `0b9e0a89`, `cdec5098`, `1e7b303a`, `b5580232`).

### Changed
- **String literals** are typed `*const [N]u8` and decay warning-cleanly in C89 output (`5b9208c7`, `821c932f`).
- **Implicit enum→int** is now rejected; use `@enumToInt` (`40fd672c`, `c153f31c`).
- **Invalid Zig coercions** now fail with `error[3000]` (`40fd672c`).
- **`zig0` is retired**; rebuild from the committed seed via `scripts/seed/build_from_seed.sh` (`fbe40e9f`).
- **Windows emission** is strict-C89, CRLF, warning-clean, and no longer passes `/Za` `/WX` `/za` `/we`; MinGW fallback scripts are generated (`6941244f`, `1339eb4a`).
- **Lowering** uses an explicit continuation stack, fixing deep-expression C-stack failures (`dd5d8a2e`, `1891be6f`, `09ed4ae5`, `c0c23ea8`, `395ccdfd`).
- **`-d`/`--debug`** requires `--output-dir` (`4df9a753`).

### Removed
- **`zig0` from the release/build path**; no zig0 binaries or archives ship in 0.21.0 (`fbe40e9f`; design §2/§5).

### Fixed
- **Coroutine emission**: `__Z98Step_<f>` is emitted in the owning module; `std.async` stores task handles by pointer and traps non-suspending `awaitTask` (`b8ffe1bb`, `af2d7080`).
- **String slicing**: switch/if string-literal prongs recover the real length; un-annotated expressions infer `[]const u8`; error-union/optional payloads coerce (`b6ec2da5`, `5fa8a3d5`).
- **False positives**: 48 spurious `warning[3000]` removed; bare enum literals lower correctly (`466fd2cc`).
- **`[*]*T` field stores** no longer ICE with `error[3043]` (`5b9208c7`).
- **`strtod`**: direct `null` optional arguments emit `(void*)NULL`; examples declare `endptr` correctly (`ee6345b2`, `1a10ebd2`).
- **Windows spill**: update-stream `fseek` elision fixed; Windows-hosted compiler matches Linux corpus classes (`4805a742`, `908fd08b`).
- **Debugger maps**: lazy sections, optional C names, COFF line RVAs, dump/step semantics (`99b2c1cf`, `9519eece`).
- **Editor**: save failure/replace/backup, wheel, clipboard, Delete, minimize/live pump (`4fcd08f2`, `1baa0199`, `4b04c597`, `fee47e86`, `6b4abb36`).
- **Theme**: black color-atlas background fixed for light themes (`b0e7fc44`).
- **Win9x**: D11 declaration ordering, CRLF, flag cleanup, warning-clean emission, MinGW fallback (`6941244f`, `1339eb4a`).
- **Win9x truth hotfix**: source identifiers reserved by MSVC 6 / OpenWatcom (`cdecl`, `near`, `far`, `stdcall`, …) plus the emitted `Z98_*`/`zig_*`/`pal_*`/`zT_*`/`zF_*`/`zG_*` namespaces are escaped in the raw-mint path while convention tokens stay raw; emitted `.bat` files are `command.com`-safe (no `set OUT`/`set CFLAGS`, no `%ERRORLEVEL%`/`&&`/`||`/`setlocal`), stop on `if errorlevel 1 goto z98_fail`, never print `Built:` after a failure, and link gcc via `@z98_link.rsp` (`cdec5098`; seed v129).

## [0.20.0] - "Oxalic Acid"

### Added
- **Self-Hosted Compiler (zig1)**: Z98 now compiles itself — `zig1`, written in Z98, builds Z98 source deterministically to a byte-identical fixed point.
- **Deterministic Fixed Point**: `-s0` self-compiles emit byte-identical C89 at every hop; the recorded fixed-point binary md5 `10f0ca2b` is reproduced byte-for-byte.
- **Language Builtins**: `@offsetOf`, `@bitSizeOf`, `@bitOffsetOf`, `@intFromPtr`, `@ptrFromInt`, `@fieldParentPtr`, `@bitCast`.
- **Export Support**: `export fn` / `export var`, keeping source-level symbol names in the emitted C.
- **Cross-Module `pub var` Stores**: stores to `pub var` across modules compile and link.
- **Switch Case Ranges**: inclusive (`...`) and exclusive (`..`) case ranges in switch prongs.
- **Clean Diagnostics**: stable, non-cascading error diagnostics for malformed input.
- **Target Model**: `-osl` (linux) / `-osw` (windows) and the `--target linux|windows` alias select the compile target; `@isWindows()` is target-aware.
- **std_net Extern Bindings**: target-selected `wsock32` / libc extern bindings with `WSAStartup` init, `createTcpClient`, `htonsManual`, `htonlManual`, and the `net_prelude.h` prelude header.
- **Spill Management**: `-s<N>` and `-mm<N>` spill-to-disk controls (all-spill `-s0` self-compile: ≈14.5 MB pool, ~13 MB peak RSS).
- **Upgraded Showcase Examples**: `lisp_interpreter_upgraded` (demo builtins) and `rogue_mud_upgraded` (local `i` demo + network variant) with committed canonical + demo goldens, plus the `verify_upgraded.sh` closeout harness (A1–B7).

### Changed
- **std_net Rewritten**: compiler socket builtins replaced by std_net target-selected extern bindings; the net demo client migrated from `@socket*` builtins to `std_net` (`createTcpClient`).
- **Networking Programs**: mud_server, rogue_mud (+upgraded) and the net demos now link the extern net path (linux libc; windows `wsock32` with WSAStartup init).
- **Windows std-lib Discovery**: win32 `zig1` needs an explicit std-lib dir (`-I`) — `fopen` cannot open a directory handle on Windows, so the exe-relative `lib/` auto-discovery does not fire there.

### Removed
- **`@socket*` Builtins**: 11 socket builtins removed from the compiler (semantic analyzer, lowerer, C89 emitter, LIR); direct use now produces a clean `error[3000]` (net_builtin_test).
- **Bootstrap (`zig0`) from the current build path**: the C++98 compiler is retained only as the bootstrap-era tool and release binary; current development is fully self-hosted.

### Fixed
- **WSAStartup Init**: std_net now calls `WSAStartup`, removing win32 `10093` (WSANOTINITIALISED) failures — mud_server binds and serves, and the client connects, under wine.
- **Connect Loopback**: `createTcpClient` connects to `htonl(0x7F000001)` (127.0.0.1) with `htons(port)` — no double byte-swap.

## [0.13.0] - "2-Propanol"

### Added
- **Hardened Cross-Module Type Alias Resolution**: Resolved "Transitive Alias Blockades" by enhancing `isTypeExpression` to correctly identify `NODE_MEMBER_ACCESS` originating from types or modules.
- **Systemic Symbol Table Stability**: Hardened `Scope::insert` to prevent overwriting valid symbol metadata with uninitialized `NULL` values during module-level updates.
- **Forced Local Type Resolution**: Implemented a mandatory second-pass resolution for local variables with inferred types (`TYPE_UNDEFINED`) at the end of block visitation.
- **Static Analyzer Robustness**: Decoupled `LifetimeAnalyzer` and `NullPointerAnalyzer` from scope-based lookups during post-check phases; they now utilize the `getRootSymbol` helper for provenance tracking.
- **Memory Safety**: Added proactive NULL guards in `TypeChecker::visitMemberAccess` and static analyzers to prevent crashes during analysis of incomplete or erroneous modules.
- **Developer Experience**: Added permanent trace logging for symbol resolution and type-checking phases to assist in diagnosing complex cross-module visibility issues.
- **Canonical Module Identity**: Modules now use interned absolute paths for identity, resolving type visibility issues in large multi-module projects.
- **Fixed-Point Placeholder Resolution**: Phase 0.5 now iterates until convergence (up to 10,000 passes) to handle deep transitive alias chains.
- **Deep Alias Unwrapping**: Type constants are now deeply unwrapped during placeholder resolution to find concrete underlying types immediately.
- **Aggregate Initializer Lifting**: Automatically decomposes struct/union/tuple literals in expression contexts into field assignments for C89 compatibility.
- **Enhanced Tagged Union Coercion**: Support for returning naked tag literals from control-flow branches.

## [0.12.0] - "Isophthalic acid"

### Added
- **OpenWatcom Compatibility**: The bootstrap compiler and generated C89 code are now fully compatible with the OpenWatcom 1.9 compiler suite, including optimized build scripts and standardized PAL headers.
- **Tuple Support**: Implemented Tuple types (`struct { T1, T2 }`), literals (`.{ a, b }`), and member access (`t.0`). C89 lowering uses structs with indexed fields (`field0`, `field1`, etc.).
- **Networking Support**: Added a minimal socket API to the Platform Abstraction Layer (PAL), supporting TCP server creation, `select()`, `recv()`, and `send()` on both Windows (Winsock 1.1) and POSIX.
- **MUD Server Example**: Added a minimal telnet Multi-User Dungeon (MUD) server example in `examples/mud_server/` to demonstrate networked application development in Z98.
- **Unified Logging System**: Implemented a global `Logger` architecture intercepted at the platform layer, ensuring robust debugging across 32-bit targets.
- **Documentation**: Added comprehensive test suite documentation in `archive/zig0/tdocs/` and a detailed Lexer Design Specification.

### Fixed
- **Lifetime Analysis**: Upgraded `LifetimeAnalyzer` to detect dangling pointers in complex expressions involving field access, array indexing, and slices via recursive provenance tracking.
- **Double-Free Detection**: Major upgrade to `DoubleFreeAnalyzer` (Phases 5-8). Added multi-level aggregate tracking (nested members, arrays, tuples), transfer history diagnostics showing original owner/transfer site, path-aware `errdefer` semantics, and arena leak suppression via the `-Warena-leak` flag.
- **Aggregate Lifting**: Resolved issues where `TYPE_ANYTYPE` placeholders reached the emitter. Implemented two-layer defense for error unions and preserved direct assignments for literals.
- **C89 Global Visibility**: Fixed `CBackend::generateHeaderFile` to correctly emit `extern` declarations for public global variables while skipping type aliases and imports.
- **TypeChecker Robustness**: Improved handling of error unions in control-flow conditions (`if`, `while`) and refined lookahead disambiguation for anonymous literals (named initializers vs. tuples vs. naked tags).
- **Array Initialization**: Ensured valid C89 static initialization for global arrays of aggregates by forcing decomposition of initializers in `C89Emitter`.
- **Lexer Stability**: Resolved an infinite loop bug in the lexer when encountering tuple member access (e.g., `.0`) and stabilized numeric literal parsing.

### Changed
- **Lexer**: Standardized floating-point literal rules (must have a leading digit; `.5` is invalid) and removed `TOKEN_MEMBER_NUMBER` in favor of generic numeric member access.
- **C89 Emitter**: Optimized `emitArrayInitializer` to use positional C89 compound literals to ensure compatibility and valid static initialization.
- **PAL**: Standardized `plat_write_file` to return `long` (bytes written) and simplified `plat_accept` signature for cross-platform ease.
- **Project Status**: Marked as the final feature release for the bootstrap compiler (`zig0`). Future development transitions to the self-hosted phase.

## [0.11.0] - "para-Cresol"

### Added
- **Switch Ranges**: Support for inclusive (`...`) and exclusive (`..`) ranges in switch prongs for integers, enums, and character literals.
- **Braceless Control Flow**: Full support for braceless `if`, `while`, `for`, and `defer` statements.
- **Payload Captures**: Support for `while (optional) |capture|` and `switch (union) |capture|`.
- **Print Lowering**: `std.debug.print` is now lowered by the compiler into multiple runtime calls, allowing for safe and efficient printing on legacy systems.
- **Built-ins**: Added `@intToPtr` and optimized `@sizeOf`/`@alignOf` for all types.
- **Documentation**: Comprehensive Z98 Language Specification and updated Lisp interpreter documentation.
- **Mandelbrot Example**: Added a Mandelbrot set renderer example to demonstrate floating-point and fixed-point arithmetic capabilities.
- **C89 Compatibility Macros**: Introduced `ZIG_UNUSED` and `ZIG_INLINE` in `zig_compat.h` to ensure portability across OpenWatcom and MSVC 6.0.

### Fixed
- **Recursion**: Fully resolved recursion in Z98 applications (like the Lisp interpreter) via a "mutable slot" strategy in `eval.zig`.
- **Tagged Unions**: Fixed a critical bug where nested anonymous struct payloads in `union(enum)` initializers caused `TYPE_UNDEFINED` propagation. Introduced `TYPE_ANONYMOUS_INIT` for robust resolution.
- **C89 Compliance**: `C89Emitter` now ensures all compiler-generated temporaries (`opt_tmp`, `for_idx`) are declared at the top of their respective blocks, maintaining strict C89 definition-before-statement rules.
- **String Literals**: Resolved `-Wpointer-sign` warnings by specializing `__make_slice_u8` to accept `const char*` with internal casts.
- **Local Const Aggregates**: Fixed an issue where local `const` aggregate declarations were treated as type aliases; they now generate correct C89 initializers.
- **Switch Captures**: Fixed state corruption in loops using switch captures; captures are now correctly scoped and initialized within the loop block.
- **Visibility**: Improved cross-module symbol visibility and resolution for tagged union tags and type aliases.
- **Runtime IO**: Standardized `__bootstrap_print`, `__bootstrap_write`, and `__bootstrap_panic` to use `const char*` signatures for better platform compatibility.

### Changed
- **Toolchain**: Reverted primary build recommendation to MinGW due to ongoing incompatibilities with OpenWatcom and MSVC 6.0 for the bootstrap compiler itself.
- **Codegen**: Refactored `C89Emitter` to use centralized keyword constants and standardized statement terminators.

## [0.10.0] - "Xylene"

### Optimized
- Reduced memory usage by resetting token arena after parsing all modules and dependencies.
- Implemented a transient arena reset between file emissions in the C backend, reclaiming per-file overhead (~2.8MB saved).
- Tuned `ArenaAllocator` default chunk size to 256KB to reduce internal fragmentation.

### Fixed
- Fixed switch statement prong bodies containing expressions (e.g., function calls) by making `C89Emitter::emitStatement` handle expression nodes correctly.
- Ensured `zig_special_types.h` is included in all generated `.c` and `.h` files, resolving "unknown type name 'Slice_u8'" errors.
- Fixed placeholder finalization to preserve the original type name and generate proper C identifiers, resolving issues with recursive types and cross-module imports.
- Allowed comparison of optional types with `null` literal (`==`, `!=`).
- Improved `@ptrCast` error messages when source is an optional, suggesting `.value`.
- Fixed a potential segfault in `TypeChecker::visitFnBody` when analyzing functions returning complex union literals. Added robust null checks and forced signature resolution.
- Added `loc` field to `ASTFnDeclNode` to support precise error reporting in function bodies.

### Added
- Added common narrowing conversion helpers (`__bootstrap_u8_from_i32`, etc.) to `zig_runtime.h` to resolve implicit declaration warnings during narrowing casts.
- Supported read-only member access for optional types via `.value` and `.has_value`.
- Regression test for function return segfault in Batch 62.
- Implemented "Union Naked Tags" (Milestone 9 Phase 1 extension). Support for writing `Null` instead of `Null: void` in tagged unions.
- Improved Windows 98 compatibility: defensive console output (`WriteConsoleA`), large memory allocations (`VirtualAlloc`), and optimized build scripts.
