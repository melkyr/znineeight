> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" Release Content Audit

Task 9 report for `docs/superpowers/plans/2026-12-20-bootstrap-archive-0.30-release-plan.md`.
Design spec: `docs/superpowers/specs/2026-12-20-bootstrap-archive-0.30-release-design.md`.

- Execution UTC date: **2026-12-20** (`date -u +%F` -> `2026-12-20`)
- Branch: `zig1_start`
- HEAD audited: `2d9879c584c792eaddb8c19e48aa4e88f4f9c493` (`docs: trim obsolete bootstrap sections from QUICK_REF`)
- HEAD commit date: `2026-12-20 17:50:50 +0000`
- Scope: Task 9 release-content audit only. No release-doc edits, no staging/artifacts, no source/seed changes. Untracked DDraw/y2038 plan/spec files were not modified and those unexecuted features are explicitly excluded from all 0.30.0 claims.
- Verification: every proposed bullet below has commit, seed-entry, and/or plan/spec evidence in the repository. `CHANGELOG.md` `[Unreleased]` contains zero bullets (Section 2). No fresh release measurements or artifacts are claimed here; Tasks 10-11 own those.

## 1. Timeline and Evidence Boundary

### 1.1 Release UTC date source

`date -u +%F` was run at execution time and returned `2026-12-20`. Later release docs should use **2026-12-20** as the release UTC date (actual execution date; do not invent a future date).

### 1.2 0.21.2 / seed v135 boundary and commit count

| Boundary fact | Evidence |
|---|---|
| Last 0.21.2 release commit (`README truth-up`) | `a7f0d6effe45f27d530116e637e47394a5b701a7`, 2026-11-04 20:05:12 +0000, `docs: Z98 0.21.2 README truth-up` |
| 0.21.2 release-notes/changelog commit | `ba1f207ba908ba210e6462708e897ba79bc0651a`, 2026-11-04 20:05:12 +0000 |
| Seed v135 rotation commit (included in 0.21.2) | `af8cb0a96b072960a86840c675959b7b34072625`, 2026-11-04 18:05:00 +0000, packaging base HEAD `5f901b4f1ec86f46cff5a820dfbc5e76a10f17b0` |
| Final 0.21.2 gate commit before docs | `ec1dd79d0` (`fix(gate): accept static-CRT startup imports for the Win9x binaries`) |
| Post-0.21.2 range `a7f0d6eff..2d9879c58` | **1,245 commits** total = 1,223 non-merge + 22 merge commits |
| Seed-v135-rotation-to-HEAD range `af8cb0a96..2d9879c58` | 1,248 commits (includes the 3 remaining 0.21.2 commits `ec1dd79d0`, `ba1f207ba`, `a7f0d6eff`) |
| Elapsed time | 2026-11-04 -> 2026-12-20 = **46 days** (~6.6 weeks) |

Commands used:

```sh
git rev-list --count a7f0d6eff..HEAD                 # 1245
git rev-list --count --no-merges a7f0d6eff..HEAD     # 1223
git rev-list --count --merges a7f0d6eff..HEAD        # 22
git rev-list --count af8cb0a96..HEAD                 # 1248
git show -s --format='%H %ci %s' a7f0d6eff af8cb0a96 HEAD
```

The 0.21.2 release boundary is `a7f0d6eff`; seed v135 was rotated at `af8cb0a96` three commits before the release docs, so both counts are recorded to avoid ambiguity.

### 1.3 Tasks 1-8 archive/tidy commits in the audited range

| Commit | Subject |
|---|---|
| `77366179f` | `docs: add bootstrap archive and repository hygiene audit` |
| `4a2e6c9d8` | `docs: complete bootstrap archive audit coverage` |
| `f3f896cab` | `chore(archive): move zig0 bootstrap source and tooling to archive/zig0` |
| `350a477ca` | `chore(archive): move zig0 bootstrap docs and tests to archive/zig0` |
| `28b75c71b` | `fix(archive): preserve current self-host caveats in active reference` |
| `45415a574` | `chore(release): add repository hygiene gate and clean script defaults` |
| `8c698cd6b` | `docs: update active references for archived bootstrap material` |
| `981d0281c` | `docs: add non-affiliation disclaimer to active documentation` |
| `82afa2474` | `docs: amend AGENTS guidance for post-bootstrap repository` |
| `2d9879c58` | `docs: trim obsolete bootstrap sections from QUICK_REF` |

## 2. `CHANGELOG.md` `[Unreleased]` Verification

`CHANGELOG.md` lines 7-9 are:

```markdown
## [Unreleased]

## [0.21.2] - "Terephthalic Acid"
```

Result: `[Unreleased]` contains **0 bullets**. There are no unsupported bullets to verify or drop. All proposed 0.30.0 content must come from the evidence table below; Tasks 12 must not carry unverified `[Unreleased]` claims.

## 3. Seed Rotation v135 -> v183 Summary

Source: `release/seed/CHANGELOG.md`, sections v135 through v183 (49 rotations, 2026-11-04 through 2026-12-19). Archive hashes re-verified at audit time: `md5sum release/seed/zig1-seed.tgz` = `87cc316158d6f5c59240387a04c43cda`; `md5sum release/seed/zig1_seed_w9.zip` = `d458c3babcb71ae0869765dd2f075811`; archive `lib/` contains 130 `std*.zig` entries.

### 3.1 Fixed-point and library-count transitions

