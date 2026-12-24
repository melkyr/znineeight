# undersanded M16 — Win98 hardware bring-up + ship — Implementation Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: Tasks 0-3a implementation landed; Tasks 4-7 are accepted as deferred/closed under this operator ruling.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prove the game **compiles and runs on real Windows 98SE hardware first**, then repair the hardware-discovered UX/perf/audio gaps, then ship: crash UX proven, manual + CD laid out, imports clean.

**Architecture:** Hardware-first. Build a git-ignored `lin_bin/undersanded_m16_kit/` containing the emitted C, required support files, `data.z98`, assets/audio, `sample.txt`, and OWC/MSVC6 static-CRT build scripts. The operator compiles and launches on the P4/Win98 box; the first real play pass feeds Task 3a (hardware UX/perf repair), and only after that gate passes do the crash probe, manual, release/CD staging, full session, and ship tier run.

**Tech Stack:** Z98 `-osw` emission; OpenWatcom 1.9 static-CRT (`build_owc_crt.bat`), MSVC 6 static-CRT (`build_target_crt.bat`), MinGW CRT fallback; `check_win9x_imports.sh`; `std.debug` crash trio (§33).

**Spec:** `docs/superpowers/specs/2026-11-12-undersanded-design.md` §22 (constraints/imports), §26–§27 (window/UI), §31 (audio), §32 (CD data dir), §33 (crash files), §34 (operator hardware row), §35 (budgets), §36 (M16 row), §38 P44/P45, §40 (ship checklist).

**Sequence:** PREVIOUS: `2026-11-12-undersanded-m15-balance-plan.md`. NEXT: none — project complete.

**Prior status (superseded by operator ruling 2026-12-20):** **PARTIAL CLOSEOUT (user-authorized, 2026-12-01).** Tasks 0–3a implementation landed; Tasks 4–7 are deferred. This is not a ship candidate and not a final sign-off. See “Partial closeout” below.


## Global Constraints

**HARDWARE-FIRST GATE (binding).** Tasks 4–7 must not start until Task 2 (compile), Task 3 (first launch/play pass), and Task 3a (hardware UX/perf/audio repair) are recorded as PASS on real Win98SE hardware. Compile or launch failure is a **HARD STOP**: capture exact errors, fix the compiler/kit, retry. Producing crash/manual/CD/tier artifacts before the hardware build works is forbidden.

**Hardware UX repair (P45/P46, binding).** The first hardware play pass exposed a white cell-terminal vs dark art-fight split, input/screen lag, black minimize/restore, high idle CPU, and no audible sound. The second pass confirmed the lag is overall (every key), the background is effectively hidden by the 16px header + near-black body, and the WAVs contain audio but ambient is not noticed. Task 3a must use **Option A** presentation: full-screen zone art on top-level dock/map/node, no opaque text box, transparent glyphs with a dark shadow/wash; journal/help/submenus stay readable dark panels. It must use dirty-first/progressive rendering so a key visibly acknowledges before the full frame completes: immediate feedback region, dirty page rows/fight widgets, staged full-page transitions, batched text runs, and present only dirty rects or the staged region. Idle CPU stays near zero; restore/repaint is correct; audio uses the real HWND and logs failures/success once. P46 authorizes replacing only `assets/audio/ambient.wav` with a CC0/public-domain track (provenance recorded); no other audio data, content, save, RNG, phase, or gameplay changes. Window-only presentation changes must leave terminal dumps and existing goldens unchanged; a new window-page test may be added without re-pinning art goldens.

**Kit location.** `lin_bin/undersanded_m16_kit/` (git-ignored). The generator script is committed; generated C, exes, logs, and local evidence are not. The kit must contain:
- emitted C/H for the GUI entry (`under.exe`) and, optionally, the CUI `undtool.exe`;
- compiler-generated `build_owc_crt.bat` / `build_target_crt.bat` plus the kit wrappers needed to link `user32`, `gdi32`, `winmm` and the GUI subsystem;
- `data.z98`, `sample.txt`, `assets/assets.man`, `assets/out/*.zsp`, `assets/audio/{ambient,hit,subdue,kill,bosskill}.wav`;
- `README.txt` with exact OWC/MSVC commands, expected output, and the DX7 runtime prerequisite.

