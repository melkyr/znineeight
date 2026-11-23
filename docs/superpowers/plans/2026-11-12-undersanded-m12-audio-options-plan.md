# undersanded M12 — audio + options — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** DirectSound audio (ambient loop + 4 cues, mandatory focus-loss Stop) and the options menu (volume, keybindings, save slot, colour-blind), plus the Esc menu — alt-tab pauses and silences, options persist.

**Architecture:** `sf/src/std_audio.zig` wraps DirectSound **static buffers**: WAV load (22.05 kHz mono PCM16), `Play(0)` / `Stop()` / `SetVolume` (0–100 → negative hundredths-of-dB); **cue replay protocol: `Stop()` → `SetCurrentPosition(0)` → `Play(0)`**; caps `DSBCAPS_GLOBALFOCUS|DSBCAPS_STATIC|DSBCAPS_CTRLVOLUME` (**CTRLVOLUME mandatory**), never `LOCHARDWARE`; cooperative level `DSSCL_NORMAL`. `audio.zig` owns ambient start-once-loop and cue overlap. The pure fight/expedition path never calls audio: it raises a transient `GameState.cue_mask` consumed by the window loop. `options.zig` owns the options state/menu and persistence. Pause-on-focus reuses `focus_lost`/`focus_gained` + `gfxWaitEvent`.

**Tech Stack:** Z98 → C89 `-fsafe`; dsound.dll dynamic load; std_file for WAV; M7 save `[options]` + `options.cfg` for `save_slot`; procedurally synthesized WAVs generated offline (transitory tooling, committed artifacts).

**Spec:** `docs/superpowers/specs/2026-11-12-undersanded-design.md` §31 (audio), §29 (timing), §26 (options start-menu-only), §28 (Esc menu), §32 (`[options]`, `options.cfg`), §34 (focus-pause row), §36 (M12 row), §38 S5/T1/T2/P32.

**Sequence:** PREVIOUS: `2026-11-12-undersanded-m11-boss-score-plan.md`. NEXT: `2026-11-12-undersanded-m13-t234-content-plan.md`.

## Global Constraints

**Test model (spec §26, binding):** tiers run natively — `undtool.nix` + native test drivers are the FAST gate; Wine/DD7/DSound probes are SLOW evidence only, never the gate; operator hardware is M16-only. Logic goldens must be runnable in CI without Wine. `undtool.exe` is audio-less.

Audio is never fatal (cannot open → continue silently). No threads, no callbacks, no streaming. **Focus loss: logic pauses AND `Stop()` fires — mandatory**; restart only after player confirms resume. Volume persisted via M7. Colour-blind mode: dotted borders + inline numerics stay unconditional; the option ON adds hatch-pattern bar fills. No RNG/phase/save-format changes except the additive `[options]` keys; `version=2`/`data_version=2`.

**P32 rulings (binding):**
1. Keybinds are the nine actions **Strike / Restrain / Equipment / Flee / Attempt / Decline / Continue / Journal / Help**.
2. Cue WAVs are **procedurally synthesized offline**; the generator is transitory/uncommitted, the five WAVs + provenance are committed.
3. Options opened from the start menu **temp-load the active save**, edit `[options]` (and `options.cfg` save_slot), then write the active save back through the normal save path before returning to the menu. Options are start-menu only; Esc menu is Journal/Map/Save/Quit.

**Pure cue-request contract (from M11 NOTES):** the pure path ORs bits into `GameState.cue_mask`; audio consumes them. HIT at `fight.strike` `MSG_STRIKE` success (including 0-damage armor; misses silent); SUBDUE at `expedition.postFight` `OUT_SUBDUE`; KILL at `postFight` for `OUT_KILL`/`OUT_OVERKILL` **after the Hull-0 guard and before the boss branch**; BOSSKILL only when lifetime `world.boss_kills == 0` before `boss.onDefeat`. Never `fight.checkDeath`. BOSSKILL+KILL may overlap first defeat. Subdue failure/decline, flee/ascent, misses stay silent.

## File Structure

- `sf/src/std_audio.zig` — `audioOpen() ?*Audio`, `audioLoadWav(path) ?*Buffer`, `audioPlay(buf, loop: bool)`, `audioStop(buf)`, `audioSetVolume(v: i32)`, `audioClose`; named errors (R15).
- `sf/src/std_dsound_pal.zig` — add typed `SetCurrentPosition`/`SetVolume` slots, static/CTRLVOLUME caps, `DSSCL_NORMAL`; preserve MinGW dsound.h slot order.
- `examples/z98/undersanded/audio.zig` — ambient start-once-loop, 4 cue buffers (HIT×2 rotating, SUBDUE/KILL/BOSSKILL cold), consume `cue_mask`, WAV paths under `assets/audio/`, apply volume after open, focus Stop.
- `examples/z98/undersanded/options.zig` — options state/menu (`volume`, `keybinds[9]`, `colorblind`), `[options]` save keys, `options.cfg` save_slot writer, temp-load/save flow.
- `examples/z98/undersanded/assets/audio/{ambient,hit,subdue,kill,bosskill}.wav` — committed 22.05 kHz mono PCM16; ambient 90 s gapless, cue lengths per §31.
- `examples/z98/undersanded/def.zig` — `CUE_*` bits, `NAV_OPTIONS=27`, `NAV_ESC_MENU=28`, `GameState.cue_mask`; ids >=25.
- `examples/z98/undersanded/nav.zig`, `loop_gfx.zig`, `input.zig`, `save_ux.zig`, `save_scan.zig`, `save_io.zig`, `render_term.zig`, `render_art.zig`, `undtool.zig`, `build.sh`.
- `examples/z98/undersanded/tests/audio_test.zig`, `options_test.zig`, `tier_m12_audio.sh`, `run_dsound_probe.sh`.