| Seed range | Fixed point | `lib/` std files | Main rotation cause |
|---|---|---:|---|
| v135-v141 | `cf68f192900e7f6618c11e1712b74b3a` | 51 -> 52 | Phase 3 missing libraries/stdlib, zstd/deflate/HTTP POST+streaming, crypto perf, z9git |
| v142-v143 | `cd8d283b917749009961f4445043666b` | 56 | Phase 3.1 general-purpose allocator + decommit fix |
| v144-v145 | `cd8d283b917749009961f4445043666b` | 59 | Phase 3.3 HTTP/2 client |
| v146 | `de5e99b6314835c2adf364980cdc43ab` | 59 | Phase 3.5 defect closure + docs |
| v147-v149 | `73c75a65e30dfd212fdf93ae1e57a687` | 59 -> 65 | Phase 3.5 final closeout; z9gb P3 DirectDraw/DirectInput/DirectSound |
| v150 | `0f72ce60ae90f426696b47a6826a3061` | 65 | Win9x `-osw` emission restore (main decl order + module diagnostic) |
| v151-v153 | `a2fc81055dc1cb7a67099fe3934d22ee` | 65 -> 69 | Windows console prelude guards; paint/present + non-565 GDI fix |
| v154 | `0ed51f64e94ba8cfcdecca276938dc61` | 69 | Compiler critical-defect fixes F1-F8 (D17, D18, D22-D26, D28) |
| v155 | `edaa9547d769ef6791bb5ff612b636a6` | 69 | F9 array-value transport generalization |
| v156-v160 | `9b0f17fb245692bd4a93bc8008d4ef7c` | 69 -> 88 | F10/F11 D31 + P5 M1 trusted base, M2 bytes-in/out, Win32 binding ownership |
| v161-v176 | `1a42993a219f5f402bd906503ba814d5` | 88 -> 122 | cdecl fix, P5 M3 codecs/pixels, M4A/M4B/M4C, M4D Part A |
| v177-v179 | `0e78817e97d520355ea13406a38c5637` | 112 -> 122 | Post-M4D OWC/UI repair; refactors/TLS/X.509/PQ hardening |
| v180 | `d29feed885fdd3a2f03e2e20fc00f8d8` | 122 | P5 no-CRT CRT shims |
| v181-v183 | `f6f7fc8adecc6c38802e2acfa04000aa` | 122 -> 130 | Hardware/OWC fixes, P5M5 stdlib, FPE2 `std_epub` + seed v183 |

### 3.2 Final seed v183 facts (from `release/seed/CHANGELOG.md` and spec)

- Version: **v183 (P5M5 post-audit stdlib batch)**, rotation date 2026-12-19, packaging base HEAD `f8d45462`.
- Fixed point / seed binary md5: `f6f7fc8adecc6c38802e2acfa04000aa`.
- Archive md5: `87cc316158d6f5c59240387a04c43cda`.
- Win9x companion zip md5: `d458c3babcb71ae0869765dd2f075811`.
- Self-emission C: 48 `.c` + 49 `.h` (13,488,153 bytes).
- `lib/`: 130 std `.zig`; manifest md5 `c4d2cc2d2b3cbc662dd9f3d033cb75f0`.
- Fixture pin: 532 dirs (recorded in spec and `docs/sf/QUICK_REF.md`).
- Win9x companion status: `build_target_crt.bat`/`build_owc_crt.bat` static-CRT (no `msvcrt.dll`); `-fsafe`-clean compiler source; no-CRT `zig1` deferred to asm_x86 (emitted programs still default to no-CRT).

### 3.3 Per-rotation table (`release/seed/CHANGELOG.md`)