**Build-tool gate.** OWC 1.9 static-CRT (`build_owc_crt.bat`) and MSVC 6 static-CRT (`build_target_crt.bat`) are both attempted. At least one must compile and launch; if both fail, **STOP**. GUI no-CRT OWC is unsupported; use static CRT.

**Imports.** Final exact set is `KERNEL32`, `USER32`, `GDI32`, **`WINMM`**. `WINMM` is the static `waveOut*` fallback; DirectDraw/DirectSound stay dynamically loaded. Static `DDRAW.DLL`/`DSOUND.DLL` are rejected. `MsgWaitForMultipleObjectsEx` must remain in USER32; verify, do not re-add.

**Manual.** HTML 4.0 pages **1–9** + Legends, diffed against embedded `manual.1..9` and `legend.1..5`.

**Test model (spec §26, binding):** native tiers are the FAST gate; Wine/DD7/DSound probes are SLOW evidence only; operator hardware is the M16 gate. Logic goldens must run without Wine.

**Regression.** Task 0 records `TIER_M15 PASS 40/0` as baseline. `tier_m16_ship.sh` nests `tier_m15_balance.sh` and requires TIER_M15 PASS plus nested M14/M13/M12/M10.1/M10/M13_SIM summaries.

**Release candidate.** `release/under.exe`, `release/undtool.exe`, `release/data.z98`, `release/sample.txt`, `release/assets/assets.man`, `release/assets/out/*.zsp`, `release/assets/audio/*.wav`, `release/manual/*.html`, `release/README`.

**No changes** to save format, RNG semantics, phase rules, gameplay, or audio data during M16, except Task 3a's P46 CC0 ambient replacement. Only Task 3a hardware UX/perf/audio plumbing, the crash UX delta, manual/release files, kit generator, and ship tier.

## File Structure

- `examples/z98/undersanded/tests/prepare_m16_kit.sh` — generate/verify the hardware kit.
- `lin_bin/undersanded_m16_kit/` — git-ignored operator kit (Task 1).
- `examples/z98/undersanded/release/` — RC staging (Task 5).
- `examples/z98/undersanded/manual/` — HTML 4.0 pages 1–9 + Legends (Task 5).
- `examples/z98/undersanded/tests/tier_m16_ship.sh`, `tests/crash_probe.zig` — ship tier + deliberate trap (Tasks 4/7).
- `examples/z98/undersanded/{main,app,loop_gfx,render_art,render_term,audio}.zig` — Task 3a window presentation, progressive frame job, page/fight dirty render, event/present, and audio-init plumbing.
- `sf/src/{std_gfx,std_gfx_pal,std_gfx_px_core,std_gfx_px,std_audio,std_dsound_pal}.zig` — Task 3a dark theme, restore, batched/fast text (core glyph-run helper), dirty present, and real-HWND audio open; no std API change beyond the audio window parameter and a game-only fast text path.
- `examples/z98/undersanded/assets/audio/ambient.wav` — P46 CC0/public-domain replacement, with source URL, license, and SHA256 recorded in NOTES; other cue WAVs unchanged.
- `examples/z98/undersanded/tests/{art_test,audio_test,pause_flow_test}.zig` — Task 3a page/restore/audio/usability tests; existing goldens unchanged.

## Review Focus

- Kit missing a runtime-required file (`sample.txt`, WAVs, manifest, `.ZSP`) → launch dies before dock; Task 1 must pin the full staged set, not only exes.
- OWC/MSVC compile fails despite Linux/mingw evidence → hardware gate is the only proof; do not substitute cross-compilation.
- Crash probe faults inside its own handler or loses buffered output → pre-allocated backtrace + `@stderrWrite`; prove on hardware.
- Import creep or impossible exact-set claim → exact KERNEL32/USER32/GDI32/WINMM; no static DDRAW/DSOUND; strict check in the ship tier.
- CD fallback path never shown → implement once in `under.exe` or explicitly amend spec/evidence.
- Background still hidden behind a near-black text box → Option A full backdrop with transparent shadowed glyphs; verify the window page, do not alter terminal goldens.
- Input still waits for a full frame → dirty-first/progressive job must present the feedback region first; a new **game** key must cancel/restart the job, not queue behind it. Non-game events must not abort a chunked page job (symptom: only rows 1–7 paint; dock menu and map Z6–D vanish).
- Idle CPU still high → no redraw without input/animation/unfinished job; record hardware idle/first-pixel/full-frame numbers.
- Minimize/restore still black → on focus gained restore both px and cell surfaces and force one full repaint, including the pause overlay.
- Ambient still inaudible or provenance unclear → real HWND, one-shot failure/success logs, CC0 ambient with URL/license/SHA; Kill cue verified on a real kill.
- Dirty render desyncs → every dirty rect must overdraw its full background+text/widget; sprite/log/bar changes must mark all affected rects, and the first fight frame after restore must be full.