## Review Focus

- Focus-loss audio leak: `GLOBALFOCUS` keeps playing without `Stop()` — tier asserts Stop on `focus_lost` and no restart before resume.
- LOCHARDWARE caps on the 3.9 MB ambient buffer: caps assertion + probe.
- WAV reject matrix (stereo, 44.1 kHz, truncated) and cue replay `Stop→SetCurrentPosition(0)→Play`.
- Pure-path purity: no audio I/O in `fight`/`expedition`/`nav`; cue mask consumed only by the window/audio layer.
- Options bootstrap: `options.cfg` read before save load; temp save writes back; no save-format bump.
- Keybind collisions/unknown keys rejected; nine actions only.
- Colour-blind hatch delta; dotted border/numerics unchanged.

---

### Task 0: Preflight

- [ ] Record P32 in NOTES. Generate the five WAVs offline (procedural, transitory generator not committed) to `assets/audio/`; ambient 90 s gapless with 250 ms tail→head crossfade; lengths per §31; reject subdue-failure cue. Pin provenance, filenames, staging via `build.sh`. Pin the nine keybind actions/defaults, `[options]` keys, `options.cfg` save_slot, Esc menu copy, colour-blind hatch, temp-load/save flow, cue mask/ids. Baseline `TIER_M10.1`.

### Task 1: `std_audio` static buffers + WAV load

**Interfaces:** File Structure. WAV parser: RIFF/WAVE PCM16 mono 22.05 kHz only; caps `DSBCAPS_GLOBALFOCUS|DSBCAPS_STATIC|DSBCAPS_CTRLVOLUME`; never `LOCHARDWARE`; `DSSCL_NORMAL`. Type `SetCurrentPosition`/`SetVolume` in the PAL; exact slot order.
- [ ] Tests: WAV accept/reject matrix; mock-buffer second-fire of every cue asserts `Stop→SetCurrentPosition(0)→Play`; CTRLVOLUME path calls SetVolume; truncated/oversize/format mismatch rejected; static caps pinned. Probe = SLOW evidence only. Implement. PASS. Commit `feat(std): std_audio static buffers + WAV load`.

### Task 2: Ambient + cues (`audio.zig`)

**Interfaces:** `ambientStart/Stop`; `cuePlay(kind)` HIT/SUBDUE/KILL/BOSSKILL; HIT×2 rotating; cold cues replay protocol. Hooks raise `def.CUE_*` bits in the pure path exactly as the contract above. `loop_gfx` consumes/clears after `audio`. `undtool.exe` never opens dsound.
- [ ] Tests: trigger matrix (landed Strike incl. armor → HIT; miss → none; subdue success → SUBDUE; kill/overkill → KILL; first lifetime boss defeat → BOSSKILL; overlap first defeat; subdue failure/decline/flee/ascent silent); ambient single-start; cue mask cleared once; no audio calls from fight/nav. Implement. PASS. Commit `example(undersanded): ambient + 4 cues`.

### Task 3: Pause-on-focus (T2)

- [ ] Wire `focus_lost` → pause state, `audioStop(ambient)`, keep last frame, freeze logic; overlay `Paused — [C]ontinue`; `focus_gained` does **not** auto-resume; `C` resumes and restarts ambient. Test via `gfxTestFocus`: cycle/action counters frozen, ambient stopped, no restart until confirm. Commit `example(undersanded): pause-on-focus + audio Stop`.

### Task 4: Options + Esc menu

**Interfaces:** `options.zig` state `{volume 0–100, keybinds[9], colorblind}`; keys exactly `volume`, `keys`, `colorblind` in `[options]` (ASCII ints for the nine binds). Save-slot `options.cfg` is read at boot before save load and is the **only** `save_slot` location; M12 adds the writer. Start-menu Options only; `NAV_OPTIONS=27` both allow-lists, `artMode` no (cell), help page 1. Temp-load active save, edit options, write back through the normal save path; no save exists → Options greyed. Keybind validation: 9 distinct printable keys, no collisions; defaults `s/r/e/f/a/d/c/j/?`. Colour-blind ON = hatch bar fills; T8 dots/numerics unconditional. Implement **Esc menu** `NAV_ESC_MENU=28` with Journal/Map/Save/Quit, replacing dock Esc=Save; Save greyed mid-fight/pending; no Options in Esc menu.
- [ ] Tests: round-trip `[options]`; volume applied after audio open; rebind/collision/unknown reject; save_slot routes save1 via options.cfg; temp load/save preserves world/expedition and only changes options; Esc menu actions and save-block reasons; colour-blind hatch golden; no save-format bump. Implement. PASS. Commit `example(undersanded): options menu + Esc menu`.

### Task 5: `tier_m12_audio.sh`

- [ ] Tier: Tasks 1–4 tests + cue/focus/options/colour-blind + `undtool` audio-less + `undtool --dump-grid` goldens unchanged + prior tiers. Dsound probe SLOW evidence only. Nest `TIER_M10.1`. Non-vacuous. Run PASS. Commit `example(undersanded): M12 audio tier`.

**Gate:** alt-tab pauses and silences; options persist; Esc menu works; audio plays with no callback thread; no pure-path audio I/O.

### Task 6: Next-milestone amendment review (M13)

- [ ] Read `2026-11-12-undersanded-m13-t234-content-plan.md`; judge data schema sufficiency for 56 creatures / 12 zones and new text keys. Amendment or “no amendment needed” in NOTES.md.