| Seed | Date | HEAD (seed base) | Fixed point | `lib/` |
|---:|---|---|---|---:|
| v183 | 2026-12-19 | `f8d45462` | `f6f7fc8adecc6c38802e2acfa04000aa` | 130 |
| v182 | 2026-12-18 | `c83f120b` | `f6f7fc8adecc6c38802e2acfa04000aa` | 130 |
| v181 | 2026-12-17 | `2911b7c3` | `f6f7fc8adecc6c38802e2acfa04000aa` | 122 |
| v180 | 2026-12-17 | `bbb73553` | `d29feed885fdd3a2f03e2e20fc00f8d8` | 122 |
| v179 | 2026-12-14 | `a533cea6` | `0e78817e97d520355ea13406a38c5637` | 122 |
| v178 | 2026-12-13 | `d909f682` | `0e78817e97d520355ea13406a38c5637` | 112 |
| v177 | 2026-12-12 | `da2fdf65` | `0e78817e97d520355ea13406a38c5637` | 112 |
| v176 | 2026-12-11 | `02f58a3c` | `1a42993a219f5f402bd906503ba814d5` | 112 |
| v175 | 2026-12-11 | `1d1a2af0` | `1a42993a219f5f402bd906503ba814d5` | 112 |
| v174 | 2026-12-10 | `fcc4d429` | `1a42993a219f5f402bd906503ba814d5` | 106 |
| v173 | 2026-12-10 | `17904708` | `1a42993a219f5f402bd906503ba814d5` | 106 |
| v172 | 2026-12-10 | `e7c14037` | `1a42993a219f5f402bd906503ba814d5` | 106 |
| v171 | 2026-12-10 | `e8b6cf95` | `1a42993a219f5f402bd906503ba814d5` | 106 |
| v170 | 2026-12-09 | `6a8955df` | `1a42993a219f5f402bd906503ba814d5` | 103 |
| v169 | 2026-12-09 | `ad71915d` | `1a42993a219f5f402bd906503ba814d5` | 103 |
| v168 | 2026-12-09 | `45e7c55e` | `1a42993a219f5f402bd906503ba814d5` | 97 |
| v167 | 2026-12-08 | `f79c3e4d` | `1a42993a219f5f402bd906503ba814d5` | 97 |
| v166 | 2026-12-07 | `9b7c245d` | `1a42993a219f5f402bd906503ba814d5` | 97 |
| v165 | 2026-12-07 | `bc166de4` | `1a42993a219f5f402bd906503ba814d5` | 97 |
| v164 | 2026-12-07 | `11df7f6b` | `1a42993a219f5f402bd906503ba814d5` | 97 |
| v163 | 2026-12-07 | `3089c305` | `1a42993a219f5f402bd906503ba814d5` | 97 |
| v162 | 2026-12-07 | `1ac06480` | `1a42993a219f5f402bd906503ba814d5` | 97 |
| v161 | 2026-12-06 | `352a8655` | `1a42993a219f5f402bd906503ba814d5` | 88 |
| v160 | 2026-12-05 | `af9f908b` | `9b0f17fb245692bd4a93bc8008d4ef7c` | 88 |
| v159 | 2026-12-05 | `6493d798` | `9b0f17fb245692bd4a93bc8008d4ef7c` | 85 |
| v158 | 2026-12-04 | `dfbb6d56` | `9b0f17fb245692bd4a93bc8008d4ef7c` | 76 |
| v157 | 2026-12-04 | `4043eb76` | `9b0f17fb245692bd4a93bc8008d4ef7c` | 76 |
| v156 | 2026-12-04 | `3049734d` | `9b0f17fb245692bd4a93bc8008d4ef7c` | 69 |
| v155 | 2026-12-04 | `040fdb41` | `edaa9547d769ef6791bb5ff612b636a6` | 69 |
| v154 | 2026-12-03 | `6155cc2f` | `0ed51f64e94ba8cfcdecca276938dc61` | 69 |
| v153 | 2026-12-02 | `69c75571` | `a2fc81055dc1cb7a67099fe3934d22ee` | 69 |
| v152 | 2026-12-02 | `5032fc1d` | `a2fc81055dc1cb7a67099fe3934d22ee` | 69 |
| v151 | 2026-11-17 | `2287a254` | `a2fc81055dc1cb7a67099fe3934d22ee` | 65 |
| v150 | 2026-11-17 | `935fe1b5` | `0f72ce60ae90f426696b47a6826a3061` | 65 |
| v149 | 2026-11-11 | `50190ea4` | `73c75a65e30dfd212fdf93ae1e57a687` | 65 |
| v148 | 2026-11-11 | `fb896e2b` | `73c75a65e30dfd212fdf93ae1e57a687` | 65 |
| v147 | 2026-11-09 | `2383dc29` | `73c75a65e30dfd212fdf93ae1e57a687` | 59 |
| v146 | 2026-11-09 | `23431f34` | `de5e99b6314835c2adf364980cdc43ab` | 59 |
| v145 | 2026-11-07 | `07144129` | `cd8d283b917749009961f4445043666b` | 59 |
| v144 | 2026-11-07 | `952b0bb3` | `cd8d283b917749009961f4445043666b` | 59 |
| v143 | 2026-11-07 | `a9c6d323` | `cd8d283b917749009961f4445043666b` | 56 |
| v142 | 2026-11-07 | `1518e08c` | `cd8d283b917749009961f4445043666b` | 56 |
| v141 | 2026-11-06 | `7dbd5e32` | `cf68f192900e7f6618c11e1712b74b3a` | 52 |
| v140 | 2026-11-05 | `ae694a0b` | `cf68f192900e7f6618c11e1712b74b3a` | 52 |
| v139 | 2026-11-05 | `6e49471d` | `cf68f192900e7f6618c11e1712b74b3a` | 52 |
| v138 | 2026-11-05 | `d08d07ab` | `cf68f192900e7f6618c11e1712b74b3a` | 52 |
| v137 | 2026-11-05 | `c4bb4fa2` | `cf68f192900e7f6618c11e1712b74b3a` | 52 |
| v136 | 2026-11-04 | `315939a2` | `cf68f192900e7f6618c11e1712b74b3a` | 52 |
| v135 | 2026-11-04 | `5f901b4f` | `cf68f192900e7f6618c11e1712b74b3a` | 51 |

## 4. Proposed 0.30.0 Bullet Evidence Table

Every proposed release bullet has at least one commit hash, seed-changelog entry, and/or plan/spec section. Bullet wording is proposed for Tasks 12-13; exact final text must stay within these claims. No DDraw-shared-presentation or y2038 work is included.