---

### Task 0: Preflight

- [ ] Re-run `TIER_M15 PASS 40/0`; record baseline, compiler md5, git state.
- [ ] Freeze hardware-first order, kit contents, import set, manual pages 1–9, RC layout, and operator evidence shapes in NOTES.
- [ ] Commit `example(undersanded): M16 preflight`.

### Task 1: Win9x hardware kit

- [ ] Add `tests/prepare_m16_kit.sh`: emit `-osw` C for `under.exe` (and optional `undtool.exe`), copy the generated build scripts/support files, `data.z98`, `sample.txt`, assets (manifest, `.zsp`, all five WAVs), and write `README.txt`. Output to `lin_bin/undersanded_m16_kit/`. Linux/mingw compile is evidence only, not the gate.
- [ ] Verify kit completeness and compile the emitted C with the mingw fallback; record result. Commit `example(undersanded): Win9x hardware kit`.

### Task 2: Operator compile gate (real hardware)

- [ ] On Win98SE/P4, run `build_owc_crt.bat`; then `build_target_crt.bat` if OWC fails. Capture exact commands, errors, and produced exe. At least one must produce `under.exe`; both failing is a HARD STOP.
- [ ] Record operator evidence in NOTES. Commit `docs(undersanded): M16 hardware compile record`.

### Task 3: Operator launch/play gate (real hardware)

- [ ] Launch the hardware-built `under.exe`: fresh boot, dock, map, travel, one fight, save/restore, exit. Any crash or launch failure is a HARD STOP; no release work.
- [ ] Record evidence. If play exposes UX/perf/audio defects (white cell screens, lag, black restore, high idle CPU, silence), record them and proceed to Task 3a; Task 3 is PASS only after the Task 3a rerun. Commit `docs(undersanded): M16 hardware play record`.

### Task 3a: Hardware UX/perf repair (real hardware, P45/P46)

The first implementation pass is **not a review candidate**; land this rework first.

- [ ] Set the game window to `THEME_DARK` after `gfxOpen`. Use **Option A** for top-level dock/map/node: full-screen resident zone background, no opaque full-body text box, transparent glyphs with a dark 1px shadow/wash for readability. Journal/help/submenus stay on readable dark panels. Retain cell fallback for `<16bpp`/px failure. Window-only; terminal dumps and existing goldens unchanged.
- [ ] Replace the all-at-once draw with a dirty-first/progressive frame job: on input, present a cheap feedback region immediately (row 29/status, pressed button/key, caret/selection, or title); then render only dirty page rows/fight widgets. For full-page transitions, stage background/title/footer first, then body rows in bounded chunks while polling input; a new **game** key cancels/restarts the job. Non-game events (key-up, mouse-move, resize, paint) must be drained and ignored without aborting the job; otherwise a queued key-up leaves only the first chunk painted (dock menu and map Z6–D missing). Do not block input behind the full frame.
- [ ] Fight art: keep the first fight frame full, then use `renderScreen(full=false)` + `dirtyRects` and present only changed rects; boss sprite only on phase/variant change; log/bars/buttons dirty as they change. Page: diff the 80×30 Screen rows and present dirty bands.
- [ ] Batch text: add a pure glyph-run helper (one call per row/run) so a full page is not ~2,400 per-cell calls. Route page/art text through it without changing terminal output. Add `--perf` split fields for page text, art paint, dirty present, full present; preserve the existing `perf frames=...` line and its golden.
- [ ] Keep idle blocking: redraw only on input, animation, focus change, restore, or an unfinished frame job. Add idle wake/frame counters to `--perf`. Target idle CPU 0–5% and input-to-first-pixel <100 ms on the P4.
- [ ] On `focus_gained` restore both px and cell surfaces and force one full repaint, including the pause overlay; do not auto-resume audio. Add cell-backend lost-surface restore.
- [ ] Pass the real window HWND into `audioOpen`/`SetCooperativeLevel`; log device-open/WAV-load/play failure once; add one success log for ambient start. Replace only `ambient.wav` with a CC0/public-domain track; record URL/license/SHA256; verify ambient + one cue + Kill cue on hardware. Other audio data unchanged.
- [ ] Add native tests for page/dirty/progressive/restore/audio-init seams. Commit `example(undersanded): hardware UX and perf repair`.
- [ ] Operator rerun: idle CPU, input-to-first-pixel/full-frame latency, dock/map/node/fight consistency, minimize/restore, ambient + hit + Kill. Record evidence; commit `docs(undersanded): M16 hardware UX record`.

