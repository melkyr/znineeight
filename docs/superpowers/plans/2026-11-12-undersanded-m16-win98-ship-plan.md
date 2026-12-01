# undersanded M16 — Win98 hardware bring-up + ship — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prove the game **compiles and runs on real Windows 98SE hardware first**, then repair the hardware-discovered UX/perf/audio gaps, then ship: crash UX proven, manual + CD laid out, imports clean.

**Architecture:** Hardware-first. Build a git-ignored `lin_bin/undersanded_m16_kit/` containing the emitted C, required support files, `data.z98`, assets/audio, `sample.txt`, and OWC/MSVC6 static-CRT build scripts. The operator compiles and launches on the P4/Win98 box; the first real play pass feeds Task 3a (hardware UX/perf repair), and only after that gate passes do the crash probe, manual, release/CD staging, full session, and ship tier run.

**Tech Stack:** Z98 `-osw` emission; OpenWatcom 1.9 static-CRT (`build_owc_crt.bat`), MSVC 6 static-CRT (`build_target_crt.bat`), MinGW CRT fallback; `check_win9x_imports.sh`; `std.debug` crash trio (§33).

**Spec:** `docs/superpowers/specs/2026-11-12-undersanded-design.md` §22 (constraints/imports), §26–§27 (window/UI), §31 (audio), §32 (CD data dir), §33 (crash files), §34 (operator hardware row), §35 (budgets), §36 (M16 row), §38 P44/P45, §40 (ship checklist).

**Sequence:** PREVIOUS: `2026-11-12-undersanded-m15-balance-plan.md`. NEXT: none — project complete.

## Global Constraints

**HARDWARE-FIRST GATE (binding).** Tasks 4–7 must not start until Task 2 (compile), Task 3 (first launch/play pass), and Task 3a (hardware UX/perf/audio repair) are recorded as PASS on real Win98SE hardware. Compile or launch failure is a **HARD STOP**: capture exact errors, fix the compiler/kit, retry. Producing crash/manual/CD/tier artifacts before the hardware build works is forbidden.

**Hardware UX repair (P45, binding).** The first hardware play pass exposed a white cell-terminal vs dark art-fight split, input/screen lag, black minimize/restore, high idle CPU, and no audible sound. Task 3a must make the game presentation consistent (dark theme; zone art on top-level screens where practical; dark panels elsewhere), keep idle CPU near zero, restore/repaint correctly, and make audio device/playback failures visible. No content, save, RNG, phase, audio-data, or gameplay changes. Window-only presentation changes must leave terminal dumps and existing goldens unchanged; a new window-page test may be added without re-pinning art goldens.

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

**No changes** to save format, RNG semantics, phase rules, gameplay, or audio data during M16. Only Task 3a hardware UX/perf/audio plumbing, the crash UX delta, manual/release files, kit generator, and ship tier.

## File Structure

- `examples/z98/undersanded/tests/prepare_m16_kit.sh` — generate/verify the hardware kit.
- `lin_bin/undersanded_m16_kit/` — git-ignored operator kit (Task 1).
- `examples/z98/undersanded/release/` — RC staging (Task 5).
- `examples/z98/undersanded/manual/` — HTML 4.0 pages 1–9 + Legends (Task 5).
- `examples/z98/undersanded/tests/tier_m16_ship.sh`, `tests/crash_probe.zig` — ship tier + deliberate trap (Tasks 4/7).
- `examples/z98/undersanded/{main,app,loop_gfx,render_art,render_term,audio}.zig` — Task 3a window presentation, page render, event/present, and audio-init plumbing.
- `sf/src/{std_gfx,std_gfx_pal,std_gfx_px,std_audio,std_dsound_pal}.zig` — Task 3a dark theme, restore, batched/fast text, and real-HWND audio open; no std API change beyond the audio window parameter and a game-only fast text path.
- `examples/z98/undersanded/tests/{art_test,audio_test,pause_flow_test}.zig` — Task 3a page/restore/audio tests; existing goldens unchanged.

## Review Focus

- Kit missing a runtime-required file (`sample.txt`, WAVs, manifest, `.ZSP`) → launch dies before dock; Task 1 must pin the full staged set, not only exes.
- OWC/MSVC compile fails despite Linux/mingw evidence → hardware gate is the only proof; do not substitute cross-compilation.
- Crash probe faults inside its own handler or loses buffered output → pre-allocated backtrace + `@stderrWrite`; prove on hardware.
- Import creep or impossible exact-set claim → exact KERNEL32/USER32/GDI32/WINMM; no static DDRAW/DSOUND; strict check in the ship tier.
- CD fallback path never shown → implement once in `under.exe` or explicitly amend spec/evidence.
- Hardware UX still reads as a white terminal next to dark fights → force dark theme, render top-level pages with zone art where practical, and test the window page; do not alter terminal goldens.
- Idle CPU still high or input lag persists → no redraw without input/animation; batch cell text or use the px page path; record hardware idle/frame numbers.
- Minimize/restore still black → on focus gained restore both px and cell surfaces and force one full repaint, including the pause overlay.
- Audio remains silent → pass the real HWND to DirectSound and log open/load/play failures; assets already exist.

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

### Task 3a: Hardware UX/perf repair (real hardware, P45)

- [ ] Set the game window to `THEME_DARK` after `gfxOpen`; add a window page path for dock/map/node using the resident zone background as a header/frame or practical backdrop and a dark body panel; keep journal/help/submenus on dark panels; retain cell fallback for `<16bpp`/px failure. Window-only; terminal dumps and existing goldens unchanged.
- [ ] Make idle blocking: redraw only on input, animation, focus change, or restore; add idle wake/frame counters to `--perf`; batch cell text or route cell screens through the px page path; target idle CPU near 0–5% and input-to-screen <100 ms on the P4.
- [ ] On `focus_gained` restore both px and cell surfaces and force one full repaint, including the pause overlay; do not auto-resume audio. Add cell-backend lost-surface restore.
- [ ] Pass the real window HWND into `audioOpen`/`SetCooperativeLevel`; log device-open/WAV-load/play failure once; verify ambient + one cue. No audio data change.
- [ ] Add native tests for the page/restore/audio-init seams. Commit `example(undersanded): hardware UX and perf repair`.
- [ ] Operator rerun: idle CPU, transition lag, dock/map/node/fight consistency, minimize/restore, ambient + cue. Record evidence; commit `docs(undersanded): M16 hardware UX record`.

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