| ID | Section | Proposed bullet (evidence-bounded) | Evidence |
|---|---|---|---|
| A1 | Added/Notes | **Seed v183** committed: fixed point `f6f7fc8adecc6c38802e2acfa04000aa`, archive md5 `87cc316158d6f5c59240387a04c43cda`, Win9x zip md5 `d458c3babcb71ae0869765dd2f075811`, 48 `.c` + 49 `.h` (13,488,153 bytes), 130 std `lib/*.zig` (manifest `c4d2cc2d2b3cbc662dd9f3d033cb75f0`), fixture pin 532; rotations v135-v183 summarized above. | `release/seed/CHANGELOG.md` v135-v183; commit `52f8b7ddf`; P5M5 plan Task FPE2; spec v183 baseline |
| A2 | Added | **P5M5 stdlib batch**: `std_xml` resumable pull parser, `std_flow` reader layout/pagination, `std_html` subset parser, `std_ui` progress/table/tree/pager widgets + shared key constants, `std_dav`, `std_ws`, `std_rss`, `std_epub`; `std_http` auth/status/redirect/417 helpers and 32 KiB transport buffer; `std_time` RFC1123/RFC3339 parsers; gates/fuzz/perf fixtures. | Commits `60ea8c052`, `c58d7a4dc`, `39267ebea`, `e72a64477`, `bc1fa9740`, `1668ae10f`, `308481d4e`, `2dae9bf6c`, `eb2ee9e2d`, `1650c1ddd`, `24c2d04af`, `3605bac6d`, `446b953c1`, `c83f120b0`, `78111782a`; seed `9badac113` (v182); P5M5 plan Tasks S1-S10 and spec |
| A3 | Added | **P5M5 apps and A-series completion**: A0 `z9gem` live Gemini request send fix; A0b real-site live Gemini navigation verification; A1 `z98dav` CLI/WebDAV client + credential redaction; A2 `z98dav` dual-pane commander; A3 `z98feed` store/refresh service; A4 `z98feed` list/preview reader UI; A5 `z98epub` EPUB import/library store; A6 `z98epub` library/paginated reader UI; A7 20-app kit/docs/final verification. | Commits `783d580f7`, `09dca2323`, `61ffafc58`, `3d932bea1`, `516350f66`, `be4bf7705`, `a1e46baa0`, `a386454df`, `bbef2fe74`, `76603eca6`, `04d8b7369`, `b33c6ad37`, `b7e0d84ea`, `18cafe8fd`, `728099619`, `6a4120baa`, `e28ef3090`, `b1c2602c9`; P5M5 plan Tasks A0/A0b/A1-A7 |
| A4 | Fixed | **PE1 audit + FPE1-FPE3 fixes**: 27 PE1 findings triaged; FPE1 stdlib non-EPUB fixes (XML alloc/decl/caps, HTML raw href/hidden handling, WS post-close/key_out, RSS allocation reuse, HTTP auth wipe/overflow guard, DAV redirect mapping/docs, UI flags contract, cleanup); FPE2 `std_epub` transient/reusable scratch, validated listing/index reuse, O(n) duplicate check, additive `openScratch`/`openIndexed`/`extractChapterRawIndexed`, named guard constant; FPE3 app/common fixes (bounded TLS conn lifetime, post-resolve deadline recheck/docs, feed rollback/overflow, epub library bounded summaries/transactional remove/cap-before-cast, auth/work-arena wipes, production-sized perf gate). | Commits `f8d454623` (FPE1), `52f8b7ddf` (FPE2), `f0e41abc4` + `728099619` (FPE3); P5M5 plan Task PE1/Tasks FPE1-FPE3 + operator rulings; fixture `stdlib_epub_workspace_xmod` etc. |
| A5 | Fixed/Notes | **P5M5 final verification/fixture closeout**: SF1 safe-mode expectations for 3 legacy fixtures and generic safe-golden override (`2054b7159`); SF2 D34-invalid catch fallbacks repaired in 3 app fixtures (`e3a4a59b2`); kit 20 apps/20 prebuilt/120 wrappers/2238 C/H and recorded gates (verify_stdlib 532/0, crosscheck 10/10, fuzz 5x10000, perf 6/6, 20/20 Win9x import gate, live Gemini under Wine/Xvfb). These are **pre-release recorded evidence**, not Task 10 fresh release measurements. | Commits `2054b7159`, `e3a4a59b2`, `b1c2602c9`; P5M5 plan SF1/SF2/A7; `.superpowers/sdd/2026-12-17-p5m5-wireup-plan/task-A7-report.md`; seed v183 changelog |
| A6 | Added/Changed | **Phase 3 missing libraries and stdlib/app work (v136-v141)**: `std_zstd` dictionaries + frame content-size helper, `std_deflate` zlib/deflate inflate, `std_http` POST/streaming sink/GET/body helpers/EOF flush, crypto/checksum performance (GHASH, SHA-1, SHA-256/512, BLAKE2s, MD5, ChaCha20, CRC32, deflate, adler32), `z9zstddecomp`, `z9git` object store/smart HTTP/resumable clone/bounded memory, `tls_demo` HTTPS POST, `z9torr` scheduler/verification improvements. | Commits `fd1222584`, `ca9871291`, `188b20e86`, `5c9612960`, `315939a25`, `896edd5e1`, `501c86bd4`, `59a9133c4`, `c758672ca`, `6e49471d4`, `80cdd23ea`, `ecb19e13e`, `b199c191b`, `ae694a0b9`, `7dbd5e32d`, `f734db670`, `57cbc2eb5`, `d5210ae0e`, `48f12377b`; seeds v136-v141; plan `2026-11-04-phase3-missing-libraries-plan.md` |
| A7 | Added | **Phase 3.1 general-purpose allocator**: portable page allocator, TLSF small tier, medium page free lists, large objects/profiles/stats/resize, safe checks/decommit, `std.pool`, limited GPA-aware analyzer, integration/docs/gates. | Commits `6ccbdf4de`, `3380b2865`, `3c00e1307`, `abc3a70d9`, `23c4d674a`, `7c702f932`, `8906bd779`, `722f595fa`, `dbc1266f4`, `1518e08ca`, `a9c6d3238`, `ecca4105c`; seeds v142-v143; plan `2026-11-06-phase31-general-purpose-allocator-plan.md` |
| A8 | Added | **Phase 3.3 HTTP/2 client**: TLS ALPN negotiation, HPACK codec, HTTP/2 frame codec, connection/streams/flow control, body API, local h2 integration tests, graceful/force close hardening. | Commits `472fa8b42`, `490d647be`, `62df00379`, `9d2b76973`, `9ba83caf3`, `952b0bb35`, `7c7a5f862`, `8707aa10a`, `a29dc7c72`, `34005538a`, `071441291`; seeds v144-v145; plan `2026-11-07-phase33-http2-plan.md` |
| A9 | Fixed | **Phase 3.5 compiler/analyzer fixes**: D3 import dead-arm selection, D4 analyzer upgrade (real null/double-free/lifetime/provenance + iterative stack), D5/D10 extern conventions, D7.3 array fields/slices, D8 PAL stdout/stderr/getchar routing, D12 declared array literal typing, D13 full `enum(u64)` discriminant range, D14 async tail-return EU ABI, D15 switch value-prong expected-type rules, documentation truth-up. | Commits `d30f56c47`, `ac67aa36d`, `cb1a3bd01`, `36d977e77`, `78551ee24`, `08f344dc2`, `b213ffbbb`, `6f5c01ce4`, `1ccf69440`, `ab06e15c9`, `5487d71ec`, `e6d7b0786`, `ffa277e61`, `d950c87c2`, `e69c07c60`, `c84abdbf8`, `280a3b125`, `ace045744`, `2383dc296`, `23431f346`; seeds v146-v147; plan/spec `2026-10-29-phase35-defects-*` |
| A10 | Added | **Phase 4 z9gb Game Boy emulator**: headless deterministic platform, DMG core/PPU/APU/MMU/MBC/timer/saves, CGB banking/palettes/double-speed/HDMA/APU, SM83 x86 dynarec with interpreter fallback, DirectDraw/DirectInput/DirectSound Win32 backend with GDI/waveOut fallbacks, compatibility fixes (VBlank/joypad IRQ, MBC7, MBC5 rumble, coverage stats, configurable keymap, explicit `--frames`). | Commits `f34bc3e09`, `ee65e8179`, `94fee217e`, `367df0259`, `1e471f6cf`, `7d96a4027`, `33f9fc921`, `44430455a`, `6bb4a36c0`, `a7dc82f67`, `b29f99bcd`, `8f899c4c3`, `d78e91acb`, `17caac5fa`, `75ef2fa9c`, `4fc725806`, `071c27606`, `cf56919d8`, `62aa0329f`, `7c98a7705`, `725f2d1a4`; seeds v147-v149; plans `2026-11-10-phase4-p{1,2,3,4,5}-*` and `2026-11-12-z9gb-compat-fixes-plan.md` |
| A11 | Added | **Undersanded game example M1-M15 + M16 partial**: content/data/save/UI/economy/combat/audio/options/assets/boss/score/balance milestones plus partial Win9x hardware UX/perf work; do not claim complete M16 hardware signoff. | Plan set `2026-11-12-undersanded-m01..m16-*`, `2026-11-21-undersanded-m10.1-*`, `2026-11-25-undersanded-m13.1-*`; commits `69f89a100`, `1cebc1649`, `eef8b005d`, `839ad1906`, `514bd15d7`, `364985ecc`, `b91da1c74`, `4e2c6a4a5`, `33ce29a9d`, `7e801e298`, `2c428cdf1`, `2816db605`, `32d008f89`, `de2efc98c` |
| A12 | Changed/Perf | **stdlib paint/present + graphics path**: px row/span fill/blit, cell present/clear fast path, run-based cell text, px glyph runs/present policy, direct-consumer runner/app perf tracking, non-565 GDI present fix. | Commits `13fa3a593`, `8342e76de`, `a642144e1`, `950b659f6`, `fe75b32a4`, `fef1c4a4c`, `69c755712`, `f9970d964`; seeds v152-v153 (`940ee8953`, `1dcf8a9e3`); plan `2026-12-01-z98-stdlib-paint-present-plan.md` |
| A13 | Fixed | **Compiler critical-defect fixes F1-F11 (v154-v156)**: D17/D25 array-by-value transport, D18 nested/indexed-base array lvalues, D24 untyped nested array fields, D26 cross-module/submodule function aliases, D28 zero-length array initializers, D22 explicit cdecl on bare fn pointers, D23 header-aware Win32 extern calls, D31 array-copy sink family, F9 array-value generalization, quality remediation. | Commits `7b61fbc28`, `6f14c30c6`, `29eb31d49`, `791409944`, `1d3900fae`, `3c7a022a6`, `15377c819`, `26f67b96e`, `eba65bcb7`, `b2ccb8a76`, `74ecd44e6`, `6155cc2f0`, `633748009`, `cc5a04724`, `382902a91`, `af2b54603`, `c7ddd15a0`, `3049734d0`; seeds v154-v156 (`efb923bf6`, `a785e5b24`, `28b99bc91`); plan `2026-12-02-compiler-critical-defect-fixes-plan.md` |
| A14 | Added | **P5 M1 trusted base (v157-v158)**: `std_time` UTC/civil, `std_sntp`, `std_state` CRC rollback writer, `std_time_sync`, `std_rootca` bundle/time gate, `std_qr` encoder, `std_bmp` writer; `z98time` clock rescue and `qrtool`. | Commits `c7ea86306`, `260baa49a`, `c09260d88`, `836ca47ee`, `2ca03b28e`, `2e7c510fe`, `4167507f9`, `4043eb762`, `160c88817`, `79aa57c5b`, `dfbb6d561`; seeds v157-v158 (`0eba1c21a`, `0b3744e40`); plan `2026-12-04-z98-p5-m1-trusted-base-plan.md` |
| A15 | Added | **P5 M2 bytes-in/out (v159-v160)**: `std_http1`, `std_multipart`, `std_path83`, `std_shell`, `std_resident`, `std_wsa_async`/`std_net` TCP extension, `std_gdi_capture`; Win32 binding ownership; `z98shot`, `z98drop`, `z98res`. | Commits `5ac72590f`, `303887375`, `45be75555`, `202ff603c`, `8f088620e`, `40f2f7073`, `8440adfaf`, `6493d7981`, `ef91eb483`, `f4a12e9a1`; seed v159 `5137ab263`; plan `2026-12-04-z98-p5-m2-bytes-in-out-plan.md` |
| A16 | Added | **P5 M3 codecs/pixels (v162-v166)**: `std_json` parser, `std_image`/font, gzip/`std_zip`, `std_bmp` read, `std_png`/`std_pngenc`, `std_gif`, `std_tga`/`std_pnm`, baseline JPEG decoder, `z98view`, `z98wall` (composition/collection/cache/HTTPS/resident/calendar), optional `z98zip`. | Commits `6ee6f3a79`, `78070b644`, `d57c3a0d6`, `45d9a6783`, `a57dec646`, `4eff2349f`, `bcc220d8b`, `c312108fa`, `9423a70a3`, `4da29cc2f`, `5f137ea67`, `65d846c2b`, `33bc4fca1`; seeds v162-v166 (`3353fb409`..`02692b2a7`); plan `2026-12-06-z98-p5-m3-codecs-pixels-plan.md` |
| A17 | Added | **P5 M4A/M4B (v167-v170)**: scaled JPEG/PNG decode/downscale, resident launcher/LAN address, metadata-first fetch, worker/resident wall; PQ TLS (`SHAKE`/Keccak, ML-KEM, ML-DSA, SLH-DSA, AES-256-GCM/SHA-384, PQ X.509 OIDs, RSA-PSS, hybrid PQ TLS/HRR), `z98tls --probe`, PQ W9x kit. | M4A commits `3dbaab1e8`, `68cf14634`, `d9658bcfb`, `75a105ef2`, `6e6bda417`, `17d7d495e`, `24ca603b1`, `810a24664`; M4B commits `4a1cb339d`, `7190a0193`, `948e602a4`, `a63ce7b2a`, `2c06ab1c1`, `ef5314632`, `361f5ca05`; seeds v167-v170; plans `2026-12-07-z98-p5-m4a-*` and `m4b-*` |
| A18 | Added | **P5 M4C/M4D (v171-v177)**: publish/upload substrate (`std_jsonw`, PNG enc, larger QR, uploads/redirects/credentials/clipboard), `z98arch`/`z98sky`/`z98up`/`z98clip`/photo ingest; M4D `std_ui` contracts/dock/diff/scroll/widgets/modals, `std_gfx` scroll, TLS TOFU/line reader, 100-continue/IPP, `std_gemini`/`std_irc`/`std_ipp`/`std_ps`/`std_pwg`, app-common UI/PixelSource, `z98gem`/`z98irc`/`z98print`/`z98shot` integration. | M4C commits `f0515931a`, `33f8b8574`, `9e0855bcd`, `8f4581508`, `eb0cf420d`, `2e411b1b5`, `66721b73d`, `a1b67960b`, `591bbe5b2`; M4D commits `653412be2`, `dd8b7d520`, `9df69aab6`, `3a54cf5b8`, `93dfa3914`, `49f0896e0`, `64866afc7`, `8e5f9cf65`, `9650ac0bc`, `68b0a2e59`, `0e7689e5f`, `eecfc0ea5`, `1d1a2af04`, `c901a555c`, `ccd636806`, `b473c15f3`; seeds v171-v176; plans `2026-12-07-z98-p5-m4c-*` and `2026-12-10-z98-p5-m4d-*` |
| A19 | Added/Fixed | **Post-M4D OWC/UI repair; TLS/X.509/PQ hardening; std/app refactors (v177-v179)**. OWC literal chunking (`c9ad0a654`, `e55e9f2e4`), `std_pq_test` startup hardening, OWC generated-C gate (`026d9d741`), gfx geometry/full-surface clear, UI frames/lists/scrollbars/modals/replay/theme adapters, z98gem/z98irc/z98print UI completion; TLS/X.509 interop, P-521/ECDSA-SHA512, chain policy/KeyUpdate, PQ TLS hardening; shared app/common/std helpers and HTTP2 seam refactor. | Commits `c9ad0a654`, `e55e9f2e4`, `026d9d741`, `4d4903b2b`, `4369bd08b`, `fa6922d85`, `ccb244461`, `da2fdf655`, `f4198e2ed`, `97b14b4f4`, `a6d812620`, `1d56a924d`; hardening `853e51e15`, `6640f3b0e`, `1728b90df`, `103b5e832`, `1de8ed185`, `bcd071dcf`, `8017662ac`, `26f3d3429`, `a533cea66`, `3589bafa0`, `60d7fa8a7`; seeds v177-v179; plans `2026-12-11-z98-p5-postm4d-owc-ui-repair-plan.md`, `2026-11-17-example-performance-program.md` |
| A20 | Added/Fixed | **Hardware/OWC + IRC/Gemini/print fixes, no-CRT CRT shims (v180-v181)**: `fix(emit): add no-CRT CRT shims` (seed v180); G1 declaration-order struct-field array zeroing, G2-a/b/c aggregate zero-init, G2-d tagged-union array payload zeroing; strict-C89/OWC generated-C gate extension; authorized F1 fast depth pin rebaseline; IRC local echo/help/`/list`, Gemini TOFU/status/help, z98print F1 help; v181 kit regeneration. | Commits `bbb735538`, `64d58036f`, `c94fbaa16`, `1c2c1efc8`, `729046c6e`, `2911b7c3a`, `12dad5ca6`, `f6be9c382`, `6b5c05614`, `a2b86ebdf`, `fae35e9b8`; seeds v180-v181; plan `2026-12-17-hardware-owc-irc-gemini-fixes-plan.md` Tasks F1a-c/F1-Z/F2-F5 |
| A21 | Fixed | **Compiler R/I/F defect closures (D16, D19, D20, D29, D30, D32-D38; D21 cleanup commit)**: mixed statement switch rejection, module/type value diagnostics/binding rules, iterative initializer mark search, reserved `Z98_` array-result name, string-literal slice coercion, typed aggregate `undefined` return, typed undefined struct/union literal fields, D34 consumed catch Option B, LBPE lexical-binding family, stale oracle-reference cleanup. | Commits `f609df42d`, `2e4b5c274`, `b907fb17f`, `7f4e1ea5c`, `ec44c1b3d`, `f122282f2`, `c803c9936`, `a0a6f5045`, `aa13dfbfd`, `07bbc3c09`, `fb60b99eb`, `fd3f8f238`, `7654349a1`, `37ce6a6ae`, `a0a6f5045`, `27c20a403`, `6b1dc9781`, `3c2827be1`, `73ff063a8`, `886936a52`, `0179e5f6f`, `d306e8e22`; plan `2026-12-15-compiler-defects-ri-plan.md` and `2026-12-16-compiler-defects-f-plan.md`; `examples/compiler_defects.md` |
| A22 | Changed/Docs | **Documentation/lifecycle truth-ups**: Phase 3.5 language-spec/tech-doc/manual refresh; manual presentation/structure refinement (fixed CSS1/table frame, generated includes, source-label audit, palette/sidebar fixes); app/kit README/WIN98 and handoff docs. | Commits `4dd3a1be1`, `2935f25b5`, `1ccbd9f13`, `1abf4d1f8`, `fd25a31f9`, `4eb275644`, `29e9dc80f`, `7ec2513d8`, `1058803ff`, `6d9f7d8ab`, `81286c073`, `6c1ee36e9`, `1303b1293`, `2c7f3c1ff`; spec `2026-12-14-manual-presentation-refinement-design.md`; P5M5 A7/SF reports |
| A23 | Changed/Removed from active paths | **Archive and repository tidy (Tasks 1-8)**: complete bootstrap classification/disclaimer/dependency audit; 888 tracked bootstrap-era files moved byte-unchanged to `archive/zig0/` with README/MANIFEST/checksums (Caveats split preserves current self-host sections); tracked hygiene gate `scripts/release/check_repo_hygiene.sh` with self-tests; active script defaults require explicit compiler paths; active references rewritten to current/`archive/zig0/...` targets; canonical disclaimer added to 685 active docs (671 files touched); AGENTS/QUICK_REF amended to post-bootstrap v183 truth. | Commits `77366179f`, `4a2e6c9d8`, `f3f896cab`, `350a477ca`, `28b75c71b`, `45415a574`, `8c698cd6b`, `981d0281c`, `82afa2474`, `2d9879c58`; `docs/development/bootstrap-archive-audit.md`; `archive/zig0/README.md` + `MANIFEST.md`; plan Tasks 1-8 |
| B1 | Breaking | **Compiler breaking/contract changes**: D16 mixed statement switches now reject `error[3000]` (Item 2; Items 1/3/4/5 retained documented divergences); D19 module-scope `var` of module type and address-of-module reject `error[3000]`, direct `_ = <module member>` accepts with `warning[3023]` (documented divergence); D29 `export`/`extern` names starting `Z98_` reject `error[3000]` (hidden array-result parameter renamed `Z98_array_result`); D34 consumed non-void `catch` with valueless continuing fallback rejects `error[3000]` (Option B). | `examples/compiler_defects.md` §§D16/D19/D29/D34; commits `f122282f2`, `c803c9936`, `a0a6f5045`, `ec44c1b3d`, `f609df42d`; plans `2026-12-15-compiler-defects-ri-plan.md`, `2026-12-16-compiler-defects-f-plan.md` |
| B2 | Breaking/Changed | **Stdlib/P5M5 contract tightening**: HTTP transport buffer reduced to fixed 32 KiB; `std_xml` XML declaration whitespace/version strictness + exact-output entity allocation; `std_html` decoded raw href >1024 returns `TextTooLong` and hidden `<base>` ignored; `std_ws` stops after close and leaves `key_out` unchanged on `OutputTooSmall`; `std_rss` allocation reuse preserves caps/semantics; `std_http.basicAuthValue` wipes transient credentials and `percentEncode` guards overflow; `std_dav` maps `RedirectDenied` to `DavError.RedirectDenied` and documents decoded logical request paths; `std_ui` invalid flags: `uiAdd` false / `uiInit` panic; `std_flow` bit7 documented as public `FLAG_LOGICAL_WRAP_SPACE`; `std_epub` additive `openScratch`/`openIndexed`/`extractChapterRawIndexed` with legacy APIs preserved. | Commits `60ea8c052` (S1), `f8d454623` (FPE1), `52f8b7ddf` (FPE2), `f0e41abc4` (FPE3); P5M5 plan Tasks S1/PE1/FPE1-FPE3 + operator rulings; `sf/docs/std_lib/*.md`; `examples/z98/z98epub/README.md` |
| N1 | Notes | **Recorded pre-release verification evidence only** (Task 10 must produce fresh v183 measurements): A7 recorded verify_stdlib 532/0, crosscheck 10/10, fuzz 5x10000, perf 6/6, corpus 1545 = 1335 OK/63 GREEN/147 FAIL/0 ICE/0 CRASH, frozen-1124 951/58/115, 20-app kit 20/20 import gate, recorded app tiers and live Gemini PASS under Wine/Xvfb. Do not present these as fresh 0.30.0 release measurements. | `.superpowers/sdd/2026-12-17-p5m5-wireup-plan/task-A7-report.md`; commits `b1c2602c9`, `2054b7159`, `e3a4a59b2`; `release/seed/CHANGELOG.md` v183; plan Task 10 |