### Task 4: Crash UX (`crash_probe.zig` + §33 paths)

- [ ] Deliberate trap fixture: overflow/OOB under `-fsafe` writes `crash.dmp`, `crash.log`, best-effort `crashstate.dat`; error screen copy *"The game has crashed. A crash file has been written. Please report it."* Test asserts all three shapes. Commit `example(undersanded): crash UX probe`.

### Task 5: Manual HTML + release staging

- [ ] Generate `manual/*.html` pages **1–9 + Legends** from embedded text; diff test vs `manual.1..9` + `legend.1..5`.
- [ ] Stage the exact RC layout, including `sample.txt`, WAVs, manifest, `.ZSP`; implement the CD read-only fallback path shown once; add CD layout, README, DX7 prerequisite. Commit `example(undersanded): manual + release staging`.

### Task 6: Win98SE operator session (manual gate)

- [ ] On real hardware 64 MB: full loop fresh → boss → score → continue; CD read-only run; alt-tab pause/silence; ambient gapless; save/restore across reboot; idle CPU; working set; deliberate trap; 256-colour desktop; DX7 prerequisite; 2nd/3rd/4th save on FAT32; ≥1 h soak; `--perf` numbers or explicit waiver. Record every item as attested evidence. Commit `docs(undersanded): M16 operator session record`.

### Task 7: `tier_m16_ship.sh` + close

- [ ] Add a dedicated strict import assertion for both exes: exactly KERNEL32/USER32/GDI32/WINMM; reject static DDRAW/DSOUND. Do not rewrite the shared 9x profile. Verify `MsgWaitForMultipleObjectsEx` already allowed.
- [ ] Tier: Task 1 kit checks + Task 3a page/restore/audio tests + Task 4–5 tests + staged RC battery + manual diff + imports + budgets + nested `tier_m15_balance.sh`. Gate report: full loop on Win98SE/64 MB; CD ready. Final commit `release(undersanded): ship candidate` + retrospective in NOTES. STOP-present for final sign-off.

**Gate (project done):** hardware kit compiles and runs on Win98SE/64 MB first; Task 3a passes the idle/perf/restore/audio rerun; full loop completes; crash trio proven; manual + CD ready; all tiers green on the RC.

## Partial closeout (user-authorized, 2026-12-01)

M16 is **closed partially, not completed and not shipped**. The user accepted a
partial milestone so the shared stdlib paint/present work can take priority.

**Landed:**
- Task 0 preflight.
- Task 1 Win9x hardware kit and D28 zero-length-array workaround.
- Task 3a P45/P46 implementation: Option A page presentation, dirty-first and
  progressive rendering, event filtering, restore/audio plumbing, perf split,
  and the CC0 ambient replacement.
- `undersanded/m16` merged into `zig1_start` at `bcd81a62` (merge commit
  recorded in git history). Operator hardware compile/play and the P46 pass
  were exercised out-of-band; the formal Task 2/Task 3 evidence records and the
  Task 3a operator rerun sign-off are **not** committed.

**Deferred:**
- Task 4 crash UX (`crash_probe.zig`, §33 trio).
- Task 5 manual HTML + release/CD staging.
- Task 6 full Win98SE operator session.
- Task 7 `tier_m16_ship.sh`, final ship candidate, and sign-off.

**Consequences:**
- No `release/` ship candidate, no CD image, no M16 ship tier, and no final
  Win98SE acceptance.
- The merged build is development evidence only, not a release.
- Remaining M16 ship/cosmetic work is deferred to a future milestone/plan.
- Priority now moves to the standalone stdlib paint/present plan; app-level
  performance tracking stays in the existing example-performance program.