**Explicit exclusions:** the untracked `2026-12-20` DDraw shared-presentation plan/spec and y2038 time plan/spec are unexecuted and not part of 0.30.0. Existing Tracked z9gb DDraw/DirectInput/DirectSound work (v148) and tracked paint/present work (v152-v153) are included only from their actual commits above.

## 5. Breaking Changes and Known Issues (Repository Evidence Only)

### 5.1 Evidenced breaking/contract changes since 0.21.2

See rows B1 and B2. Source details:

- **D16** — `examples/compiler_defects.md` §D16 (commit `f122282f2`, fixed point `31b7f92d9b40d0e49d065ccca1a290f7`): mixed statement switches `switch (v) { 0 => 1, else => true }` now reject with level-0 `error[3000]`; retained items 1, 3, 4, 5 are documented Z98 divergences.
- **D19** — `examples/compiler_defects.md` §D19 (commits `c803c9936`/`a0a6f5045`, fixed point `7165b807fae260ea4d1b6f7e70b4f716`): direct `_ = <module member>` accepts with one `warning[3023]` (explicit Z98 divergence from Zig 0.17.1); module-scope `var` of module type rejects `error[3000]`; address-of-module rejects `error[3000]`; accepted residual: 8+ parenthesis pairs around named type values bypass type-value detection (tracked follow-up).
- **D29** — `examples/compiler_defects.md` §D29 (commit `ec44c1b3d`, fixed point `66498e65434d59f876cf01939c3bb45a`): hidden array-result parameter renamed `Z98_array_result`; `export`/`extern` declarations beginning `Z98_` now fail closed with `error[3000]`.
- **D34** — `examples/compiler_defects.md` §D34 (commit `f609df42d`, fixed point `a7741dbec122b8877b53b4262308fd3c`): consumed non-void `catch` rejects valueless continuing fallbacks (`error[3000]`); three pre-existing P5M5 app fixtures required repair (`e3a4a59b2`).
- **Stdlib FPE1/FPE2 contract changes** — P5M5 plan Task FPE1/FPE2 and reports/commits `f8d454623`/`52f8b7ddf`: the tightening items in row B2; legacy `std_epub` APIs remain, new scratch/indexed APIs are additive.

### 5.2 Known issues / limitations evidenced in current repository docs

- **D19 accepted residual** (`examples/compiler_defects.md` §D19): fixed 8-parenthesis cap in `semanticAnalyzerExprIsTypeValue` can let named type values in 8+ parenthesis pairs bypass detection and emit invalid C; documented follow-up, not fixed.
- **Caveats** (`docs/reference/Caveats_and_Workarounds.md`): `try` on a non-error-union value is still silently typed `void` (latent unguarded gap); `undefined` poison fill under `-fsafe` has the documented `array_type` struct/union literal-field exception; pointer captures in `if`/`while`/`switch` conditions/prongs remain rejected (only `for` mutable captures supported).
- **EPUB residual bound** (`examples/z98/z98epub/README.md` "Memory / caps"): fixed open workspace requires retained listing/metadata plus the largest single resource to fit `MAX_OPEN_ARENA_BYTES` (2,375 KiB); fixtures pass, but a valid archive combining near-cap retained metadata with a near-2 MiB container/OPF/nav resource could still return `OutOfMemory` within caps.
- **Win9x companion seed** (`release/seed/CHANGELOG.md` v183): no-CRT `zig1` deferred to asm_x86; emitted programs still default to no-CRT.
- **External conformance suites** (P5M5 plan G3/R14; A7 report): `run_external_conformance.sh` prints `SKIP <suite>: corpus not present` for xmltest/autobahn/litmus in CI; operator gate requires all three corpora present and passing.

### 5.3 Evidence discrepancy requiring operator/ledger attention (no invented closure)

- **D21 ledger vs check script contradiction:** `examples/compiler_defects.md:10` currently lists `Open: **D21**`, and §D21 still says `Status: OPEN (documentation debt)` with measured stale `0.15.2` references; however current `bash repro/compiler_defects/D21_oracle_ref_staleness/check.sh` returns `stale 0.15.2 references: 0` / `result: PASS` (rc 0), current scoped grep count is 0, and commit `0179e5f6f` (`docs: remove stale 0.15.2 oracle references`) landed the cleanup while the F-plan explicitly excluded `examples/compiler_defects.md` from F1 edits. Task 9 reports both facts and makes no release claim that D21 is closed or still active; Task 12/13 and operator should resolve ledger status before writing the known-issues section.

### 5.4 Operator hardware/live pending items (unresolved; do not claim PASS)

- **Real Win98/Win9x hardware, OWC 1.9, and MSVC 6** remain operator-only **PENDING**; Wine/Xvfb/MinGW evidence is not hardware proof (e.g. `examples/z98/z98gem/WIN98.md`, `z98dav/WIN98.md`, `z98feed/WIN98.md`, `z98epub/WIN98.md`, `z98irc/WIN98.md`, `z98print/WIN98.md`; specs `2026-12-10-z98-p5-m4d-final-review.md`, `2026-12-11-z98-p5-postm4d-owc-ui-repair-final-review.md`; P5 plans M1-M4D hardware STOP sections).
- **P5 kit app-tier pending hardware items recorded in A7 report:** qrtool 3 pending, z98time 3 pending, z98res 6 pending, z98ingest 2 pending, z98drop 3 pending, z98shot 2 pending, z98wall_resident 1 pending, z98clip 4 pending; P5M5 app README/WIN98 files mark real Win98/OWC/MSVC interactive pixels and live NAS/feed/TLS/print server behavior as operator-only pending.
- **Live services/printers:** P5M4D/P5M5 live Gemini was verified under Wine/Xvfb with real network/TLS (`09dca2323`, A7 report), but real Win98 hardware/OWC/MSVC and live NAS/WebDAV, live feed/TLS, live IRC, live CUPS/printer, publish-service (IA/Bluesky/YouTube) behavior remain operator gates; plans M4C/M4D/A7 and app WIN98/README documents state no hardware/live-service PASS claim.
- **Operator checklist items from P5 M1-M3:** real Win98 clock set/tray/QR/upload/download/screenshot/power session, hardware pixel checks, and OWC/MSVC builds remain PENDING (plans `2026-12-04-z98-p5-m1-*`, `2026-12-04-z98-p5-m2-*`, `2026-12-06-z98-p5-m3-*`).
- **Win9x binaries/staging:** Task 11 must obtain operator-built canonical `zig1_w32.exe`, MSVC6 `zig1_w32_msvc.exe`, and optional MinGW CRT binary or record `W32_PENDING.md` STOP / operator-signed `W32_WAIVER.md`; Task 9 makes no binary/hash claim.

## 6. Verification of This Audit

- `[Unreleased]` verified empty by inspecting `CHANGELOG.md:7-9`.
- Commit boundary/counts verified with `git rev-list --count`/`git show` above.
- Seed facts verified from `release/seed/CHANGELOG.md`; archive md5s rechecked with `md5sum`; archive `lib/` count rechecked at 130 `.zig` entries; `git cat-file -e 52f8b7ddf^{commit}` confirmed.
- Every commit hash in the evidence table is checked against `git cat-file -e <hash>^{commit}` before commit.
- No release docs, source, seed, staging, archive, or untracked DDraw/y2038 files were edited by Task 9; only this new report is committed.
- Fresh measurements/hashes/artifacts are deliberately absent; Tasks 10-11 provide them.
