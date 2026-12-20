> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# UNDERSANDED M1 — notes

## F10/F11 array-copy sinks and quality remediation (seed v156, 2026-12-04)

The compiler critical-defect follow-up closed **D31** (array-copy sink family)
under F10 and finalized it under F11/Task 24b: C-adjusted parameters,
indexed/field/global rows, pointer and pointer-to-array destinations,
tagged/untagged union payloads, and the Z98-only async row source now share the
forced-byte array-copy transport. F11 additionally generalized the
field-designator and array-copy preflights, made non-array array-field sources
fail closed, hardened the scratch writers, and completed the bounded M-6/M-7
merges. **D17/D25** remain closed and generalized; **D29** (hidden array-result
name collision) and **D30** (string-literal→slice element coercion) remain open.
Operator OWC 1.9 / MSVC 6 / MinGW GCC 3.4.2 P4 / Win98 hardware evidence is
pending; Wine is supporting evidence only. The current seed is **v156** (fixed
point `9b0f17fb245692bd4a93bc8008d4ef7c`; corpus
`1306 = 1118 OK / 62 GREEN / 126 FAIL / 0 ICE / 0 CRASH`).

## F9 array-value generalization (seed v155, 2026-12-04)

The compiler critical-defect follow-up extended **D17/D25** to the remaining
array-value sources and sinks: array-field and deref returns, optional returns,
array parameters and call arguments, nested arrays, and async array stores.
F2's original local-source shapes were correct and are unchanged; F9 extends
coverage, not a rebaseline. D18/D24/D25 workarounds below remain historical.
**D29** (hidden array-result name collision) and **D30** (string-literal→slice
element coercion) remain open. Operator OWC 1.9 / MinGW GCC 3.4.2 P4 / Win98
hardware evidence is pending; Wine is supporting evidence only. At that rotation
the seed was **v155** (fixed point `edaa9547d769ef6791bb5ff612b636a6`); v156
supersedes it (see the F10/F11 section above).

## Compiler defect closeout (seed v154, 2026-12-03)

The compiler critical-defect fixes closeout closed **D17, D18, D22, D23, D24,
D25, D26, and D28** in `examples/torrent_example_defects.md`; the historical
D18/D24/D25 workaround notes below are retained as the as-found record but are
no longer required. D18 nested field-array stores, D24 runtime untyped nested
field literals, and D25 fixed-array returns now compile/run. **D29** (hidden
array-result name collision) remains open/deferred and **D30** records
string-literal→slice element coercion as a separate open defect. Operator OWC
1.9 / MinGW GCC 3.4.2 P4 / Win98 hardware evidence is pending; Wine is
supporting evidence only. At that closeout the seed was **v154** (fixed point
`0ed51f64e94ba8cfcdecca276938dc61`); v155 supersedes it (see the F9 section
above).

## Preflight

- Compiler seed: **v149** (committed seed `release/seed/zig1-seed.tgz`).
- Compiler binary: `/tmp/zig1-m1/zig1_5_clean`, md5 `73c75a65e30dfd212fdf93ae1e57a687`
  (md5 matches the v149 archived-binary fixed point).
- Baseline: `ZIG=<above> OUT=/tmp/z9edit_m1_base sh examples/z98/z9edit/tests/tier_edit.sh`
  -> `TIER_EDIT PASS` (38 passed, 0 failed; lexer md5
  `dcc81009e9a36c86e4d90e104c439871`; compile max RSS 6088 KiB).
- Std test convention: fixtures under `repro/mi_matrix/stdlib_<module>_<name>_xmod/`
  (or `stdlib_test/<name>/`) with committed `expected.txt` + `expected.rc`, run by
  `scripts/stdlib/run_fixtures.sh` / `scripts/stdlib/verify_stdlib.sh`
  (`zig1 -ffast -o`, gcc binding flag-set, `build_target.sh linux`, run 3x).

## Corrected G-table (M1 Task 1 audit)

Statuses below are the as-found audit snapshot (pre-M1 patches); M1 closed
G2/G4/G5/G10/G11/G13/G14; G12 was CLOSED-ALREADY (reuse `std_math`, M2
amendment `bbc4cd27`) — see the M2 amendment review below and the tier.

Audited against `sf/src/` on 2026-11-13. Status legend: **CLOSED-ALREADY** = real
surface already satisfies the row; **PARTIAL** = some of it exists (missing part
named); **REAL GAP** = not present; **GAME-SIDE** = deliberately built in
`examples/z98/undersanded/`, not std.

Import convention (docs/sf/QUICK_REF.md:119): only L0–L2 modules are re-exported
by `std.zig`; L3+ modules (`std_file`, `std_parse`, `std_crypto`, `std_gfx`, …)
are imported by path (`@import("std_parse.zig")`), and that is supported/proven
(e.g. `examples/z98/z9torr/main.zig:8`).

| # | Status | Evidence in `sf/src/` (exact names) | Remaining work |
| :-- | :--- | :--- | :--- |
| G1 | **CLOSED-ALREADY** | `std_file.zig`: `open`:319, `close`:324, `read`:328, `write`:332, `seek`:336, `size`:343, `flush`:349, `exists`:353, `mtime`:369, `remove`:383, `rename`:393, `readAll`:405, `writeAll`:433, `openDir`:458, `readDir`:496, `closeDir`:528. `readAll`/`writeAll` confirmed. | none |
| G2 | **PARTIAL** | `std_str.zig` has `eql`:16, `startsWith`:50, `endsWith`:59, `split`:130, `splitLines`:154, `join`:181, `trim`:204, `indexOf`:227, `lastIndexOf`:238, `eqIgnoreCase`:250, `replace`:261, `count`:298, `repeat`:308. **No `splitOnce` anywhere.** **No `parseInt` in `std_str`**; it exists in `std_parse` (G17). | add `splitOnce`; decide whether `std_str.parseInt` is needed or `std_parse.parseInt` is used directly |
| G3 | **PARTIAL** | `std_mem.zig`: `copyU8`:1, `copyU32`:8, `copyU64`:15, `zeroU8`:22, `eqlU8`:29. No generic `copy`/`set`/`eql`; no value-fill (`set`/memset-style) — only zero-fill. Struct copies/eql are covered by the typed variants. | add a value-fill if any caller needs non-zero fill; otherwise the typed surface is sufficient |
| G4 | **REAL GAP** | `std_gfx.zig` has only `gfxPollEvent`:157 (delegates to `std_gfx_pal.pollEvent`:1564, a `PeekMessageA` spin). **No `gfxWaitEvent`; no `MsgWaitForMultipleObjectsEx` binding.** | implement `gfxWaitEvent(g, timeout_ms)` in `std_gfx` + `std_gfx_pal` |
| G5 | **REAL GAP** | `Event` (`std_gfx.zig`:41) fields are `x`,`y` (lines 45–46) in **cells**. `std_gfx_pal.pollEvent` computes `raw.x = mx / st.cw`, `raw.y = my / st.ch` (`std_gfx_pal.zig`:1691–1692); the raw pixels are discarded. No `px`/`py`. | add `Event.px/py` (client pixels) sourced before the cell division |
| G6 | **REAL GAP** | No `sf/src/std_gfx_px.zig` (nor `std_audio`-style sibling). `std_gfx_pal.Surface7Vtbl` (`std_gfx_pal.zig`:429) types only `Blt`:435, `Release`:432, `GetDC`:447, `ReleaseDC`:456, `Restore`:457, `SetClipper`:458, `SetColorKey`:459; `Lock`:455, `Unlock`:462, `BltFast`:437 are still `extern "stdcall" fn() void` placeholders. Reference typed signatures exist in `std_ddraw_pal.zig` (`Blt`:257, `Lock`:277, `Unlock`:284; `BltFast` still placeholder:259). | M9: create `std_gfx_px`; type `std_gfx_pal` `Lock`/`Unlock`/`BltFast` from the `std_ddraw_pal` reference |
| G7 | **REAL GAP** | `std_gfx.zig` has no `gfxSetFixedSize` (pub surface is `gfxOpen`/`gfxOpenMemory`/`gfxTestResize`/…; grep finds none). | M9: add fixed-size window support |
| G8 | **REAL GAP** | No `gfxPresentRect`; existing present is whole-window `beginFrame`/`endFrame` (`std_gfx.zig`:220/226). | M9: add dirty-rect present |
| G9 | **REAL GAP** | No `sf/src/std_audio.zig`. `std_dsound.zig` is streaming only: `dsoundOpen`:30, `dsoundWrite`:43, `dsoundQueued`:48, `dsoundBackendKind`:53, `dsoundClose`:58. No buffer/WAV/play/stop/volume. | M12: new `std_audio` (static buffers + WAV + play/stop/volume) |
| G10 | **REAL GAP** | `std_file.zig` has no path join, no 8.3/short-name validation (only internal `cstr`:123). `std_str.join`:181 is a generic slice join, not path-aware. No `GetShortPathNameA` binding in `std_file_pal.zig`. | implement game-side `pathJoin83`/`is83Name` (M1 Task 3); reject long/non-8.3 names |
| G11 | **PARTIAL** | CRC-32 already exists in `std_crypto.zig`: `crc32Init`:963, `crc32Update`:967, `crc32Final`:1009, with `Crc32Table`:781. It is **not** in `std_bits` and there is no one-shot `crc32(data)`; `std_crypto` is imported by path. | add/choose a one-shot `crc32(data)` wrapper (std_bits or a thin wrapper over std_crypto); do not duplicate the table |
| G12 | **CLOSED-ALREADY** | `std_math.zig`: `min`:1, `max`:6, `minU`:11, `maxU`:16, `abs`:21, `clamp`:26, `clampU`:32. | none (no game-side copies needed) |
| G13 | **PARTIAL** | `std_gfx.EventKind` (`std_gfx.zig`:30) has no `focus_lost`/`focus_gained`; `std_gfx` has no `gfxTestFocus`. Raw focus *is* handled in the sibling `std_ddraw_pal.zig`: `WM_SETFOCUS`:40, `WM_KILLFOCUS`:41, `EVENT_FOCUS`:66, dispatch at 816–819; `std_ddraw.DdrawEvent` (`std_ddraw.zig`:19) exposes only `kind`/`key`/`close`. | M1 Task 4: add `EventKind.focus_lost`/`focus_gained` + `gfxTestFocus` to `std_gfx`/`std_gfx_pal` (reuse the `std_ddraw_pal` WM_SETFOCUS/KILLFOCUS pattern) |
| G14 | **GAME-SIDE** | No writability probe / fallback in `std_file`/`std_os`. `std_os` has `initArgs`:45, `argc`:50, `argv`:54, `exit`:61, `env`:66, `cwd`:240 but **no `modulePath`/exe-dir helper** (`GetModuleFileNameA` not bound). | M1 Task 5: `paths.zig` (`probeWritable`, `resolveDataDir`, `dataDirOrFallback`); add `std_os.modulePath` as needed |
| G15 | **CLOSED-ALREADY** | Link config exists: compiler-generated build targets default to `/subsystem:console,4.0` (`sf/src/c89_emit.zig`:10044, 10102); GUI is opt-in via `EXTRA_LDFLAGS=-Wl,--subsystem,windows` (`scripts/win32_cross/cross_nocrt.sh`:62; used by `examples/z98/z9edit/tests/tier_edit_gui.sh`:119). Both subsystem paths are already exercised by z9edit. | M1 Task 6: game-side `build.sh` picks GUI for `under.exe`, console for `undtool.exe` |
| G16 | **PARTIAL** | `std_file.remove`:383 and `std_file.rename`:393 exist and verify failure via `error.RemoveFailed`/`error.RenameFailed`. No rollback-safe wrapper. Note `rename` uses `MoveFileA`, which does **not** replace an existing target (`examples/z98/z9git/httpgit.zig`:1553). | M7: game-side backup/rollback-safe save wrapper (remove-then-rename dance) |
| G17 | **CLOSED-ALREADY** | `std_parse.zig`: `parseInt`:42, `parseUint`:67, `parseInt64`:82, `parseUint64`:109, `parseFloat`:124, `itoa`:165, `utoa`:191, `itoa64`:208, `utoa64`:231, `ftoa`:429. Importable by path and already used (`examples/z98/z9torr/main.zig:8` imports `std_parse.zig`, `itoa64` at :87). Not re-exported by `std.zig`, which matches the documented path-import convention. | none; do not add duplicate twins |

Other audit facts relevant to M1 tasks: `std_debug` has `setTrapHandler`:119,
`backtrace`:128, `writeCoreDump`:149, `logInt`:31 (trap handler can be wired as
specified). `std_os` lacks an exe/module path helper (Task 5 must add it).
`std_bits` has no CRC (`popcount`/`clz`/`ctz`/rot/`mask`/`extract`/`insert`/
`isPow2`/`nextPow2` only).

## Task 4 import gate amendment

`scripts/win32_cross/check_win9x_imports.sh` `USER32_ALL` adds
`MsgWaitForMultipleObjectsEx` (sorted between `MessageBoxA` and `OpenClipboard`)
and `GetForegroundWindow` (USER32 allow-list; sorted between `GetDC` and
`GetKeyState`), the latter used for real focus polling.
`gfxWaitEvent` uses `MsgWaitForMultipleObjectsEx` to block on the thread input
queue (QS_ALLINPUT) instead of spinning `PeekMessageA`; the call is `nCount=0`,
`pHandles=NULL`, so only queued input signals it. The symbol is exported by
Win98 user32.

## Task 5 import gate amendment

`scripts/win32_cross/check_win9x_imports.sh` `KERNEL32_9X` adds
`CreateDirectoryA` (sorted between `ContinueDebugEvent` and `CreateEventA`;
`KERNEL32_NT` inherits the 9x list). `paths.dataDirOrFallback` uses it to create
the writable-data fallback directory on the win32 branch (POSIX uses `mkdir`).
The symbol is exported by Win98 kernel32.

## Task 6 link configs + skeleton + trap handler (G15)

Ruling A (user-approved): Z98 has no program-level `-D` build option, so the
two presentation modes are chosen at **link time** by thin entries over one
shared implementation, not by a runtime `--headless` flag:

- `app.zig` — shared skeleton: `std_os.initArgs`, trap handler, data-dir
  resolution/probe, read `sample.txt` from the exe dir, write `probe_out.txt`
  into the writable dir (`paths.dataDirOrFallback`), draw one line, exit 0.
- `main.zig` — GUI entry: `gfxOpen(80, 30)` titled `UNDERSANDED`.
- `main_console.zig` — CUI entry: `gfxOpenMemory(80, 30)` + stdout, no window.

`build.sh` (from repo root; `ZIG`/`OUT` env overrides):

- `under.exe` — GUI, no-CRT: `cross_nocrt.sh` with `DUMP_TARGET="-osw"`,
  `EXTRA_LIBS="-luser32 -lgdi32"`, `EXTRA_LDFLAGS="-Wl,--subsystem,windows"`,
  entry `main.zig` (precedent: `z9edit/tests/tier_edit_gui.sh`).
- `undtool.exe` — CUI, no-CRT: `DUMP_TARGET="-osw"`, entry
  `main_console.zig`, console subsystem (no `--subsystem` override). The GDI32/
  USER32 import libs are still linked because the reachable `std_gfx` cell
  surface is compiled into the image even in memory mode; the *subsystem* is
  the console default.
- Both entries get an explicit `-fsafe -W` (warnings-as-errors) dump before the
  cross build; `cross_nocrt.sh` handles the actual dump + no-CRT link.
- `tests/fixtures/sample.txt` is copied beside both exes. `probe_out.txt`
  receives the fixture bytes verbatim (25 bytes:
  `UNDERSANDED M1 sample OK\n`).

Trap handler wiring (spec §33): `debug.setTrapHandler(onTrap)` is installed
after the writable dir is resolved. `onTrap` only uses pre-allocated state:
the `crash.dmp`/`crash.log` path strings are built at startup, the backtrace
`Buf` is `std_buf.initCapacity`-backed by a fixed 64 KiB arena (4 KiB capacity,
1024 frames), and the handler does no allocation or path resolution.
`crash.dmp` uses `std_debug.writeCoreDump`; `crash.log` uses
`std_debug.backtrace`; the handler then prints one line via `@stderrWrite`.
`data.z98` is not created: M1 uses `sample.txt` only (Task 6 vs M6 ruling).

Import gate: `under.exe` and `undtool.exe` both pass
`check_win9x_imports.sh <exe> 9x` with exactly GDI32/KERNEL32/USER32; no
allow-list change was needed in this task.

## Task 7 acceptance tier

`tests/tier_m1_std.sh` (POSIX sh; `ZIG`/`OUT` env, paths resolved from the
script) is split into a FAST gate and SLOW Wine/operator evidence.

FAST (the gate):

- `build.sh` builds both no-CRT Win9x exes; both `-fsafe -W` logs must exist
  and contain no `warning` text.
- `check_win9x_imports.sh <exe> 9x` on both `under.exe` and `undtool.exe`.
- Native Linux driver: `tests/paths_test.zig` via `zig1 -osl` +
  `build_target.sh linux`; it must exit 0 and print `paths_test PASS`, with the
  crc32/8.3/path-join/writability/fallback cases green. Task 7 added test-only
  `std_parse.parseInt`/`std_parse.itoa` reuse cases (`std_parse_parseInt_reuse`,
  `std_parse_itoa_reuse`) — G17 stays closed by reuse; no std twins were added.
- `scripts/stdlib/run_fixtures.sh` for `stdlib_str_splitonce_xmod` and
  `stdlib_crypto_crc32_xmod` (2 PASS / 0 FAIL).
- `z9edit/tests/tier_edit.sh` green (38 cases) with its lexer md5 line
  byte-identical 3x and unchanged from the M1 baseline
  `dcc81009e9a36c86e4d90e104c439871`.
- `git ls-files examples/z98/undersanded` must contain no `.py` tooling.

SLOW evidence (Wine; not a Win98 hardware claim):

- `undtool.exe` in a writable temp workdir exits 0 and writes `probe_out.txt`
  with exactly the `sample.txt` bytes.
- `undtool.exe` in a `chmod 0555` copy directory exits 0: the read-only exe dir
  gains no file, stdout reports `(read-only)` and
  `writable_dir=C:\WINDOWS\TEMP\UNDERSAN\`, and the fallback output is recorded
  at `<wineprefix>/drive_c/windows/temp/UNDERSAN/probe_out.txt` (bytes match
  the sample).
- `under.exe` runs under Xvfb + Wine: `xwininfo -root -tree` sees a window
  titled `UNDERSANDED`, the process exits 0, a root screenshot is recorded, and
  the windowed run also writes a matching `probe_out.txt`.

Each executed slow check prints an `EVIDENCE` line; a failure prints
`EVIDENCE-FAIL` and makes the tier exit nonzero. Missing wine/Xvfb prints
explicit `operator-hardware:` lines (never a silent skip) and is counted as an
evidence skip. The summary is `TIER_M1 PASS` / `TIER_M1 FAIL` with
pass/fail/skip counts. The std set must be synced to the compiler's `lib/`
first (`cp sf/src/std_*.zig /tmp/zig1-m1/lib/`).

## Post-gate follow-up (Task 0.3)

- Trap backtrace frame cap: `std_debug.backtraceLimited` stops after
  `max_frames`; `app.zig` calls it with `1024`, so the handler cannot grow past
  its pre-allocated 4 KiB backtrace budget. `backtrace` remains an unbounded
  wrapper (behavior unchanged) for the blueprint §3 L1 signature.
- `pathJoin83` rejects joined paths of 260+ bytes (Win98 `MAX_PATH`) as `null`,
  in addition to the existing `out.len` bound.
- Accepted evidence-only items (no code change): the Wine/Xvfb `under.exe` root
  screenshot is black (captured outside the presented DDraw surface), and
  missing Wine/Xvfb is counted as an evidence skip via the explicit
  `operator-hardware:` lines rather than a failure.

## M2 amendment review: no amendment needed

Checked the M2 plan's consumed surfaces against M1 actuals (code at
`8b65795d`) and spec §23/§24/§25 (G12 plan/spec amendment `bbc4cd27`):

- **`game.zig` purity:** M2 authors `game.zig` with no I/O; none of the M2
  game modules (`def`/`math`/`rng`/`behavior`/`fight`/`game`) need
  `std_file`/`std_io`/`std_gfx`. M1 adds no dependency that forces I/O.
- **RNG:** xorshift32 is game-owned per spec §25.5 (shifts/XOR only, no
  multiply). `sf/src/std_rand.zig` exists (PCG32 + xoshiro256**) but is
  unusable here — spec §25.5/R7 mandates game-owned xorshift32; M1 adds no
  conflicting surface.
- **Fixed point / i32 math:** `applyPct`, integer ceil, and i32-only combat
  math are self-contained in M2's `math.zig`. G12 is CLOSED-ALREADY by reuse:
  `std_math` provides `min`:1, `max`:6, `abs`:21, `clamp`:26 (plus unsigned
  variants). M2 Task 2 and spec §23 G12 were amended in `bbc4cd27` to reuse
  these — no game-side copies.
- **Flat structs/capacities:** spec §25.1–§25.3 sizes (`MAX_LOG=64`, etc.) are
  authored in M2 Task 1 (`def.zig`); M1 fixed no contradicting values and
  mandates no resize.
- **`GameState`/`LogEntry`/`FightState`:** authored in M2 Task 1
  (state/`def.zig`) from spec §25.3. **`Effect`** is authored in M2 Task 1
  (`def.zig`). No std/platform surface required.
- **std APIs M2 calls:** `std_gfx` cell tier is present — `gfxOpen`:107,
  `gfxOpenMemory`:128, `gfxWaitEvent`:197, `gfxPollEvent`:163,
  `Event.px/py`:49–50, `focus_lost`/`focus_gained`:39–40, `gfxTestKey`:236,
  `gfxTestMouse`:244, `gfxBeginFrame`:258, `gfxDrawText`:305,
  `gfxDumpGrid`:348. `std_io` has `write`:5, `printInt`:19, `readByte`:54.
  The `gfxWaitEvent` import amendment (`MsgWaitForMultipleObjectsEx`) is in
  this NOTES and the import gate.
- **Plumbing:** `under.exe` (GUI) + `undtool.exe` (CUI) no-CRT links, import
  gate, and the native Linux test-driver convention are green in M1.

Verdict: **no amendment needed** for M2.

## M2 preflight

- Compiler: `/tmp/zig1-m1/zig1_5_clean`, md5 `73c75a65e30dfd212fdf93ae1e57a687`,
  seed **v149**. Harness rule after std edits: run
  `cp sf/src/std_*.zig /tmp/zig1-m1/lib/` before the tier.
- Controller resolution: the brief's "3-creature stat rows" means all **five**
  rows its sentence lists (3 commons + 2 flex rares). No `creatures_t1.zig`
  exists yet; it is authored at Task 4. Task 0 only validates/records these
  five rows and their behaviors — no fight code is implemented here.
- Stat rows verbatim from spec §14.2:

  | # | Creature | Family | Role | Zones | Phase | HP | Res | Spd | Atk | Subdue | Sale | Respawn |
  | :-- | :--- | :--- | :--- | :--- | :--- | --: | --: | --: | --: | --: | --: | :--- |
  | 1 | Mystic Eel | Eel | common | Z1,Z2 | both | 70 | 80 | 10 | 6 | 95 | 20 | 3/9/15 |
  | 2 | Mystic Electric Eel | Eel | common | Z1,Z2 | night | 80 | 100 | 16 | 7 | 95 | 30 | 3/9/15 |
  | 4 | Steel Tuna | Tuna | common | Z1,Z2 | both | 120 | 70 | 6 | 8 | 95 | 20 | 3/9/15 |
  | 18 | Anemoniacus *(flex)* | Anemone | rare | Z2 | both | 95 | 80 | 7 | 9 | 65 | 50 | 6/18/30 |
  | 19 | Freezing Perch *(flex)* | Perch | rare | Z3 | both | 105 | 95 | 13 | 10 | 65 | 55 | 6/18/30 |

- Behaviors verbatim from spec §14.3:
  - Mystic Eel — Despair override **+8**. Tutorial creature, learnable bare.
  - Mystic Electric Eel — Thrash override **+8**. **Discharge:** one-shot 8 Hull
    when Resolve crosses below 50%.
  - Steel Tuna — **Armor:** Strike 60% unless Plate. HP<30% → Speed +4.
  - Anemoniacus — Thrash override **+10**. **Discharge:** one-shot 10 Hull when
    HP crosses below 50%.
  - Freezing Perch — Despair override **+8**. **Flees next turn if a single hit
    deals >20% max HP (21).**
- Ruling (§9.1, D10): commons auto-roll silently; rare/named use the subdue
  modal (`SUBDUE_PROMPT_BELOW = 90`).
- Baseline tiers observed from this worktree:
  - `tier_edit.sh` → `TIER_EDIT PASS`, 38 passed / 0 failed; lexer md5
    `dcc81009e9a36c86e4d90e104c439871` (3x); compile max RSS 5916 KiB.
  - `tier_m1_std.sh` → `TIER_M1 PASS`, 37 passed / 0 failed / 0 evidence skips.

## Rule op mapping (frozen for M6/M8 data authoring)

The numeric op values in `behavior.zig` are frozen. M6/M8 `[rules]` rows must
author exactly these numbers; `behavior_test.zig` pins every literal.

Condition ops (`Rule.cond_op`):

| Name | Value |
| :--- | --: |
| `HP_BELOW` | 1 |
| `RES_BELOW` | 2 |
| `ROUND_MOD` | 3 |
| `FIRST_ROUND` | 4 |
| `ALWAYS` | 5 |

Effect ops (`Rule.effect_op`, also `Effect.op` in `def.zig`):

| Name | Value |
| :--- | --: |
| `REGEN_RES` | 1 |
| `REGEN_HP` | 2 |
| `HULL_DMG` | 3 |
| `SET_ARMOR` | 4 |
| `SET_FLEE` | 5 |
| `SET_BLIND` | 6 |
| `SET_INK` | 7 |
| `ADD_SPEED` | 8 |
| `MULT_ATK` | 9 |
| `MISS_STRIKE` | 10 |

Timing (`Rule.timing`): `TIMING_ONESHOT = 0`, `TIMING_PERSISTENT = 1`.

Condition semantics (frozen):

- Round base is **1** (the first round is `round == 1`); `FIRST_ROUND_NUM = 1`.
- `HP_BELOW` holds when `now_hp < cond_a`.
- `RES_BELOW` holds when `now_res < cond_a`.
- `ROUND_MOD` holds when `round % cond_a == cond_b`; `cond_a == 0` → false
  (never divides, so no `-fsafe` trap).
- `FIRST_ROUND` holds when `round == FIRST_ROUND_NUM` (i.e. `round == 1`).
- `ALWAYS` holds unconditionally.
- Threshold one-shot crossing: fire when `prev >= cond_a && now < cond_a`
  (exactly at the threshold counts as not-yet-crossed).
- Non-threshold one-shot (`ROUND_MOD`, `FIRST_ROUND`, `ALWAYS`): `crossed` is
  the condition itself, so the row fires on the first evaluation where it
  holds; the consumed bit prevents any later fire.
- Persistent rows report their effect on every evaluation while the condition
  holds. Unknown condition/effect/timing values are a no-op.

## Percent-threshold convention (M6/M8 data authors)

"Below X%" / "above X%" is the **exact-rational** comparison, never
floor-then-strict-`<`:

- below: `v * 100 < max * pct`
- above: `v * 100 > max * pct`
- single-hit "exceeds X% max HP": `damage * 100 > max_hp * pct` (strict `>`)

Consequences for non-100-divisible maxima: max_res 115 -> 50% boundary is
57.5, so `res = 57` is still below and `res = 58` is above; max_hp 95 -> 30%
boundary is 28.5, so `hp = 28` is below and `hp = 29` is not; the strict `>`
also excludes an exact boundary: max_hp 105 -> 20% is exactly 21, so a
21-damage hit does not trigger the Flee and 22 does.
This matches the frozen rule-row integer form (e.g. Anemoniacus
`HP_BELOW cond_a = 48` for 95 max HP), so `fight.zig`'s coupling gates,
`speed_below` / `armor_below` / `atk_below`, and `discharge_th` fields must
use the same form.

## M2 gate

`tests/tier_m2_fight.sh` is the M2 FAST/native gate (no Wine/DDraw evidence in
this tier). It builds and runs `core_test`, `behavior_test`, `fight_test`, and
`ui_test` with `-fsafe -W -osl` + `build_target.sh linux`, checks the scripted
full-fight goldens, the 20-fight evidence table, the purity rule
(`game.zig`/`fight.zig`/`behavior.zig` import no `std_gfx`/`std_io`), and the
z9edit `tier_edit.sh` regression with unchanged lexer goldens.

```
ZIG=/tmp/zig1-m1/zig1_5_clean OUT=/tmp/undersanded_m2_tier \
  sh examples/z98/undersanded/tests/tier_m2_fight.sh
TIER_M2 PASS 29 passed / 0 failed
```

Native driver case counts: `core_test` 12, `behavior_test` 25, `fight_test` 41,
`ui_test` 17. `fight_test` pins the exact full log bytes (`class:msg_id:a:b;`
per entry) for four scripted fights: fight 1 (Subdue), fight 2 (Kill), fight 3
(Overkill), and fight 4 (rare modal). All use the fixed seed 98.

### 20 scripted fights (fixed seed 98, varied action streams)

The gate wording "20 manual fights played" is reproduced mechanically as these
20 deterministic scripted fights (the same runs are asserted in
`fight_test.zig`'s `scripted_20_fight_table`). Actions: `S` Strike, `R`
Restrain, `E` Equipment (no tool), `P` Equipment with Plate (tool arg 1), `F`
Flee, `A` Attempt at a modal. "(cycled)" means the stream repeats until the
fight ends; `A` is supplied at each rare modal unless "declined" is noted.
`Hull` is the player Hull left; `notable` is drawn from the same run's log.

| # | Creature | Outcome | Actions (stream) | Steps | Hull | Notable behavior |
| --: | :--- | :--- | :--- | --: | --: | :--- |
| 1 | Mystic Eel | SUBDUE | `R×8` | 8 | 58 | Common silent auto-roll; Thrash coupling (`msg 9`, +5 Resolve) fired 5×, forcing the extra Restrains; no parting hit on success. |
| 2 | Steel Tuna | KILL | `S×12` | 12 | 12 | 60% armor chipped every Strike; Despair coupling regenerated HP 5×; HP<30% Speed 6→10 still only ties the player; overshoot 3 < margin 12 → Kill, not Overkill. |
| 3 | Mystic Eel | OVERKILL | `S×4` | 4 | 82 | One Despair coupling tick; overshoot 8 ≥ margin 7; creature acted in every live round. |
| 4 | Anemoniacus | SUBDUE | `R` cycled + `A` at modal | 15 | 0 | Rare modal path: 14 Restrains then one successful Attempt; 11 Thrash coupling ticks (+10 Resolve); no failed Attempt/Last Surge; Hull drained to 0; no discharge. |
| 5 | Freezing Perch | CREATURE_FLED | `SRSR` cycled | 6 | 50 | 4 bar switches; the last Strike (24) exceeded 21, so the Perch fled next turn. |
| 6 | Mystic Electric Eel | OVERKILL | `RSRSRSRS` cycled | 8 | 36 | Discharge fired once (8 Hull) when Resolve crossed below 50%; 7 switches, 1 coupling tick; overshoot 8 ≥ margin 8. |
| 7 | Steel Tuna | SUBDUE | `R×10` | 7 | 52 | Restrain-only path; 4 Thrash coupling ticks (+5 Resolve); armor irrelevant to Resolve; silent 95% roll. |
| 8 | Mystic Electric Eel | SUBDUE | `R×12` | 13 | 1 | Speed 16 acted first each round; 9 Thrash ticks; one discharge tick; subdue at Hull 1. |
| 9 | Freezing Perch | SUBDUE | `R×12` | 10 | 10 | Rare modal path, first Attempt succeeded; 5 Thrash ticks; no discharge/surge. |
| 10 | Anemoniacus | KILL | `SRSRSR` cycled | 9 | 18 | No modal opened in this row (killed before Resolve reached 0, `modal=no declines=0`); 8 switches, 1 coupling tick; one discharge (10 Hull) on the HP<50% crossing; overshoot 2 < margin 9 → Kill, not Overkill. |
| 11 | Steel Tuna | KILL | `P` then `S×12` | 7 | 52 | Plate spent one action to negate the 60% armor; the same Strike stream killed in 7 actions instead of 12 (fight 2), with only 2 coupling ticks. Overshoot 1 < margin 12. |
| 12 | Mystic Eel | OVERKILL | `E` then `S×4` | 5 | 76 | Bare Equipment (no tool) only bought a free creature hit; 1 coupling tick; overshoot 8 ≥ margin 7. |
| 13 | Mystic Eel | PLAYER_FLED | `F` | 1 | 100 | Player flee ends the fight immediately, no creature action. |
| 14 | Freezing Perch | CREATURE_FLED | `S×10` | 3 | 80 | Second Strike (24) exceeded 21, so the Perch fled next turn. |
| 15 | Anemoniacus | OVERKILL | `S×10` | 5 | 54 | One discharge tick (10 Hull) on HP<50%; 1 coupling tick; overshoot 10 ≥ margin 9. |
| 16 | Mystic Electric Eel | KILL | `S×12` | 4 | 72 | Speed 16 hit first each round; 1 coupling tick; overshoot 1 < margin 8; Resolve untouched so no discharge. |
| 17 | Steel Tuna | SUBDUE | `RRSRRSRRSRRS` cycled | 11 | 20 | 6 bar switches, 7 coupling ticks; Thrash pulled Resolve back up (`msg 9`, +5) before the silent subdue. |
| 18 | Mystic Eel | SUBDUE | `RRSRRS` cycled | 10 | 46 | 6 bar switches, 2 coupling ticks; mixed stream still closes both gates for a 95% subdue. |
| 19 | Freezing Perch | CREATURE_FLED | `RRSSRRSS` cycled | 5 | 60 | 1 bar switch; second Strike (25) exceeded 21, so the Perch fled next turn. |
| 20 | Anemoniacus | OVERKILL | `RRRRS` cycled, modal declined | 26 | 0 | Rare modal genuinely opened at Resolve 0 and was declined (`modal=yes declines=1`, no RNG); after declining the gate never re-opens; 9 switches, 6 coupling ticks, one discharge; overshoot 9 ≥ margin 9. |

Playable-path evidence (already captured in the Task 4 report from the real
console path under Wine): `undtool.exe` transcripts completed SUBDUE in 8
actions (fight 1), KILL in 12 (fight 2), OVERKILL in 4 (fight 3), and the rare
modal SUBDUE in 15 (fight 4). Those interactive transcripts are the playable
path; the table above is the deterministic, machine-checked equivalent.

### §41 three questions

1. **Does the creature's behavior make me switch which bar I push, mid-fight?**
   **Yes.** The coupling gates invert the bars: Strike pushes HP toward the red
   zone and opens Despair (HP<30%, Res>50%), which regenerates HP, so you switch
   to Restrain to drag Resolve below 50% and close it (fight 2: an all-Strike
   run got 5 Despair HP ticks; fight 14 all-Strike and fight 19 mixed
   `RRSSRRSS`: 2 each). Restrain pushes
   Resolve down and opens Thrash (Res<50%, HP>50%), which regenerates Resolve,
   so you switch back to Strike (fight 1: 5 Thrash ticks in an all-Restrain
   run; fight 4: 11 ticks; fights 7/8/9: 4/9/5 ticks). The discharge rows add a
   second forced switch: repeating one bar through a threshold crossing costs
   8–10 Hull (fights 6, 8, 10, 15, 20).
2. **Does the equipment slot change how I fight, or is it just a damage bonus?**
   **Yes — it changes how I fight.** A Plate action spent a turn to negate
   Steel Tuna's 60% armor, after which the same Strike stream killed in 7
   actions instead of 12 (fight 11 vs fight 2): the slot changes the action
   plan (commit a tempo turn, then full Strikes), not just a passive number.
   Conversely a bare Equipment action with no tool is only a wasted tempo turn
   (fight 12: the creature got a free hit), so the slot is a real
   action-economy decision.
3. **Does Speed feel like a trade-off, or a dominant stat?**
   **Yes — a trade-off, not dominant.** Speed only decides who acts first, and
   ties go to the player: Steel Tuna's HP<30% +4 Speed (6→10) only ties the
   player, so it never steals the first action (fight 2). Fast creatures
   (Mystic Electric Eel 16, Freezing Perch 13) hit before your action and tax
   Hull — MEE subdue ended at Hull 1 (fight 8), and the mixed Perch/MEE runs
   lost Hull before the finisher (fights 5, 6, 16) — while slow Mystic Eel and
   Steel Tuna let you finish cleanly (fights 1, 3, 7). No single Speed value
   dominates: slow creatures still have coupling/armor that forces switches.

All three answers are **yes**; the M2 fight is cleared for M3 without a
stop-present.

## M2 known issues / provisional

- **Post-gate hardening:** `defAt` panics on invalid index, `rngRange` panics on `hi < lo`, the 20-fight table pins `declines`, and Wine `undtool.exe` runs get `</dev/null`.
- **Plate/Brine-Net model is PROVISIONAL.** Spec §10 marks both as Rigged
  (passive, no charge), while M2 honours them only when `tool_active != 0`
  (activated). §41 Q2's answer must be re-validated at M5 with rigged
  semantics.

## M2 → M3 amendment review

Read `2026-11-12-undersanded-m03-sim-replay-plan.md` against the committed M2
surface. Verdict: **no amendment needed**. Every M3-consumed surface is public
and headless, and the M2 gate already drives all five creatures through
`game.startFight`/`game.gameStep`.

- **Full action stream incl. A/D.** `def.Action{kind,arg}` with
  `ACT_STRIKE`…`ACT_DECLINE` (`ACT_ATTEMPT=5`, `ACT_DECLINE=6`,
  `def.zig:105–112`); `game.gameStep` dispatches all six (`game.zig:68–76`), and
  `fight.step` resolves A/D in the rare modal (`fight.zig:511–537`).
  `input.mapKey` already sends A → Attempt and F/Esc → Decline
  (`input.zig:32–37`), so the replay recorder consumes the same Action stream.
- **Deterministic RNG state visibility.** `FightState.rng_state: u32` is public
  (`def.zig:59`); per-fight seeding is `exp.seed + fight_index*77` plus three
  warm-up draws (`fight.zig:155–158`, `rng.zig:32–38`). Decline consumes no
  draws (`fight.zig:526–537`; test `decline_no_rng_gate_refire`).
- **Headless driving.** Pure
  `startFight(s: *GameState, def_index: i32)` and
  `gameStep(s: *GameState, a: Action)` (`game.zig:53`, `:68`); no I/O in
  `game`/`fight` (tier purity check).
- **Log for replay goldens.** Stable `LogEntry{class,msg_id,a,b}` (`def.zig:84`)
  in `GameState.log[64]` + `log_n` (`def.zig:96–97`), drop-oldest
  (`fight.zig:80–91`). M2 already pins exact `class:msg_id:a:b;` bytes
  (`scripted_golden_{subdue,kill,overkill,rare_modal}_bytes`).
- **Five-creature roster.** `creatures.DEFS[5]` + `defAt(0..4)`
  (`creatures_t1.zig:193–210`): Mystic Eel, Mystic Electric Eel, Steel Tuna,
  Anemoniacus (rare), Freezing Perch (rare); `role`/`ROLE_RARE`
  (`creatures_t1.zig:13`) and `F_SHELL` (`def.zig:135`) are public for the
  §25.9 policy. Caveat: no M2 creature sets `F_SHELL` (all `flags=0`), so the
  §25.9 Kill/Shell path cannot be exercised by the five-creature gate — M3
  needs a synthetic shell fixture.
- **Evidence:** `TIER_M2 PASS 29 passed / 0 failed`; `fight_test` prints 20
  headless `FIGHT` rows covering all five creatures, modal Attempt (e.g. fight
  4) and a real modal Decline (fight 20).
- **M3 implementation notes (not M2 amendments).** `game.startFight` hardcodes
  the M2 stream at seed 98 / fight 0 (`game.zig:11–13`); M3's
  `runSim(seed0)` can vary seeds through public state
  (`rng.rngSeed(&s.fight.rng_state, seed0 + i*77)`, or pre-fill `s.exp` and
  call public `fight.startFightDef`). M2 has no `OUT_ASCENT` (Hull-0
  termination is M4), so M3 must report Emergency Ascent rate as the fights
  where `FightState.hull` reaches 0 — the plan's Review Focus already requires
  pinning that metric definition.
- **Average actions must count steps, not `FightState.actions`.** That field
  increments only for Strike/Restrain/Equip (`fight.zig:445–460`); Attempt,
  Decline and Flee do not count. M3's "avg player actions" must count
  `gameStep` calls/steps or rare-modal fights are undercounted.
- **M3 lever 2 is wired.** `LAST_SURGE_RESTORE_PCT` (`fight.zig:37`) drives
  `lastSurge` through `math.ceilPct(max_res, LAST_SURGE_RESTORE_PCT)`
  (`fight.zig:350`); the previous 30% default was bit-identical to the old
  `ceilPct30`, and the M3 lever sets it to 25.
- **Replay headers (`tool=`, `zone=`, `phase=`).** M2 exposes `FightState.tool`
  and the tool constants; M3 can set/record these through public state. Sonar
  itself is later content, not an M3 surface requirement.
- **`--creature <id>` mapping.** Strings (e.g. `perch`) map to def indices in
  M3 tooling; defs carry numeric `id` only. Roadmap note (not verified from M2
  code): display names exist in `render_term.creatureName`; content naming is
  later-milestone work.

## M3 preflight

- Compiler: `/tmp/zig1-m1/zig1_5_clean`, md5
  `73c75a65e30dfd212fdf93ae1e57a687` (seed v149, unchanged from M1/M2).
  Harness rule after std edits still applies: sync the std set to the
  compiler's `lib/` first (`cp sf/src/std_*.zig /tmp/zig1-m1/lib/`).
- M2 tier baseline from this worktree (the hand-played §41 log the sim must
  corroborate; see "§41 three questions" above):

  ```
  ZIG=/tmp/zig1-m1/zig1_5_clean OUT=/tmp/m3_t0/m2_baseline \
    sh examples/z98/undersanded/tests/tier_m2_fight.sh
  TIER_M2 PASS 29 passed / 0 failed
  ```

  Native driver case counts observed: `core_test` 12, `behavior_test` 25,
  `fight_test` 39, `ui_test` 17; `fight_test` prints 20 `FIGHT` rows. z9edit
  `tier_edit.sh` green (38 passed / 0 failed) with lexer md5
  `dcc81009e9a36c86e4d90e104c439871` byte-identical 3x; compile max RSS
  5888 KiB.
- M3 gate premises (pinned; Task 2's report header must print
  `actions=gameStep_steps ascent=hull0 bars=fights_with_switch`):
  - **Loadout:** all gate metrics at **Hull 150** (two T1 Hull upgrades; real boat state is M4). Rare-fight actions reported per-mille (`rare_actions_pm`).
  - **Actions:** player actions = `gameStep` calls/steps (NOT
    `FightState.actions`, which excludes Attempt/Decline/Flee).
  - **Ascent:** Emergency Ascent = `FightState.hull` reached 0; M2 clamps at 0
    and does not terminate, so the sim stops that fight and counts it. Real
    Hull-0 termination is M4.
  - **Bar-switch:** fights with `FightState.switches > 0` over total fights.
  - **Prompt:** a modal-required gate, i.e. `gateOpen` true with
    `subdue_chance < SUBDUE_PROMPT_BELOW` (commons 95 -> 0, so commons never
    prompt).
  - **Freezing Perch flee is reachable:** fights may end `CREATURE_FLED`; the
    sim must count that outcome rather than treating it as an error.
  - **Shell policy fixture:** no M2 def sets `F_SHELL`, so the §25.9 Kill/Shell
    path uses a synthetic `F_SHELL` test fixture in `sim_test`/`ruletest`
    (never added to `DEFS[5]`).
  - **Replay `creature` token table** (spec §28 Player Interaction): `eel` = Mystic Eel,
    `electric_eel` = Mystic Electric Eel, `steel_tuna` = Steel Tuna,
    `anemoniacus` = Anemoniacus, `freezing_perch` = Freezing Perch
    (`eel|electric_eel|steel_tuna|anemoniacus|freezing_perch`).

## M3 gate (final)

`tests/tier_m3_sim.sh` is the M3 FAST/native gate. Run at the gate loadout
(`--sim 200 --seed 98 --hull 150`) it reports **65 passed / 0 failed / 1
evidence skip**: `TIER_M3 PASS 65 passed / 0 failed` (the skip is the SLOW
Wine `undtool.exe` evidence section: no built exe / wine in the native-only
worktree; it is non-gating by design).

- **W1 deferred-fix re-pin:** decline logs the plain copy
  (`MSG_DECLINE_PLAIN`, "The creature recovers its footing.") unless Thrash is
  live (`MSG_DECLINE` keeps the recovering-will wording; Despair-active declines
  also use the plain copy); the `--dump-grid` golden was re-pinned for the
  pinned `DUMP_SEED=98`; rare actions report per-mille (`rare_actions_pm`). No
  assertion was weakened.
- **W1 decline copy:** `MSG_DECLINE` ("will begins to recover") is logged only
  when Thrash is live; otherwise `MSG_DECLINE_PLAIN` (spec §9.3).

| Creature | token | rare_actions_pm | ascent % | switches % | prompts |
| :--- | :--- | ---: | ---: | ---: | ---: |
| Mystic Eel | `eel` | 0 | 0.0 | 100 | 0 |
| Mystic Electric Eel | `electric_eel` | 0 | 0.0 | 100 | 0 |
| Steel Tuna | `steel_tuna` | 0 | 0.0 | 100 | 0 |
| Anemoniacus | `anemoniacus` | 11525 | 4.0 | 100 | 292 |
| Freezing Perch | `freezing_perch` | 5385 | 1.5 | 25 | 73 |

- Rare pm gate `rare_actions_pm ≤ 12000` applies to the two rares: PASS
  (Anemoniacus 11525pm, Freezing Perch 5385pm); commons print 0 and are not
  gate subjects.
- Ascent rate `≤15%` at Hull 150 (`ascent_pm ≤ 150`): PASS (Anemoniacus 40pm,
  Freezing Perch 15pm; commons 0pm).
- Bar-switch `>0`: PASS (100% on eel/electric_eel/steel_tuna/anemoniacus, 25%
  on freezing_perch). Commons prompts `=0`: PASS. Exact report header
  `defs actions=steps ascent=hull0 bars=switches prompt=modal`: PASS.
  Fixed-seed determinism (identical output run twice): PASS.
- `--test-rules` exit 0 with `rules_ok=100`: PASS. `--replay <fixture>` exact
  pinned line: PASS (`replay_eel_98.rep`). `--dump-grid --screen fight`
  byte-identical to `dump_grid_fight.golden`: PASS. Replay v2 writer artifact
  byte-identical to `replay_eel_98.rep`: PASS.
- Unit drivers: `replay_test` 4/4, `sim_test` 8/8, `ruletest_test`
  (`rules_ok=100`), `safety_test` 5/5 (incl. decline-no-RNG,
  commons-never-prompt, surge caps), `replay_cli_test` 3/3.
- Prior gates: `tier_m1_std.sh` `TIER_M1 PASS` (37 passed / 0 failed / 0
  evidence skips); `tier_m2_fight.sh` `TIER_M2 PASS 29 passed / 0 failed`
  (core 12, behavior 25, fight 41, ui 17); z9edit `tier_edit.sh` 38/0 with
  lexer md5 `dcc81009e9a36c86e4d90e104c439871` byte-identical 3x.

### Lever trace + content rebalance (user-authorized)


- **Lever 1:** both flex rares' `subdue_chance` 60→65 (Anemoniacus and
  Freezing Perch). **Lever 2:** `LAST_SURGE_RESTORE_PCT` 30→25
  (`res = (max_res*25 + 99)/100`, integer ceil).
- **Rebalance:** Anemoniacus Resolve 115→80 in `creatures_t1.zig` (HP 95,
  Thrash +10, Discharge 10 Hull unchanged). Required for the
  ≤12 rare-actions gate and is recorded as spec
  §38 P21 under the user's “go 1, yes lets rebalance” authorization. No other
  creature or coupling constant was changed; the ascent-gate loadout is Hull 150.
- **Ascent gate loadout:** measured at **Hull 150** (two T1 Hull upgrades).
  Seed 98: Anemoniacus 4.0%, Freezing Perch 1.5%. Cross-seed worst:
  Anemoniacus **8.5% (85 pm, seed 4)**, Freezing Perch **5.0% (50 pm, seed
  59)**. Recorded, not tuned.

### M3 -> M4 amendment review (Task 6)

Read `2026-11-12-undersanded-m04-expedition-loop-plan.md` against the
shipped M3 sim surfaces. Verdict: **no amendment needed** — the M3 report is
per-creature fight metrics with no World/availability/rare-pipeline input, so
M4's World and encounter work is validated by M4's own `world_test`/
`encounter_test` (M4 plan Tasks 1–2) without a per-zone report shape.

- **Hull-0 is not an outcome.** `fight.zig` clamps `hull` at 0
  (`fight.zig:314-315`, `:500-502`) and `def.OUT_*` has no ascent value
  (`def.zig:114-119`); `sim.zig:135-138` stops the loop at `hull == 0` and
  counts `ascents` (`sim.zig:147-148`). M4 owns termination, the +1 phase and
  dropping current-fight loot (spec §6); do not expect the fight resolver to
  end the fight at Hull 0.
- **Seed convention.** `fight.startFightDef` seeds each fight from
  `exp.seed + fight_index*77` with three warm-up draws (`rng.zig:33-40`;
  spec:1173,1186). M4 `depart` must draw `exp.seed` from `world.rng_state`
  (M4 plan:56; spec:1186) and set `exp.fight_index` per fight; the sim bypasses
  Depart and sets `exp.seed = seed0`, `exp.fight_index = i` directly
  (`sim.zig:117-118`).
- **`--hull` is sim-only.** `undtool` defaults Hull to 100 and overrides it per
  sim fight (`undtool.zig:248`, `:310-323`; `sim.zig:120-121`); the gate uses
  150 (spec:1249). M4's real Hull is persistent fight/boat state (spec §6,
  spec:1249), not the tool flag.
- **Dense `DEFS` index vs `id`.** `creatures.DEFS` is a 5-element array indexed
  0..4 (`creatures_t1.zig:193-199`; `undtool.zig:28-34`), while
  `CreatureDef.id` is 1/2/4/18/19 (`creatures_t1.zig:81,101,126,149,174`).
  `World.ready` is `zone*MAX_CREATURES + def_index` (spec:1229); M4 must pin
  `def_index` to the dense array index (converting ids in tables), not index
  `ready[]` by `id`.
- **Zone/phase masks are not populated.** All five shipped rows leave
  `zone_mask` and `phase_mask` at 0 (`creatures_t1.zig:24-25`; constructors
  never write them). M4's `tables_t1.zig` must carry the per-zone/per-phase
  pools itself (M4 plan:26,51), or M4 must fill the masks; availability cannot
  be derived from the current `DEFS` as shipped.
- **Only five creature rows exist.** `DEFS` has Mystic Eel, Mystic Electric
  Eel, Steel Tuna, Anemoniacus, Freezing Perch (`creatures_t1.zig:193-199`),
  but spec §13 Z1–Z3 names additional creatures (Rust Tuna, Kelp Crab, Spark
  Anemone, …; spec:536-578) with no defs yet. M4 implements the Z1–Z3 tables
  itself (M4 plan:51 stubs Z4–Z8/D); the real gap is that those Z1–Z3 tables
  name creatures whose `CreatureDef` rows do not exist until M8.
- **M3 report shape is independent.** `SimReport` aggregates one `CreatureDef`
  (`sim.zig:35-48`, `:102-162`), the §25.9 policy reads fight state plus
  `cdef.flags`/`cdef.subdue_chance` (`sim.zig:81-97`, `:131`) but no World
  input; the header/`sim creature=` line are tooling output
  (`undtool.zig:67-90`, `:400-401`). Availability, rare-chance arithmetic,
  renormalization and empty-pool Rest belong to M4 unit tests; per-zone sim
  runs would only re-partition the same fight metrics.
- **R8 note.** The sim is safe with `var s: GameState = undefined` because
  `fight.startFightDef` reads only the seed fields of `exp` and never touches
  `world` (`sim.zig:115-119`; `fight.zig:115-158`); M4's World/expedition path
  must explicitly initialize `GameState.world` (R8, spec §24).

## M4 preflight

M3 gate confirmed green from this worktree before M4 work starts:

```
ZIG=/tmp/zig1-m1/zig1_5_clean OUT=/tmp/m4_t0/m3_gate \
  sh examples/z98/undersanded/tests/tier_m3_sim.sh
TIER_M3 PASS 65 passed / 0 failed / 1 evidence skips
```

The single skip is the SLOW Wine `undtool.exe` evidence section (no built exe /
wine in the native-only worktree); non-gating by design.

- **13 missing non-boss T1 defs are authored at M4 (DEFS 5→18):** Rust Tuna,
  Kelp Crab, Brine Jelly, Chitin Barnacle, Spark Anemone, Mileel, Tunisteel,
  Coral Crab, Abyssal Lantern-Jelly, Neon Ghost-Ray, Glass Squid, Brine Angler,
  Ironclad Wrasse. The boss row stays M11; M4 authors no boss def.
- **Boat tiers:** `boat[5]` stores tier counts 0–3 (0 = base). Derived tables:
  Hull 100/125/150/200, Speed 10/12/15/19, Cargo 0/1/2/3, Oxygen 3/4/5/6,
  Precision margin 10/15/20/25. Max fights = 3 + `boat[OXYGEN]`.
- **`World.hull` added** (base 100, persists across the expedition;
  `FightState.hull` is the per-fight copy). Dock Rest +40 clamps to the Hull
  table max.
- **Return leg = travel phases only** (no arrival action); outbound = 1 Depart
  phase + travel.
- **Grudge application = M5.** M4 sets/clears `family_overkill_mask` on
  overkill and applies wariness at fight start (+15 res/max_res, clear bit) via
  `consumeWariness`; release sets the wary bit.
- **Renewal semantics (spec §5/§14.2):** `ready = cycle + respawn[outcome]`
  used **verbatim** for subdue/kill/overkill — no multiplying. Creature-flee
  uses the subdue-length value; boss 20/40 is handled at M11.
- **Dormant M4 fields:** `F_PHASING`/`F_INK`/`F_DECOY`/`blind_chance` will be
  set at M4 but stay inert until M8 wires the fight logic. `--dump-grid
  --screen dock|map|node` is extended at M4.

### M4 resume amendments (2026-11-18)

- **Compiler seed v151** (`a2fc8105…`, `/tmp/seed151_build/zig1_5_clean`) is the
  compiler for the remaining M4 tasks; the v149 pin above is historical. Re-run
  the M4 drivers with v151 before dispatching.
- **Dock Rest is Task 4d** (spec §5): `restAtDock(g)` — +40 Hull clamped to
  `hullMax`, exactly 1 phase, no condition, no RNG. The earlier `restAtNode`
  path (+30) stays node-only; `expeditionStep` already returns early at dock.
- **Console nav is Task 4c:** pure `nav.zig` (`navStep` + `navRun`), nav-local
  screen ids, keys per the plan (dock `R/U/C/B/T/D/Q`; map `1–9`/`Esc`; node
  `H/R/S`; when a Subdue settlement is pending the node hint becomes
  `[R]elease  [S]ell`). `undtool --play` (gfx-free) and `undtool --fight` (M2
  chooser) are the two entry points; `app.runConsoleFight` runs nav.
  Enablers: `NO_FIGHT` moves to `def.zig`, `game.newGame`, `input.readKey` pub.
  `renderMap` gains a key-hint line (map golden regenerated); `renderNode`
  gains the conditional settlement line.
- **`MSG_SECURED` (Task 4b)** gets the static row text `"Secured."`; parts
  detail stays in `securedLine`.
- **D18 discipline:** no indexed writes through a nested struct field
  (`g.exp.hold[i]`, `g.world.ready[i]`, `g.world.boat[i]`) in nav/tests; use a
  `*Expedition`/`*World` pointer or a whole-struct literal.
- **Historical snapshot:** `examples/torrent_example_defects.md` at the time
  ended at D18; `zig1_start` then had D16–D23 (D22 OWC bare fn-ptr, D23 MinGW
  3.4.2 import casts), next free slot D24. D18 was the only one that touched
  game code. All of D17/D18/D22/D23/D24/D25/D26/D28 are now closed at the v154
  closeout (see the top section); only D16/D19/D20/D21/D29/D30 remain open.

### M5 amendment review (M4 Task 6)

Resolved at M5 kickoff (spec §38 **P22**): the M5 plan now owns `nav.zig`/`render_term.zig` dock dispatch, `World.materials`/`tools_owned`/`tool_selected`, persistent `Expedition.hold`, per-expedition tool state, the deep-refine 0-yield rule, the M8 split for blind/decoy/ink/phasing tool effects, and the real-E0 economy walk. M7's persisted-field list adds `materials` + the dock parts hold.

Verdict: **amendment required** — M5's dock UI/dispatch, refined-material
inventory, persistent craft parts, cosmetic-unlock gating, tool ownership, and
per-expedition tool charge are not covered by M4 or by the M5 plan's file list.

- **Dock action dispatch/messages are unowned.** M4 `dockStep` handles only
  `q/d/t`; `r/u/c/b` are deliberate no-ops (`nav.zig:63-69`) and `renderDock`
  prints `Refine, Upgrade, Craft, Buy: not yet (M5).` (`render_term.zig:422`).
  M5's Refine(material) / Upgrade(axis) / Craft(tool) / Buy(cosmetic) need key
  dispatch, selection sub-prompts, and result/refusal messages. Amend
  `2026-11-12-undersanded-m05-dock-economy-plan.md` File Structure and Task 2
  to add `nav.zig` + `render_term.zig` (with nav/screens test and golden
  updates); no M4 code change is needed because the stubs are intentional.
- **No persistent refined-material inventory.** M4 stores only loot parts in
  `Expedition.hold`, which is kept on return but zeroed at the next `depart`
  (`expedition.zig:299-305`), so M5 Refine output would vanish before the next
  dock use. Amend `examples/z98/undersanded/def.zig` §25.7 `World` with
  `materials: [MAX_MATERIALS]i32`, reset it in `game.zeroWorld`
  (`game.zig:16-53`), and consume it from M5 `economy.zig`/`dock.zig`. Add the
  field to the §25.7 layout row and the M5 plan File Structure/Task 2.
- **No persistent parts for Craft.** M5 Craft consumes parts (e.g. Sonar Ping
  = Glass Pane ×2 + Gland Sac ×1), but T1 tables never supply both in one
  expedition and `depart` zeroes `Expedition.hold` (`expedition.zig:299-305`).
  Amend the M5 plan File Structure/Task 2 to **stop zeroing `hold` at
  `depart`** (kept on return already, `expedition.zig:170-178`): the hold is
  already the §7 parts store, so this is simpler than a second inventory and
  needs no new World field. Adjust the M4 loop tests/goldens that assume a
  fresh hold.
- **Cosmetic gating reuses `World.cosmetics_unlocked`.** `World` already has
  `cosmetics_owned` / `cosmetics_unlocked: u32` (`def.zig:80`, persisted by
  M7); no new field is needed. Amend the M5 plan Task 2 to set the relevant
  `cosmetics_unlocked` bits on first arrival at Z1/Z2/Z3 (and boss-kill
  milestones) in the M5-owned depart/kill path, and consume that mask in Buy
  gating.
- **No persistent tool-ownership field.** M5 Task 2/3 craft owned-forever tools
  and equip one at depart, but `def.World` has no `tools_owned` (only
  `cosmetics_owned` / `cosmetics_unlocked`; `def.zig:80`) and nothing else
  persists ownership. Amend `examples/z98/undersanded/def.zig` §25.7 `World`
  with `tools_owned: u32` (7 tools fit `MAX_TOOLS=8`) and reset it in
  `game.zeroWorld` (`game.zig:16-53`); consume it from M5 `dock.zig`/
  `tools.zig`. Add the matching §25.7 layout row.
- **FightState tool/charge is fight-local, not per-expedition.**
  `startFightDef` zeroes `tool`, `tool_charge`, `tool_broken`, and
  `tool_active` on every fight (`fight.zig:136-139`), while M5 needs
  equip-at-depart, 1 activated charge per expedition, and broken clearing only
  at the next Depart. Amend the M5 plan File Structure (add `expedition.zig`)
  and Task 2/3 plus `def.Expedition` (or a documented World equivalent) to
  persist `tool`, `tool_charge`, and `tool_broken` across fights, initialized/
  cleared by the M5-owned `expedition.depart` hook (`expedition.zig:293-318`)
  and copied into `FightState` after `startFightDef` (as `hunt` already does
  for Hull/cond). `game.newGame` must clear them, and `game.startFight` also
  builds an `Expedition` literal (`game.zig:71-84`) so it must initialise any
  new fields too. M5 must own the `expedition.zig` depart hook rather than
  relying on the per-fight reset.
- **Save/load downstream.** `World.materials` (and the persistent parts store
  chosen above) must be on the M7 persisted-field list or refined materials
  vanish on save/load. Amend
  `2026-11-12-undersanded-m07-save-system-plan.md` Global Constraints and its
  Task 3 save-list bullets; M7 already lists expedition state + hold
  (`2026-11-12-undersanded-m07-save-system-plan.md:19,43`), so keep that hold
  entry if the hold is the chosen parts store.

- **Speed and Precision boat tables are dead.** The tier tables exist
  (`world.speedMax`, `world.precisionMargin`), but `fight.startFightDef`
  hardcodes `BASE_SPEED = 10` and `DEFAULT_MARGIN_PCT` (`fight.zig:125-126`)
  and `hunt` copies only Hull/cond into the fight (`expedition.zig`).
  M5 must copy `world.speedMax(&g.world)` and
  `world.precisionMargin(&g.world)` into `FightState.player_speed` /
  `margin_pct` at fight start; this is M5-owned, not an M4 change.
- **Five M2-era defs have blank §14.4 drop tables.** Mystic Eel, Mystic
  Electric Eel, Steel Tuna, Anemoniacus, and Freezing Perch have no authored
  drops; M8 Task 2 authors all drops when the content moves to `data.z98`.
  Until then a kill/subdue of those creatures legitimately shows
  `Secured: nothing` in M4 play. The loop golden's fight 2 is Anemoniacus,
  hence its empty kill line.

Checked, no amendment needed: `World` already carries `money`, `expertise[10]`,
`boat[5]` tier counts, `hull`, `cosmetics_owned`, and `cosmetics_unlocked`
(`def.zig:77-80`); part/keystone ids 1–9 exist (`creatures_t1.zig:39-47`); the
derived boat tables are in `world.zig:24-28,117-139`. `NO_FIGHT` lives in
`def.zig:116` and `newGame`/`zeroWorld` is the clean reset path
(`game.zig:16-69`). Dock Rest is already split correctly: public `restAtDock`
is +40 Hull, one phase, no RNG/condition (`expedition.zig:89-96`) vs node Rest
(+30, condition roll, `expedition.zig:349-363`).

### M5 preflight (2026-11-18)

**Spec §38 P22 rulings (binding):**
- Deep refine is legal at **0 yield** and still grants +1 expertise; never
  clamp and never refuse for a 0 yield. Deep loses 1 per part below E5.
- Tool scope split: M5 wires only post-M4 behaviors (Plate armor negation,
  Brine Net shell/restrain bypass, Coral Shield discharge negation, Pressure
  Hook flee prevention, Electric Gland stun). Blind/decoy/ink/phasing and
  Lure/Sonar reveals move to **M8**; M5 only stores/passes their flags.
- Sonar lookahead peeks on a **copied flat `FightState`**, discards it, and
  never mutates `GameState`, log, or world; M8 extends it with ink/decoy.
- `Expedition.hold` is the persistent dock parts store: `depart` must not
  zero it. Craft/keystones consume the hold; Refine consumes all of one type.
- Persistence: `World.materials`, `World.tools_owned`, `World.tool_selected`;
  `Expedition.tool/tool_charge/tool_broken` (tool selection is free at
  Depart; broken tools clear at the next Depart).
- Refusals (insufficient parts/materials/coins, failed E2/E4 gate) cost **no
  phase and no RNG**; every successful dock action costs exactly 1 phase.
- The M5 economy walk starts at **0 materials / E0** and asserts materials
  **spent** = 111 + Steel Fins ×2; full-run pacing stays M15.
- Rare-batch refine warning: Glow Polyp → Luminescence and Glass Pane → Glass
  need a second confirming press stating part count and yield (including
  `0 materials` below E5); commons refine on one press; keystones never refine.

**M5 files:** `economy.zig`, `dock.zig`, `tools.zig`; modify `def.zig`,
`game.zig`, `expedition.zig`, `fight.zig`, `nav.zig`, `render_term.zig`,
`tables_t1.zig`; tests `economy_test.zig`, `dock_test.zig`, `tools_test.zig`,
`tier_m5_dock.sh`, `fixtures/economy_full.md`; dock/sub-menu goldens.
Task 0 adds only `ToolRow`/`UpgradeRow`/`CosmeticRow` (+ local `CostSlot`) to
`tables_t1.zig`; `MaterialAmt` belongs to Task 1's `economy.zig`.

**§17 arithmetic (verified against the rows):**
- Hull: Chitin 3 + 6 + 10 = 19; Plate 2 + 4 = 6.
- Precision: Gland 2 + 4 + 8 = 14; Luminescence 1 + 2 + 2 = 5.
- Cargo: Brine 3 + 6 + 10 = 19; Coral 1 + 2 + 4 = 7.
- Oxygen: Coral 3 + 6 + 10 = 19; Brine 1 + 2 + 4 = 7.
- Speed: Glass 2 + 2 + 4 = 8; Gland 1 + 2 + 4 = 7; Steel Fins ×2.
- Totals: Chitin 19, Plate 6, Gland 21, Lum 5, Brine 26, Coral 26, Glass 8
  = **111** + Steel Fins ×2.
- Parts at E3 (deep yields 2, commons 3): Shell 19/3↑=7, Plate 6/3=2,
  Gland 21/3=7, Glow Polyp 5/2↑=3, Brine 26/3↑=9, Coral 26/3↑=9,
  Glass Pane 8/2=4 → **41 parts** + Steel Fins ×2.
- Cosmetics: 12 items summing 2,100 coins (150/175/200 ×4 categories).

**M4 baseline:** compiler `/tmp/seed151_build/zig1_5_clean` (md5
`a2fc81055dc1cb7a67099fe3934d22ee`); `ZIG=… OUT=/tmp/m5_t0 sh
tests/tier_m4_loop.sh` → `TIER_M4 PASS 47 passed / 0 failed` (1 Wine
evidence skip).

**Deliberate M4 edit (Task 2):** `depart` stops zeroing `hold`/`hold_n` so the
dock keeps its parts store. No current M4 test depends on a fresh hold; the
M4 tier above is the baseline to re-verify after that change.

### M5 Task 5 — real-E0 economy walk + dock tier

- **Walk driver:** `tests/economy_walk_test.zig` is the P22.7 walk. It starts
  from `game.newGame` (0 materials, E0, boat 0), does four one-part refines per
  material to reach E4, adds one measured E4 batch when the four refines are
  short of the §17 target, grants Steel Fins ×2, then buys every axis T1→T3.
  It asserts 111 materials **spent**, Steel Fins `hold[9] == 0`, every axis at
  T3, no negative material/hold count, and +1 `field_phases` per successful
  refine/upgrade. The gate is not bypassed: each purchase asserts
  `canBuyTier`, and the same Hull T2 cost is refused at E1 with no spend and
  no phase.
- **Walk result:** 34 refines + 15 upgrades = 49 phases; 117 materials
  produced, 111 spent, 6 left.

  | Mat | Target | Granted | Produced | Spent | Left | Exp |
  | :-- | --: | --: | --: | --: | --: | --: |
  | Chitin | 19 | 8 | 20 | 19 | 1 | 5 |
  | Steel Plate | 6 | 4 | 8 | 6 | 2 | 4 |
  | Gland | 21 | 9 | 23 | 21 | 2 | 5 |
  | Brine | 26 | 10 | 26 | 26 | 0 | 5 |
  | Coral | 26 | 10 | 26 | 26 | 0 | 5 |
  | Luminescence | 5 | 5 | 6 | 5 | 1 | 5 |
  | Glass | 8 | 6 | 8 | 8 | 0 | 5 |
  | **Total** | **111** | **52** | **117** | **111** | **6** | |

  Table self-check: 41 parts at E3, §17 target sum 111, cosmetics 2,100.
- **Fixture:** `tests/fixtures/economy_full.md` records the §17 table plus the
  §21.5 full-game projection: boat cost fixed at 111 + Steel Fins ×2 (global,
  not per-tier), T2–T4 sale bands (T2 20–80, T3 30–90, T4 40–100; envelope
  20–100), and deep Luminescence/Glass sources per band. Projection only; M13
  re-derives source rows and M15 measures pacing.
- **Tier:** `tests/tier_m5_dock.sh` is FAST/native only: `economy_test`,
  `dock_test`, `tools_test`, `grudge_test`, `economy_walk_test`, key case names
  and exact walk totals, the fixture existence/size/marker check, and a nested
  `tier_m4_loop.sh` (whose dock golden is byte-matched). Result:
  `TIER_M5 PASS 56 passed / 0 failed`.
- **§41 Q2 re-check:** Steel Plate is now **rigged/passive from fight start**
  (`rigged_active_at_fight_start_no_charge`), so M2's "spend a tempo turn to
  equip Plate" no longer exists. Tools still change how a fight is played via
  passive effects (Plate armour negation, Brine Net shell/restrain bypass,
  Pressure Hook flee prevention, Coral Shield discharge negation) and the
  activated Electric Gland stun — not just a damage number. The M2 answer's
  mechanism changes; the "equipment changes the action plan" conclusion still
  holds.
- **Pacing:** full-run pacing/day-count measurement stays **M15**; this task
  only closes the §17 arithmetic from a cold start.

### M6 amendment review (M5 Task 6)

Compared M6 plan Tasks 0–4 (Global capacities, the `Tables` contract, `[tools]`/`[upgrades]`/`[cosmetics]`, validation, and the frozen ID contract) against the M5 actuals: `tables_t1.zig` `ToolRow`/`UpgradeRow`/`CosmeticRow`/`CostSlot`, `economy.zig` `MAT_*`/`MaterialAmt`/`upgradeCost`, `def.zig` §25.1 capacities + `World`/`Expedition` fields, and `expedition.zig` unlock/tool wiring.

Verdict: **amendment required** — the §25.1 capacities already match and need no change, but M6's tool/upgrade/cosmetic row schema, validation, and ID contract must be pinned to the landed M5 shapes.

- **M6 Task 0/Task 2 (`[tools]`).** Freeze row keys as `id,kind,cost0_kind,cost0_amt,cost1_kind,cost1_amt,cost2_kind,cost2_amt`, loading directly into `tables_t1.ToolRow { id, kind, cost: [3]CostSlot }`. `id` is a tool id **1..7, unique** (= `MAX_TOOLS-1`, since `MAX_TOOLS=8`); never 0 and never 8. `tools_owned` is a bit per id 1..7. `kind` is 0 (`TOOL_KIND_ACTIVATED`) or 1 (`TOOL_KIND_RIGGED`); cost kinds are **part ids 1..9** (0 = unused), not material ids.
- **M6 Task 0/Task 2 (`[upgrades]`).** Freeze row keys as `axis,tier,cost0_kind,cost0_amt,cost1_kind,cost1_amt,cost2_kind,cost2_amt`, loading into `UpgradeRow { axis, tier, cost: [3]CostSlot }`. `axis` is the `World.boat` index 0..4 (`BOAT_HULL/SPEED/CARGO/OXYGEN/PRECISION`), `tier` is 1..3; require the full 5×3 grid (15 rows). Cost kinds: 0 unused, 1..7 material (`World.materials[kind]`), 8..9 keystone part (`Expedition.hold[kind]`; Speed T3 uses Steel Fins=9). Load via `CostSlot`; `economy.upgradeCost` is the only `CostSlot`→`MaterialAmt` conversion (both are `{kind,amt}`; do not add a second cost type/table).
- **M6 Task 0/Task 2 (`[cosmetics]`).** Freeze row keys as `name,price,unlock` matching `CosmeticRow`; row order is the cosmetic item index 0..11 (the `cosmetics_owned`/`cosmetics_unlocked` bits). `unlock` is a **condition id 1..4** (Z1/Z2/Z3/Derelict), not an item index; 12 rows. Names are ASCII (spaces allowed; no commas/`=` unless the row grammar gains quoting).
- **M6 Task 2 ID contract.** Extend the frozen append-only contract beyond creature `name`: tool ids 1..7 (bits in `tools_owned`), cosmetic row order 0..11, upgrade `(axis,tier)` keys, material ids 1..7 + keystone parts 8..9. `[encounter]` rows use the **dense `def_index`** (load order) as in `EncounterRow.def_index`, not `CreatureDef.id` (T1 `id` is not load order: e.g. the flex rows have ids 18/19 at indexes 3/4); M13 appends at the end. `[zones]` still maps to `ZONE_COST`/`ZONE_IS_BOSS` `[MAX_ZONES]`.
- **M6 Task 2 (`CreatureDef` schema).** The `CreatureDef` row schema itself needs no amendment; only the `EncounterRow.def_index` vs `CreatureDef.id` distinction above is new.
- **M6 Task 3 validation.** Add tool/upgrade/cosmetic checks: unique tool ids/order, kind ranges, the cost-kind ranges above, full 5×3 upgrades, 12 cosmetics with unlock 1..4, cosmetic prices >0. `MAX_MATERIALS=10` means `World.materials` is `[MAX_MATERIALS]i32` with indexes 0..9: materials use indexes 1..7; indexes 0 and 8..9 are unused (ids 8/9 keystones spend from `Expedition.hold` instead); there is no index 10. Reject kind ≥10 in upgrade costs. Tool cost part ids are 1..9 (future keystones are ids 10..12; `MAX_PARTS=14` leaves 13 as spare, and keystones are drop-only and never required by tools).
- **M6 Task 6 (M7 review).** When checking the save-section overlap, confirm M7's already-listed fields cover the M5 persisted state: `World.materials[10]`, `World.tools_owned`, `World.tool_selected`, `Expedition.hold[14]/hold_n`, `Expedition.tool/tool_charge/tool_broken`, plus `expertise`, `boat`, `money`, and `cosmetics_owned/unlocked` (all already named in the M7 plan); the `FightState` tool fields are transient. `Tables` stays content-only; no save state in `data.z98`.

Checked, no amendment needed: §25.1 capacities in M6 Global (56/12/4/8/14/10/96/24/12) match `def.zig` exactly; the `MAX_TEXT_KEYS=256`/48 KB `[text]` contract is unchanged (M5 adds no text keys), and no `[options]` section is required (`options.cfg` is M12, not `data.z98`); `CostSlot` and `MaterialAmt` are identical `{kind,amt}` layouts, so no extra conversion type is needed.

### M6 preflight

**Authorities:** spec §25.10 (`docs/superpowers/specs/2026-11-12-undersanded-design.md:1270`)
and ruling P23 (`:1831`); M6 milestone row (`:1759`). M6 ships the §25.10
loader plus spec-complete T1 content: 18 creature rows with §14.2 stats, names,
zone/phase masks and §14.4 drops (`:654`), 4 `owner=` rules, §10–§11
tools/upgrades/cosmetics, §13 Z1–Z3 encounters, empty Z4–Z8, manual page 1
text. Loaded tables must match the compiled-in fallback field-for-field, and
malformed rows are rejected with line numbers.

**Z98 override probe (controller-verified on seed v151; do not re-derive):**
the P23(1) mechanism is legal — module-level `pub var content_override:
?*Tables = null`, install `&g_tables`, read through `if (content_override) |p|`.
Probe saw the fallback value 7, then 42 after install, rc=0. Array-of-slices
struct fields (`[256][]const u8`) also compile and run (rc=0).

**M5 baseline** (re-run 2026-11-18 from the repo root; compiler
`/tmp/seed151_build/zig1_5_clean`, md5 `a2fc81055dc1cb7a67099fe3934d22ee`;
base HEAD `bea1bc50`):

```
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m6t0 sh examples/z98/undersanded/tests/tier_m5_dock.sh
...
== tier_m5_dock summary: 57 passed, 0 failed ==
TIER_M5 PASS 57 passed / 0 failed
```

Nested M4 result from the same run:

```
== tier_m4_loop summary: 47 passed, 0 failed, 1 evidence skips ==
TIER_M4 PASS 47 passed / 0 failed
```

**Goldens expected to move:** only
`examples/z98/undersanded/tests/fixtures/loop_golden.txt` — the five M2-era
defs (Mystic Eel, Mystic Electric Eel, Steel Tuna, Anemoniacus, Freezing Perch)
gain their §14.4 drops per P23(4), so loop fight 2 (Anemoniacus) adds kill
parts and the `hold ...` line changes. Grep for drivers that hardcode a blank
drop table: **none found**; the drivers derive expected drops from the
compiled-in defs, and the `dump_grid_*`/replay goldens carry no drop text.

**Recorded follow-ups:**
- (a) Derelict kill drops are 5 lines but `MAX_DROP_LINES = 4`; recorded as
  §39 TBD (`:1937`), resolve at M8/M11 (raise the cap to 6 or merge two lines).
- (b) At the M7 Task 7 review, reconcile M8 plan Task 1/2 wording: M6 now
  authors the rows/names/masks/drops, so M8 must not re-author them or assume
  the old blank tables.

### M6 Task 3 loader

`data.loadFile(arena, path, tables) LoadErr!void` reads the whole file with
`std_file.readAll(arena, path)` and commits `tables.*` only after the whole
parse succeeds. `data.err_line` is the 1-based line for
`DamagedLine`/`BadRef`/`Overflow`/`TooMany` failures. All `std_file` errors
(`OpenFailed`, `ReadFailed`, `SizeFailed`, `OutOfMemory`, ...) are
`catch`-mapped to `LoadErr.Io`; `Missing` remains in the set for the Task 5
startup path. Unknown sections are `sectionId == -1`; unknown/duplicate/missing
row keys reject at the row line; the header is compared raw (no surrounding
spaces). `[text]` values are compacted in place and stored as slices of the
arena file buffer; `manual.1` is required. `[rules]` packs by owner
first-appearance order and writes each creature's `rule_start/rule_count`.
`dumpDefs` is field-by-field text (never struct bytes); its committed golden is
`tests/fixtures/defs_golden.txt`.

### M7 amendment review (M6 Task 7)

Read the whole M7 plan, spec §25.10, §32, §38 P23/P24, and the landed M6 shapes
(`def.Tables`, `data.loadFile/buildFallback/install`, `validate.validateAll`,
`creatures.defAt/defCount/rules`, `tables.rows/tools/upgrades/cosmetics/
zoneCost/zoneIsBoss`).

Verdict: **amendment required** — the M7 design is sound, but Task 1's "M6
parsers" is too broad, the persisted-field list does not stand as written (no
Field Record / Last Run / release-count fields exist), the `data_version` source
and the `manual.1` lookup are not pinned, and `BadId` must be a load-order check.
The amendments below are clarifications, not a redesign; the M7 plan itself is
not edited here.

#### 1. Parser reuse (save grammar vs §25.10)

The save is **not** a §25.10 file. §25.10 rows are comma-separated
`key=value` fields (many keys per line) with a mandatory `format=2` header and
the fixed `[creatures]`…`[text]` vocabulary. The M7 save is a `version=` /
`data_version=` header followed by save-local sections (`[world]`, `[boat]`,
`[cooldowns]`, `[journal]`, `[score]`, reserved `[options]`) with **one
scalar `key=value` per line** and arrays written as `name=i,i,i`; `[crc32]` is
last.

May reuse:

- `data.parseI32` for every i32 scalar and every array element (thin wrapper
  over `std_parse.parseInt`).
- `data.parseRowKV` **only** for a comma-free, non-empty scalar line (one
  `key=value`, no comma in the value). It trims surrounding spaces, strips a
  trailing `\r`, and rejects an empty key/value or a duplicate key. Because it
  splits on **every** comma, a value containing a comma (or an empty value) is
  not save-compatible; do not use it for arrays or any value that may contain a
  comma. It may not validate save keys; M7 keeps its own section/key schema.
- The line-splitting/CRLF contract: split on `\n`, strip one trailing `\r`.
  M6 has **no exported splitter** (`stripCR` is private and `classifyLine`
  wraps it), so M7 must reproduce the same short scan (or M6 could export
  `stripCR` as a follow-up; not required).
- For `u32` fields (`rng_state`, `seen_mask`/`journal_mask`/`wary_mask` words,
  `tools_owned`, `cosmetics_*`, `boss_variants_seen`) use
  `std_parse.parseUint`, not `parseI32`; M6 exposes no `parseUint` wrapper.
  Parse `[crc32] hash=0xXXXXXXXX` as hex, not `parseI32`.

Must **not** reuse:

- `data.sectionId` — it is the §25.10 vocabulary and returns `-1` for every save
  section (`world`, `boat`, `cooldowns`, `journal`, `score`, `crc32`, `options`).
- `data.classifyLine` as the header/section classifier — it treats `format=2` as
  the only valid header (save starts with `version=`/`data_version=`) and its
  section/comment rules are data-file rules.
- `beginTextEntry`/`finishTextValue` and the `[text]` continuation rules
  (one-space paragraph lines, comments inside prose). Saves have no prose
  payload; `[options]` is an ordinary KV section.
- `validate.validateAll`, `data.buildFallback`, and `data.textKeyKnown` — all
  content-schema, not save-code, concerns.
- `parseRowKV` for arrays: `name=i,i,i` splits at each comma into fields with no
  `=`, so it fails. Split the value at `=` first, then at commas, and run
  `parseI32` per element (M7-local helper).

**Exact amendment text (M7 Task 1, replace "Implement `persist.zig` with M6
parsers"):**

> Implement `persist.zig` reusing only `data.parseI32` for i32 scalars/array
> elements and `data.parseRowKV` for comma-free, non-empty scalar lines (never
> for arrays or comma-bearing values); use
> `std_parse.parseUint` for every `u32` field and a hex parser for `[crc32]
> hash=0xXXXXXXXX`. Write a save-local line scanner (`\n`, strip one trailing
> `\r`), a save-local array parser (`name=v[,v...]`), and the save section
> vocabulary (`version`, `data_version`, `[world]`, `[boat]`, `[cooldowns]`,
> `[journal]`, `[score]`, reserved `[options]`, `[crc32]` last). Do not use
> `data.sectionId`, `data.classifyLine`'s `format=2` header rule, the `[text]`
> continuation logic, `validateAll`, or `buildFallback`.

#### 2. `data_version` ↔ `content_version`

`loadFile` publishes `format=2` as `Tables.content_version = 2`; `buildFallback`
also sets 2. §25.10 requires the save's `data_version` to equal
`content_version`, so the comparison source is the **installed P23(1) tables**,
not a literal:

```
const cv = if (def.content_override) |t| t.content_version else 2;
```

The game installs `data.g_tables` via `content_boot.loadFromDir` →
`data.install` before any save read; the tool fallback path leaves
`content_override == null` and uses 2. There is no `data.contentVersion()`
wrapper. Place the check in `saveRead`'s §32 load-check block, after parsing
`version`/`data_version` and in §32 order (version → data_version → CRC → IDs),
returning `BadDataVersion` on mismatch; no migration.

**Exact amendment text (M7 Task 1, add after the error/test sentence):**

> Compare the save's `data_version` with the installed content version, not the
> literal 2: `const cv = if (def.content_override) |t| t.content_version else 2;`
> In `saveRead`, perform the comparison after the `version` check and before
> accepting the save, in §32 order (`version` → `data_version` → CRC → IDs).
> Mismatch returns `BadDataVersion`; never migrate.

#### 3. `[text]` page-1 handoff

Confirm all four points:

- **Key:** `manual.1` (exactly). `data.z98` line 130 carries it.
- **Non-empty rule:** `validate.validateAll` requires `manual.1` to be present
  and non-empty whenever `text_count > 0`; the compiled-in fallback is
  tables-only (`text_count = 0`) and is exempt (P24(1)). The game always loads
  the shipped file, so first-run must read the loaded value, never the fallback.
- **API:** M6 has **no production text-value getter**; only `text_key[]` /
  `text_val[]` on `def.Tables` (public) and `data.textKeyKnown` (validation
  only). Read through the installed tables
  (`def.content_override.?.text_key`/`text_val`) with a linear scan for
  `manual.1`, or add a tiny M7-local `textGet(t, key) ?[]const u8`. The test-only
  `textFind` helpers in `data_load_test.zig` and `data_content_test.zig` are not
  production code.
- **Paragraph breaks:** P24(2)/§25.10 store a one-space continuation line as a
  retained blank line, so the arena value uses literal `\n` line breaks and
  `\n\n` between paragraphs; `\r` is stripped. A `#` after the leading space is
  prose, not a comment. Render/emit those `\n`s; do not re-trim or rewrap.

**Exact amendment text (M7 Task 3, replace "embedded `[text]` from data.z98"):**

> Read page 1 from the installed tables with a local lookup for key `manual.1`
> (`def.content_override.?.text_key`/`text_val`; M6 has no value getter). Treat
> the stored value as literal text: `\n` is a line break and `\n\n` is a
> paragraph break (P24). Show it only when the loaded value is present and
> non-empty; the tables-only fallback is not a content source. M7 consumes
> `manual.1`; it does not author it (M6 ships it in `data.z98`).

#### 4. Persisted-field list vs M6 shapes

Verified: `git diff bea1bc50..HEAD -- examples/z98/undersanded/def.zig` adds
`MAX_NAME_LEN`/`MAX_TEXT_KEYS`/`MAX_TEXT_BYTES`, `CreatureDef.name`/`name_len`,
the content row types, `Tables`, and `content_override`; **`World` and
`Expedition` are unchanged** (no new fields), and `world.zig` has no M6 diff.

However, the landed `World`/`Expedition` (`def.zig:130-157`) contain **no**
Field Record or Last Run structs and **no** "release count" field, while M7's
Global Constraints list "score stats, Field Record + Last Run" and "release
counts + bonuses + wary flags", and `saveWrite(path, w, exp)` accepts only
`World` + `Expedition`. **M7's list does not stand as written:** M7 Task 0 must
define those persisted fields (or explicitly defer the Field Record / Last Run /
score payload and release counts to M11) before freezing the save grammar and
before Task 1's `saveWrite` interface.

M6 changes that touch saves are content-only or index-contract facts:

- Creature `name`/`name_len`, zone/phase masks, stats, drops, and rules are
  content, not save state. `CreatureDef.id` is the content id; it is **not** the
  array index used by saves.
- `World.ready[zone*MAX_CREATURES + def_index]`, `seen_mask`, `journal_mask`,
  and `wary_mask` are indexed by **load-order `def_index`** (`0..defCount-1`).
  M7's "unknown creature id in cooldowns → BadId" must validate against
  `creatures.defCount()` (installed count), not `CreatureDef.id`. T1 row order
  is unchanged/append-only; `data_version` guards future content changes.
- `tooltip_shown` and `field_phases` already existed before M6; M7 Task 3
  already lists them. `World.rng_state` is a pre-existing §25.7 field absent
  from M7's list; it is not an M6 change, but M7 should decide whether reload
  determinism requires persisting it (if so, add it to the Task 0 checklist).

**Exact amendment text (M7 Task 0, add to the persisted-field checklist):**

> The landed `World`/`Expedition` (`def.zig:130-157`) have no embedded Field
> Record or Last Run structs and no release-count field. Before freezing the
> save grammar, either (a) add the flat persisted structs/fields (and extend
> `saveWrite`/`saveRead` beyond `World` + `Expedition` if they live outside
> those structs), or (b) explicitly defer the Field Record, Last Run, score
> stats, and release counts to M11 and remove them from the frozen list. Also
> decide whether `World.rng_state` must persist for reload determinism.

#### 5. Cross-plan follow-up for M8

Recorded for the **M7 Task 7 review** in the M6 preflight: M8's plan still says
rows move from `tables_t1.zig` fixtures to `data.z98` and that Task 1 "Implement
rows" / Task 2 "M5 fixtures → real file". **M6 already authors `data.z98`**: 18 non-boss creature rows with
names/stats/zone-phase masks/§14.4 drops, 4 M2-era `[rules]`, 7 tools, 15
upgrades, 12 cosmetics, Z1–Z3 encounters, the zone ladder incl. boss zone D, and
`manual.1`. Reconcile at that review:

- M8 Task 1 adds the Derelict **boss sentinel row** (the 19th row) and reconciles
  the remaining §14.3 behavior encoding (which effects are already M6 named
  fields vs. still need `[rules]` rows); it must not re-author the 18 M6 rows,
  names, masks, or drops.
- M8 Task 2 does not re-author tools/upgrades/cosmetics/encounters/zone D; it
  keeps/verifies them and only adds content M6 did not ship.
- M8 Task 3 authors `manual.2..8`, journal entries, legends, zone flavor, and
  error copy; it must not re-author `manual.1` (M6 ships it; M7 consumes it).
- Align M8's "19 rows" goal wording with the split: M6 ships 18 (all non-boss);
  M8 adds the boss row.

### M7 kickoff rulings (P25)

User-authorized R1–R4 ("lets do the ammendments, R1. yes. R2. yes R3. yes R4. Yes."),
applied to spec §20/§25.7/§32/§38 P25 and the M7 plan:

- **R1** — `canSave` blocks mid-fight **and** while a subdue Release/Sell choice
  is pending; spec §32 amended. Nothing is lost: no other action is legal in
  that state.
- **R2** — `FieldRecord`, `LastRun` and lifetime
  `score_subdued/score_killed/score_overkilled/score_money_earned` are added to
  `World` **now** (flat scalars, zeroed by `zeroWorld`); M11 populates them and
  the save stays `version=2` with no format bump.
- **R3** — fresh install follows §20 exactly (page 1 → world init → dock, no
  menu); the start menu appears only on a boot where a save exists.
- **R4** — `New Game` on an existing save asks `Erase this save? [Y] [N]`, then
  re-inits the world without repeating page 1.

Controller calls (not user-facing) folded into the same amendments:

- `pending_cond` moves from `GameState` to `Expedition` (cleared at `depart`,
  set by rough-sleep Rest, read+cleared at fight start) and is persisted in
  `[expedition]`; all call sites update.
- Save-local scanner and section vocabulary (`version`/`data_version`,
  `[world] … [crc32]`), never the §25.10 parser; `std_crypto.crc32`;
  `data_version` compares to installed `Tables.content_version`.
- `manual.1` is authored by M6 and only consumed by M7; M7 authors the
  save/crash error copy.
- `options.cfg` holds `save_slot` only; M7 adds a read-only reader (default 0),
  M12 owns writing it.
- Save lines 8192 B, file cap 64 KiB, arrays one line each, `[crc32]` last with
  nothing after it; unknown keys strict except inside `[options]`.
- Two error surfaces: §33 fatal screen (`[Enter] Quit`) for content/crash; a
  save-error screen (`[F]resh [B]ackup slot [Q]uit`) for load checks.
- Load is all-or-nothing into a zeroed temp `World`/`Expedition`; range checks
  beyond ID resolution (hull ≤ boat max, phase 0/1, boat tiers 0..3, expertise
  0..5, masks < `defCount()`).
- `errors.log` append helper (recovery/warning lines) and startup recovery runs
  before any fresh-install decision.
- `tier_m7_save.sh` nests `tier_m6_data.sh`.
- D18: nested array-field writes (`w.field_record.boat[i]`, `.expertise[i]`) must use a
  pointer or a whole-struct assignment; plain nested indexed writes silently
  miscompile.

### M7 Task 0 preflight (frozen)

**Save grammar (spec §32, frozen for Tasks 1–4).**

- Header: `version=2`, then `data_version=2`.
- Save-local section order: `[world]`, `[boat]`, `[cooldowns]`, `[journal]`,
  `[expedition]`, `[score]`, reserved `[options]`, `[crc32]`.
- **One scalar `key=value` per line**; arrays are **one line each** as
  `name=i,i,i`; no multi-key lines, no prose/continuation lines.
- `[crc32] hash=0xXXXXXXXX` is last; **nothing may follow it**. The CRC covers
  the file start through the newline immediately before the `[crc32]` section
  line; nothing after `hash=` is covered.
- Unknown key = `Damaged`, except inside the reserved `[options]` section
  (skipped; M12 fills it).
- Line buffer **8192 B** (worst-case `ready[672]`); whole-file cap **64 KiB**.
- Save-local line scanner (`\n`, strip one trailing `\r`) and save-local array
  parser (`name=v[,v...]`); never `data.zig`'s §25.10 parser.
- **`save_slot` lives only in `options.cfg`** beside the saves, read at boot
  before any save; M7 adds a read-only parser (`save_slot=0|1`, default 0 when
  absent/damaged), M12 owns writing it.
- Load check order: `version` → `data_version` → CRC → IDs; no auto-migration.

**Persisted-field checklist (Task 1 must cover every item).**

World (P25/R2 structs are flat scalars, zeroed by `zeroWorld`):

- [ ] `cycle`, `phase`
- [ ] `ready[672]`
- [ ] `seen_mask[2]`
- [ ] `journal_mask[2]`
- [ ] `tooltip_shown`
- [ ] `field_phases`
- [ ] `hull`
- [ ] `release_bonus[12]`
- [ ] `lockout_until[12]`
- [ ] `family_overkill_mask`
- [ ] `wary_mask[2]`
- [ ] `rng_state`
- [ ] `boat[5]`
- [ ] `money`
- [ ] `expertise[10]`
- [ ] `materials[10]`
- [ ] `tools_owned`, `tool_selected`
- [ ] `cosmetics_owned`, `cosmetics_unlocked`
- [ ] `field_record_written`
- [ ] `boss_variants_seen`, `boss_kills`
- [ ] P25 `FieldRecord`: `cycles`, `field_phases`, `creatures_seen`,
      `rares_seen`, `bosses_killed`, `final_phase2`, `subdued`, `killed`,
      `overkilled`, `expertise[10]`, `money_earned`, `cosmetics`, `boat[5]`
- [ ] P25 `LastRun`: `cycles`, `phase2`, `outcome`, `actions`, `hull_spent`,
      `boss_kills`
- [ ] P25 lifetime `score_*`: `score_subdued`, `score_killed`,
      `score_overkilled`, `score_money_earned`

Expedition:

- [ ] `active`, `zone`, `fight_index`, `seed`
- [ ] `hold[14]`, `hold_n`
- [ ] `tool`, `tool_charge`, `tool_broken`
- [ ] `pending_cond`

**P25 rulings (verbatim).**

- **R1** — `canSave` blocks mid-fight **AND** while a subdue Release/Sell
  choice is pending.
- **R2** — `FieldRecord`/`LastRun`/`score_*` counters added to `World` now,
  zeroed by `zeroWorld`, persisted, save stays `version=2`, M11 populates only.
- **R3** — fresh install follows spec §20 (page 1 → world init → dock, no
  menu), start menu only when a save exists.
- **R4** — New Game asks `Erase this save? [Y] [N]` then re-inits without
  page 1.

**M6 handoff facts.**

- Load-order `def_index` order:
  `[1,2,4,18,19,5,7,8,9,10,3,6,11,12,13,14,15,16]`.
- M8's Derelict appends at index 18.
- `BadId` validates against `creatures.defCount()`, never `CreatureDef.id`.
- `manual.1` is authored by M6 and only **consumed** here.
- `data_version` compares to the installed `Tables.content_version`
  (`def.content_override` else 2).

**Controller calls (binding).**

- NAV ids: `NAV_LORE=19`, `NAV_MENU=20`, `NAV_SAVE_ERR=21`.
- Files: `save0.dat`/`save1.dat`/`save.bak`/`save.tmp` in
  `dataDirOrFallback`; `options.cfg` in the same dir with read-only
  `save_slot=0|1` (`save1.dat` is manual only, never auto-written).
- CRC range: file start through the newline immediately before the `[crc32]`
  section; nothing after `hash=` is covered.
- Menu keys `[C]ontinue [N]ew [O]ptions [Q]uit`; New Game confirm
  `Erase this save? [Y] [N]`; Options greyed until M12.
- `SaveErr.Io` catch-maps `FileError` via the shared M6 mapping.
- Fault-injection seam: module-level plain fn fields `fs_rename`/`fs_remove`
  (defaults `std_file`; no `?fn` call-throughs).
- D18: nested-array writes must go through a pointer or whole-struct
  assignment.

**Error surfaces + log helper.**

- §33 fatal screen: full-screen text, `[Enter] Quit`, for content/crash
  failures.
- Save-error screen: `[F]resh  [B]ackup slot  [Q]uit`, for load-check failures
  (exists / `version` / `data_version` / CRC / IDs).
- `errors.log` append helper writes recovery/warning lines to the writable dir
  (`dataDirOrFallback`, beside the saves).

**Baseline + files.**

- Compiler: `/tmp/seed151_build/zig1_5_clean` (seed v151, md5
  `a2fc81055dc1cb7a67099fe3934d22ee`).
- `ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m7_t0/baseline sh
  examples/z98/undersanded/tests/tier_m6_data.sh` → **`TIER_M6 PASS 90 passed /
  0 failed`** (nests M5 57/0, M4 47/0, M3 65/0); `TIER_M1 PASS 41/0`.
- M7 files: `def.zig`, `expedition.zig`, `persist.zig`, `save_ux.zig`,
  `nav.zig`, `render_term.zig`, `undtool.zig`, `app.zig`, `game.zig`,
  `paths.zig`; tests `tests/persist_test.zig`, `tests/bind_test.zig`,
  `tests/tier_m7_save.sh`, `tests/fixtures/save_v1_bad.sav`; docs `NOTES.md`.
  No other files.

**D18 hazard.** `FieldRecord.boat[i]` / `FieldRecord.expertise[i]` and other
nested array-field writes must go through a pointer (for example
`var fr: *FieldRecord = &w.field_record; fr.boat[i] = v;`) or a whole-struct
assignment; plain nested indexed writes silently miscompile (D18).

### M8 amendment review (M7 Task 5)

Read `2026-11-12-undersanded-m08-t1-content-plan.md` against the landed M6
content and the M7 save/UI surfaces. Verdict: **amendment required** — the M8
design is still sound, but its Task 1/2/3 wording re-authors content M6 already
ships, its Derelict row cannot load under the current validator and
`MAX_DROP_LINES`, and the journal/help/message/error-copy wiring is stale.

**(a) `[text]` capacity — no amendment needed.**

- Keys: `manual.1..8` (8) + `journal.1..19` (19) + `legend.1..2` (2) +
  `error.1..6` (6) = **35** vs `MAX_TEXT_KEYS=256` (`def.zig:20`;
  spec:1089). Zone-flavor keys, if added, still leave ~215 free.
- Bytes: the whole T1 prose set is roughly 8–14 KB worst case (19 journal
  paragraphs, 7 manual pages, 2 legends, 4 zone paragraphs, 6 short errors)
  vs `MAX_TEXT_BYTES=48 KiB` (`def.zig:21`; spec:1090; the loader counts
  `text_val` bytes, `validate.zig:331-341`). `data.z98` currently carries one
  text value (`manual.1`, `data.z98:130`). No capacity amendment.

**(b) Task 1/2/3 wording is stale — amendment required.**

- M6 already ships **18** creature rows with names/stats/masks/§14.4 drops
  (`data.z98:6-23`), 4 `[rules]` (`data.z98:25-29`), 7 tools
  (`data.z98:31-38`), 15 upgrades (`data.z98:40-55`), 12 cosmetics
  (`data.z98:57-69`), Z1–Z3 encounters (`data.z98:71-113`), the full zone
  ladder including boss zone D (`data.z98:115-127`, D at `:124`), and
  `manual.1` (`data.z98:129-132`). The M6 preflight records the same split.
- Task 1 must not "move rows from `tables_t1.zig`" or re-author those 18
  rows: it appends **one** Derelict row at load-order index **18** (`id=17`;
  current def_indexes 0..17) and completes only the remaining §14.3 behavior
  encoding. Task 2 verifies the already-shipped drops/tools/upgrades/
  cosmetics/encounters/zone D and adds only Derelict drop rows/content M6 did
  not ship; gate/telegraph are code constants, not `[zones]` rows. Task 3
  must not re-author `manual.1`; pages 2..8 only. The plan goal/manual line
  "17 rows + 2 flex" and "page 1 at M7" (`m08 plan:5`) are stale.

**(c) Derelict drops and row validity — amendment required.**

- §14.4 gives the Derelict **5** kill-drop lines (Plate ×5, Gland ×3, Glow ×3,
  Glass ×2, Coral ×2) but `MAX_DROP_LINES=4` (`def.zig:10`; spec:1079; §39
  says M8/M11). The loader's drop key tables are 4-wide
  (`data.zig:540-545`) and the fallback rows are 4-wide, so "raise to 6"
  means `def.zig` + `data.zig` + `creatures_t1.zig` + dump goldens; merging
  lines changes §14.4. Resolve before appending the boss row (or defer the
  row to M11 explicitly).
- The boss row also trips current validation even before drops: `role`
  "boss" = 4 (`render_term.zig:357`) exceeds `ROLE_MAX=3`
  (`validate.zig:12-13,89-92`); `family` must be 1..12
  (`validate.zig:14-15,85-88`) and no boss family id is defined; `sale<=0`
  is rejected (`validate.zig:119-122`) although §14.2 shows "—"; `resolve`
  is a required data key (`data.zig:622`) but `resolve=0` is not rejected by
  validation, so §14.2's "—" still needs a numeric row value; and
  `subdue_chance=-1` must pair with `flags&F_BOSS` (`validate.zig:108-117`).
  Pin role/family/sale/resolve (or add boss exemptions) at M8.

**(d) Ownership — amendment required to Task 3 wording.**

- `manual.1` stays **M6-author / M7-consume** (`data.z98:130`;
  `save_ux.zig:171-179`; NOTES P25). M8 authors `manual.2..8` only.
- M7 already owns and shipped the save/crash copy as code constants
  (`content_boot.zig:15-17`; `save_ux.zig:155-162`). `[text]` accepts
  `error.1..6` (`data.zig:799-802`) but **no code reads them**. Task 3's
  "error copy 6 messages … M7 consumes the keys" (`m08 plan:56`) is stale:
  either keep M7 ownership and drop error copy from M8, or name the exact
  remaining messages and add a reader; do not ship dead `error.*` keys.

**Other concrete amendments M8 needs.**

1. **H4 uses `journal_mask`, not `spd_revealed`.** The plan names a
   `spd_revealed` bit (`m08 plan:56`) that does not exist. `World.journal_mask`
   is the persisted per-def bit set (`def.zig:151`; `persist.zig:326-327`),
   and `render_term.effectiveSpeed` currently always prints Speed
   (`render_term.zig:139,340`; `:339` is the SPD label). Key the reveal off
   the journal bit for `def_index`; seen (`seen_mask`, fight start, §8.8) is
   separate from journal
   (first fight end, §18).
2. **Message table completion.** M8's blind/ink/decoy/phase/Lure/Sonar logs
   have no ids/text; `def.MESSAGES` has three rows (`def.zig:252-265`) and
   `msgLine` lacks these cases (`render_term.zig:235-260`), so new logs would
   render "Log N.". Add msg ids, `MESSAGES` rows and/or switch copy with the
   fight wiring.
3. **Unwired M8 fight behaviors + Lure/Sonar constants.** The flags/fields
   exist but no behavior is wired: `F_PHASING`/`F_INK`/`F_DECOY` and
   `blind_chance` (`def.zig:35,230-232`), `pending_blind`/`pending_ink` are
   only initialized/set (`fight.zig:160-161,391-400`), and neither the strike
   path nor `peekCreatureAction` consumes them (`fight.zig:65,296`). Also
   `TOOL_LURE` (4) and `TOOL_SONAR` (6) exist in content
   (`data.z98:35,37`) and names (`render_term.zig:448,450`) but not in
   `fight.zig` (only 1/2/3/5/7 at `fight.zig:57-61`). Add the constants and
   wire phasing/ink/decoy/blind plus the counters/reveals; `peekCreatureAction`
   still says M5-only.
4. **Journal/help need UI wiring.** `journal.zig`/`help.zig` do not exist and
   the M8 file list omits `nav.zig`/`render_term.zig` (`m08 plan:22-26`).
   `?` manual, the Esc-menu Journal/"New entry" indicator, and hidden Speed
   all need new screen/key handling; `nav.zig` already has
   dock/map/node/settle/refine/upgrade/craft/buy/tools/lore/menu/save-error
   screens (`nav.zig:26-38,280-309`; spec:1447-1456) but lacks the M8
   journal/help screens. Add those screens to the M8 structure and pin their
   ids/keys; do not rebuild the existing navigation. The indicator also needs
   a viewed marker (journal_mask only records unlocks).
5. **Zone flavor has no text vocabulary.** `textKeyKnown` accepts only
   `manual.*`, `journal.*`, `legend.*`, `error.*` (`data.zig:786-804`;
   spec:1307), so the four zone paragraphs cannot be authored as planned
   without extending the key vocabulary/validation (and spec §25.10) or
   deferring/deleting that item. No renderer reads zone flavor today.
6. **Boss journal trigger timing.** M8 authors all 19 entries, but the boss
   fight is M11; only `journalOnBossKill`/its trigger test can ship in M8.
   Do not claim an end-to-end boss-kill journal test in M8.

## M8 preflight (P26 amendments applied)

User rulings applied to the spec (§25.1/§25.2/§25.10/§32/§38 P26) and the M8
plan before implementation. Baseline at commit `139aebdf`: `TIER_M7 PASS
126/0` (nested M6 90/0), seed v151.

**Scope is verification + one new row, not re-authoring.** M6 already ships
18 creature rows, all §14.3 named-field encodings, §14.4 drops, 7 tools, 15
upgrades, 12 cosmetics, Z1–Z3 encounters, zone D and `manual.1`. M8 adds the
Derelict row (load-order index 18), wires blind/ink/decoy/phasing + Lure/Sonar,
and authors journal/manual 2–8/legends/zone text.

**Rulings (P26):** (C1) boss row this milestone; `MAX_DROP_LINES` 4→6;
`ROLE_BOSS=4`, `FAMILY_BOSS=13`; boss exemptions `sale=0`/`resolve=0`;
`subdue_chance=-1` + `F_BOSS`. (C2) "New entry" = persisted `journal_viewed`
mask as an **additive optional save key** (absent ⇒ 0), §32. (C3) keep M7's
Esc-at-dock = Save / `q` = Quit; add `J` + dock "New entry"; no Esc menu this
milestone. (C4) zone flavour authored now: `[text]` gains `zone.1..9`;
T1 authors `zone.1/2/3/9`.

**Behaviour drivers (binding, §25.2):** coupling = regen fields; discharge =
`[rules]` one-shot (`discharge_*` pin); armor/speed-below/atk-below/flee-on-hit/
grudge/resist = named fields; Rust flee = `[rules]` `SET_FLEE` `HP_BELOW 24`;
blind = `[rules]` `SET_BLIND` (`RES_BELOW 65`, `effect_b=50`, persistent);
ink = `[rules]` `SET_INK` (`ROUND_MOD` 3/0, persistent); decoy = `[rules]`
`MISS_STRIKE` (`FIRST_ROUND`, one-shot); **phasing is the sole VM exception**
(`F_PHASING` + §25.8 algorithm, no phase op). Every §25.6 effect op executes
(`MISS_STRIKE`, `ADD_SPEED`, `MULT_ATK` are implemented, not no-ops).
Thresholds are absolute integers (50% of 130 = 65), never percentages.

**VM correction (supersedes the first M8 draft):** ink and decoy are *rule
rows*, not flag+logic. `applyRules` runs once per round, so `SET_INK` +
`ROUND_MOD` fires once per matching round and the consumer randomises the
next action; `MISS_STRIKE` + `FIRST_ROUND`+one-shot fires round 1 only. The
landed `applyEffect` already sets `pending_ink`; the missing pieces are the
MISS_STRIKE implementation and the latch consumers. Phasing stays
algorithmic because the vocabulary has no phase op.

**Derelict row:** `id=17`, `family=13`, `role=4`, `zone_mask=256`,
`phase_mask=3`, `hp=300`, `resolve=0`, `speed=7`, `attack=10`, `subdue=-1`,
`flags=1`, `sale=0`, `respawn 20/20/40`, `counter_tool=1`; kill =
Plate×5/Gland×3/Glow×3/Glass×2/Coral×2; over = Plate×2/Gland×1.

**Corrections applied to the plan:** manual page 1 is M6-authored/M7-consumed
(pages 2–8 here); `error.*` is not authored (M7 owns the copy); journal key =
`journal.<def_index+1>` (boss = 19); H4 uses `journal_mask`, not a
`spd_revealed` field; zone flavour vocabulary added.

**Baseline (`0a0f8b9b`):** measured at this HEAD with seed v151
(`/tmp/seed151_build/zig1_5_clean`, md5 `a2fc81055dc1cb7a67099fe3934d22ee`):

```
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m8_t0 sh examples/z98/undersanded/tests/tier_m7_save.sh
```

`TIER_M7 PASS 126 passed / 0 failed`. M7 nests M1–M6, so `tier_m1_std.sh`
was not run separately. Nested: `TIER_M6 PASS 90 passed / 0 failed`;
`TIER_M5 PASS 57 passed / 0 failed`; `TIER_M4 PASS 47 passed / 0 failed`
(47/0, 1 evidence skip); `TIER_M3 PASS 65 passed / 0 failed` (65/0, 1
evidence skip); `TIER_M2 PASS 29 passed / 0 failed`; `TIER_M1 PASS`
(41/0, 0 evidence skips; the M1 line itself carries no counts).

### M9 amendment review (M8 Task 5)

Read `2026-11-12-undersanded-m09-pixel-tier-plan.md` against the landed M8
fight surface (`render_term.zig:112-401`, `nav.zig:261-388`,
`data.z98:133-182`) and spec §8.8/§26/§27/§36. Verdict: **amendment required**
— M9 is still fight-only (spec §36; plan Goal/Task 4), so the M8
dock/map/node/journal/help screens, zone flavour, and boss telegraph remain
terminal and need no art layout now. But the art fight screen must render six
M8 fight-surface facts the plan does not pin.

- **Hidden Speed / Sonar reveal.** M8 prints `SPD ??` unless
  `render_term.speedRevealed` is true (`render_term.zig:120-123`, `:385-390`):
  the `World.journal_mask` bit for `fight.def_index`, or
  `tool_active && tool == fight.TOOL_SONAR`. Amend M9 `layoutFight`/stats to
  carry the same state and reveal paths, with unit checks for hidden,
  journal-revealed, and Sonar-revealed Speed (only call/display
  `effectiveSpeed` when revealed). Otherwise §8.8/H4 regress in art mode.
- **Tool status line.** The terminal fight draws
  `TOOL <name> <kind> charge N broken yes/no active yes/no`
  (`render_term.zig:347-370`); the longest live form is 69 chars
  (`Bioluminescent Lure`, activated, charge 1). The §27 art layout names only
  a generic HUD `tool`; pin the full status in the layout (or state where it
  is dropped) and keep it within the 640 px / 8 px glyph = 80-column width.
- **Mid-fight help overlay.** M8 makes `?` work on every screen, including
  mid-fight (`nav.zig:289-298`), rendering `journal.helpPage(g.screen)`
  (`nav.zig:361-365`, `render_term.zig:1016-1021`). M9 must either draw the
  same overlay over the art fight or explicitly fall back to terminal; the
  current plan says only "wire art fight screen".
- **Zero-max Resolve bar (boss row).** M8 ships the Derelict with
  `resolve=0` (`data.z98:24`), and the terminal bar helper guards `max <= 0`
  before `value * width / max` (`render_term.zig:125-133`). M9 Task 3's
  fill/red-zone formulas and hp 0/half/max tests omit `max_res == 0`; add the
  guard and a boss-row bar case so the art Resolve bar cannot divide by zero.
- **Art subdue modal.** The fight surface early-returns into `renderModal` for
  `SCREEN_SUBDUE`/`SCREEN_SUBDUE_POST` (`render_term.zig:375-377`, copy/actions
  at `:323-345`). M9 Task 4 says only "wire art fight screen" and Task 3 only
  defines `layoutFight`; nothing pins an art modal layout or a terminal
  fallback. M9 must pin an art modal layout (or explicitly reuse the terminal
  modal) and test it.
- **`msgLine` sharing.** `msgLine` is private (`render_term.zig:174`), so the
  art renderer cannot call the terminal formatter directly. M9 must
  export/share the message text or duplicate the copy mapping
  deterministically, with a parity test-golden against `render_term`.

Checked, no amendment needed:

- **Fight log line lengths.** M9's 8 lines at 8×16 = 128 px inside the 140 px
  log band; 640 px = 80 glyph columns. All authored/dynamic M8 fight lines fit
  (longest fixed line 57 chars: Lure true-target; longest dynamic subdue line
  52; Ink 53), so the art log needs no wrapping or taller band once the
  message text is shared/duplicated (see `msgLine` sharing above).
- **Dock/map/node/journal/help geometry and zone flavour.** These M8 screens
  stay terminal in M9, and Task 5's M8 byte-identical `--dump-grid` goldens
  protect them. M9 implies no art dimensions for them; no layout change is
  needed now. If a later milestone adds art screens, it must reserve the
  journal text block/help page area then.
- **Boss telegraph / role.** "Hull 150+ recommended." is a node-screen string
  (`render_term.zig:799-801`) and boss fight UI/telegraph behavior is M11;
  M9 only needs the boss row's zero-Resolve guard, and `ROLE_BOSS=4` already
  renders as `boss` through `roleName` (`render_term.zig:164-172`).
- **Sonar / Lure / blind / ink / decoy / phase copy.** These M8 messages are
  already encoded in `MSG_*`/`msgLine` (`render_term.zig:253-295`), so no
  art-only text or width is required.

### M9 preflight (P27 amendments applied)

Kickoff rulings (spec §38 P27; user-authorized "3. A"):

- **PAL base = `std_gfx_pal` window/pump** (spec §23.1 is literal). px owns its
  own opaque `Gfx`, a 16bpp 565 `DDSCAPS_SYSTEMMEMORY` offscreen and a px-only
  GDI `StretchDIBits` fallback. `std_ddraw_pal.zig:199-301` is the typed
  signature source only; `std_gfx_pal` `Lock`/`Unlock`/`BltFast` placeholders
  (`:455`/`:462`/`:437`) get typed. `GetPixelFormat` is typed and 565/555 is
  queried at open.
- **Native gate split.** `sf/src/std_gfx_px_core.zig` is pure (no Windows
  includes): Surface/fill/blit/LUT/clip/dirty merge/bar math/framebuffer dump.
  `sf/src/std_gfx_px.zig` is the thin `std_gfx_pal` wrapper. Art goldens are
  core dumps; `<windows.h>` never enters a native TU (M3 proved the PAL is
  unlinkable with `-osl`).
- **`under.exe` becomes playable (option A).** One window. Dock/map/node/
  journal/help keep the existing 80×30 `render_term` Screens and are
  cell-blitted via `std_gfx`; the fight presents the px surface on the same
  window; switching happens only at fight boundaries. `std_gfx` gains
  `gfxNativeState` and px gains `gfxPxAttach` so the cell window/clipper/pump
  is shared (no second window). New `input.keyFromEvent`,
  `render_term.blitToGfx`, `nav.navRunGfx`. Desktop <16bpp → all-cell fallback
  (logged).
- **G7 folded into `gfxPxOpen`** (fixed 640×480 client, no resize/scale);
  **G8 = `gfxPxPresent`**. Spec §23.1 adds `gfxPxOpenMemory`,
  `gfxPxDump`, `gfxPxPollEvent/WaitEvent`.
- **`under.exe --perf`** writes frame-timing percentiles to `errors.log` (M16
  evidence; never a gate).
- **M8's six art facts are binding in M9:** hidden `SPD ??` unless journal bit
  or active Sonar (shared reveal helper), full tool status line, mid-fight `?`
  help overlay (or documented terminal fallback), zero-max boss Resolve guard,
  art subdue modal, exported `msgLine` + parity test.
- **Allowlist delta only what is used** (`StretchDIBits`; `SetWindowLongA` only
  if the fixed-size path needs it) — recorded here when implemented and gated
  by `check_win9x_imports.sh`. **Recorded M9 Task 2 delta:** GDI32 adds
  `StretchDIBits` (24-bit DIB px fallback), USER32 adds `SetWindowLongA`
  (standalone px fixed-size frame) and `IsWindowVisible` (probe visibility
  evidence). No `CreateDIBSection` was needed: the DIB pixels are a fixed
  module buffer passed to `StretchDIBits`. The typed surface `GetSurfaceDesc`
  query is a COM vtable slot, not a PE import.
- **D24/D25:** new atlas/table data uses explicit `[N]T{...}` literals; no
  array-returning APIs. (`examples/torrent_example_defects.md` D24/D25).
- **Tier split:** native core/art/loop tests + `tier_edit.sh` (byte-identical)
  = gate; px probe, `tier_edit_gui.sh`, Wine runs = SLOW evidence, loud skip.

Task 0 records the M8/`tier_edit` baseline at the amended HEAD before code.

### M9 quality cut (P28)

The final two M9 tasks are the tech-debt cut before M10/M13 (user-authorized):

- **Task 8 — smell removal (mechanical):** ids only in `def.zig`; `items.zig`
  owns tool/material ownership/kind; `paths.join` + `text_scan.zig` own the
  path/text primitives; dead/alias layers removed; `tests/quality_smells.sh`
  (grep + LOC) runs in the tier. Golden-identical.
- **Task 9 — structural refactor:** compiled content fallback generated from
  `data.z98` (`undtool --emit-fallback` + byte-equal diff gate; M13 authors
  once); `render_text`/`fight_rules`/`fight_tools`/`data_scan`/`data_load`/
  `save_scan`/`save_io` splits; renderers stop importing
  dock/economy/save_ux/journal/data and consume a prepared view struct.
  Golden-identical; any golden drift = STOP.
- Deferred: test-harness consolidation; PAL de-duplication.
- Task 5 fix round (review Important): share `input.filterKey` with
  `loop_gfx` (10/13/space parity; raw for lore) and update the obsolete
  `tests/tier_m1_std.sh` SLOW `under.exe` evidence to launch → window check →
  kill (loud skip without Wine/Xvfb).

#### Baseline + facts

Baseline at HEAD `32e85ba4c05695d20f14ad9b01d5ac2ff2d5b71c` (branch
`undersanded/m9`), seed v151 compiler `/tmp/seed151_build/zig1_5_clean`
md5 `a2fc81055dc1cb7a67099fe3934d22ee`:

```
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m9_t0_m8 sh examples/z98/undersanded/tests/tier_m8_content.sh
-> TIER_M8 PASS 52 passed / 0 failed
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m9_t0_edit sh examples/z98/z9edit/tests/tier_edit.sh
-> TIER_EDIT PASS (== tier_edit summary: 38 passed, 0 failed ==)
   lexer md5 3x: dcc81009e9a36c86e4d90e104c439871 (run1 = run2 = run3)
   compile max RSS: 5848 KiB
```

Facts verified in this tree:

- **Opaque `Gfx`.** `std_gfx.zig:17-18` states the opaque contract; private
  `GfxState` at `:69-79`, public `Gfx = struct { opaque: *GfxState }` at `:81`.
  No cell buffer or raw COM pointer is app-reachable.
- **PAL surface placeholders.** In `std_gfx_pal.zig` the vtbl slots are still
  `extern "stdcall" fn() void` for `BltFast` (`:442`), `GetPixelFormat`
  (`:456`, placeholder), `Lock` (`:460`), `Unlock` (`:467`). Typed already:
  `Blt` (`:440`, returns `u32`) and `Restore` (`:462`,
  `fn(iface: *void) u32`). Public: `State` (`:564`), `open` (`:1078`),
  `waitEvent` (`:1663`), `pollEvent` (`:1694`).
- **No px format today.** `makeSurface` (`std_gfx_pal.zig:779-795`) sets only
  `DDSD_CAPS` for the primary (`:782-783`) and
  `DDSD_CAPS|DDSD_WIDTH|DDSD_HEIGHT` + `DDSCAPS_OFFSCREENPLAIN` for the
  offscreen (`:785-786`); the calls are `:1059-1061`. Format fields exist in
  `DdSurfaceDesc2` (`:333-340`) but `zeroDesc` leaves them zero (`:365-372`),
  and the constants cover only `DDSCAPS_PRIMARYSURFACE`/`OFFSCREENPLAIN`/
  `DDSD_CAPS|HEIGHT|WIDTH` (`:64-68`). The surface is 32-bit
  (`std_gfx.zig:8`; `std_gfx_pal.zig:6-8`). px needs its own 16bpp 565
  offscreen created with `DDSD_PIXELFORMAT` + `DDSCAPS_SYSTEMMEMORY`, plus a
  typed `GetPixelFormat` query at open.
- **Allowlist delta is exactly the used symbols.**
  `scripts/win32_cross/check_win9x_imports.sh:34` GDI32 ends
  `... SelectObject SetBkMode SetTextColor TextOutA`; `:35` USER32 ends
  `... SetWindowTextA ShowWindow TranslateMessage UnregisterClassA UpdateWindow`.
  Neither list contains `StretchDIBits` or `SetWindowLongA`; add each only
  when the px code actually imports it, and keep the script green.
- **`render_term` art facts** (art rendering must match):
  - Hidden Speed: `speedRevealed` (`render_term.zig:120-123`) is the journal
    bit for `fight.def_index` or active Sonar; the `SPD ??` branch
    (`:385-390`) prints `??` when false and calls `effectiveSpeed` only when
    revealed.
  - Full tool status: `renderToolStatus` (`:347-370`) draws
    `TOOL <name> <kind> charge N broken yes/no active yes/no`; called on row 6
    (`:396`).
  - Subdue modal: `renderFrame` early-returns to `renderModal` for
    `SCREEN_SUBDUE`/`SCREEN_SUBDUE_POST` (`:375-378`); copy/actions at
    `:323-336` (`SUBDUE ATTEMPT`, chance row, Last Surge copy,
    `[A]ttempt   [F] Fight on   [Esc] Cancel`).
  - Zero-max bar guard: `barFill` returns 0 when `max <= 0 or width <= 0`
    before dividing (`:125-133`, guard `:126`); keeps the boss `max_res = 0`
    case safe.
  - `msgLine` is private (`render_term.zig:174`); M9 must export/share it (or
    duplicate it byte-identically) for the art log and a parity test.
  - Mid-fight help overlay: `nav.zig:289-298` handles `?` on every screen
    (including mid-fight) and any key dismisses it; `drawCurrent` renders the
    page first (`:361-365`). Art mode draws the same overlay or documents the
    terminal fallback.
- **D24/D25 guard.** New atlas/table data uses explicit `[N]T{...}` literals;
  no array-returning APIs. Reference: `examples/torrent_example_defects.md`
  (D24/D25).
- **Art font:** `font8x16.zig` is the public-domain IBM VGA/MCGA ROM 8x16 font `VGA8.F16` (source URL and sha256 in the file header).

### M10 amendment review (M9 Task 7)

Read `2026-11-12-undersanded-m10-assets-pipeline-plan.md` against the landed
M9 interfaces (`sf/src/std_gfx_px_core.zig:21-27` `Sprite`, `:134-201`
`pxCoreBlit/BlitPart`, `:318-329` memory `gfxPxBlit/BlitPart`;
`render_art.zig`; `tests/px_test.zig:35` art golden; `tests/tier_m9_px.sh`)
and spec §23.1/§30/§35. Verdict: **amendment required**. The `.ZSP` header
already fits `Sprite` (`w/h u16 LE` widen to `u32`, `key u8`, one `ramp u8`)
and `pxCoreBlitPart` already does indexed→565 via `lut[]` with key skip, so M9
needs no code change. But M10 does not yet pin recolor derivation, the
manifest/recolor ledger, canonical-RLE re-encoding, the missing
`--validate-assets` hook, or the art-golden re-pin.

**1. Pin the recolor LUT API and ledger (blocking).** M10 says "ramp
assignment" but the decoder contract has no recolor path. Add to `zsp.zig`:

```zig
pub fn zspRecolorLut(out: *[256]u16, base: *const [256]u16,
                     from_ramp: u8, to_ramp: u8) void
```

Exact rule: copy `base` to `out`; require `from_ramp <= 15`, `to_ramp <= 15`,
`from_ramp != to_ramp`, and reject `from_ramp == 0` for creature recolors
(ramp 0 is the outline/UI ramp); for every `i < 255` with
`i >> 4 == from_ramp`, set `shade = i & 15` and
`out[i] = base[to_ramp * 16 + shade]`; when `to_ramp == 15 and shade == 15`
use `base[254]` because index 255 is the key (ramp 15 has only 15 usable
shades); always leave `out[255] = base[255]`. Recolor uses the same base
pixels: `Sprite{ .idx = base.idx, .lut = out, .w = base.w, .h = base.h,
.key = base.key }`, with one 512-byte LUT per loaded variant. No new `.ZSP`
per recolor.

`assets.man` must carry both asset and variant records (exact line forms):
`A <name8.3> <kind> <w> <h> <encoded_bytes> <allowed_ramps_csv>` and
`V <variant_id> <base8.3> <from_ramp> <to_ramp>`. `A.name8.3`, `V.base8.3`,
and the `F` name are checked as lowercase 8.3 (≤8-char base, ≤3-char
extension, no spaces); the full `A` list is exactly the 26 files `eel00
tuna00 crab00 jelly00 barn00 anem00 ray00 squid00 angler00 wrasse00 boss00
bg_a bg_b bg_c bg_d bg_dock boat00 fig_merm fig_angl fig_krak flag_pen
flag_ref flag_trn dec_barn dec_sqid dec_boss`, plus `F font8x16 95 16`.
`V.variant_id` is a symbolic id, not a filename. The validator must require
every `V.base8.3` to be an `A` row, `from_ramp` to equal that row's `.ZSP`
header ramp, every demo def to have exactly one mapping (base defs map to
their `A` row, recolors to their `V` row), and no orphan/duplicate variants.

Pin the actual mapping (def id -> base, from -> to); base defs are identity
rows and get no `V`: id1->eel00, id4->tuna00, id7->crab00, id8->jelly00,
id9->barn00, id10->anem00, id13->ray00, id14->squid00, id15->angler00,
id16->wrasse00, id17->boss00 (Armor, see below). The six non-flex recolors:
id2 eel00 6->1 (Mystic Electric Eel), id3 eel00 6->5 (Mileel), id5 tuna00
7->14 (Rust Tuna), id6 tuna00 7->10 (Tunisteel), id11 crab00 8->11 (Coral
Crab), id12 jelly00 9->5 (Abyssal Lantern-Jelly). Flex recolors: id18 anem00
11->5 (Anemoniacus), id19 tuna00 7->1 (Freezing Perch, icy). Base ramps from
§30: eel00=6, tuna00=7, crab00=8, jelly00=9, barn00=10, anem00=11, ray00=12,
squid00=13, angler00=14, wrasse00=15.

Boss identity contract (option A: Armor = base, no `V` row). `boss00`
header.ramp = 10 (Armor); `id=17` maps directly to `A boss00` and has no `V`
row. Four non-identity boss `V` rows use `base8.3=boss00`, `from_ramp=10`:
`boss00:sliver 10->2`, `boss00:hoard 10->4`, `boss00:drown 10->13`,
`boss00:blur 10->5`. Thus the boss has five identities (base/Armor + four
`V` rows), all `from_ramp != to_ramp`; the validator must not create an
identity `V` row for id=17 or Armor.

Boat paint uses the same helper, not a new asset: re-blit `boat00.idx` with a
paint LUT (`from_ramp` = hull ramp, `to_ramp` = cosmetic paint ramp) clipped
to the authored hull rect via `pxCoreBlitPart`/`gfxPxBlitPart`; record the
hull rect in NOTES. M11's `base → paint → decal → figurehead → flag` order
then needs no new pixel data.

**2. Make canonical RLE an actual check.** M10 Task 1 currently checks only
"counts 1–255 within bounds"; that accepts non-canonical runs and lets
byte-exact goldens drift. Add `zspCanonicalEncode(pix, w, h, out) usize` (one
run per maximal stretch; for a stretch >255 emit greedy 255-byte runs, then
the remainder 1..255) and have `validateAsset` re-encode the decoded pixels
and byte-compare the data section. The decoder golden and regeneration recipe
then share one canonical rule.

**3. Fix decoder/validator sequencing and pin the output contract.** The
decode golden belongs to Task 2's `zsp.zig` unit test; File Structure line 23
also gives `validate_assets.zig` a "decode golden compare", but Task 1
precedes Task 2. Move `zsp.zig` before `validate_assets.zig` or move that
check to Task 2; `validate_assets.zig` must import the one decoder, never
duplicate it. Pin: success sets `sprite.w/h` from the header, `sprite.idx = pix.ptr`,
`sprite.lut = out_lut.ptr`, `sprite.key = header.key`,
`pix_len.* = w*h`; requires `pix.len >= w*h`; fills all 256 `u16` from the
512-byte embedded palette (`flags == 0`, `reserved == 0`); on any failure
returns false without writing outside `pix`. Caller/arena owns both `pix` and
`out_lut`; the decoder never allocates.

**4. Add the missing `--validate-assets` hook; no `--emit-*` now.** This tree
has no such dispatcher case (`undtool.zig:416-` parses only
`--sim/--replay/--test-rules/--dump-grid/--dump-defs/--save-roundtrip/
--play/--fight/--screen/--creature/--seed/--hull`). M10 must add
`--validate-assets <manifest> [assets_dir]` to `undtool.zig` (exit 0 valid,
2 usage/invalid as existing `fail`) and list `undtool.zig` in the M10 file
structure; `undtool_native.zig` already forwards. No `--emit-*` is needed by
M10: `--emit-fallback` is the unlanded M9 Task 9 content hook, not assets.

**5. Re-pin the art golden once.** `art_fight.golden` is the M9 stand-in
checksum (`px_test.zig:35`), so M10 Task 4's sprite wiring necessarily changes
it. Regenerate it exactly once with the same `goldenFight` fixture (seed 98,
def 0) in that commit, update the `tier_m9_px.sh:12/:287` "never regenerated"
comments to say M10 re-pinned it, and have M10 Task 5 assert the art golden
plus M8/M9 terminal `--dump-grid` goldens byte-identical. Otherwise M10 turns
the M9 tier red. Keep `render_art` pure: load `assets/out/*.zsp` through a
small file/arena loader (new `assets.zig`, or equivalent) and pass decoded
`Sprite`s in; no file I/O in `render_art`.

**6. Manifest/font and budget accounting.** `font8x16` is landed compiled code
(`font8x16.zig`, 95×16 = 1,520 bytes), not a `.ZSP`; either drop it from
`assets.man` or add an explicit non-`.ZSP` `F font8x16 95 16` record and
never expect `font8x16.zsp`. Compute the gate from the manifest: indexed
bytes = sum of `w*h` over distinct `A` `.ZSP` rows (recolors and boss ramps
must not multiply base pixels), LUT bytes = 512 × `A` rows + 512 × `V` rows.
Gates: indexed ≤1.35 MB; indexed + LUTs ≤2 MB sprite arena (§35); each
background encoded ≤120 KB; demo RLE disk ≤400 KB (spec §35's 300–400 KB
range, not the plan's "≈300 KB").

### M9 Task 8 ownership map (P28)

Mechanical smell cut; all M1–M9 goldens stay byte-identical.

- **IDs:** `NAV_*`, `SCREEN_*` (including `SCREEN_W/H`), `MSG_*`, `OUT_*`,
  `TOOL_*` (ids and kinds), `UNLOCK_*`, `NO_FIGHT` live only in `def.zig`.
  Consumers spell `def.<ID>`; no aliases or duplicates remain.
- **Tools:** `items.zig` owns `toolKind`, `isRigged`, `isActivated`,
  `toolOwned` (owned-bit keyed by tool id). `tools.zig` keeps its public API
  and delegates; `dock.zig`, `expedition.zig`, `render_term.zig`, and tests
  consume `items`.
- **Paths/text:** `paths.join(dir,name,out)` is the one platform-separator
  join for saves/config (`persist.zig`, `save_ux.zig`); `paths.pathJoin83`
  stays for 8.3 asset names. `text_scan.zig` owns `stripCR`, `trimSpaces`,
  `findEq`, `appendText`, `appendInt`, `appendUint`; `data.zig`,
  `persist.zig` (Buf wrappers only format digits via `text_scan`),
  `save_ux.zig`, `nav.zig`, `perf.zig`, and `undtool.zig` consume them.
- **Allowed dependency direction:** domain/logic modules (def, world, fight,
  expedition, dock, items, tools, data, persist, text_scan, paths) never
  import render modules. Renderers (`render_term`, `render_art`, `loop_gfx`)
  may import domain modules. IDs flow one way from `def`.
- **Content source:** `data.z98` remains the authored content source; Task 9
  owns generating the compiled-in fallback and any split/decoupling.
- **Gate:** `tests/quality_smells.sh` (grep + LOC, shell only) runs as a
  required case in `tests/tier_m9_px.sh`.

### M9 Task 9 phase 1: generated fallback + module splits

Behaviour-preserving structural cut; all M1–M9 goldens stay byte-identical.

- **Content single source:** `undtool --emit-fallback <outdir>` loads
  `data.z98` and writes `<outdir>/fallback_rows.zig` (deterministic; no
  timestamps). The checked-in `fallback_rows.zig` is that output;
  `creatures_t1.zig` and `tables_t1.zig` consume it and keep their public API
  (`DEFS`, `defAt`, `defCount`, `rules`, `rows`, `tools`, `upgrades`,
  `cosmetics`, `zoneCost`, `zoneIsBoss`, override behavior). `tests/tier_m9_px.sh`
  regenerates twice, proves determinism, and `cmp`s against the checked-in file.
- **Splits:** `render_text.zig` owns the cell canvas + log/tool/modal/help copy
  (render_term and render_art import it); `fight_rules.zig` + `fight_tools.zig`
  own derived-stat/effect math and equipped-tool predicates; `data_scan.zig` +
  `data_load.zig` split the scanner and loader (`data.zig` is the hub);
  `save_scan.zig` + `save_io.zig` split the read path and image builder
  (`persist.zig` is the hub and keeps the `fs_*` seams).
- **Z98 note:** aliases to functions (`pub const f = sub.f`) emit invalid C
  globals in this compiler, so hubs use thin forwarding wrappers; constants and
  array values still alias directly. Array sizes in `data_scan` use `ROW_MAX`
  (D27); this compiler is import-order sensitive, so keep nav's `data` import
  before `render_term`.

## M10 preflight (P29 rulings applied)

- **Palette contract:** anchors at shade indices **0/5/10/15**; linear 8-bit
  interpolation with integer round-to-nearest; RGB565 round-to-nearest. Index
  255 is the key, so ramp 15 has 15 usable shades; recolor `15/15` uses
  `base[254]`.
- **Boss:** `boss00` is re-authored at **96×96** with header ramp **10**
  (Armor). `id=17` maps to `A boss00` with no V row; four boss V rows are
  `10→2` (sliver), `10→4` (hoard), `10→13` (drown), `10→5` (blur). The
  available 160×160 ramp-14 boss SVG is not the M10 source; do not copy it.
- **Manifest:** exactly 26 A files + 12 V rows + `F font8x16 95 16`; A is the
  only indexed-byte source, V adds a 512-byte LUT. The exact A/V ledger and
  allowed ramps are in the M10 plan Global Constraints.
- **Scope:** M10 wires creature sprites + one resident zone background into the
  art fight and re-pins `art_fight.golden` once. Boat render, overlays, and the
  score screen stay M11. `font8x16.zig` already exists (M9); verify provenance,
  do not re-import.
- **Order:** `zsp.zig` (decoder + `zspRecolorLut` + `zspCanonicalEncode`)
  lands before `validate_assets.zig`; the validator re-encodes and byte-compares,
  checks embedded palette equality, exact A/V/F ledger, per-asset allowed
  ramps, and def→base/V coverage.
- **Budget:** indexed (distinct A rows) ≤1.35 MB; indexed+LUTs ≤2 MB; each
  background encoded ≤120 KB; demo RLE disk ≤400 KB.

### M10 Task 0 preflight — expected A table, ledger, budgets

Baseline at `7c2d6901` (branch `undersanded/m10`): `TIER_M9 PASS 67/0`
(1 Wine evidence skip), log `/tmp/m10_base.log`. Task 0 changes only this file
and creates the empty `assets/` + `assets/out/` skeletons; no product code, no
plan/spec edit, no side fix.

**Palette contract (P29, unchanged).** Each ramp anchors at shade indices
**0/5/10/15** (Dark/Mid/Light/Hi). Intermediate shades are 8-bit linear
interpolation with integer round-to-nearest:
`c(i) = (c0*(a1-i) + c1*(i-a0) + (a1-a0)/2) / (a1-a0)`. RGB565 uses
round-to-nearest: `r5=(r*31+127)/255`, `g6=(g*63+127)/255`,
`b5=(b*31+127)/255`. Index **255 is the transparent key**, not ramp-15
shade-15; ramp 15 has 15 usable shades, recolor `to_ramp==15 && shade==15`
uses `base[254]`, and `out[255] = base[255]` always.

**Boss contract.** `boss00` is **96×96** with header ramp **10** (Armor);
`id=17` maps directly to `A boss00` with **no** V row. Four boss V rows use
`base8.3=boss00`, `from_ramp=10`: `boss00:sliver 10->2`,
`boss00:hoard 10->4`, `boss00:drown 10->13`, `boss00:blur 10->5`. There is no
identity boss V row. The available 160×160 ramp-14 boss SVG is **not** the M10
source and must not be copied.

**Expected A table (validator `AssetSpec`).** These values are hardcoded in
`validate_assets.zig`; the manifest is never trusted for them. `kind` tokens
pinned for Tasks 2/3 are `creature`, `bg`, `boat`, `overlay`.
`allowed_ramps_csv` is decimal ramp indices, comma-separated, no spaces; it is
the union of ramps used by the source fills plus the mandatory stage-5
ramp-0/shade-0 outline for alpha sprites (backgrounds are opaque and get no
outline). Source fills came from the read-only ignored document
`/workspace/znineeight/examples/undersanded_assets.txt` (not added or committed).

| A name | kind | w | h | allowed_ramps_csv |
| :--- | :--- | --: | --: | :--- |
| `eel00` | creature | 96 | 96 | `0,6` |
| `tuna00` | creature | 96 | 96 | `0,7` |
| `crab00` | creature | 96 | 96 | `0,5,8` |
| `jelly00` | creature | 96 | 96 | `0,5,9` |
| `barn00` | creature | 96 | 96 | `0,10` |
| `anem00` | creature | 96 | 96 | `0,4,11` |
| `ray00` | creature | 96 | 96 | `0,3,12` |
| `squid00` | creature | 96 | 96 | `0,13` |
| `angler00` | creature | 96 | 96 | `0,4,9,14` |
| `wrasse00` | creature | 96 | 96 | `0,15` |
| `boss00` | creature | 96 | 96 | `0,2,4,10` |
| `bg_a` | bg | 640 | 300 | `0,1,14` |
| `bg_b` | bg | 640 | 300 | `0,1,6,8,14` |
| `bg_c` | bg | 640 | 300 | `0,1,3,5,6,10,15` |
| `bg_d` | bg | 640 | 300 | `2,4,10,14` |
| `bg_dock` | bg | 640 | 300 | `0,1,2,4,10,14` |
| `boat00` | boat | 200 | 150 | `0,1,10` |
| `fig_merm` | overlay | 64 | 64 | `0,14` |
| `fig_angl` | overlay | 64 | 64 | `0,4,14` |
| `fig_krak` | overlay | 64 | 64 | `0,4` |
| `flag_pen` | overlay | 64 | 64 | `0,9,14` |
| `flag_ref` | overlay | 64 | 64 | `0,5,8,14` |
| `flag_trn` | overlay | 64 | 64 | `0,6,10` |
| `dec_barn` | overlay | 64 | 64 | `0,10` |
| `dec_sqid` | overlay | 64 | 64 | `0,13` |
| `dec_boss` | overlay | 64 | 64 | `0,2,14` |

Notes on the derivation (Task 3 must author/verify per §30; Task 0 does not
change source art):

- `boss00` is the required 96×96 ramp-10 re-authoring: the ramp-14 body fills
  become ramp 10, the sensor eye stays ramp 2, the amber lamps stay ramp 4, and
  outline stays ramp 0. Do not carry ramp 14 into the asset.
- `dec_barn` (`#A8B2BA`, `#3A4248`) and `dec_sqid` (`#CCE4F4`, `#44607A`) have
  no source stroke; ramp 0 is allowed for the uniform stage-5 outline.
- `bg_d` uses only ramps 2/4/10/14; it has no ramp-0 fill, so ramp 0 is not in
  its allowed set.
- Source-vs-plan deviations to resolve in Task 3 (recorded, not fixed here):
  `bg_dock.svg` is authored 640×480 with 17 unique colours while the plan/spec
  require 640×300 / ≤8 colours; `bg_b.svg` has 10 colours and `bg_c.svg` has 9
  (both must drop to ≤8); `boat00.svg` uses `#D8E2EA`, which is not a locked
  palette hex (ramp-0 hi is `#9AAABA`), so it must snap to a locked ramp-0
  shade; `boat00.svg` portholes are `<circle>` and must become 16/12/8-sided
  polygons. The allowed sets above are safe supersets for those corrections.
- **Source key-colour collision (must fix in Task 3).** `wrasse00` source
  fills/eyes and the `bg_c` glow rectangles use `#6AE0C0`, which is ramp-15 Hi
  = shade 15 = index 255 = the transparency key. The validator's "allowed
  ramps ∪ key" rule cannot catch an opaque key-coloured source fill. Remap or
  re-author those pixels to a non-key shade (shade <=14; recolor `15/15` uses
  `base[254]`). The allowed ramp sets are unchanged.

**A/V/F ledger (binding).**

- A rows: exactly the 26 names in the table above (11 creature bases, 5 demo
  backgrounds, `boat00`, 9 cosmetic overlays).
- V rows: exactly 12. Non-flex: `id2 eel00 6->1`, `id3 eel00 6->5`,
  `id5 tuna00 7->14`, `id6 tuna00 7->10`, `id11 crab00 8->11`,
  `id12 jelly00 9->5`. Flex: `id18 anem00 11->5`, `id19 tuna00 7->1`.
  Boss: `boss00:sliver 10->2`, `boss00:hoard 10->4`, `boss00:drown 10->13`,
  `boss00:blur 10->5`.
- F row: `F font8x16 95 16` (not a `.ZSP`; never expect `font8x16.zsp`).
- Base identity rows (no V): `id1->eel00`, `id4->tuna00`, `id7->crab00`,
  `id8->jelly00`, `id9->barn00`, `id10->anem00`, `id13->ray00`,
  `id14->squid00`, `id15->angler00`, `id16->wrasse00`, `id17->boss00`.
- Every demo def has exactly one mapping (identity A or one V); every V base is
  an A row; `from_ramp` equals the base `.ZSP` header ramp; no orphan or
  duplicate V. `A` is the only indexed-byte source; each `V` adds only a
  512-byte LUT.

**Budgets (binding).** Indexed bytes = `sum(w*h)` over distinct A rows
(recolors/boss V rows never multiply base pixels). With the table dimensions:
11×96×96 = 101,376; 5×640×300 = 960,000; 200×150 = 30,000; 9×64×64 = 36,864;
total **1,128,240 B (~1.08 MiB) ≤ 1.35 MB**. LUT bytes = 512×(26 A + 12 V) =
**19,456 B**; indexed + LUTs = **1,147,696 B (~1.09 MiB) ≤ 2 MB** sprite
arena. Each background encoded ≤120 KB; demo RLE disk ≤400 KB; both measured
after Task 3 conversion. (For reference, §35's roll-up adds font 12 KB and UI
chrome 60 KB to reach ~1.2 MB indexed + ~6 KB of V LUTs.)

**P19 — no committed tooling outside Z98 + shell.** The SVG→`.ZSP` converter is
transitory and uncommitted; it never enters the repo and is never a build/test
dependency. Artifacts of record are the SVG sources, the `.ZSP` files, and
`assets.man`; CI's only asset gate is the committed Z98
`undtool --validate-assets`.

**Regeneration recipe (stub; one paragraph, incl. canonical RLE rule).**
Rasterize each SVG at its declared target size 1:1 with `rsvg-convert` (no
resampling), composite on ramp-0 shade-0 and map `alpha<128` to index 255,
enforce the 1px ramp-0/shade-0 outline around the alpha mask, assert every
pixel is inside the asset's allowed ramps ∪ key, then encode canonical RLE —
one run per maximal stretch, count 1..255, greedy 255 split for longer
stretches — into the `.ZSP` header (`ZSP1`, w/h u16 LE, key u8, ramp u8,
flags=0, reserved=0) + 512-byte RGB565 palette + data runs. The converter is a
throwaway host script; `undtool --validate-assets` re-decodes, re-encodes and
byte-compares the data section, so the canonical rule is the single contract.

**Font verification (do not re-import).** `font8x16.zig` is landed and
verified: `GLYPH_COUNT = 95`, `GLYPHS = [95][16]u8` (95 glyph rows, each
exactly 16 bytes), ASCII 32..126, 8×16, MSB-left. Provenance recorded in its
header: IBM VGA/MCGA ROM 8×16 font, file `VGA8.F16` from VileR's public-domain
VGA text-mode font collection (`FONTS/PC-IBM/VGA8.F16`), URL
`https://raw.githubusercontent.com/viler-int10h/vga-text-mode-fonts/master/FONTS/PC-IBM/VGA8.F16`,
sha256 `a8bad6fd78475a6bc2a05438c19207a9bb8c0f4f4099f60384e158cdc3eba580`.
No font was generated or re-imported in M10.

**Scope.** M10 wires creature sprites + one resident zone background into the
art fight (backgrounds are wired in M10). Boat render, cosmetic overlays, and
the score screen stay **M11**; `boat00` is authored/validated in M10 but not
rendered. `render_art` stays pure (no file I/O). `art_fight.golden` is re-pinned
exactly once in Task 4 and the M9 tier comment is updated to say M10 re-pinned
it; terminal/M8/M9 `--dump-grid` goldens stay byte-identical.

**Skeletons.** `assets/` (SVG sources) and `assets/out/` (`.ZSP` outputs) are
created empty in this task; contents land in Task 3.

### M10 Task 3 — demo art set, corrections, style sign-off

**Artifacts.** `assets/` now holds all 26 authored SVG sources; `assets/out/`
holds the 26 matching `.zsp` files; `assets/assets.man` is the exact 26 A +
12 V + `F font8x16 95 16` ledger. No converter, script, or `.py` file is
committed (P19).

**Conversion provenance (transitory, uncommitted).** `rsvg-convert` was not
available, so the host used ImageMagick 6 `convert -background none +antialias`
with raw RGBA output at each SVG's declared 1:1 size (no resampling). The
throwaway script lived only in `/tmp`; it mapped `alpha<128` to index 255,
enforced the 1px ramp-0/shade-0 outline on every alpha sprite's mask, asserted
every non-key pixel was inside that asset's allowed ramps, and wrote canonical
RLE (one run per maximal stretch, 1..255, greedy 255 split) into `ZSP1` +
16-byte header + 512-byte RGB565 palette + runs. `+antialias` produced only
exact palette colours (binary alpha), so no blend/fringe pixels reached the
encoder. `undtool --validate-assets` re-decoded, re-encoded and byte-compared
the result: exit 0.

**Source corrections applied.** `boss00` is a fresh 96×96 ramp-10 re-authoring
(outline 0, body 10, sensor eye 2, lamps 4; the 160×160 ramp-14 source was not
used). `bg_dock` is re-authored at 640×300 with 7 colours. `bg_b` drops to 8
colours (the extra ramp-6 band merges into ramp 1; ramp-8 highlights replace
the ramp-8 Hi speckles). `bg_c` drops to 8 colours and its `#6AE0C0` glow
rectangles become `#5DD5B5` (ramp-15 shade 14, non-key). `wrasse00`
fills/eyes likewise move from key `#6AE0C0` to `#5DD5B5`. `boat00` snaps the
off-palette `#D8E2EA` highlight to ramp-0 Hi `#9AAABA` and replaces the three
porthole circles with 16/12/8-sided polygons.

**Side-by-side style sign-off.** The 11 bases were reviewed together as one
set (decoded `.zsp` pixels, six per row): eel00, tuna00, crab00, jelly00,
barn00, anem00, then ray00, squid00, angler00, wrasse00, boss00. They share the
same 1px ramp-0 silhouette weight, flat banded shading, centred 96×96 mass,
and a consistent eye/feature scale; the gray ramp-10 Armor boss reads as the
same set while staying distinct from the ten coloured bases. No base was
regenerated; style set **signed off**.

**Budgets (measured after conversion).** Indexed = 1,128,240 B; LUTs =
512×(26+12) = 19,456 B; indexed + LUTs = 1,147,696 B ≤ 2 MB. Each background
encoded ≤ 6,044 B (bg_d) ≤ 120 KB. All 26 A files total 62,956 B encoded
≤ 400 KB. Validator rc 0 on the real manifest + `assets/out`.

### M11 amendment review (M10 Task 6)

Reviewed `2026-11-12-undersanded-m11-boss-score-plan.md` at `4e2c6a4a`
against the M10 artifacts and spec §15/§19/§30. Verdict: **amendment
required** for M11's file-list/bookkeeping gaps; **no boss or score design
change** is needed, and the plan's boss/boat/score ownership matches the
landed M10 split. The required amendments and plan-text clarifications are
recorded below.

**Boss contract confirmed.** `assets/out/boss00.zsp` header is **96×96**,
key 255, ramp **10**; `assets/assets.man` has
`A boss00 creature 96 96 2250 0,2,4,10`, and exactly four boss V rows:
`boss00:sliver 10->2`, `boss00:hoard 10->4`, `boss00:drown 10->13`,
`boss00:blur 10->5`. There is no boss identity V row: `id17` maps to
`A boss00` (Armor) directly. The five identities are therefore base/Armor
plus the four V recolors, not five V rows. `validate_assets.zig` pins the
same ledger, and `assets.zig` decodes the base plus all four boss LUTs into
the asset arena.

**A/V manifest availability.** `assets.man` is committed with the exact
26 A + 12 V + `F font8x16 95 16` ledger. All M11-consumed names/ramps are
present: `boss00` (ramp 10), its four V rows, `boat00` (200×150, header
ramp 1, allowed `0,1,10`), and the nine 64×64 cosmetic overlays
(`fig_merm`, `fig_angl`, `fig_krak`, `flag_pen`, `flag_ref`, `flag_trn`,
`dec_barn`, `dec_sqid`, `dec_boss`). `assets.zig`'s `A_NAMES` pins the
same order. M11 should note the loader currently exposes `spriteForDef`
only; boss V rows have symbolic ids (`var_def_ids = -1`), so
`spriteForDef(17)` always returns Armor, and the overlays have no
name/index accessor. **Amendment required:** M11 Task 4 needs boss-variant
and overlay sprites, so the M11 plan must add `assets.zig` to its File
Structure (or pin an equivalent accessor contract). This is an M11 plan
file-list gap, not an M10 data gap.

**Boat/score ownership confirmed.** `assets/out/boat00.zsp` and the nine
overlay `.zsp` files are committed and validated. M10 wires only creature
sprites plus the resident zone background: `render_art.ArtAssets` carries
only `bg`/`sprite`, `loop_gfx.artView` only calls `ensureBackgroundZone` +
`spriteForDef`, and `boss.zig`/`score.zig` do not exist yet. Boat render,
the blit order (base -> paint ramp -> decal -> figurehead -> flag), the
overlays, the boss screen, and the three-panel score/Field Record remain
M11-owned.

**Boat paint amendment (M11).** The authored `boat00` outer hull body bbox is
**x=30, y=42, w=153, h=67** (inclusive coordinates). Hull paint swaps the
hull **ramp-0 shades 5/10/15** only (outline shade 0 and porthole ramp 1
stay). The source mapping is **not** a plain `from_ramp`/`to_ramp` for all
three paints: **Abyss Teal maps to ramp 1**; **Foam White** and
**Leviathan Black** are **ramp-0 light/dark shade remaps**, so M11 must pin
the exact shade LUT before Task 4. This is an M11 amendment, not a design
change now.

**M11 plan text: required amendments + stale/contradictory items (no design
change).**

- The plan's "`boss00` sprite × 5 ramp recolors" and "boss screen (5 ramp
  recolors)" are realized by the base/Armor row plus four V rows (above).
  Treat Armor as the identity base, not a fifth V row.
- The architecture line says `boss_variants_seen`, `boss_kills`, and
  `runReset` are "persisted via M7". `boss_variants_seen`/`boss_kills` (and
  the Field Record/Last Run rows) are persisted by M7 (`save_io.zig`/
  `save_scan.zig`); `runReset` is an M5 `world.zig` function, not a saved
  field. M11 Task 0 already states the correct `runReset` check.
- M11's File Structure lists `boss.zig`, `score.zig`, `render_art.zig`,
  `render_term.zig`, tests/goldens but not `assets.zig`. **Amendment
  required:** add `assets.zig` (or pin an equivalent accessor contract),
  because current `spriteForDef(17)` returns only the base/Armor boss, boss
  V rows parse with `def_id=-1`, and overlays have no name/index accessor;
  M11 Task 4 needs boss-variant and overlay sprites.
- Tiebreak reminder (not a contradiction): `World.boat` indices are H=0,
  S=1, C=2, O=3, P=4 (`world.zig`), while the required variant tiebreak is
  H>P>C>O>S. M11's pinned helper must encode the tiebreak order explicitly,
  not scan `boat[0..4]` or max the array.

Task 0's existing-state checks are already true in the committed tree:
`data.z98` id17 has `subdue_chance=-1`, HP 300, Speed 7, Attack 10, and
respawn kill/overkill 20/40; `def.World` already carries
`boss_variants_seen`, `boss_kills`, `field_record_written`, `field_record`,
and `last_run`.

## M10.1 preflight

Baseline at `5c8597f1` (branch `undersanded/m10.1`), compiler
`/tmp/seed151_build/zig1_5_clean` (seed v151), md5
`a2fc81055dc1cb7a67099fe3934d22ee`:

```
TIER_M10 PASS 71 passed / 0 failed
TIER_EDIT PASS 38 passed / 0 failed
```

Task 0 changes only this file. No product code, plan, spec, test, or golden is
edited. Console boot is recorded here as a test-only ruling, not fixed.

**P30 M10.1 UX rulings (user-authorized).** (1) one M10.1 milestone covers all
UX tasks; (2) `undtool.exe --play` may skip boot — it is test-only;
`under.exe` is the real game; record, do not fix; (3) subdue success always
shows `NAV_SUBDUE_INTRO` and `[C]ontinue`; settlement keys are **1/2**, never
R/S; (4) one-action status line in terminal and window row 29, exact copy in
§7.1; (5) help pages 1–9 with the §7.1 page map, `[?]` on every screen,
`[J]ournal` on dock/field; (6) lore wraps, save-error `[F]resh` confirms erase;
(7) silent mechanics get visible feedback (rough sleep, wariness, grudge, rare
chance, lockout, Heavy, sale, respawn, phase); (8) art subdue intro is a modal
over the last fight frame; (9) tool/upgrade/cosmetic effects get in-game copy;
(10) art polish, Esc menu (M12), boss journal wiring (M11), `legend.1/2` and
`zone.4..8` (M13/M16) stay deferred.

**Status-line rule (§7.1).** Every field action leaves a one-line result; no
screen change is unexplained. The status line is identical in terminal and
window: terminal prints it after the frame; window renders it on cell row 29.
It lives for one action and is cleared at the start of the next key, including
no-ops. A subdue success is an explicit intro, not an immediate screen swap;
art mode draws it as a modal over the last fight frame. The fight log remains
the in-fight record; the status line never overwrites a live art log.

**Subdue flow / settlement (§7.1, §9.3, §9.7).**

1. `NAV_SUBDUE_INTRO` — art: modal over the last fight frame; cell: full screen:
   `SUBDUED <name>` / `Secured: <parts>` / `[C]ontinue`.
   Only `C`/`c` advances. `1`/`2`/`R`/`S` and other keys do nothing.
2. `NAV_SETTLE` — header `UNDERSANDED  SETTLE`:
   `Subdued <name>` / `Secured: <parts>`
   `[1] Release - parts kept; rare chance +8 where rares exist (cap +40); returns +15 Resolve`
   `[2] Sell - parts kept; +<sale> coins`
   Keys are **1/2**, never `R`/`S`: node `R`=Rest and `S`=Surface must not
   collide with an irreversible choice. No stale Rest hint.
3. After the choice, one status line:
   `Released <name> - parts kept; +15 Resolve next time.`
   `Sold <name> for <sale> coins - parts kept.`

The §9.3 rare/named subdue modal keeps HP/Resolve/Hull visible and states
`+25% Resolve, +25% Attack, +2 Speed (cap +6)`; `[A] Attempt`, `[F] Fight on /
decline`, `[Esc] Decline` (F and Esc are identical, consume no RNG, and record
as `decline`). If Thrash is live when declining, log *"You hold off. Its will
begins to recover."* §9.7: Release = +8 pp node rare chance per release, cap
+40 pp, resets on a rare encounter in that node; the creature returns warier at
the next fight only (`res`/`max_res` +15, then the wary bit clears). Sell pays
its sale price; normal renewal. Parts are kept either way; zones with no rares
(the tutorial zone) get no rare effect.

**Exact §7.1 field status copy.**

| Event | Copy |
| :--- | :--- |
| Depart | `Departed to <zone> - travel <t> out, <t> back (+1 depart action).` |
| Hunt kill | `Killed <name>.` (node `Secured:` line carries the parts) |
| Hunt overkill | `Overkilled <name> - the rarest line is ruined.` |
| Creature flee | `The creature fled - no loot; it renews.` |
| Player flee | `You fled - no loot; returned to dock.` |
| Hull 0 | `Emergency ascent - Hull 0; returned to dock.` |
| Node Rest | `Rested at the node: +<n> Hull.` |
| Rough sleep | `Rough sleep (<condition>): <effect>.` |
| Dock Rest | `Rested at dock: +<n> Hull.` |
| Surface | `Returned to dock - travel <t> phases.` |
| No fights | `No fights left - surface or rest.` |
| Empty pool | `Nothing answers the hook here.` |
| Boss locked | `The Derelict is silent - <seen>/6 species seen.` |
| EQUIP refused | `No tool selected.` / `Tool is broken.` / `No charge left.` / `Tool is rigged - always on.` |

Fight-ending copy must survive the screen change: kill/overkill/flee/ascent/
creature-flee use the status line above; subdue uses the settlement intro.
**Silent state is forbidden.** Release/Sell effects, wariness, grudge, rare
chance, lockout, Heavy travel, sale price, rough-sleep condition, respawn
availability, and phase/cycle must have a visible surface (status line,
node/map line, help copy, or fight log). Heavy is included in the map's
displayed travel cost.

**Help / manual (§7.1, §18).** Every screen footer shows `[?] Help`; dock/field
screens show `[J]ournal` when a save is active. `?` opens the manual page for
the screen and consumes no action/RNG. Pages are **1–9**; page 9 is Journal &
Speed.

Page map (exact): DOCK 1 · MAP 5 · NODE 5 · FIGHT/SUBDUE/SUBDUE_POST 2 ·
SUBDUE_INTRO/SETTLE 3 · REFINE/UPGRADE 4 · CRAFT/TOOLS 6 · JOURNAL 9 · BUY 8 ·
LORE/MENU/SAVE_ERR 1.

`manual.3` covers Release/Sell; `manual.5` covers rough sleep and phases;
`manual.6` describes each tool; `manual.7` covers the boss gate; `manual.9`
covers the Journal and Speed reveal. `SPD ??` is explained on page 9 (journal)
and page 2 (Sonar). The Esc menu remains M12; M10.1 leaves dock Esc=Save /
`q`=Quit unchanged and adds no mid-fight menu.

**Boot/save safety copy.** First-run lore wraps at 80 columns, preserving `\n\n`
paragraph breaks; `dump_grid_lore.golden` is re-pinned. Save-error `[F]resh`
asks `Erase this save? [Y] [N]`; only `Y` erases, `N` returns (new
`boot_pending=2`). This is an explicit confirm, not a one-key erase.

**Console boot skip is test-only.** `undtool.exe` and native `undtool.nix
--play` start at the dock; they do not run the lore/menu/save-error boot. This
is a test affordance, not the shipped experience: `under.exe` is the real game
and always runs the shared boot machine. No console boot is implemented in
M10.1; record only.

**Goldens expected to change (intentional only).**

- New: `tests/fixtures/dump_grid_subdue.golden`,
  `tests/fixtures/dump_grid_settle.golden`.
- `dump_grid_fight.golden`: red-zone `|` marker, `COND` line, `[E] Use tool`.
- `dump_grid_dock.golden`, `dump_grid_map.golden`, `dump_grid_node.golden`:
  new §7.1 copy/status, phase/cycle, rare/lockout/pool, Heavy travel, help and
  Journal hints.
- `dump_grid_help.golden`: pages 1–9 and the corrected page map.
- `dump_grid_lore.golden`: 80-column wrap.
- `dump_grid_journal.golden`, `dump_grid_menu.golden`: only where the
  Journal/Speed or `[?]` hint copy appears.
- `art_fight.golden`: at most **one** intentional re-pin, only if the new
  copy/status requires it.

**Normal-screen goldens that must not drift.** The normal art fight frame is
not the subdue intro: the intro modal is a new state and must not alter the
ordinary fight golden except for the single permitted copy-driven re-pin above.
Behavior/data gates stay untouched: `defs_golden.txt`,
`defs_boss_golden.txt`, replay (`replay_eel_98.rep` and replay golden), save
fixtures/goldens (no save field/version change), decoded asset goldens,
`px_core_test` 320×200 framebuffer, and `loop_golden.txt` unless the new §7.1
copy actually appears in the loop output. No RNG draw, phase count, save
field/version, or fight-resolution change; `canSave` semantics stay as M7.

**Deferred (not M10.1).** Full art polish; Esc menu (M12); boss journal wiring
(M11); `legend.1/2`, `zone.4..8`, and `error.*` (M13/M16).

### M11 amendment review (M10.1 Task 10)

Reviewed `2026-11-12-undersanded-m11-boss-score-plan.md` at `f805d8ba`
against the landed M10.1 tree and spec §7.1/§15/§19/§30. Verdict:
**amendment required** for integration and file-list text; **no boss or score
design change** is needed. The M10 review's amendments still stand; this review
adds the M10.1-specific items below.

**1. New status/event and help plumbing (M11 amendment).** M10.1 added
`def.NAV_SUBDUE_INTRO=24` (`def.zig:269`), so the next free nav id is **25**.
M11's score/credits screens must allocate ids >=25 and join **both** M10.1 NAV
allow-lists: `nav.navRun` (`nav.zig:929-935`) and `loop_gfx.navRunGfx`
(`loop_gfx.zig:233-239`). (`nav.navRunGfx` does not exist.) Also update
`loop_gfx.artMode` (`loop_gfx.zig:130-136`) and the screen routing.
`NAV_SUBDUE_INTRO` is a non-boss path (`subdue_chance=-1`); boss kills still use
the shared post-fight path. `GameState.last_event/last_event_def/last_event_value`
are transient (`def.zig:193-196`); `EV_NONE=0` through `EV_BOSS_LOCKED=16`
(`def.zig:285-303`); `navConsumeEvent` (`nav.zig:149`) fills `NavState.field_msg`
and `navResultLine` (`nav.zig:868`) prints it in terminal plus window row 29
(`setRow29`, `loop_gfx.zig:75-88`, used at `191`/`295`); art uses `drawNotice`
(`render_art.zig:682`). `EV_SUBDUE` deliberately emits no status because the
intro owns it. M11 must set `EV_KILL`/`EV_OVERKILL` or deliberately transition
to the score screen, reuse `EV_BOSS_LOCKED` for the six-species gate (exact copy
is already in the M10.1 NOTES), and make boss phase/variant/respawn changes
visible under §7.1 rather than silently changing state. Existing page 8 is
already `BUY`/`manual.8` ("Cosmetics & Score"): M11 must map score/boat to that
existing page and extend `manual.8` (not add a new page), choose a credits page,
and give every new screen `[?] Help`. Do not let the art status row erase a live
fight log; decide whether the boss-kill status survives into the score
transition or is intentionally replaced.

**2. `assets.zig` accessors and M11 file-list additions.** The public surface
is only `spriteForDef`, `ensureBackgroundZone`, `backgroundLoaded`, `current`,
`available` (`assets.zig:84-97,269-290,433-440`). `spriteForDef(17)` always
returns base/Armor; boss V rows are symbolic (`var_def_ids=-1`), and there is
no accessor for the nine `fig_*`/`flag_*`/`dec_*` overlays or `boat00`. M11
Task 4 needs boss-variant and overlay/boat sprites, so add `assets.zig`
accessors (for example by A index/name plus boss variant id) and extend
`render_art.ArtAssets` beyond `bg`/`sprite`; `ArtAssets` is built in
`loop_gfx.artView` (`loop_gfx.zig:140-149`). The M11 File Structure must add at
least `assets.zig`, `loop_gfx.zig`, `nav.zig`, `journal.zig`, `expedition.zig`
(boss route/flow), `undtool.zig` (a `--screen score|boat` dump path; today
`dumpFixedScreen` knows only dock/map/node/subdue/settle/lore/menu/help/journal,
`undtool.zig:195-245`), and `def.zig` if new nav ids/events are added. For the
new `[text]` vocabulary (item 6) it must also add `data_schema.zig`, `data.z98`,
`tests/data_load_test.zig`, and `defs_golden.txt`. The already-listed
`boss.zig`/`score.zig`/`render_*`/tests/goldens remain.

**3. Boat hull bbox and paint LUT to pin.** Re-affirm the M10 review: the
authored `boat00` outer hull body bbox is **x=30, y=42, w=153, h=67**
(inclusive). Only hull ramp-0 shades **5/10/15** change; outline shade 0 and
the porthole ramp 1 stay. The base SVG uses ramp-0 shade 5 `#2A3A4A`, shade 10
`#5A6A7A`, and shade 15 `#9AAABA`. **`boat00.zsp` header ramp is 1**, so M11
must pin the hull `from_ramp=0` (or a custom hull LUT) explicitly; do not use
the asset header ramp for the hull swap. **Abyss Teal** is a ramp-0 to ramp-1
swap at those same shades (ramp 1 `#0E5A72`/`#1E9AB8`/`#5FD4EC`). **Foam White**
and **Leviathan Black** are ramp-0 light/dark shade remaps, not plain ramp
swaps. The spec only says "Paint = ramp swap on the hull region", so M11 must
pin and record the **exact three-shade LUT** (which base shade maps to which
target shade) before Task 4, then re-blit clipped to this rect with
`pxCoreBlitPart`/`gfxPxBlitPart`. Do not derive it at runtime. Ramp-0
hull-shaded pixels also exist **outside** the bbox (bow/stern/cabin regions);
M11 must record whether clipping to `x=30,y=42,w=153,h=67` is intentional or
whether those bow/stern/cabin regions also repaint.

**4. `journalOnBossKill` wiring (M11 amendment).** `journalOnBossKill` exists
(`journal.zig:80-88`) but has **no production caller**; `journalOnFightEnd`
explicitly returns for the boss (`journal.zig:72-78`), and only the test calls
the boss hook (`tests/journal_test.zig:149-155`). The boss is load-order index
18, so the hook unlocks `journal.19` (`journal.zig:137`). M11 must call it
exactly on the boss **kill** path (not overkill, flee, ascent or subdue), before
or with the score snapshot, and add a production-path test. The M10.1 deferred
list still records boss journal wiring as M11.

**5. Stale M11 Task 2 text.** The gate, telegraph, zone D, travel cost 5, and
20/40 respawn **already landed**: `render.bossGateOpen`/`seenNonBossCount`
(`render_term.zig:284-296`), the map gate branch (`nav.zig:518-527`), the
`Hull 150+ recommended.` node/map text (`render_term.zig:670-672`), zone D as
`The Derelict` (`render_term.zig:252`; `data.z98` id=8 cost=5 boss=1), and the
boss row `respawn_kill=20`/`respawn_over=40` consumed by `world.markTaken`
(`world.zig:171-193`). M11 Task 2 should verify these and add only variant
selection, the 1-fight boss cap, and integration tests, not reimplement the
gate/telegraph/zone/cost/respawn.

**6. Other stale M11 text found.** M11 Task 0 says to add the five boss Phase-2
flavor lines and twelve cosmetic descriptions as `[text]` copy, but
`data_schema.textKeyKnown` (`data_schema.zig:331-353`) only accepts
`manual.1..9`, `journal.1..19`, `legend.1..2`, `zone.1..9`, and `error.1..6`.
M11 must add a key vocabulary for those 17 lines and update `data.z98`, the
`data_load_test` text count of 34 (`tests/data_load_test.zig:235`), and
`defs_golden.txt` (all four files must join the M11 File Structure per item 2).
The plan's "`boss00` sprite × 5 ramp recolors" wording is still the base/Armor
row plus four V rows (prior review). Also `World.runReset` exists
(`world.zig:199-204`) but is **not called from the Derelict kill yet**; that
wiring belongs to M11's boss-kill integration, not Task 0 preflight, as the
prior review already recorded.

## M11 preflight (P31 rulings applied)

M11 plan/spec/NOTES amended from the M10.1 tree; **no M11 code executed**.

**Defeat.** Boss defeat means **Kill or Overkill** for credits, score, Field Record first-defeat, `journal.19`, `runReset`, and `boss_kills`. Overkill respawn stays 40 (Kill 20). Defeat returns to the dock with normal D-route travel after credits → score.

**Boat paint.** Hull bbox `x=30,y=42,w=153,h=67`; only ramp-0 shades 5/10/15 change; outline 0 and porthole ramp 1 stay; outside-bbox base. `boat00.zsp` header ramp is 1, so hull `from_ramp=0`/custom LUT is pinned. Abyss Teal 0→1 at same shades; Foam White 5/10/15→10/15/15; Leviathan Black 5/10/15→0/5/10. Do not derive at runtime.

**Cosmetics.** Index order 0/1/2 paints; 3/4/5 → `fig_merm`/`fig_angl`/`fig_krak`; 6/7/8 → `flag_pen`/`flag_ref`/`flag_trn`; 9/10/11 → `dec_barn`/`dec_sqid`/`dec_boss`. Highest owned index per slot shows; no equip UI.

**Hoard.** Jettison the first non-empty non-keystone hold slot every 3 rounds.

**Plan/spec changes.** M11 File Structure expanded; M10.1 status/help contract and both nav allow-lists (`nav.navRun`, `loop_gfx.navRunGfx`) are binding; nav ids >=25; nest `TIER_M10.1`; Task 0 pins score/credits layout + `boss.1..5`/`cosmetic.1..12` text keys + `data_load_test` count 34→51; Task 2 verifies landed gate/telegraph/zone D/cost 5/20-40 respawn rather than reimplementing; Task 1/3 wire `journalOnBossKill`+`runReset`+counters; Task 4 owns boat/overlay accessors, paint LUT/clip, highest-owned cosmetics, credits; Task 5 includes Task 4 and nests M10.1; `LastRun.actions` = `FightState.actions`.

**Score screen layout (pinned, terminal 80×30; art mode uses the same labels).**
Every screen keeps the `[?] Help` footer; score/boat/credits all map to `manual.8` (no new page). The three panel titles are exactly `FIELD RECORD`, `VARIANTS SEEN`, `LAST RUN`. Field Record rows, in order: cycles, field time (`World.field_phases`, phases), species seen, rares seen, bosses killed, final Phase 2 identity, subdued/killed/overkilled, expertise per material, money earned, cosmetics, boat tiers. Variants Seen prints `n / 5` and the five identity rows grayed when unseen. Last Run prints cycles, Phase 2 identity, outcome, actions (`FightState.actions`), Hull spent, and lifetime boss kills.

```
UNDERSANDED  SCORE                                                  [?] Help
FIELD RECORD                          VARIANTS SEEN
Cycles: <n>                           Variants: <n> / 5
Field time: <n> phases                [x] The Armor
Species seen: <n>/<N>                 [ ] The Sliver
Rares seen: <n>/<N>                   [ ] The Hoard
Bosses killed: <n>/1                  [ ] The Drown
Final Phase 2: <identity>             [ ] The Blur
Subdued/Killed/Overkilled: <a>/<b>/<c>
Expertise: <e0> <e1> ... <e9>
Money earned: <n>
Cosmetics: <n>/12
Boat: Hull <n> Speed <n> Cargo <n> Oxygen <n> Precision <n>

LAST RUN
Cycles: <n>
Phase 2: <identity>
Outcome: <Kill|Overkill|Fled|Ascent|Lost>
Actions: <n>
Hull spent: <n>
Boss kills: <n>

Thank you for playing. The ocean is still there.
```

The Field Record title and closing line are the two §40 authoring lines: title `FIELD RECORD`, closing line exactly `Thank you for playing. The ocean is still there.` (code constants in `score.zig`, not `data.z98`). The boat is rendered in full (base → paint → decal → figurehead → flag) in the Field Record panel in art mode; terminal prints the boat-tier line above.

**Credits screen (pinned).** Exact copy, one line per row, centered; `[C]ontinue` (only `C`/`c`) advances to the score screen. No nav/help state is lost: the boss-kill status is deliberately replaced by this transition.

```
UNDERSANDED
A Z98 demo.
Design, code, art, and data by the Undersanded team.
[C]ontinue
```

**Identity labels (pinned).** Phase-2 identity order is spec §15 table order: `The Armor`, `The Sliver`, `The Hoard`, `The Drown`, `The Blur`. `boss.1..5` map in that same order; the 5-bit Variants Seen mask uses the same bit order (Armor=bit 0 … Blur=bit 4). Last Run outcome labels: `Kill`, `Overkill`, `Fled`, `Ascent`, `Lost` (boss defeat is only Kill or Overkill).

**Text vocabulary (pinned; authored in Task 0).** `boss.1..5` are the Phase-2 flavor lines in identity order above; `cosmetic.1..12` are one line per `[cosmetics]` row in item order (1 Foam White, 2 Abyss Teal, 3 Leviathan Black, 4 Gull Skull, 5 Lantern Jaw, 6 Derelict Cog, 7 Patched Pennant, 8 Reef Signal, 9 Trench Mark, 10 Barnacle Stamp, 11 Glass Squid, 12 Boss Sigil). `data_schema.textKeyKnown` accepts `boss.1..5` and `cosmetic.1..12`; `data.z98` ships all 17 rows; `tests/data_load_test.zig` text count is **51** (34→51). `defs_golden.txt` **does** contain text rows (`[text-keys]`), so it is re-pinned with the same 17 keys in the same order (after `journal.19`). `defs_boss_golden.txt` is a single boss row and needs no change.

**Field Record boat freeze (M11 final review; P31 extension).** `def.FieldRecord.cosmetics_mask: u32` snapshots `World.cosmetics_owned` in `score.freezeFieldRecord`; the second defeat never refreshes it. Save format is unchanged (`data_version` stays 2) and the `field_record` CSV length is still 26. The mask persists as the **optional** `[score]` key `field_cosmetics`, written only when nonzero; absent means 0, so old saves (including `save_v2_valid.sav`) load as 0 and resave byte-identically when the mask is 0. `save_scan` rejects duplicate keys or a mask with any bit outside 0..11. The art score boat draws through `boat.paintIndexMask`/`selectedCosmeticMask` + `render_art.drawBoatMask` from `field_record.cosmetics_mask`; `--screen boat` and the live boat screen keep using `World.cosmetics_owned`.

**Phase-2 identity surface (M11 final review).** `def.MSG_BOSS_PHASE2 = 37` is appended once on the transition into Phase 2 (`boss.startBoss` when starting there, or `boss.bossPhaseUpdate` crossing 1→2), with `a = boss_variant + 1`; Phase 2→3 does not repeat it. `render_text.msgLine` maps that id through `data.textFind("boss.N")` so terminal and art logs show the authored `boss.1..5` line, falling back to the compiled-in `def.MESSAGES` row when content is absent. `loop_gfx.artView` uses `assets.bossSpriteForPhase`: the base boss sprite until `boss_phase >= 2`, then the variant recolor.

**Known cell-mode limitation (unseen Variants Seen).** The 80×30 cell renderer has no color attributes, so unseen identity rows keep the existing `[ ]` marker and cannot be grayed; art mode shares the same pinned labels. Do not invent a cell-mode color.

**Minor review notes.** The score screen adds a `[C]ontinue` hint on row 24 (below the closing line) and the pinned score golden carries exactly the 30-row dump; the boat/score goldens have no rows beyond the 30-row content. Sonar `peekCreatureAction` returns `CREATURE_ACT_NONE` on Phase-2 non-volley rounds and `msgLine` renders that as "nothing" instead of an attack.

**Content/existing-state confirmation.** `data.z98` id17 (`The Derelict`) already has `subdue_chance=-1`, HP 300, Speed 7, Attack 10, `respawn_kill=20`/`respawn_over=40`. `World` already carries `field_record_written`, `field_record`, `last_run`, `score_subdued`/`score_killed`/`score_overkilled`, `score_money_earned`, `boss_variants_seen`, `boss_kills`. `World.runReset` exists (`world.zig`) but has **no production caller**; wiring it (with `journalOnBossKill` and the score counters) belongs to Tasks 1/3, not this preflight.

**Baseline (before Task 0 edits, from this worktree).** `TIER_M10.1 PASS 133 passed / 0 failed`, nested `TIER_M10 PASS 71 passed / 0 failed`. Post-edit data/content drivers and `TIER_M10.1` are rerun and recorded in the Task 0 report.

### M12 amendment review (M11 Task 6)

Reviewed `2026-11-12-undersanded-m12-audio-options-plan.md` against the landed
M11 tree (`boss.zig`, `fight.zig`, `expedition.zig`, `nav.zig`, `loop_gfx.zig`)
and spec §31/§34. Verdict: **amendment required** to M12 Task 2's cue-hook
wording. No game-design change is needed, and this task changes no M12
plan/spec/code.

**Fight/nav stays pure.** `fight.zig` and game state must not perform audio
I/O. M12 must consume a cue-request/event from the pure fight/nav path, not
call the audio layer from `fight.strike`/`postFight` directly. Every hook below
names where the pure path raises the request, not where `audio.zig` is called.

**HIT has no event hook.** No `EV_*` covers a landed Strike. `fight.strike`
logs `MSG_STRIKE` only after the Phase/Decoy/Blind early returns, so the pure
path must raise the HIT cue request on that success point (including a
0-damage Strike absorbed by armor). Misses (`MSG_PHASE`, `MSG_DECOY`,
`MSG_BLIND`) stay silent. A Strike that also kills or subdues raises HIT and
the outcome request; §31 allows overlap.

**SUBDUE funnels through `postFight`.** `fight.finishSubdue` sets `OUT_SUBDUE`
and `expedition.postFight` settles it once before `NAV_SUBDUE_INTRO`. The rare
modal path reaches the same outcome via `resolveModal`, so the SUBDUE request
belongs on that `OUT_SUBDUE` settlement. Keep `finishSurgeFailure`, declined
modals, flee, creature-flee, and ascent silent (§31: subdue failure has no
cue).

**KILL must not rely on `EV_KILL` and must settle in `postFight`.** Normal
kills emit `EV_KILL`/`EV_OVERKILL`, but the Derelict branch in `postFight`
returns before those events and goes straight to credits. Pin the KILL cue
request at `postFight` **after the Hull-0 guard and before the boss branch**,
for `OUT_KILL`/`OUT_OVERKILL`, so a boss defeat also raises KILL. Do not hook
`fight.checkDeath`: a same-turn kill plus Hull-0 settles as Ascent by the
earlier Hull-0 guard, so `checkDeath` would play KILL wrongly. Both Kill and
Overkill are death outcomes; pin KILL for both rather than leaving Overkill
silent.

**BOSSKILL's "first kill" is lifetime, not per-fight.** `boss.onDefeat` returns
`first_defeat`, but `boss_defeat_done` resets in `startBoss`, so that flag is
true on every boss defeat; its callers are idempotent (`freezeFieldRecord` is
write-once, `journalOnBossKill` is mask-idempotent). For the §31 "Derelict
first kill", test lifetime `world.boss_kills == 0` before `boss.onDefeat` and
raise BOSSKILL only on that first defeat. `field_record_written == 0` is only
effectively equivalent under normal flow, so it is not the predicate. Boss
defeat is Kill or Overkill (§38 P31), so BOSSKILL covers either first defeat;
later defeats play KILL only. BOSSKILL and KILL may overlap on the first
defeat.

**Exact amendment text (M12 Task 2, replace the hooks clause):**

> hooks raise a cue request from the pure path (the audio layer consumes it;
> fight/nav does not call audio): landed Strike at `fight.strike`
> (`MSG_STRIKE` path) → HIT; `OUT_SUBDUE` settlement in
> `expedition.postFight` → SUBDUE; `OUT_KILL`/`OUT_OVERKILL` settlement in
> `expedition.postFight` **after the Hull-0 guard and before the boss
> branch** → KILL; first lifetime Derelict defeat (`world.boss_kills == 0`
> before `boss.onDefeat`) → BOSSKILL. Do not use `fight.checkDeath`: a
> same-turn kill + Hull-0 settles as Ascent and would play KILL wrongly.
> `EV_KILL`/`EV_OVERKILL`/`EV_SUBDUE` alone are not sufficient: the boss
> branch skips the kill events and HIT/BOSSKILL have no events. Subdue
> failure/decline, flee/ascent, and misses stay silent.

No other cue-trigger contradiction was found. `loop_gfx.readWindowKey` still
ignores focus/resize (the M12 ownership comment), so M12 Task 3 remains the
sole owner of `focus_lost` handling and ambient `Stop()`.

## M12 preflight (P32 rulings applied)

**Ruling 1.A — keybinds.** Exactly nine actions: Strike / Restrain / Equipment /
Flee / Attempt / Decline / Continue / Journal / Help. Defaults
`s/r/e/f/a/d/c/j/?`; unknown actions, duplicate keys and non-printable keys are
rejected. Apply the same mapping in window and console input.

**Ruling 2 — audio source.** The five WAVs are procedurally synthesized
offline. The generator is transitory/uncommitted; the committed artifacts are
`assets/audio/{ambient,hit,subdue,kill,bosskill}.wav` (22.05 kHz mono PCM16,
ambient 90 s gapless with 250 ms tail→head crossfade, cue lengths per §31) plus
provenance here.

**Ruling 3 — options bootstrap.** Options are start-menu only. Opening Options
temp-loads the active save, edits `[options]` (`volume`, `keys`, `colorblind`)
and `options.cfg` `save_slot`, then writes the active save back through the
normal save path before returning to the menu. `options.cfg` is read at boot
before any save load; it holds `save_slot` only. No save exists → Options
greyed. No `version`/`data_version` bump.

**Cue-request contract.** Fight/nav stays pure: raise `GameState.cue_mask` bits,
consumed by the window/audio layer. HIT on a landed Strike `MSG_STRIKE`
(including 0-damage armor; misses silent); SUBDUE on `postFight` `OUT_SUBDUE`;
KILL for `OUT_KILL`/`OUT_OVERKILL` in `postFight` after the Hull-0 guard and
before the boss branch; BOSSKILL only when lifetime `world.boss_kills == 0`
before `boss.onDefeat`. Never `fight.checkDeath`. BOSSKILL/KILL may overlap
first defeat; subdue failure/decline, flee/ascent, misses stay silent.

**Plan/spec changes.** M12 plan now covers std_audio static buffers + typed
DirectSound slots, audio.zig cues, focus pause/Stop, start-menu options + Esc
menu, WAV assets/staging, keybind list, colour-blind hatch, and tier nesting.
Spec §26/§28/§31/§32/§34/§36/§38 P32 updated. M12 has not started.

### M12 Task 0 preflight record (binding pins)

**Baseline (this worktree, before the Task 0 commit).**
`ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m12_t0_baseline
sh examples/z98/undersanded/tests/tier_m101_ux.sh` ->
`TIER_M10.1 PASS 133 passed / 0 failed`; nested
`TIER_M10 PASS 71 passed / 0 failed`.

**Nine rebindable actions** — exact action order and default keys:

| # | Action | Default | ASCII |
| -: | :--- | :---: | ---: |
| 0 | Strike | `s` | 115 |
| 1 | Restrain | `r` | 114 |
| 2 | Equipment | `e` | 101 |
| 3 | Flee | `f` | 102 |
| 4 | Attempt | `a` | 97 |
| 5 | Decline | `d` | 100 |
| 6 | Continue | `c` | 99 |
| 7 | Journal | `j` | 106 |
| 8 | Help | `?` | 63 |

The ASCII default list is exactly `115,114,101,102,97,100,99,106,63`.
Unknown actions, duplicate keys, and non-printable keys are rejected. The
same map applies to window and console input.

**`[options]` keys (save) — exactly three:** `volume` int `0..100` (default
100), `keys` nine ASCII ints in the action order above (defaults above), and
`colorblind` `0|1` (default 0). Absent keys take those defaults. Unknown keys
inside `[options]` are skipped (reserved section). `options.cfg` contains only
`save_slot=0|1` (default 0); it is read at boot before any save load. No
`version` or `data_version` bump in M12.

**Cue mask / navigation ids (def.zig):** `CUE_NONE=0`, `CUE_HIT=1`,
`CUE_SUBDUE=2`, `CUE_KILL=4`, `CUE_BOSSKILL=8`; `NAV_OPTIONS=27` and
`NAV_ESC_MENU=28` (both ids > `NAV_CREDITS=26`).

**Esc menu (M12).** Exact copy: `[J]ournal  [M]ap  [S]ave  [Q]uit` (two spaces
between entries). There is no Options entry. Save is greyed while a fight is
live or a Release/Sell choice is pending; Esc closes the menu.

**Colour-blind delta.** OFF: no hatch. ON: add 1-px 45-degree hatch lines at a
4-px period inside bar fills only. The 1-px dotted red-zone border and the
inline numerics on every bar stay unconditional in both modes.

**Options temp-load/save flow.** Options open from the start menu only; with no
save they are greyed. Opening Options temp-loads the active save; edits apply
to a copy. On accept, write the edited active save back through the normal save
path first, then write `options.cfg`. If the save write fails, do not change
`options.cfg`, show the failure, and stay in Options. No save-format bump.

**Audio provenance (Task 0).** The five committed WAVs were procedurally
synthesized offline by a transitory, uncommitted Python generator under `/tmp`
(deterministic seeded sine/noise synthesis, equal-power envelope fades; no
sampled or external source). Files are RIFF/WAVE PCM16, 22050 Hz, mono. Ambient
is exactly 90.0 s (1,984,500 frames) with a 250 ms tail→head equal-power
crossfade over 5,513 frames (≈250.02 ms), giving a gapless loop. (P46 later
replaced **only** ambient with a 30.0 s CC0 melody; see "Ambient replacement
provenance" under M16 Task 3a rework.) Cue lengths
are exact: hit 0.50 s, subdue 1.00 s, kill 1.00 s, bosskill 3.00 s. No
subdue-failure cue exists (spec §31 rejects it).

| file | seconds | frames | data bytes | file bytes | SHA256 |
| :--- | --: | --: | --: | --: | :--- |
| `ambient.wav` | 30.00 | 661,500 | 1,323,000 | 1,323,044 | `f0bbbcae12410b09767b3cc1b157a30b35178d39a47d6489c7b897026cedf11b` |
| `hit.wav` | 0.50 | 11,025 | 22,050 | 22,094 | `c80dd271afc5f6e7fd0e1389890d8be507df37933ce66b9626899a1a49c39bbb` |
| `subdue.wav` | 1.00 | 22,050 | 44,100 | 44,144 | `b1550b5ebdabf734e6e9228c9c6776b0980b4aad7429e05d4c682bb8ffb1294b` |
| `kill.wav` | 1.00 | 22,050 | 44,100 | 44,144 | `96c073e3d864891b95c1e2309af1264b4b01142eaa99ecbf1d2fc2168c9c0694` |
| `bosskill.wav` | 3.00 | 66,150 | 132,300 | 132,344 | `ba28dd461cc7231bf049502a23a533ed53e93051f3bf094f994c1a79479eb9d2` |

Total audio file bytes: 4,211,770 (4,211,550 data bytes). All five live under
`assets/audio/`. `build.sh` already stages the tree with
`cp -R "$ASSETS" "$OUT/assets"`; Task 0 adds a post-staging assertion that
`$OUT/assets/audio/ambient.wav` exists, so the WAVs land beside the exe. The
generator is **not** committed.

### M13 amendment review (M12 Task 6)

> Historical pre-P33 review; the legend STOP and the code-gap list below were
> resolved by `M13 preflight (P33 rulings applied)` at the end of this file.

Reviewed `2026-11-12-undersanded-m13-t234-content-plan.md` at `5101d648`
against the landed schema/loader/validator/content and spec §21/§25/§30/§36/
§38 (P12/P20/P22/P28/P29/P31/P32). Verdict: **amendment required**. The static
capacities fit, but several landed couplings reject or hide the planned rows
and text; one **STOP** remains (legend count). No design change is proposed, no
M13 plan/code is edited here, and no save-format bump is needed.

**Capacities verified (no amendment).**
- `MAX_CREATURES=56` (`def.zig:8`): shipped 19 (`data.z98:6-24`) + 30–36 =
  49–55. The boss stays load-order **18** (id 17, `data.z98:24`); M13 must
  append rows after index 18 and never insert/reorder (spec §25.2;
  `data.z98:2`).
- Zone/phase masks: `zone_mask < 4096` (bits 0..11) and `phase_mask` 1..3
  (`validate.zig:93-104`). T2–T4 use zone bits 3..7 (Z4–Z8 = indices 3..7);
  boss bit 8.
- `MAX_RULES=96` (`def.zig:14`): 7 shipped + ~2/row × 30–36 ≈ 67–79; the
  ledger must keep the total ≤96. `MAX_ENCOUNTER=24` per zone/phase
  (`def.zig:15`; `data_schema.zig:299-308`); the current busiest bucket has
  10 rows (Z2 day; Z2/Z3 night have 8), so the conclusion stands.
- `MAX_DROP_LINES=6` (the boss already uses 5), `MAX_PARTS=14` (9 base + ≤3
  keystone = 12; `validate.zig:22` allows 0..13), `MAX_TOOLS=8` (7 shipped),
  `MAX_MATERIALS=10` (7), `MAX_COSMETICS=12` (12 shipped). No row additions
  are needed for tools/upgrades/cosmetics.
- `[text]` caps are sufficient: 51 keys / 9,044 bytes now; +36 journal, +3
  legend and +5 zone ≈ 95 keys / 17–20 KB vs `MAX_TEXT_KEYS=256` /
  `MAX_TEXT_BYTES=49152`. `Tables` is already full-game fixed size.
- Assets: M13 authors no A/V/F rows. `assets.A_COUNT=26` / `V_COUNT=12`
  (`assets.zig:23-24`), 11 bases and the `BASE_DEFS` demo ids
  (`assets.zig:64-77`). Keep every new row inside families 1..13 / the 11
  frozen bases; invented rare names are recolor+overlay only (spec §21.1).
  M14 owns `BASE_DEFS`/manifest extension and the five backgrounds.

**Required amendments (landed code rejects/hides M13 content).**
1. **One-shot rule mask is 32-bit.** `FightState.rule_consumed` is `u32`
   (`def.zig:127`), `behavior.ruleFire` drops any `bit >= 32`
   (`behavior.zig:86-89`), and `fight.zig:373,388` passes the **global** rule
   index. Shipped rules end at index 6, so M13's 26th new rule overall is
   rule index 32; any one-shot row at or after that index silently stops
   firing (discharge, threshold flee, `MISS_STRIKE`, `HULL_DMG`).
   Required: widen to `[3]u32` (96 bits) with
   word/bit indexing in `ruleFire`; update `ruletest` literals/tests.
   `FightState` is never saved (`save_ux.canSave` blocks mid-fight), so
   **no save bump**.
2. **`[text]` journal vocabulary stops at 19.** `data_schema.textKeyKnown`
   caps `journal.1..19` (`data_schema.zig:336-339`), but §18 requires one
   entry per creature and `journal.journalKey` keys
   `journal.<def_index+1>` (`journal.zig:141-153`). New rows at indices
   19..54 need `journal.20..55`. Required: extend to `journal.1..MAX_CREATURES`
   (56) in `data_schema.zig` and spec §25.10. Key/byte caps still fit.
3. **`[text]` legend vocabulary stops at 2.** `textKeyKnown` caps
   `legend.1..2` (`data_schema.zig:340-343`); M13 Task 2 needs the 3 Named.
   Required: `legend.1..5` (2 T1 + 3 T2–T4) — see the STOP before authoring.
4. **Journal screen only lists 19.** `render_term.renderJournal` loops
   `d < creatures.defCount() and d < 19` and prints `[1-9,a-j]`
   (`render_term.zig:804-825`); `nav.journalStep` maps only `1-9/a-j`
   (`nav.zig:619-623`). Entries 20–55 would be unreachable. Required: page/
   scroll the list over `defCount()` and extend/replace the key map; update
   `journal_test`/`nav_test`.
5. **New keystone parts are not recognized.** `items.isKeystone` is hardcoded
   to parts 8/9 (`items.zig:27-30`), so Cargo would treat a new keystone as the
   primary line (`expedition.zig:140-158`) and the Derelict Hoard could
   jettison it (`boss.zig:198-210`). `render_term.partName` also only names
   1..9 (`render_term.zig:684-697`) → "Unknown Part". Required: recognize
   parts 8..12 (or a table) and add names. `validate.zig` already permits part
   0..13, and `COST_KIND_MAX=9` keeps 10..12 drop-only, preserving the 111+2
   economy.
6. **Compiled fallback accessors are fixed to 19/3 zones.**
   `creatures_t1.defAt` switches cases 0..18 (`creatures_t1.zig:71-92`) while
   `fallback_rows.DEFS` is regenerated from `data.z98`; and
   `tables_t1.fallbackRows` switches only zones 0..2 (`tables_t1.zig:22-38`)
   while `data_fallback.buildFallback` calls it for all 12
   (`data_fallback.zig:173-225`). After M13, fallback/test paths panic on
   def_index ≥19 and see Z4–Z8 as empty (`tLoadMatchesFallback` then fails).
   Required: index `DEFS`/extend the switch and return
   `fallback.ENCOUNTERS[zone][phase]` for every zone; regenerate
   `fallback_rows.zig`.
7. **Sim harness cannot express the M13 loadouts.** `undtool` parses only
   `--sim/--creature/--seed/--hull` (`undtool.zig:552-596`);
   `sim.runSimDef` sets only hull (`sim.zig:120-121`), leaving player Speed
   10/tool 0, and never calls `boss.startBoss`, so `boss_axis`/`boss_variant`
   stay 0 (Armor). Task 4's "band's realistic tool load" and boss gate
   (Hull 150 + Steel Plate, Speed 15, Precision 15, max Hull) cannot be
   produced as written. Required: add loadout/variant inputs (or a dedicated
   boss-policy entry) and record both hull points; no save change.
8. **Tier bands are not in `validate.zig`.** It checks only broad ranges
   (`role` 1..4, `family` 1..13, sale ≥0, subdue 0..100 or −1 boss;
   `validate.zig:85-144`), with no tier field/HP/Attack/sale band. Task 1's
   "validation: scaling bands, subdue roles, sale ranges" must be a content
   test keyed by the ledger/zone band in `tier_m13_content.sh`, not a new
   generic schema field.
9. **Goldens/count tests will fail until extended:**
   `tests/fixtures/defs_golden.txt` (append 30–36 defs, rules, text keys);
   `data_load_test.zig` (`text_count==51`, `defCount()==19`);
   `data_content_test.zig` (`defs_19`, `rules_7`);
   `content_test.zig` (`DEFS.len`/`EXPECTED_* == 19`);
   `encounter_test.zig`/`fight_test.zig`/`ui_test.zig`/`bind_test.zig`/
   `world_test.zig` (19/`DEFS.len` asserts); and `journal_test.zig`
   (`boss = defCount()-1` must become 18, its 19-key loop the new max).
   Task 5 must run every prior tier, not only the new content test.

**Stale wording / no-conflict checks.**
- M13 Task 3's `economy_full.md` is `tests/fixtures/economy_full.md` (it
  exists); the plan omits the path.
- "MAX_RULES=96 (spec §25.1 amended)" — §25.1 already says 96; no amendment
  is needed for the number, only the 32-bit consumed mask above.
- §36's M13 row still says "journal/manual additions"; the plan and this
  review use journal/legends (the manual stays pages 1–9, §18). Treat the §36
  wording as stale; the spec is not edited here.
- Boss/score/boat/overlays/options/cues need no M13 change. The boss remains
  index 18 / id17 / `journal.19`; new rows append after it. M12 `[options]`
  keys and `CUE_*` ids are untouched; new creature fights reuse
  HIT/SUBDUE/KILL.
- "Unique silhouette" for rares means recolor+overlay within the frozen
  family base, not new A rows (spec §21.1); M13 stays data-only.
- Save: new defs 19..54 fit the existing `[2]u32` seen/journal/wary masks
  (`def.zig:155-162`; `save_scan.maskBitsValid` allows bits 0..63). No new
  persisted field and no `data_version` change; content stays `format=2`.

**STOP — legend count needs a ruling.** D4 says the Legends page gets
"2 entries per tier band"; §18 says T2–T4 Named creatures add entries; M13
Task 2 says "the 3 Named". T2–T4 each have one Named, so this review assumes
3 new entries (`legend.3..5`, 5 total). If D4's literal 2-per-band is binding,
M13 needs 6 new entries (`legend.1..8`) and Task 2/ledger must change. Author
no legend rows until ruled; the other M13 tasks are unblocked.

## M12 final review notes

Ruling — mid-fight Esc menu. Spec §28 is self-contradictory on the Esc menu:
the same passage says "Save is greyed while a fight is live" *and* "there is
no mid-fight Esc menu". A greyed Save only makes sense inside an Esc menu that
can open mid-fight. The M12 plan Task 4 explicitly lands the Esc menu with
Journal/Map/Save/Quit and "Save greyed mid-fight/pending", so a mid-fight Esc
menu with Save greyed is the intended behaviour and supersedes the
contradictory §28 sentence. The spec wording is to be reconciled at a later
milestone; it is not edited here (M12 forbids spec changes).

## M13 preflight (P33 rulings applied)

M13 was pre-scanned against the landed M12 code. The old plan was still
data-only and could not execute; it is now amended. P33 (user-authorized,
1A–5A):

1. **Legends = 5 total** (`legend.1..5`): 2 T1 + one per T2–T4 Named. The
   earlier 2-per-tier-band STOP is resolved in favour of one entry per Named
   (`legend.3..5`); `legend.1..8` is not used.
2. **Legends are in-game:** `NAV_LEGENDS=29`, opened with `[L]` from the
   Journal list; `Esc` returns to the Journal. The view renders all five
   `legend.*` entries; no dead `legend.*` keys remain.
3. **Journal pages:** 19 entries per page, `Page n/N`; `[`/`]` change page;
   `1-9/a-j` select within the visible page. 52 entries = 3 pages.
4. **Exact roster:** 33 new rows = T2/T3/T4 each 5 commons + 1 Named + 5
   rares. Total 52; new ids 20–52; load-order indices 19–51 appended after
   the boss (index 18, id 17, `journal.19`). `journal.20..52`; text count 92
   (51 current + 33 journal + 5 zone + 3 legend). MAX_CREATURES 56.
5. **Sims:** every T2–T4 row at 200 fights, seeds 0–15; loadouts T2
   Hull125/Speed12/Precision10, T3 150/15/15, T4 200/19/25, all Steel Plate;
   action gates T2 ≤12 / T3 ≤14 / T4 ≤15, ascent ≤15%, bar-switch >0. Boss
   feasibility Hull150 and Hull200 + Speed15/Precision15/Plate, Armor variant;
   kill+overkill ≥50%/≥90%; all five variants report-only.

Supporting M13 amendments now in the plan/spec:

- `FightState.rule_consumed` widens `u32` → `[3]u32` (96 one-shot bits);
  `behavior.ruleFire` word/bit indexing; `ruletest` covers 31/32/95. Fight
  state is not saved, so no save bump.
- New Named keystones are part ids 10–12; `items.isKeystone`, `partName`,
  Cargo and Hoard recognise 8–12; keystones stay drop-only and are never
  refined or charged as tool/upgrade costs.
- ARMOR grudge uses `cdef.grudge_value`; Tunisteel remains 30.
- `data_schema.textKeyKnown` accepts `journal.1..56` and `legend.1..5`;
  total `[text]` count 92.
- `creatures_t1.defAt` indexes all `DEFS`; `tables_t1.fallbackRows` returns
  `fallback.ENCOUNTERS[zone][phase]` for all 12 zones; `fallback_rows.zig`
  regenerates via `undtool --emit-fallback`.
- `undtool`/`sim` gain `--def`, loadout flags, and boss mode/variant; the
  replay token table stays the five T1 tokens.
- `tier_m13_content.sh` nests `tier_m12_audio.sh` (164/0) and includes the
  full-roster load, fallback parity, source coverage, and sim gates.

M13 plan tasks are now 0–7: preflight ledger; runtime/schema enablement;
creature rows; Z4–Z8 text/UI; economy; sims; tier; M14 review. The only
remaining STOP is Task 0's authoring ledger (names, ids, zones, keystones),
which must be presented before any content row is written. No M13 code has
run; the baseline `TIER_M12 164/0` is recorded at Task 0.

### M13 authoring ledger

**Scope gate.** Task 0 only. This ledger pins the complete T2–T4 authoring plan;
no creature row, rule, drop, encounter, text entry, test, or code has been
authored. The controller must present this ledger (names, ids, zones, keystones,
legends) to the human for approval before Task 1 starts.

**Baseline (this worktree, before this commit).**

- Branch `undersanded/m13`, base `fd68be3c1c8f188bcd6ec657fc97780bc3366d89`
  (`docs(undersanded): M13 preflight amendments (P33)`).
- Compiler `/tmp/seed151_build/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v151).
- `ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m13_t0
  sh examples/z98/undersanded/tests/tier_m12_audio.sh` (fresh OUT) ->
  **`TIER_M12 PASS 164 passed / 0 failed`**, exit 0.
- Nested regressions in the same run: **`TIER_M10.1 PASS 133/0`** and
  **`TIER_M10 PASS 71/0`**. SLOW DSound probe skipped as evidence-only (no
  DirectSound device in this container); it is not part of the M12 gate.

**Roster shape (binding, P33).** Exactly 33 new rows = T2 11 + T3 11 + T4 11,
each tier **5 commons + 1 Named + 5 rares**. New ids **20–52**; load-order
**indices 19–51** appended after the boss at index 18 (id 17, `journal.19`).
Never insert or reorder an existing row. Total roster 52 of `MAX_CREATURES=56`.

For every new row `def_index = id - 1`. Family ids are spec §21.1:
Eel 1, Tuna 2, Crab 3, Jelly 4, Barnacle 5, Kelp 6, Ray 7, Squid 8, Angler 9,
Anemone 10, Perch 11, Wrasse 12, Boss 13. Zone indices: Z4=3 (mask 8), Z5=4
(16), Z6=5 (32), Z7=6 (64), Z8=7 (128). Phase masks: day 1, night 2, both 3.
Family id 6 is Kelp: numeric 6 is valid for data rows; a `FAMILY_KELP`
constant is optional Task 1 code, not a data-schema change.

#### Def_index / id map

| Index | ID | Tier | Name | Family | Role | Zone (mask) | Phase (mask) |
| --: | --: | :-- | :--- | :--- | :--- | :--- | :--- |
| 19 | 20 | T2 | Chitin Wrasse | Wrasse (12) | common | Z4 (8) | both (3) |
| 20 | 21 | T2 | Kelp Jelly | Jelly (4) | common | Z4 (8) | night (2) |
| 21 | 22 | T2 | Sunken Barnacle | Barnacle (5) | common | Z4 (8) | both (3) |
| 22 | 23 | T2 | Coral Perch | Perch (11) | common | Z4 (8) | both (3) |
| 23 | 24 | T2 | Rust Ray | Ray (7) | common | Z4 (8) | night (2) |
| 24 | 25 | T2 | Hollowmaw | Angler (9) | named | Z4 (8) | day (1) |
| 25 | 26 | T2 | Abyssal Kelp-Crab | Kelp (6) | rare | Z4+Z5 (24) | both (3) |
| 26 | 27 | T2 | Neon Veil-Jelly | Jelly (4) | rare | Z4+Z5 (24) | night (2) |
| 27 | 28 | T2 | Glass Fang | Angler (9) | rare | Z4+Z5 (24) | both (3) |
| 28 | 29 | T2 | Trench Wrasse | Wrasse (12) | rare | Z4+Z5 (24) | day (1) |
| 29 | 30 | T2 | Sunken Ghost-Ray | Ray (7) | rare | Z4+Z5 (24) | night (2) |
| 30 | 31 | T3 | Trench Eel | Eel (1) | common | Z6 (32) | both (3) |
| 31 | 32 | T3 | Abyssal Tuna | Tuna (2) | common | Z6 (32) | both (3) |
| 32 | 33 | T3 | Sunken Crab | Crab (3) | common | Z6 (32) | both (3) |
| 33 | 34 | T3 | Hollow Jelly | Jelly (4) | common | Z6 (32) | night (2) |
| 34 | 35 | T3 | Pale Squid | Squid (8) | common | Z6 (32) | night (2) |
| 35 | 36 | T3 | Gloomspine | Wrasse (12) | named | Z6 (32) | day (1) |
| 36 | 37 | T3 | Void Ray | Ray (7) | rare | Z6+Z7 (96) | night (2) |
| 37 | 38 | T3 | Ember Angler | Angler (9) | rare | Z6+Z7 (96) | both (3) |
| 38 | 39 | T3 | Mirror Squid | Squid (8) | rare | Z6+Z7 (96) | night (2) |
| 39 | 40 | T3 | Bone Barnacle | Barnacle (5) | rare | Z6+Z7 (96) | both (3) |
| 40 | 41 | T3 | Drowned Kelp | Kelp (6) | rare | Z6+Z7 (96) | both (3) |
| 41 | 42 | T4 | Hadal Eel | Eel (1) | common | Z8 (128) | both (3) |
| 42 | 43 | T4 | Trench Tuna | Tuna (2) | common | Z8 (128) | both (3) |
| 43 | 44 | T4 | Hollow Crab | Crab (3) | common | Z8 (128) | both (3) |
| 44 | 45 | T4 | Deep Jelly | Jelly (4) | common | Z8 (128) | night (2) |
| 45 | 46 | T4 | Pressure Perch | Perch (11) | common | Z8 (128) | both (3) |
| 46 | 47 | T4 | Duskcrown | Kelp (6) | named | Z8 (128) | day (1) |
| 47 | 48 | T4 | Starfall Ray | Ray (7) | rare | Z8 (128) | night (2) |
| 48 | 49 | T4 | Voidglass Squid | Squid (8) | rare | Z8 (128) | both (3) |
| 49 | 50 | T4 | Sunless Angler | Angler (9) | rare | Z8 (128) | both (3) |
| 50 | 51 | T4 | Obsidian Barnacle | Barnacle (5) | rare | Z8 (128) | both (3) |
| 51 | 52 | T4 | Trenchcrown | Kelp (6) | rare | Z8 (128) | both (3) |

Names are ASCII, unique, and all ≤17 chars (max:
`Abyssal Kelp-Crab`/`Obsidian Barnacle` 17), well under `MAX_NAME_LEN=24`; no
name collides with any T1 row. Named creatures are day-only; all rares carry
their commons-zone bit for the ≤10% bleed.

#### Stats, counter, rule count, behavior

Respawn is sub/kill/over. Counter ids: 1 Steel Plate, 2 Brine Net, 3 Electric
Gland, 4 Lure, 5 Pressure Hook, 6 Sonar, 7 Coral Shield. In the behavior column
`(p)` = persistent, `(1s)` = one-shot; percentages are max-stat percentages
(Task 2 precomputes absolute `cond_a` integers). Field pins must equal the rule
where §25.2 names one (`discharge_*`, `blind_chance`, `F_INK`, `F_DECOY`).

| ID | Name | HP | Res | Spd | Atk | Sub | Sale | Respawn | Ctr | Rules | Behavior |
| --: | :--- | --: | --: | --: | --: | --: | --: | :--- | --: | --: | :--- |
| 20 | Chitin Wrasse | 110 | 80 | 8 | 7 | 95 | 25 | 3/9/15 | 1 | 1 | Despair +8; HP<40% MULT_ATK +20 (p) |
| 21 | Kelp Jelly | 100 | 105 | 9 | 6 | 95 | 25 | 3/9/15 | 3 | 1 | Despair +10; RES<50% REGEN_HP 5 (p) |
| 22 | Sunken Barnacle | 140 | 70 | 3 | 6 | 95 | 20 | 3/9/15 | 1 | 1 | HP<50% SET_ARMOR 70 (p); stationary |
| 23 | Coral Perch | 120 | 85 | 11 | 8 | 95 | 30 | 3/9/15 | 5 | 1 | Thrash +6; HP<30% ADD_SPEED +4 (p) |
| 24 | Rust Ray | 105 | 90 | 14 | 7 | 95 | 30 | 3/9/15 | 5 | 1 | Thrash +8; HP<30% SET_FLEE (1s); flee_kind 0 |
| 25 | Hollowmaw | 150 | 110 | 8 | 9 | 80 | 50 | 4/12/20 | 4 | 2 | Despair +10; HP<50% MULT_ATK +20 (p); FIRST_ROUND MISS_STRIKE (1s, F_DECOY) |
| 26 | Abyssal Kelp-Crab | 160 | 105 | 5 | 10 | 60 | 60 | 6/18/30 | 2 | 1 | Shell (resist 50); Thrash +12; HP<40% SET_ARMOR 60 (p) |
| 27 | Neon Veil-Jelly | 130 | 115 | 11 | 9 | 60 | 60 | 6/18/30 | 7 | 2 | Despair +12; RES<50% REGEN_HP 6 (p); HP<50% HULL_DMG 8 (1s; discharge pins HP/50/8) |
| 28 | Glass Fang | 140 | 100 | 9 | 11 | 60 | 65 | 6/18/30 | 4 | 2 | Thrash +8; HP<40% MULT_ATK +20 (p); FIRST_ROUND MISS_STRIKE (1s, F_DECOY) |
| 29 | Trench Wrasse | 150 | 110 | 8 | 11 | 60 | 70 | 6/18/30 | 1 | 1 | HP<30% ADD_SPEED +4 (p); armor_below 30/50 |
| 30 | Sunken Ghost-Ray | 135 | 110 | 16 | 10 | 60 | 65 | 6/18/30 | 6 | 1 | Despair +10; RES<50% REGEN_HP 5 (p); F_PHASING |
| 31 | Trench Eel | 150 | 100 | 10 | 7 | 95 | 35 | 3/9/15 | 3 | 1 | Thrash +8; HP<30% ADD_SPEED +4 (p) |
| 32 | Abyssal Tuna | 175 | 90 | 7 | 9 | 95 | 40 | 3/9/15 | 1 | 1 | Armor 70; HP<30% ADD_SPEED +5 (p) |
| 33 | Sunken Crab | 160 | 110 | 5 | 8 | 95 | 40 | 3/9/15 | 2 | 1 | Shell (resist 50); Thrash +10; HP<50% SET_ARMOR 70 (p) |
| 34 | Hollow Jelly | 145 | 130 | 10 | 7 | 95 | 35 | 3/9/15 | 4 | 1 | Despair +12; RES<50% SET_BLIND 45 (p; blind_chance pin 45) |
| 35 | Pale Squid | 155 | 120 | 12 | 8 | 95 | 45 | 3/9/15 | 6 | 2 | Despair +8; HP<50% REGEN_HP 5 (p); ROUND_MOD/3 SET_INK (p; F_INK) |
| 36 | Gloomspine | 185 | 125 | 8 | 9 | 80 | 60 | 4/12/20 | 7 | 2 | Despair +10; HP<50% MULT_ATK +20 (p); HP<40% HULL_DMG 10 (1s; discharge pins HP/40/10) |
| 37 | Void Ray | 170 | 130 | 16 | 10 | 60 | 75 | 6/18/30 | 6 | 1 | Despair +10; HP<50% REGEN_HP 5 (p); F_PHASING |
| 38 | Ember Angler | 180 | 120 | 9 | 11 | 60 | 80 | 6/18/30 | 4 | 2 | Thrash +8; HP<40% MULT_ATK +20 (p); FIRST_ROUND MISS_STRIKE (1s, F_DECOY) |
| 39 | Mirror Squid | 165 | 130 | 14 | 10 | 60 | 80 | 6/18/30 | 6 | 2 | Despair +8; RES<50% REGEN_HP 5 (p); ROUND_MOD/3 SET_INK (p; F_INK) |
| 40 | Bone Barnacle | 200 | 110 | 4 | 9 | 60 | 70 | 6/18/30 | 1 | 1 | HP<50% SET_ARMOR 70 (p); stationary |
| 41 | Drowned Kelp | 185 | 125 | 6 | 10 | 60 | 75 | 6/18/30 | 2 | 1 | Shell (resist 50); RES<50% REGEN_HP 5 (p) |
| 42 | Hadal Eel | 190 | 110 | 11 | 8 | 95 | 50 | 3/9/15 | 5 | 1 | Despair +12; HP<40% ADD_SPEED +4 (p) |
| 43 | Trench Tuna | 210 | 100 | 7 | 9 | 95 | 55 | 3/9/15 | 1 | 1 | Armor 60; HP<30% ADD_SPEED +5 (p) |
| 44 | Hollow Crab | 200 | 120 | 5 | 8 | 95 | 55 | 3/9/15 | 2 | 1 | Shell (resist 50); Thrash +12; HP<50% SET_ARMOR 70 (p) |
| 45 | Deep Jelly | 185 | 140 | 10 | 7 | 95 | 50 | 3/9/15 | 4 | 2 | Despair +12; HP<50% REGEN_HP 5 (p); RES<50% SET_BLIND 45 (p; blind_chance pin 45) |
| 46 | Pressure Perch | 195 | 125 | 13 | 9 | 95 | 60 | 3/9/15 | 5 | 2 | Thrash +8; HP<30% ADD_SPEED +4 (p); HP<30% SET_FLEE (1s) |
| 47 | Duskcrown | 215 | 130 | 8 | 10 | 80 | 80 | 4/12/20 | 4 | 2 | Despair +10; HP<50% MULT_ATK +20 (p); FIRST_ROUND MISS_STRIKE (1s, F_DECOY) |
| 48 | Starfall Ray | 200 | 135 | 17 | 11 | 60 | 95 | 6/18/30 | 6 | 1 | Despair +10; HP<40% ADD_SPEED +4 (p); F_PHASING |
| 49 | Voidglass Squid | 195 | 135 | 14 | 11 | 60 | 95 | 6/18/30 | 6 | 2 | Despair +8; RES<50% REGEN_HP 5 (p); ROUND_MOD/3 SET_INK (p; F_INK) |
| 50 | Sunless Angler | 210 | 130 | 9 | 12 | 60 | 90 | 6/18/30 | 4 | 2 | Thrash +8; HP<40% MULT_ATK +20 (p); FIRST_ROUND MISS_STRIKE (1s, F_DECOY) |
| 51 | Obsidian Barnacle | 220 | 110 | 4 | 9 | 60 | 85 | 6/18/30 | 1 | 1 | HP<50% SET_ARMOR 70 (p); stationary |
| 52 | Trenchcrown | 200 | 130 | 6 | 10 | 60 | 100 | 6/18/30 | 2 | 1 | Shell (resist 50); RES<50% REGEN_HP 5 (p) |

Every row has at least one bar-switch pressure (coupling override or threshold);
each row has at most one signature trick (decoy, discharge, ink, phasing, shell).
Stat bands hold: T2 HP 100–180 / Res 70–150; T3 HP 140–200 / Res 90–150; T4
HP 180–220 / Res 100–150; commons Attack 6–9, rares 9–12; subdue 95/80/60;
sale T2 20–80, T3 30–90, T4 40–100; respawn commons 3/9/15, Named 4/12/20,
rares 6/18/30; Speed 3–17.

#### Keystones 10–12 (Named only, drop-only)

| Part | Name | Named (index/id) | Drop line | Notes |
| --: | :--- | :--- | :--- | :--- |
| 10 | Hollow Fang | Hollowmaw (24/25) | sub P10×1 | unique T2 Named keystone |
| 11 | Gloom Spine | Gloomspine (35/36) | sub P11×1 | unique T3 Named keystone |
| 12 | Crown Shard | Duskcrown (46/47) | sub P12×1 | unique T4 Named keystone |

Keystones 8 Hooked Barbel and 9 Steel Fins remain the T1 pair. New parts are
used as-is: never refined, never a tool/upgrade cost (`COST_KIND_MAX=9`).
`MAX_PARTS=14`; `items.isKeystone`/`partName`/Cargo/Hoard must accept 8–12.
The §17 boat stays **111 materials + Steel Fins ×2**.

#### Named grudges and legends 1–5

| Named (index/id) | Family | Grudge family | Kind | Value | Effect |
| :--- | :--- | :--- | :--- | --: | :--- |
| Hollowmaw (24/25) | Angler (9) | 9 | GRUDGE_RES (1) | 30 | +30 Resolve |
| Gloomspine (35/36) | Wrasse (12) | 12 | GRUDGE_ARMOR (2) | 30 | armor 100 → 30 (via `cdef.grudge_value`) |
| Duskcrown (46/47) | Kelp (6) | 6 | GRUDGE_RES (1) | 30 | +30 Resolve |

Grudges are Named-only and overkill-of-family-this-run. ARMOR grudge must use
`cdef.grudge_value` (Task 1); Tunisteel keeps value 30. Gloomspine keeps the
default `armor_pct=100` (no base armor reduction); its ARMOR grudge sets armor
to the grudge value 30.

Legend keys (5 total, 2 T1 + 3 new Named): `legend.1` Mileel, `legend.2`
Tunisteel, `legend.3` Hollowmaw, `legend.4` Gloomspine, `legend.5` Duskcrown.
No locations, stats, or tips; no dead `legend.*` keys.

#### Rule budget (total ≤96)

| Tier | Commons (5) | Named (1) | Rares (5) | Authored |
| :-- | --: | --: | --: | --: |
| T2 | 5 | 2 | 7 | 14 |
| T3 | 6 | 2 | 7 | 15 |
| T4 | 7 | 2 | 7 | 16 |
| **Authored** | 18 | 6 | 21 | **45** |
| Shipped T1 | — | — | — | 7 |
| **Total** | — | — | — | **52** |

`MAX_RULES=96`, so 44 spare. Shipped rules occupy indices 0–6; authored rules
occupy 7–51, including one-shot rows beyond index 31. Task 1 widens
`FightState.rule_consumed` to `[3]u32` (96 bits), indexes words/bits in
`behavior.ruleFire` by global rule index, resets all three words in `fight.zig`,
and covers indices 31/32/95 in `ruletest`. Fight state is not saved; no save
bump.

#### Drops (parts; sub / kill / over)

`P<n>` is part id `n` (1 Shell Chip, 2 Plate Scrap, 3 Gland Sac, 4 Brine Vial,
5 Coral Bud, 6 Glow Polyp, 7 Glass Pane, 8–12 keystones).

| ID | Name | Subdued | Killed | Overkilled |
| --: | :--- | :--- | :--- | :--- |
| 20 | Chitin Wrasse | P1×3, P5×1 | P1×2 | P1×1 |
| 21 | Kelp Jelly | P4×3, P1×1 | P4×1, P1×1 | P4×1 |
| 22 | Sunken Barnacle | P1×4, P5×1 | P1×2 | P1×1 |
| 23 | Coral Perch | P4×2, P2×1 | P4×1, P2×1 | P4×1 |
| 24 | Rust Ray | P2×2, P1×2 | P1×2 | P1×1 |
| 25 | Hollowmaw | P3×4, P1×2, P10×1 | P3×2, P1×1 | P3×1 |
| 26 | Abyssal Kelp-Crab | P7×3, P5×2 | P7×1, P5×1 | P5×1 |
| 27 | Neon Veil-Jelly | P6×3, P4×2 | P6×1, P4×1 | P4×1 |
| 28 | Glass Fang | P2×3, P3×2 | P2×2, P3×1 | P2×1 |
| 29 | Trench Wrasse | P5×3, P2×2, P7×1 | P5×1, P2×1 | P2×1 |
| 30 | Sunken Ghost-Ray | P6×3, P4×2 | P6×1, P4×1 | P4×1 |
| 31 | Trench Eel | P3×3, P1×1 | P3×1, P1×1 | P3×1 |
| 32 | Abyssal Tuna | P2×3, P1×1 | P2×2 | P2×1 |
| 33 | Sunken Crab | P5×3, P1×2 | P5×1, P1×1 | P1×1 |
| 34 | Hollow Jelly | P4×3, P1×1 | P4×1, P1×1 | P4×1 |
| 35 | Pale Squid | P4×2, P2×2 | P4×1, P2×1 | P4×1 |
| 36 | Gloomspine | P3×4, P5×2, P11×1 | P3×2, P5×1 | P3×1 |
| 37 | Void Ray | P6×3, P4×2 | P6×1, P4×1 | P4×1 |
| 38 | Ember Angler | P3×3, P2×2 | P3×1, P2×1 | P3×1 |
| 39 | Mirror Squid | P7×3, P4×2 | P7×1, P4×1 | P4×1 |
| 40 | Bone Barnacle | P1×4, P5×2 | P1×2, P5×1 | P1×1 |
| 41 | Drowned Kelp | P6×3, P5×2 | P6×1, P5×1 | P5×1 |
| 42 | Hadal Eel | P3×4, P1×2 | P3×2, P1×1 | P3×1 |
| 43 | Trench Tuna | P2×3, P1×2 | P2×2 | P2×1 |
| 44 | Hollow Crab | P5×4, P1×2 | P5×2, P1×1 | P1×1 |
| 45 | Deep Jelly | P4×3, P3×1 | P4×1, P3×1 | P4×1 |
| 46 | Pressure Perch | P4×2, P2×2 | P4×1, P2×1 | P4×1 |
| 47 | Duskcrown | P5×4, P3×2, P12×1 | P5×2, P3×1 | P3×1 |
| 48 | Starfall Ray | P6×4, P4×2 | P6×1, P4×1 | P4×1 |
| 49 | Voidglass Squid | P7×4, P4×2 | P7×1, P4×1 | P4×1 |
| 50 | Sunless Angler | P6×2, P3×3 | P6×1, P3×1 | P3×1 |
| 51 | Obsidian Barnacle | P1×4, P5×2, P2×2 | P1×2, P2×1 | P1×1 |
| 52 | Trenchcrown | P5×3, P6×2, P7×2 | P5×1, P6×1 | P5×1 |

#### Material-source coverage

| Material | Part | T2 sources | T3 sources | T4 sources |
| :--- | --: | :--- | :--- | :--- |
| 1 Chitin | P1 | 20,21,22,24,25 | 31,32,33,34,40 | 42,43,44,51 |
| 2 Steel Plate | P2 | 23,24,28,29 | 32,35,38 | 43,46,51 |
| 3 Gland | P3 | 25,28 | 31,36,38 | 42,45,47,50 |
| 4 Brine | P4 | 21,23,27,30 | 34,35,37,39 | 45,46,48,49 |
| 5 Coral | P5 | 20,22,26,29 | 33,36,40,41 | 44,47,51,52 |
| 6 Luminescence | P6 | 27,30 (rare) | 37,41 (rare) | 48,50,52 (rare) |
| 7 Glass | P7 | 26,29 (rare) | 39 (rare) | 49,52 (rare) |

Every material 1–7 has at least one T2–T4 source. Luminescence and Glass each
have at least one **rare** source in every T2/T3/T4 band. T1 remains globally
reachable and the boat cost stays 111 materials + Steel Fins ×2.

#### Text plan — exact count 92

| Category | Keys | New | Current | After |
| :--- | :--- | --: | --: | --: |
| Manual | `manual.1..9` | 0 | 9 | 9 |
| Journal | `journal.1..52` | 33 (`journal.20..52`) | 19 | 52 |
| Legend | `legend.1..5` | 3 (`legend.3..5`) | 2 | 5 |
| Zone | `zone.1..3,9` + new 4–8 | 5 (`zone.4..8`) | 4 | 9 |
| Boss | `boss.1..5` | 0 | 5 | 5 |
| Cosmetic | `cosmetic.1..12` | 0 | 12 | 12 |
| **Total** | — | **41** | **51** | **92** |

New journal keys are one per new creature in load order: `journal.<def_index+1>`
= `journal.20..52` for indices 19–51. New zone keys: `zone.4` Kelp Basin,
`zone.5` The Shelf, `zone.6` Wreck Line, `zone.7` The Hollow, `zone.8` The
Trench. Legends: `legend.3` Hollowmaw, `legend.4` Gloomspine, `legend.5`
Duskcrown.

Journal UI: 19 entries per page; 52 entries = 3 pages (19/19/14); header
`Page n/N`; `[`/`]` change page; `1-9/a-j` select within the visible page.
`J` opens the Journal. `[L]` opens Legends as `NAV_LEGENDS=29`; the view renders
all five `legend.*` entries; `Esc` returns to the Journal. No dead legend keys.

#### P33 sim loadouts, seeds, and gates (exact)

- Every one of the 33 T2–T4 rows: **200 fights**, **seeds 0–15**, Steel Plate
  equipped in every loadout.
- T2 loadout: **Hull 125 / Speed 12 / Precision 10 + Steel Plate**.
- T3 loadout: **Hull 150 / Speed 15 / Precision 15 + Steel Plate**.
- T4 loadout: **Hull 200 / Speed 19 / Precision 25 + Steel Plate**.
- Per-row gates: actions **≤12 T2 / ≤14 T3 / ≤15 T4**; ascent **≤15%**;
  bar-switch **>0**.
- Boss feasibility: **Hull 150 and Hull 200**, Speed 15, Precision 15, Steel
  Plate, **Armor variant** (Hull dominates H>P>C>O>S); seeds 0–15; count
  kill+overkill; gate **≥50% at Hull 150** and **≥90% at Hull 200**.
- All five Phase-2 variants are **report-only** evidence, never a gate.

**Stop.** No Task 1+ work has been started. The complete ledger above is the
approval artifact.

### M13 Task 5 sim gate — HARD STOP (not committed)

**User-authorized §25.9 policy correction (no save bump; tooling only).**
`F_SHELL` creatures use a **Strike-only** kill path (never Restrain).
`F_PHASING` creatures are phase-aware: on Phase turns Restrain (a Strike would
miss), on Solid turns the normal `hp > 50% → Strike, else Restrain` split. All
other creatures are unchanged. Spec §25.9 and `sim.chooseAction` carry this
correction; modal states still Attempt and boss mode stays always-Strike.

Implemented the Task 1 plumbing in `sim.zig`: the loadout (`--speed`,
`--precision`, `--tool`) is applied to `FightState` after `startFightDef`;
`--boss` calls `boss.startBoss`, forces the requested variant/axis (default
Armor), and uses an always-Strike policy with Restrain disabled. Existing
`--sim --creature` output is byte-identical to base `a7f3cdaa`.

Added `tests/m13_sim_gate.sh`; it builds `undtool.nix` and runs every T2–T4 row
(ids 20–52, load-order indices 19–51) at `--sim 200`, seeds 0–15, with the P33
loadouts. A gate failure stops Task 5 before commit and Task 6; no stats,
weights, or content were tuned.

Gate result after the policy correction: **M13_SIM FAIL 70 passed / 33
failed**. Boss feasibility passes; the per-row action/ascent/bar-switch gates
still fail. Residual failures:

- **Bar-switch >0 is impossible for the five pure-Strike `F_SHELL` rows**
  under the corrected policy: ids 26, 33, 41, 44, 52 (indices 25, 32, 40, 43,
  51) all report 0%.
- Remaining action/ascent failures: ids 25, 27, 28, 29, 30 (T2); 35, 36, 37,
  38, 39, 40 (T3); 45, 47, 48, 49, 50 (T4).

Per-row worst-seed metrics (action limit T2 ≤12 / T3 ≤14 / T4 ≤15;
ascent ≤150pm; bar-switch >0):

| ID | Index | Tier | Worst actions | Worst ascent pm | Min bar-switch % |
| --: | --: | :-- | --: | --: | --: |
| 20 | 19 | T2 | 9 | 0 | 100 |
| 21 | 20 | T2 | 12 | 5 | 100 |
| 22 | 21 | T2 | 9 | 0 | 100 |
| 23 | 22 | T2 | 10 | 5 | 100 |
| 24 | 23 | T2 | 10 | 0 | 95 |
| 25 | 24 | T2 | 13 | 620 | 100 |
| 26 | 25 | T2 | 9 | 0 | 0 |
| 27 | 26 | T2 | 13 | 960 | 100 |
| 28 | 27 | T2 | 12 | 845 | 100 |
| 29 | 28 | T2 | 12 | 730 | 100 |
| 30 | 29 | T2 | 13 | 1000 | 100 |
| 31 | 30 | T3 | 12 | 0 | 100 |
| 32 | 31 | T3 | 12 | 5 | 100 |
| 33 | 32 | T3 | 9 | 0 | 0 |
| 34 | 33 | T3 | 14 | 0 | 100 |
| 35 | 34 | T3 | 18 | 145 | 100 |
| 36 | 35 | T3 | 15 | 250 | 100 |
| 37 | 36 | T3 | 15 | 1000 | 100 |
| 38 | 37 | T3 | 14 | 945 | 100 |
| 39 | 38 | T3 | 16 | 910 | 100 |
| 40 | 39 | T3 | 16 | 345 | 100 |
| 41 | 40 | T3 | 10 | 0 | 0 |
| 42 | 41 | T4 | 13 | 0 | 100 |
| 43 | 42 | T4 | 13 | 0 | 100 |
| 44 | 43 | T4 | 11 | 0 | 0 |
| 45 | 44 | T4 | 22 | 75 | 100 |
| 46 | 45 | T4 | 15 | 5 | 100 |
| 47 | 46 | T4 | 18 | 260 | 100 |
| 48 | 47 | T4 | 18 | 460 | 100 |
| 49 | 48 | T4 | 20 | 500 | 100 |
| 50 | 49 | T4 | 17 | 545 | 100 |
| 51 | 50 | T4 | 17 | 65 | 100 |
| 52 | 51 | T4 | 11 | 0 | 0 |

Boss feasibility (def 18, Speed15/Precision15/Steel Plate, seeds 0–15, 200
fights each; Kill+Overkill counts as defeat):

| Hull | Variant | Defeats | Total | Rate pm | Role |
| --: | --: | --: | --: | --: | :--- |
| 150 | 0 Armor | 2975 | 3200 | 929 | **gate ≥500 PASS** |
| 200 | 0 Armor | 3200 | 3200 | 1000 | **gate ≥900 PASS** |
| 150 | 1 Sliver | 0 | 3200 | 0 | report-only |
| 150 | 2 Hoard | 2975 | 3200 | 929 | report-only |
| 150 | 3 Drown | 1173 | 3200 | 366 | report-only |
| 150 | 4 Blur | 118 | 3200 | 36 | report-only |
| 200 | 1 Sliver | 2388 | 3200 | 746 | report-only |
| 200 | 2 Hoard | 3200 | 3200 | 1000 | report-only |
| 200 | 3 Drown | 3200 | 3200 | 1000 | report-only |
| 200 | 4 Blur | 3197 | 3200 | 999 | report-only |

Evidence: `ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m13_t5_gate2 sh
examples/z98/undersanded/tests/m13_sim_gate.sh` → exit 1,
`M13_SIM FAIL 70 passed / 33 failed`. `sim_test` PASS (10 cases, including
`shell_pure_strike` and `phasing_phase_solid`); `TIER_M12 PASS 164 passed /
0 failed`. Hard stop: no commit, no Task 6.

## M13.1 preflight

Task 0 preflight for the M13.1 playability/balance plan
(`docs/superpowers/plans/2026-11-25-undersanded-m13.1-playability-balance-plan.md`)
against spec §21.3 / §25.9 / §38 P34. **No content row is edited in Task 0**
(and Tasks 0–2 are content-free by plan); no plan/spec/code/content/sim edit is
made here. The existing Task 5 WIP is preserved as Task 1's starting point; it
is not reset.

- **HEAD:** `a1ee6d9d446b19386d8590b0dbf71f5c37de77a3`
  (`docs(undersanded): add M13.1 playability plan`), branch `undersanded/m13`.
- **Compiler:** `/tmp/seed151_build/zig1_5_clean` (seed v151), md5
  `a2fc81055dc1cb7a67099fe3934d22ee`.
- **Baseline `TIER_M12`:** `ZIG=/tmp/seed151_build/zig1_5_clean
  OUT=/tmp/m13_1_t0_baseline sh
  examples/z98/undersanded/tests/tier_m12_audio.sh` →
  **`TIER_M12 PASS 164 passed / 0 failed`**, exit 0. Nested in the same run:
  **`TIER_M10.1 PASS 133/0`** and **`TIER_M10 PASS 71/0`**. The SLOW DSound
  probe is evidence-only (no DirectSound device in this container) and is not a
  gate.
- **Current WIP state (Task 1 input):**
  - `examples/z98/undersanded/sim.zig` — Task 5 loadout
    (`--speed`/`--precision`/`--tool`), boss variant/hull mode, and the
    user-authorized Shell/Phasing policy correction.
  - `examples/z98/undersanded/tests/sim_test.zig` — `shell_pure_strike` and
    `phasing_phase_solid` cases.
  - `examples/z98/undersanded/tests/m13_sim_gate.sh` — untracked P33
    per-row + boss gate.
  - `examples/z98/undersanded/NOTES.md` — the M13 Task 5 HARD STOP record
    above. Task 0 commits only this file; the code/gate WIP stays uncommitted
    for Task 1.

### Frozen prepared-policy table (spec §25.9 / §21.3 / P34)

| Item | Frozen policy |
| :--- | :--- |
| Tool per row | Equip `cdef.counter_tool` when present; fallback **Steel Plate (1)** when absent/0, reported rather than silent. Counter ids: 1 Plate, 2 Brine Net, 3 Electric Gland, 4 Lure, 5 Pressure Hook, 6 Sonar, 7 Coral Shield. |
| Shell + Brine | `F_SHELL` with Brine Net takes the **subdue** path (Brine ignores Shell); bar-switch required. |
| Shell without Brine | `F_SHELL` without Brine Net uses **Strike-only kill** (never Restrain); bar-switch exempt. |
| Phasing | `F_PHASING`: Phase turn → **Restrain**; Solid turn → normal `hp > 50% → Strike, else Restrain` split. |
| Lure / Sonar | Lure vs decoy, Sonar vs ink; the counter suppresses the effect; no new misses. |
| Flee / Hook | Pressure Hook vs flee; Hook prevents the flee. |
| Discharge / Shield | Coral Shield vs discharge; Shield negates the discharge. |
| Gland | Electric Gland vs high attack. |
| Modal / boss | Modal state → Attempt; boss → Steel Plate, Strike-only, Restrain disabled. |
| Kill/subdue estimate | `subdue ≈ hp/2/20 + res*100/(14*resist)`; `kill ≈ hp/20` (integer). Take **kill only when kill is ≥3 actions shorter**; otherwise subdue. |
| Bar rule | `bar-switch >0` is required only for fights ending in **subdue or flee** (creature/player). Pure **kill/overkill** rows are exempt and reported. |

## M13.1 Task 2 prepared gate

Prepared-player gate on top of Task 1 (`--prepared`, counter tool, kill/subdue
policy). **No content, `data.z98`, table, tool, economy, save, RNG, phase, or
audio file is edited.** Boss stays on its existing gate: `--tool 1` (Steel
Plate), **not** prepared.

- **HEAD:** `e0747550` (`fix(undersanded): M13.1 prepared policy corrections`),
  branch `undersanded/m13`.
- **Compiler:** `/tmp/seed151_build/zig1_5_clean` (seed v151), md5
  `a2fc81055dc1cb7a67099fe3934d22ee`.

`tests/m13_sim_gate.sh` now runs every T2–T4 row with `--prepared` and the
pinned Hull/Speed/Precision loadouts, with no forced `--tool`. Each row prints
its **expected counter tool** (`counter_tool` 1..7, else Steel Plate 1) parsed
from the authored `data.z98` rows, so tool evidence is in the table. The bar
rule is applied per seed: `bar-switch >0` is required only when that seed's
200-fight aggregate has `subdue + fled > 0`; pure kill/overkill seeds are
exempt and reported. Action/ascent gates are unchanged (worst seed). The gate
also builds, links, runs, and requires `sim_policy_test` PASS (11 cases); it
does not edit `tier_m3_sim.sh`.

Gate result: **M13_SIM FAIL 90 passed / 17 failed** (9 residual rows: 8 fail
both action and ascent, 1 fails action only). All bar-switch checks pass or are
correctly exempt. Boss feasibility passes; no content was tuned.

Prepared per-row table (200 fights x seeds 0–15; **bold** = residual row;
`min bar-switch % = -` means pure kill/overkill and exempt; outcomes are the
row aggregate `sub:kill:over:fled:asc`):

| ID | Idx | Tier | Tool | Worst actions / limit | Worst ascent pm | Min bar-switch % | Bar req | Outcomes |
| --: | --: | :-- | --: | --: | --: | --: | --: | :-- |
| 20 | 19 | T2 | 1 Plate | 9 / 12 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 21 | 20 | T2 | 3 Gland | 7 / 12 | 0 | - | 0 | 0:2731:469:0:0 |
| 22 | 21 | T2 | 1 Plate | 9 / 12 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 23 | 22 | T2 | 5 Hook | 6 / 12 | 0 | - | 0 | 0:2444:756:0:0 |
| 24 | 23 | T2 | 5 Hook | 6 / 12 | 0 | - | 0 | 0:2154:1046:0:0 |
| 25 | 24 | T2 | 4 Lure | 10 / 12 | 5 | - | 0 | 0:3197:0:0:3 |
| **26** | **25** | **T2** | **2 Brine** | **13 / 12** | **510** | 100 | 1 | 1820:0:0:0:1380 |
| 27 | 26 | T2 | 7 Shield | 9 / 12 | 0 | - | 0 | 0:3200:0:0:0 |
| 28 | 27 | T2 | 4 Lure | 9 / 12 | 0 | - | 0 | 0:2801:399:0:0 |
| 29 | 28 | T2 | 1 Plate | 8 / 12 | 0 | - | 0 | 0:2929:271:0:0 |
| **30** | **29** | **T2** | **6 Sonar** | **13 / 12** | **1000** | - | 0 | 0:0:0:0:3200 |
| 31 | 30 | T3 | 3 Gland | 9 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 32 | 31 | T3 | 1 Plate | 12 / 14 | 5 | 100 | 1 | 3197:0:0:0:3 |
| 33 | 32 | T3 | 2 Brine | 13 / 14 | 5 | 100 | 1 | 3199:0:0:0:1 |
| 34 | 33 | T3 | 4 Lure | 11 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 35 | 34 | T3 | 6 Sonar | 13 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 36 | 35 | T3 | 7 Shield | 12 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| **37** | **36** | **T3** | **6 Sonar** | **15 / 14** | **1000** | - | 0 | 0:0:0:0:3200 |
| 38 | 37 | T3 | 4 Lure | 11 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 39 | 38 | T3 | 6 Sonar | 11 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| **40** | **39** | **T3** | **1 Plate** | **16 / 14** | **345** | 100 | 1 | 2447:0:0:0:753 |
| **41** | **40** | **T3** | **2 Brine** | **15 / 14** | **915** | 100 | 1 | 392:0:0:0:2808 |
| 42 | 41 | T4 | 5 Hook | 13 / 15 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 43 | 42 | T4 | 1 Plate | 13 / 15 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 44 | 43 | T4 | 2 Brine | 14 / 15 | 5 | 100 | 1 | 3199:0:0:0:1 |
| **45** | **44** | **T4** | **4 Lure** | **25 / 15** | **215** | - | 0 | 0:2637:0:0:563 |
| 46 | 45 | T4 | 5 Hook | 11 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| 47 | 46 | T4 | 4 Lure | 15 / 15 | 5 | - | 0 | 0:3199:0:0:1 |
| **48** | **47** | **T4** | **6 Sonar** | **19 / 15** | **615** | 100 | 1 | 1529:0:0:0:1671 |
| 49 | 48 | T4 | 6 Sonar | 12 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| 50 | 49 | T4 | 4 Lure | 12 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| **51** | **50** | **T4** | **1 Plate** | **17 / 15** | 65 | 100 | 1 | 3054:0:0:0:146 |
| **52** | **51** | **T4** | **2 Brine** | **19 / 15** | **400** | 100 | 1 | 2069:0:0:0:1131 |

Residual rows (exact, Task 3 input — no content edited):

| ID | Idx | Tier | Tool | Action | Gate | Ascent pm | Gate | Cause summary |
| --: | --: | :-- | --: | --: | --: | --: | --: | :--- |
| 26 | 25 | T2 | 2 Brine | 13 | >12 | 510 | >150 | Shell+Brine subdue; long fight, thrash sustain |
| 30 | 29 | T2 | 6 Sonar | 13 | >12 | 1000 | >150 | Phasing; every seed ascends before subdue |
| 37 | 36 | T3 | 6 Sonar | 15 | >14 | 1000 | >150 | Phasing; every seed ascends before subdue |
| 40 | 39 | T3 | 1 Plate | 16 | >14 | 345 | >150 | Stationary Plate subdue; long fight |
| 41 | 40 | T3 | 2 Brine | 15 | >14 | 915 | >150 | Shell+Brine subdue; most seeds ascend |
| 45 | 44 | T4 | 4 Lure | 25 | >15 | 215 | >150 | Decoy kill path; very long fight |
| 48 | 47 | T4 | 6 Sonar | 19 | >15 | 615 | >150 | Phasing; many seeds ascend before subdue |
| 51 | 50 | T4 | 1 Plate | 17 | >15 | 65 | <=150 | Plate subdue; actions only |
| 52 | 51 | T4 | 2 Brine | 19 | >15 | 400 | >150 | Shell+Brine subdue; many seeds ascend |

Boss feasibility (def 18, Speed15/Precision15/**Steel Plate `--tool 1`**, not
prepared; seeds 0–15, 200 fights each; Kill+Overkill counts as defeat):

| Hull | Variant | Defeats | Total | Rate pm | Role |
| --: | --: | --: | --: | --: | :--- |
| 150 | 0 Armor | 2975 | 3200 | 929 | **gate ≥500 PASS** |
| 200 | 0 Armor | 3200 | 3200 | 1000 | **gate ≥900 PASS** |
| 150 | 1 Sliver | 0 | 3200 | 0 | report-only |
| 150 | 2 Hoard | 2975 | 3200 | 929 | report-only |
| 150 | 3 Drown | 1173 | 3200 | 366 | report-only |
| 150 | 4 Blur | 118 | 3200 | 36 | report-only |
| 200 | 1 Sliver | 2388 | 3200 | 746 | report-only |
| 200 | 2 Hoard | 3200 | 3200 | 1000 | report-only |
| 200 | 3 Drown | 3200 | 3200 | 1000 | report-only |
| 200 | 4 Blur | 3197 | 3200 | 999 | report-only |

Evidence: `ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m13_1_t2_gate sh
examples/z98/undersanded/tests/m13_sim_gate.sh` → exit 1,
`M13_SIM FAIL 90 passed / 17 failed`; `sim_policy_test PASS (11 cases)`;
`TIER_M12 PASS 164 passed / 0 failed` (nested `TIER_M10.1 PASS 133/0`,
`TIER_M10 PASS 71/0`). Task 2 STOP: gate/NOTES only; residual rows await the
Task 3 STOP-present proposal and explicit approval before any content edit.

## M13.1 Task 3 residual proposal

Docs-only STOP-present for Task 4 approval. **No content, `data.z98`, table,
tool, economy, save, RNG, phase, or spec file is edited by this task; nothing
below is applied.** The Task 2 residual table above is unchanged; this section
only adds the current stats/mechanics, the prepared evidence, and the smallest
candidate change for each failing row. Task 4 requires explicit approval of the
full change/exception set; this record does not claim approval.

- **HEAD:** `512d3e79` (`example(undersanded): M13.1 prepared gate`), branch
  `undersanded/m13`.
- **Inputs:** Task 2 residual table (above), authored `data.z98` current stats,
  spec §21.3 bands, §14.5 and §25.9 counters. Proposed results marked below were
  validated only in a throwaway `/tmp` copy during Task 2; they are not applied.
- **Docs-only:** this task edits NOTES only; no gate is rerun.

### Critical approval gap (record only — unapproved)

The prior user option-2 approval covered **"T3/T4 band exceptions."** The Task 2
candidates need more than that. The full exception set is:

| Tier | Stat | Residual rows (proposed value) | §21.3 allowed range | Covered by option-2? |
| :-- | :-- | :-- | :-- | :-- |
| T2 | HP minimum | 30 (90) | 100–180 | **No** |
| T2 | Resolve minimum | 30 (60) | 70–150 | **No** |
| T3 | HP minimum | 37 (120), 41 (120) | 140–200 | Yes |
| T3 | Resolve minimum | 37 (70), 41 (70) | 90–150 | Yes |
| T4 | HP minimum | 48 (160), 52 (140) | 180–220 | Yes |
| T4 | Resolve minimum | 48 (80), 52 (70) | 100–150 | Yes |
| any | rare Attack minimum | 30 (8), 37 (8), 41 (6) | rares 9–12 | **No** |

**Unapproved exceptions:** the **T2 HP/Resolve** cuts (ID 30) and the **rare
Attack** cuts (ID 30, 37, 41) are outside the option-2 scope and are not
approved. Two other proposals are content changes, not §21.3 band exceptions:
the F_PHASING `counter_tool` 6→2 decision (below) and ID 45's
`despair_regen` 12→6. None of these is applied.

### Current stats / mechanics (`data.z98`, current HEAD)

| ID | Idx | Tier | Current HP/Res/Spd/Atk | Signature / coupling | Counter | Subdue |
| --: | --: | :-- | :-- | :--- | --: | --: |
| 26 | 25 | T2 | 160/105/5/10 | `F_SHELL`, thrash_regen 12, resist_restrain 50 | 2 Brine | 60 |
| 30 | 29 | T2 | 135/110/16/10 | `F_PHASING`, despair_regen 10 | 6 Sonar | 60 |
| 37 | 36 | T3 | 170/130/16/10 | `F_PHASING`, despair_regen 10 | 6 Sonar | 60 |
| 40 | 39 | T3 | 200/110/4/9 | `F_STATIONARY` | 1 Plate | 60 |
| 41 | 40 | T3 | 185/125/6/10 | `F_SHELL`, resist_restrain 50 | 2 Brine | 60 |
| 45 | 44 | T4 | 185/140/10/7 | common; despair_regen 12, blind 45 | 4 Lure | 95 |
| 48 | 47 | T4 | 200/135/17/11 | `F_PHASING`, despair_regen 10 | 6 Sonar | 60 |
| 51 | 50 | T4 | 220/110/4/9 | `F_STATIONARY` | 1 Plate | 60 |
| 52 | 51 | T4 | 200/130/6/10 | `F_SHELL`, resist_restrain 50 | 2 Brine | 60 |

### Prepared evidence (Task 2; unchanged)

| ID | Worst actions / limit | Worst ascent pm | Bar | Failure |
| --: | :-- | --: | :-- | :-- |
| 26 | 13 / 12 | 510 | 100% required | action + ascent |
| 30 | 13 / 12 | 1000 | exempt (pure ascent) | action + ascent |
| 37 | 15 / 14 | 1000 | exempt (pure ascent) | action + ascent |
| 40 | 16 / 14 | 345 | 100% required | action + ascent |
| 41 | 15 / 14 | 915 | 100% required | action + ascent |
| 45 | 25 / 15 | 215 | exempt (pure kill/ascent) | action + ascent |
| 48 | 19 / 15 | 615 | 100% required | action + ascent |
| 51 | 17 / 15 | 65 | 100% required | action only |
| 52 | 19 / 15 | 400 | 100% required | action + ascent |

### Smallest proposed change per row

| ID | Proposed change | Validated result (throwaway copy) | §21.3 classification |
| --: | :--- | :--- | :--- |
| 26 | HP 160→150, Resolve 105→70, Attack 10→9 | 12 actions / 140 pm | **within §21.3** (T2 HP 150, Res 70, rare Atk 9) |
| 30 | counter_tool 6→2 (Brine) + HP 135→90, Resolve 110→60, Attack 10→8 | 12 actions / 145 pm | **exceptions:** T2 HP 90 < 100; T2 Res 60 < 70; rare Atk 8 < 9; plus tool content change |
| 37 | counter_tool 6→2 (Brine) + HP 170→120, Resolve 130→70, Attack 10→8 | 14 actions / 135 pm | **exceptions:** T3 HP 120 < 140; T3 Res 70 < 90; rare Atk 8 < 9; plus tool content change |
| 40 | HP 200→170 | 9 actions / 0 pm (route flips to kill; bar exempt) | **within §21.3** (T3 HP 170). In-band alternative: HP 180 + Resolve 90 → 14 / 125 pm |
| 41 | HP 185→120, Resolve 125→70, Attack 10→6 | 14 actions / 10 pm | **exceptions:** T3 HP 120 < 140; T3 Res 70 < 90; rare Atk 6 < 9 |
| 45 | despair_regen 12→6 | 14 actions / 0 pm | **behavior/mechanic change** (not a §21.3 stat band) |
| 48 | counter_tool 6→2 (Brine) + HP 200→160, Resolve 135→80, Attack 11→9 | 14 actions / 25 pm | **exceptions:** T4 HP 160 < 180; T4 Res 80 < 100; rare Atk 9 is in band; plus tool content change |
| 51 | Resolve 110→126 | 12 actions / 0 pm (route flips to kill; bar exempt) | **within §21.3** (T4 Res 126). In-band alternative: HP 220→200 + Resolve 110→120 → 11 / 0 pm |
| 52 | HP 200→140, Resolve 130→70, Attack 10→9 | 14 actions / 45 pm | **exceptions:** T4 HP 140 < 180; T4 Res 70 < 100; rare Atk 9 is in band |

Rows 26, 40, and 51 need no band exception. Row 45 is a behavior (regeneration)
change, not a stat-band change. Rows 30, 37, 41, 48, and 52 need the exact
exceptions listed above.

### Phasing `counter_tool` 6 Sonar vs 2 Brine (proposal only)

For the `F_PHASING` residual rows **30, 37, 48**, the authored counter is
`counter_tool=6` (Sonar). Sonar reveals Speed/the flip and prevents ink, but it
does **not** remove the Phasing Solid-turn Restrain reduction; **Brine Net**
does (`Restrain ignores Shell and Phasing reduction`, spec §14.5/§25.9; plan
global constraint "Brine Net vs Shell/Phasing"). §14.5 lists Brine Net as a
permitted Ghost-Ray counter (alongside Sonar and Lure), and these rows are ray
variants.

- **Proposal A (content change):** set `counter_tool` 6→2 on IDs 30, 37, 48 so
  the prepared policy equips Brine. This is the tool-change part of the ID
  30/37/48 candidates above.
- **Proposal B (no tool change):** keep Sonar and rely on the listed stat-band
  exceptions. Task 2 found Brine fixes the Solid reduction but not the long
  <30% Phase tail, so the tool change alone is not claimed sufficient; the
  validated candidates above combine it with the stat cuts.

This is recorded as a decision to approve or reject, **not a change**; it is
unapproved and not applied.

### Counterplay-addition alternative (not selected)

Task 2 noted a smaller cross-row counterplay addition (e.g. Brine vs
Phasing/Shell adding a small Restrain-damage or weak-point bonus) could replace
the sub-band HP/Resolve cuts. It would add a new mechanic/schema surface and
therefore carries cross-milestone cost: `data_schema.zig` / `tables_t1.zig`,
M5/M6 (tools/economy) and M15 (balance) plus a spec amendment. That cost is
higher than the stat-band exceptions, so it is listed for comparison only and is
not proposed as the smallest change.

**No content is edited. Task 4 may apply only after explicit approval of the
full exception and content-change set above (T2 HP/Resolve, T3/T4 HP/Resolve,
rare Attack, the three `counter_tool` changes, and ID 45's `despair_regen`).
This record does not claim that approval.**

## M13.1 Task 4 approved balance

**Approval:** the user approved **option A** for the full Task 3 exception and
content-change set (T2 HP/Resolve, T3/T4 HP/Resolve, rare Attack, the three
Phasing `counter_tool` changes, and ID 45's `despair_regen`). This task applies
exactly that set; no other content, stat, behavior, save, RNG, phase, or audio
change is made and no mechanic is cut.

Apply only the approved rows in `data.z98`:

| ID | Tier | Applied change |
| --: | :-- | :--- |
| 26 | T2 | HP 160→150, Resolve 105→70, Attack 10→9 |
| 30 | T2 | HP 135→90, Resolve 110→60, Attack 10→8, `counter_tool` 6→2 (Brine) |
| 37 | T3 | HP 170→120, Resolve 130→70, Attack 10→8, `counter_tool` 6→2 (Brine) |
| 40 | T3 | HP 200→170 (only) |
| 41 | T3 | HP 185→120, Resolve 125→70, Attack 10→6 |
| 45 | T4 | `despair_regen` 12→6 (only) |
| 48 | T4 | HP 200→160, Resolve 135→80, Attack 11→9, `counter_tool` 6→2 (Brine) |
| 51 | T4 | Resolve 110→126 (only) |
| 52 | T4 | HP 200→140, Resolve 130→70, Attack 10→9 |

Supporting records:

- **Spec §21.3:** added the explicit `M13.1 approved exceptions (option A)`
  table covering the T2/T3/T4 HP/Resolve and rare-Attack exceptions, the ID 45
  behavior value, and the Phasing Brine counter-tool change.
- **`fallback_rows.zig`:** regenerated with native
  `undtool.nix --emit-fallback .` (not hand-edited); only the 9 rows above
  differ, in the fields above.
- **`tests/fixtures/defs_golden.txt`:** regenerated from the canonical
  `undtool.nix --dump-defs examples/z98/undersanded/data.z98`; only the 9 rows
  differ, in the fields above.
- **`m13_content_test`:** updated the 9 authored `ROWS` expectations to the new
  values (HP/Resolve/Attack/`despair_regen`/`ctr`); all other fields, cases, and
  assertion strength unchanged.
- **`data_content_test` / `data_load_test`:** no authored scalar needed changing
  — they assert the loaded `data.z98`, the golden dump, and the regenerated
  fallback agree, which they now do. No case removed or weakened.

### Gate and test numbers (post-change)

- `M13_SIM`: **PASS 107 passed / 0 failed** — all 33 T2–T4 rows plus boss and
  bar rule green.
- `sim_policy_test`: **PASS** (11 cases).
- `m13_content_test`: **PASS**.
- `data_load_test`: **PASS**.
- `data_content_test`: **PASS**.
- `TIER_M12`: **PASS 164 passed / 0 failed** (nested `TIER_M10.1 PASS 133/0`,
  `TIER_M10 PASS 71/0`; DirectSound probe is the usual evidence-only skip).
- Boss (unchanged, Steel Plate): Hull150 Armor 2975/3200 = **929 pm** (gate
  ≥500 pm PASS); Hull200 Armor 3200/3200 = **1000 pm** (gate ≥900 pm PASS).

Changed-row prepared evidence (200 fights x seeds 0–15; worst-seed actions /
ascent, minimum bar-switch over subdue/flee seeds):

| ID | Tier | Tool | Worst actions / limit | Worst ascent pm | Bar switch |
| --: | :-- | --: | --: | --: | :-- |
| 26 | T2 | 2 Brine | 12 / 12 | 140 | 100% |
| 30 | T2 | 2 Brine | 12 / 12 | 145 | 100% |
| 37 | T3 | 2 Brine | 14 / 14 | 135 | 100% |
| 40 | T3 | 1 Plate | 9 / 14 | 0 | exempt (pure kill) |
| 41 | T3 | 2 Brine | 14 / 14 | 10 | 100% |
| 45 | T4 | 4 Lure | 14 / 15 | 0 | exempt (pure kill) |
| 48 | T4 | 2 Brine | 14 / 15 | 25 | 100% |
| 51 | T4 | 1 Plate | 12 / 15 | 0 | exempt (pure kill) |
| 52 | T4 | 2 Brine | 14 / 15 | 45 | 100% |

### Manual playtest

A native `--play` path exists in `undtool.nix`, but no interactive manual
playtest was performed in this automation session (no interactive terminal;
Wine/X11 were not used). The exact prepared-sim worst-seed action counts for
T2/T3/T4 changed rows are recorded in the table above as the playtest evidence.

## M13.1 Task 5 completion handoff

**Status:** M13.1 gate complete — the prepared policy passes all 33 T2–T4 rows
and the boss gate. No content is cut; mechanics are intact; no save, RNG,
phase, or audio change. This is a docs-only handoff, and a **STOP-present for
user sign-off before M13 Task 6 (tier) and M14**. Task 6 was not started.

- **HEAD:** `2c428cdf` (`example(undersanded): M13.1 balance pass`), branch
  `undersanded/m13`.
- **Compiler:** `/tmp/seed151_build/zig1_5_clean` (seed v151), md5
  `a2fc81055dc1cb7a67099fe3934d22ee`.
- **Prepared gate:** `ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m13_t5_gate
  sh examples/z98/undersanded/tests/m13_sim_gate.sh` → **M13_SIM PASS 107
  passed / 0 failed** (33 rows + boss + bar rule; `sim_policy_test` 11 cases
  PASS).
- **Tier:** `ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m13_t5_tier12
  sh examples/z98/undersanded/tests/tier_m12_audio.sh` → **TIER_M12 PASS 164
  passed / 0 failed** (nested `TIER_M10.1 PASS 133/0`, `TIER_M10 PASS 71/0`;
  DirectSound probe is the usual evidence-only skip).

Final prepared per-row table (200 fights x seeds 0–15, pinned loadouts;
`min bar-switch % = -` means pure kill/overkill and exempt; outcomes are the row
aggregate `sub:kill:over:fled:asc`):

| ID | Idx | Tier | Tool | Worst actions / limit | Worst ascent pm | Min bar-switch % | Bar req | Outcomes |
| --: | --: | :-- | --: | --: | --: | --: | --: | :-- |
| 20 | 19 | T2 | 1 Plate | 9 / 12 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 21 | 20 | T2 | 3 Gland | 7 / 12 | 0 | - | 0 | 0:2731:469:0:0 |
| 22 | 21 | T2 | 1 Plate | 9 / 12 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 23 | 22 | T2 | 5 Hook | 6 / 12 | 0 | - | 0 | 0:2444:756:0:0 |
| 24 | 23 | T2 | 5 Hook | 6 / 12 | 0 | - | 0 | 0:2154:1046:0:0 |
| 25 | 24 | T2 | 4 Lure | 10 / 12 | 5 | - | 0 | 0:3197:0:0:3 |
| 26 | 25 | T2 | 2 Brine | 12 / 12 | 140 | 100 | 1 | 2845:0:0:0:355 |
| 27 | 26 | T2 | 7 Shield | 9 / 12 | 0 | - | 0 | 0:3200:0:0:0 |
| 28 | 27 | T2 | 4 Lure | 9 / 12 | 0 | - | 0 | 0:2801:399:0:0 |
| 29 | 28 | T2 | 1 Plate | 8 / 12 | 0 | - | 0 | 0:2929:271:0:0 |
| 30 | 29 | T2 | 2 Brine | 12 / 12 | 145 | 100 | 1 | 2848:0:0:0:352 |
| 31 | 30 | T3 | 3 Gland | 9 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 32 | 31 | T3 | 1 Plate | 12 / 14 | 5 | 100 | 1 | 3197:0:0:0:3 |
| 33 | 32 | T3 | 2 Brine | 13 / 14 | 5 | 100 | 1 | 3199:0:0:0:1 |
| 34 | 33 | T3 | 4 Lure | 11 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 35 | 34 | T3 | 6 Sonar | 13 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 36 | 35 | T3 | 7 Shield | 12 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 37 | 36 | T3 | 2 Brine | 14 / 14 | 135 | 100 | 1 | 2867:0:0:0:333 |
| 38 | 37 | T3 | 4 Lure | 11 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 39 | 38 | T3 | 6 Sonar | 11 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 40 | 39 | T3 | 1 Plate | 9 / 14 | 0 | - | 0 | 0:3200:0:0:0 |
| 41 | 40 | T3 | 2 Brine | 14 / 14 | 10 | 100 | 1 | 3181:0:0:0:19 |
| 42 | 41 | T4 | 5 Hook | 13 / 15 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 43 | 42 | T4 | 1 Plate | 13 / 15 | 0 | 100 | 1 | 3200:0:0:0:0 |
| 44 | 43 | T4 | 2 Brine | 14 / 15 | 5 | 100 | 1 | 3199:0:0:0:1 |
| 45 | 44 | T4 | 4 Lure | 14 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| 46 | 45 | T4 | 5 Hook | 11 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| 47 | 46 | T4 | 4 Lure | 15 / 15 | 5 | - | 0 | 0:3199:0:0:1 |
| 48 | 47 | T4 | 2 Brine | 14 / 15 | 25 | 100 | 1 | 3168:0:0:0:32 |
| 49 | 48 | T4 | 6 Sonar | 12 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| 50 | 49 | T4 | 4 Lure | 12 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| 51 | 50 | T4 | 1 Plate | 12 / 15 | 0 | - | 0 | 0:3200:0:0:0 |
| 52 | 51 | T4 | 2 Brine | 14 / 15 | 45 | 100 | 1 | 3113:0:0:0:87 |

Boss numbers (Steel Plate `--tool 1`, not prepared; seeds 0–15; variant 0 Armor
is the gate and variants 1–4 are report-only):

| Hull | Variant | Defeats / total | Rate pm | Role |
| --: | --: | --: | --: | :-- |
| 150 | 0 | 2975 / 3200 | 929 | gate >=500 pm PASS |
| 200 | 0 | 3200 / 3200 | 1000 | gate >=900 pm PASS |
| 150 | 1 | 0 / 3200 | 0 | report-only |
| 150 | 2 | 2975 / 3200 | 929 | report-only |
| 150 | 3 | 1173 / 3200 | 366 | report-only |
| 150 | 4 | 118 / 3200 | 36 | report-only |
| 200 | 1 | 2388 / 3200 | 746 | report-only |
| 200 | 2 | 3200 / 3200 | 1000 | report-only |
| 200 | 3 | 3200 / 3200 | 1000 | report-only |
| 200 | 4 | 3197 / 3200 | 999 | report-only |

### M14 amendment notes (review input)

No plan, spec, code, or content is edited by this handoff.

- **Family bases/recolors:** all 33 M13 rows (IDs 20–52) stay inside the frozen
  §21.1 family→base map and use recolors only; M13.1 changed no name, family,
  base, or sprite. M14 Task 0/2 can therefore build the recolor matrix from the
  existing bases with no new silhouette.
- **Row counter-tool changes:** IDs **30, 37, 48** move `counter_tool` 6 (Sonar
  Ping) → 2 (Brine Net). This uses the existing tool and the existing
  §14.5/§21.3 permission; it implies no new tool asset, manifest row, or
  economy change.
- **No new tool/weak-point schema:** M13.1 added no tool, weak point, economy,
  or `data_schema` field. Only the approved T2/T3/T4 stat cuts, ID 45
  `despair_regen` 12→6, and those three counter-tool values changed.
- **T4 asset recolor implication:** T4 rows 42–52 still map to existing bases —
  Hadal Eel→`eel00`, Trench Tuna→`tuna00`, Hollow Crab→`crab00`, Deep
  Jelly→`jelly00`, Pressure Perch→`tuna00` (icy recolor), Duskcrown
  (Kelp)→`crab00` (kelp recolor), Starfall Ray→`ray00`, Voidglass
  Squid→`squid00`, Sunless Angler→`angler00`, Obsidian Barnacle→`barn00`,
  Trenchcrown (Kelp)→`crab00`. T4 rares/named are recolor+overlay within those
  bases, so M14's T4 work is ramp/manifest work only; no new T4 base is
  required or implied. M14 Task 0 confirms the matrix.

### Manual playtest / limitations

No interactive native `--play` session was run in this automation session (no
interactive terminal; Wine/X11 were not used). As in Task 4, the recorded
playtest evidence is the exact prepared-sim worst-seed action counts in the
table above. If a human interactive playtest is required for sign-off, it
remains the open non-code item.

### STOP

M13.1 is complete and presented for user sign-off. Do not start M13 Task 6
(`tier_m13_content.sh`) or M14 until sign-off.

### M14 amendment review (M13 Task 7)

**Verdict: no amendment needed.** The M14 plan's frozen §21.1 family→base map
covers every family used by the 33 M13 rows, and M14 Task 2 requires a manifest
row (base + recolor ramp) for every T2–T4 sprite, so Task 0 can compute the full
matrix with no new silhouette. Reviewed against HEAD `c4794998`; no plan, spec,
code, content, or asset file is edited.

**33-row base assignment (all covered).** `data.z98` still holds exactly the 33
rows IDs 20–52. Their ledger families map as:

| Base | M13 IDs |
| :--- | :--- |
| `eel00` | 31, 42 |
| `tuna00` | 32, 43 |
| `tuna00` (icy Perch recolor) | 23, 46 |
| `crab00` | 33, 44 |
| `crab00` (kelp recolor) | 26, 41, 47, 52 |
| `jelly00` | 21, 27, 34, 45 |
| `ray00` | 24, 30, 37, 48 |
| `angler00` | 25, 28, 38, 50 |
| `squid00` | 35, 39, 49 |
| `barn00` | 22, 40, 51 |
| `wrasse00` | 20, 29, 36 |

That is 33 distinct IDs. Every used family (Eel, Tuna, Crab, Jelly, Ray, Angler,
Kelp, Squid, Barnacle, Wrasse, Perch) is in the frozen map; the map's
Anemone→`anem00` entry is unused by M13. Existing `assets/assets.man` and
`validate_assets.zig` already list all 11 bases, so no new base is required and
M14 Task 0's new-base STOP is not triggered.

**M14 coverage check.**

- M14 Task 0's roster row → base + ramp matrix has a complete input in the table
  above.
- M14 Task 2's "Manifest rows for every T2–T4 sprite" covers all 33 rows; its
  named special recolors (`tuna00` icy, `crab00` kelp) match rows 23/46 and
  26/41/47/52.
- M14 Task 1 zone names match the ledger: `bg_z4` Kelp Basin … `bg_z8` The
  Trench (`zone.4..8` in `data.z98`).

**M13.1 account.** M13.1 changed no name, family, base, or sprite. IDs 30/37/48
move `counter_tool` 6→2 (Sonar→Brine); counter tools have no asset, manifest, or
LUT row, so this implies no new tool asset. The approved T2/T3/T4
HP/Resolve/Attack exceptions and ID 45 `despair_regen` 12→6 are data/behavior
values and do not touch assets. T4 rows 42–52 still map exactly to the existing
bases above (Pressure Perch→icy `tuna00`; Duskcrown/Trenchcrown Kelp→`crab00`),
so M14's T4 work remains ramp/manifest only. No new base, tool, or weak-point
schema is needed.

**Boundary.** Exact target-ramp choices remain with M14 Task 0/2; this review
verifies base coverage and assignment, not the chosen ramp per variant. No
amendment to the M14 plan or spec is required.

## M14 preflight (P35 rulings applied)

**Verdict:** plan amended before execution. No M14 code/assets yet.

- **D1 recolor-only:** T2–T4 rares use family-base recolors. No new base, no
  per-creature overlay. Boat cosmetic overlays are separate. The M14 plan's
  "any new overlays" wording is removed; spec §21.1 is amended.
- **D2 resident budget:** retire the M10 "sum every A row" formula. Full game
  ledger is **31 A / 45 V / 1 F**; 48 recolor LUTs = 45 V LUTs + 3 boat-paint
  LUTs. `resident_indexed = non-bg A + largest bg`; `resident_total =
  resident_indexed + 512*(A+V) + 3*512`. Caps: indexed ≤1,382,400;
  total ≤2,097,152. Demo/full disk RLE: ≤400 KB / ≤750 KB.
- **D3 Task 0 matrix:** Task 0 computes and commits the exact 33-row
  def id 20–52 → base / `from_ramp` / `to_ramp` matrix in NOTES, plus the
  ledger, budget formula, zone mapping, and baseline `TIER_M13 PASS 158/0`.
  No target-ramp guessing is deferred to Task 2.
- **A-table order:** append `bg_z4..bg_z8` at A indices 26–30 so existing
  `A_BOAT=16` / `A_OVERLAY_FIRST=17` and cosmetic indices stay stable.
  Update `isBackgroundA` explicitly (new rows are not contiguous with 11–15)
  and map zone 3–7 → `bg_z4..bg_z8`.
- **Tiers/tests:** `tier_m10_assets.sh` exact counts/budget values are updated
  inside M14 (temporary 31 A / 12 V after Task 1; final 31 A / 45 V after
  Task 2). `TIER_M14` nests `TIER_M13`; art/terminal goldens must not drift.
- **No new base check:** M13 Task 7 map covers all 33 rows; Task 0 confirms
  and STOPs if any row cannot be expressed with an allowed non-identity ramp.

## M14 Task 0 preflight — matrix, ledger, budget

**Scope:** docs-only. This task changes `NOTES.md` only; no pixels, no `.zsp`,
no `assets.man`/code/plan/spec edit. It pins the exact 33-row recolor matrix,
the full ledger, the resident/disk budget, the zone binding, and the baseline.
Commit subject `example(undersanded): M14 preflight`.

**Controller rulings (binding, P35):**

- **D1 recolor-only:** T2–T4 rares are family-base recolors only. No new base
  and no per-creature overlay (boat cosmetic overlays are separate).
- **D2 resident budget:** `resident_indexed = non-bg A + largest bg`;
  `resident_total = resident_indexed + 512*(A+V) + 3*512`. Caps
  `resident_indexed <= 1,382,400` and `resident_total <= 2,097,152`; demo/full
  disk RLE caps `<=400 KB` / `<=750 KB`. The old "sum every A row" formula is
  retired.
- **D3 Task 0 matrix:** the exact 33-row def id 20–52 → base / `from_ramp` /
  `to_ramp` map below is binding for Task 2; no target-ramp guessing is deferred.
- **Ramp selection policy:** `Freezing Perch`/`Pressure Perch` (icy `tuna00`) →
  ramp 0; Kelp-family rows → `crab00` ramp 5; all other rows take the base's
  manifest `allowed_ramps` list excluding `from_ramp`, in listed order, indexed
  by tier (T2 = first, T3 = second, T4 = third, wrapping to the first when
  exhausted). Every `from_ramp` is the base header ramp and `to_ramp !=
  from_ramp`.

### Base header ramps and eligible target ramps

Base header ramp / manifest `allowed_ramps` (from `assets.man`); the "eligible"
column drops `from_ramp` and applies the tier index.

| Base | `from_ramp` (header) | `allowed_ramps` | eligible (excl. from) | T2 / T3 / T4 pick |
| :--- | --: | :--- | :--- | :--- |
| `eel00` | 6 | 0,6 | 0 | 0 / 0 / 0 (wrap) |
| `tuna00` | 7 | 0,7 | 0 | 0 / 0 / 0 (Perch forced 0) |
| `crab00` (Crab) | 8 | 0,5,8 | 0,5 | 0 / 5 / 0 (wrap) |
| `crab00` (Kelp) | 8 | 0,5,8 | 5 (policy) | 5 / 5 / 5 |
| `jelly00` | 9 | 0,5,9 | 0,5 | 0 / 5 / 0 (wrap) |
| `barn00` | 10 | 0,10 | 0 | 0 / 0 / 0 (wrap) |
| `ray00` | 12 | 0,3,12 | 0,3 | 0 / 3 / 0 (wrap) |
| `squid00` | 13 | 0,13 | 0 | 0 / 0 / 0 (wrap) |
| `angler00` | 14 | 0,4,9,14 | 0,4,9 | 0 / 4 / 9 |
| `wrasse00` | 15 | 0,15 | 0 | 0 / 0 / 0 (wrap) |

Perch (`tuna00`) is the icy target-0 case for ids 23/46; Kelp (`crab00`) is the
policy target-5 case for ids 26/41/47/52. Anemone (`anem00`) is unused by M13.

### Exact 33-row matrix (def ids 20–52)

| ID | Name (tier) | Base | from_ramp | to_ramp | Rationale |
| --: | :--- | :--- | --: | --: | :--- |
| 20 | Chitin Wrasse (T2) | `wrasse00` | 15 | 0 | T2 → eligible[0] |
| 21 | Kelp Jelly (T2) | `jelly00` | 9 | 0 | T2 → eligible[0] |
| 22 | Sunken Barnacle (T2) | `barn00` | 10 | 0 | T2 → eligible[0] |
| 23 | Coral Perch (T2) | `tuna00` | 7 | 0 | icy Perch → ramp 0 (policy) |
| 24 | Rust Ray (T2) | `ray00` | 12 | 0 | T2 → eligible[0] |
| 25 | Hollowmaw (T2) | `angler00` | 14 | 0 | T2 → eligible[0] |
| 26 | Abyssal Kelp-Crab (T2) | `crab00` | 8 | 5 | Kelp → ramp 5 |
| 27 | Neon Veil-Jelly (T2) | `jelly00` | 9 | 0 | T2 → eligible[0] |
| 28 | Glass Fang (T2) | `angler00` | 14 | 0 | T2 → eligible[0] |
| 29 | Trench Wrasse (T2) | `wrasse00` | 15 | 0 | T2 → eligible[0] |
| 30 | Sunken Ghost-Ray (T2) | `ray00` | 12 | 0 | T2 → eligible[0] |
| 31 | Trench Eel (T3) | `eel00` | 6 | 0 | T3 → eligible[0] (only) |
| 32 | Abyssal Tuna (T3) | `tuna00` | 7 | 0 | T3 → eligible[0] (only) |
| 33 | Sunken Crab (T3) | `crab00` | 8 | 5 | T3 → eligible[1] |
| 34 | Hollow Jelly (T3) | `jelly00` | 9 | 5 | T3 → eligible[1] |
| 35 | Pale Squid (T3) | `squid00` | 13 | 0 | T3 → eligible[0] (only) |
| 36 | Gloomspine (T3) | `wrasse00` | 15 | 0 | T3 → eligible[0] (only) |
| 37 | Void Ray (T3) | `ray00` | 12 | 3 | T3 → eligible[1] |
| 38 | Ember Angler (T3) | `angler00` | 14 | 4 | T3 → eligible[1] |
| 39 | Mirror Squid (T3) | `squid00` | 13 | 0 | T3 → eligible[0] (only) |
| 40 | Bone Barnacle (T3) | `barn00` | 10 | 0 | T3 → eligible[0] (only) |
| 41 | Drowned Kelp (T3) | `crab00` | 8 | 5 | Kelp → ramp 5 |
| 42 | Hadal Eel (T4) | `eel00` | 6 | 0 | T4 → wrap eligible[0] (only) |
| 43 | Trench Tuna (T4) | `tuna00` | 7 | 0 | T4 → wrap eligible[0] (only) |
| 44 | Hollow Crab (T4) | `crab00` | 8 | 0 | T4 → wrap eligible[0] |
| 45 | Deep Jelly (T4) | `jelly00` | 9 | 0 | T4 → wrap eligible[0] |
| 46 | Pressure Perch (T4) | `tuna00` | 7 | 0 | icy Perch → ramp 0 (policy) |
| 47 | Duskcrown (T4) | `crab00` | 8 | 5 | Kelp → ramp 5 |
| 48 | Starfall Ray (T4) | `ray00` | 12 | 0 | T4 → wrap eligible[0] |
| 49 | Voidglass Squid (T4) | `squid00` | 13 | 0 | T4 → wrap eligible[0] (only) |
| 50 | Sunless Angler (T4) | `angler00` | 14 | 9 | T4 → eligible[2] |
| 51 | Obsidian Barnacle (T4) | `barn00` | 10 | 0 | T4 → wrap eligible[0] (only) |
| 52 | Trenchcrown (T4) | `crab00` | 8 | 5 | Kelp → ramp 5 |

**Coverage check — no STOP.** All 33 rows (ids 20–52) map to one of the **9
used existing bases** (of 11 total; `anem00` and the boss base are unused).
Every `to_ramp` is in that base's manifest `allowed_ramps`, every `from_ramp`
is the base header ramp, and every `to_ramp != from_ramp` (no identity row).
Counts by base: `eel00` 2, `tuna00` 4 (2 icy Perch), `crab00` 6 (4 Kelp),
`jelly00` 4, `barn00` 3, `ray00` 4, `angler00` 4, `squid00` 3, `wrasse00` 3
= 33. No new base is required; no row cannot be expressed, so Task 0's STOP is
not triggered.

### Full ledger

- **A rows:** exactly **31** = 26 existing (11 creature bases, 5 demo
  backgrounds `bg_a`–`bg_d`/`bg_dock`, `boat00`, 9 cosmetic overlays) +
  `bg_z4 bg_z5 bg_z6 bg_z7 bg_z8` appended at **A indices 26–30** (existing
  indices 0–25 unchanged; `A_BOAT=16` and `A_OVERLAY_FIRST=17` stay stable).
- **V rows:** exactly **45** = 12 existing (8 creature + 4 boss) + 33 new
  recolors (def ids 20–52, one each).
- **F row:** **1** = `F font8x16 95 16` (not a `.ZSP`).
- **Recolor LUTs:** **48** = 45 V LUTs + 3 boat-paint LUTs. The 48 is not a
  count of V rows.

### Resident budget and demo/full subsets (D2)

- `resident_indexed = sum(w*h over non-bg A rows) + max(w*h over all bg A rows)`;
  assert `<= 1,382,400`.
- `all_lut_bytes = 512*(A_COUNT + V_COUNT) + 3*512` (the `3*512` is boat paint);
  `resident_total = resident_indexed + all_lut_bytes`; assert `<= 2,097,152`.
- Full-set check: non-bg A = 11×96×96 + 200×150 + 9×64×64 = 168,240; largest
  bg = 640×300 = 192,000; `resident_indexed = 360,240`; `all_lut_bytes =
  512*(31+45) + 3*512 = 40,448`; `resident_total = 400,688` (both well under
  cap). Only one background is resident at a time.
- **Demo subset** = the original 26 A names; **full subset** = all 31 A names.
  Both encoded totals are computed from the one full manifest: demo RLE disk
  `<=400 KB`, full RLE disk `<=750 KB`; each background encoded `<=120 KB`.

### Zone binding (Task 1)

`ensureBackgroundZone`: exp.zone **3→`bg_z4`** (Kelp Basin), **4→`bg_z5`**
(The Shelf), **5→`bg_z6`** (Wreck Line), **6→`bg_z7`** (The Hollow),
**7→`bg_z8`** (The Trench). Existing bindings (`1→bg_b`, `2→bg_c`, `8→bg_d`,
default `bg_a`) are unchanged; `isBackgroundA` must be extended explicitly
because indices 26–30 are not contiguous with 11–15.

### Baseline

Command (fresh `OUT`, run from the worktree):

```
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m14_t0_base \
  sh examples/z98/undersanded/tests/tier_m13_content.sh
```

Result: **`TIER_M13 PASS 158 passed / 0 failed`** (nested `M13_SIM PASS
107/0`), exit 0. Compiler `/tmp/seed151_build/zig1_5_clean` (seed v151). No
Wine/X11 was used.

### Exact M14 file list

- `examples/z98/undersanded/assets/bg_z4.svg` … `bg_z8.svg` (5 new sources)
- `examples/z98/undersanded/assets/out/bg_z4.zsp` … `bg_z8.zsp` (5 new outputs)
- `examples/z98/undersanded/assets/assets.man` (5 A rows + 33 V rows)
- `examples/z98/undersanded/assets.zig` (`A_COUNT=31`, `V_COUNT=45`, append
  `bg_z4..bg_z8` at 26–30, extend `isBackgroundA`, map zone 3–7)
- `examples/z98/undersanded/loop_gfx.zig` (only if ordering changes; already
  calls `ensureBackgroundZone(g.exp.zone)`)
- `examples/z98/undersanded/validate_assets.zig` (31/45/1 ledger, resident
  budget, def coverage 1–52)
- `examples/z98/undersanded/tests/validate_assets_test.zig`
- `examples/z98/undersanded/tests/assets_golden_test.zig`
- `examples/z98/undersanded/tests/art_test.zig`
- `examples/z98/undersanded/tests/tier_m10_assets.sh` (exact counts/budget;
  temporary 31 A / 12 V after Task 1, final 31 A / 45 V after Task 2)
- `examples/z98/undersanded/tests/tier_m13_content.sh` (**unchanged**; nested)
- `examples/z98/undersanded/tests/tier_m14_assets.sh` (**new** full-game tier)

**No-new-base / no-overlay confirmation:** the matrix above uses only the 11
existing bases in `assets.man`; no new base silhouette and no per-creature
overlay is introduced. `bg_z4`–`bg_z8` are new backgrounds (A rows), not
creature bases or creature overlays; boat cosmetic overlays stay separate.

## M14 Task 1 — Z4–Z8 backgrounds + resident budget

**Scope:** code/assets only for the five new zone backgrounds. Temporary ledger
is **31 A / 12 V / 1 F** (`bg_z4..bg_z8` at A indices 26–30; `A_BOAT=16` and
`A_OVERLAY_FIRST=17` unchanged; existing indices 0–25 unchanged). No T2–T4 V
rows, no plan/spec/data/content edit, no new bases/overlays.

**Zone bindings.** `bgIndexForZone`: 3→`bg_z4` (Kelp Basin), 4→`bg_z5` (The
Shelf), 5→`bg_z6` (Wreck Line), 6→`bg_z7` (The Hollow), 7→`bg_z8` (The
Trench); 0/1/2/8/default keep `bg_a`/`bg_b`/`bg_c`/`bg_d`/`bg_a`.
`isBackgroundA` explicitly includes both 11–15 and 26–30 (the new rows are not
contiguous with the demo backgrounds).

**Authored backgrounds.** Five 640×300 banded SVGs under `assets/`, converted
1:1 with the transitory/uncommitted host converter (P19) into `assets/out/`.
All are palette-locked, `crispEdges`, gradient/opacity/text/filter-free, and
≤8 colours (the Z98 validator checks key/colour/ramp/canonical-RLE):

| Name | Zone identity | Colours | Encoded |
| :--- | :--- | --: | --: |
| `bg_z4` | Kelp Basin | 7 | 8,228 B |
| `bg_z5` | The Shelf | 8 | 4,110 B |
| `bg_z6` | Wreck Line | 8 | 3,608 B |
| `bg_z7` | The Hollow | 7 | 6,700 B |
| `bg_z8` | The Trench | 7 | 4,264 B |

No converter/Python is committed; `TIER_M10` re-asserts the P19 absence. The
five decoded backgrounds hash distinctly; `background_one_resident_slot`
walks dock→Z1→…→Z8, requires one pixel buffer for every zone and a return to
`bg_a`.

**Resident budget (D2, now in validator + tier).** `non-bg A = 168,240`;
largest bg = 192,000; `resident_indexed = 360,240 ≤ 1,382,400`;
`all_lut_bytes = 512*(31+12) + 3*512 = 23,552`;
`resident_total = 383,792 ≤ 2,097,152`. Full manifest A RLE = 89,866 B; demo
subset (original 26 A names) = 62,956 B; largest background encoded = 8,228 B
(`bg_z4`) ≤ 120 KB. The old "sum every A row" formula is retired.

**Evidence.** `TIER_M10 PASS 77 passed / 0 failed` (nested `TIER_M9 PASS 67/0`
and `QUALITY_SMELLS PASS`), and `TIER_M13 PASS 158 passed / 0 failed` (nested
`M13_SIM PASS 107/0`), both with `/tmp/seed151_build/zig1_5_clean`, native only
(no Wine/X11). Commit `example(undersanded): Z4-Z8 backgrounds + resident
budget`.

## M14 Task 2 — T2–T4 recolors + final manifest

**Scope:** assets ledger/code/tests only. Final ledger is **31 A / 45 V / 1 F**.
The 33 new V rows (def ids 20–52) use the Task 0 matrix; order is the existing
`id2,id3,id5,id6,id11,id12,id18,id19`, then `id20..id52` numeric, then the four
symbolic boss rows last. No new pixels/bases/overlays, no `.zsp` change, and no
data/content/plan/spec edit.

**Ledger/code.** `assets/assets.man` adds exactly the 33 matrix rows.
`assets.zig` sets `V_COUNT=45` (A stays 31; `BASE_DEFS` stays the 11 identity
rows). `validate_assets.zig` pins `V_COUNT=45`, the 45-row `EXPECTED_V` ledger,
def coverage ids 1–52 (`def_count[53]`, loop 1..=52) and `MAX_V_ROWS=48`.
`validate_assets_test` generates/validates the full 31-A/45-V/F ledger and adds
`new_matrix_ramps_allowed` (each new row's target ramp is in its base's allowed
list and `from_ramp != to_ramp`). `art_test` now resolves every def 20–52 via
`assets.spriteForDef`.

**Budget (final).** `non-bg A = 168,240`; largest bg = 192,000;
`resident_indexed = 360,240`; `all_lut_bytes = 512*(31+45) + 3*512 = 40,448`;
`resident_total = 400,688`. Full A RLE/disk = 89,866 B; demo subset = 62,956 B;
largest background encoded = 8,228 B (`bg_z4`). `tier_m10_assets.sh` pins the
final counts, exact V order and these values.

**Evidence.** `TIER_M10 PASS 77 passed / 0 failed` (nested `TIER_M9 PASS 67/0`
and `QUALITY_SMELLS PASS`); `TIER_M13 PASS 158 passed / 0 failed` (nested
`M13_SIM PASS 107/0`); focused `validate_assets_test PASS` (23 cases). Compiler
`/tmp/seed151_build/zig1_5_clean`, native gates only (no Wine/X11 gate).
Commit subject `example(undersanded): T2-T4 recolors`.

## M14 Task 3 — `tier_m14_assets.sh` + style sign-off

**Scope:** one new full-game tier plus a test-only zone-binding driver; no
product, content, asset, plan or spec change. No `.zsp`, `assets.man`,
`data.z98` or golden was edited. Commit subject
`example(undersanded): M14 assets tier`.

- `tests/tier_m14_assets.sh` nests `tier_m13_content.sh` and requires
  `TIER_M13 PASS` (158/0), no nested `FAIL - ` line, and the nested
  `TIER_M12 PASS` (164/0), `TIER_M10 PASS` (77/0) and `M13_SIM PASS` (107/0).
- It pins the updated `TIER_M10` exact values: 31 A / 45 V / 1 F;
  `resident_indexed = 360,240`; LUTs `512*(31+45)+3*512 = 40,448`;
  resident total `400,688`; full A RLE/disk `89,866`; demo subset (original
  26) `62,956`; largest background `8,228` (`bg_z4`).
- It independently parses the committed `assets.man`: exact A-name order with
  `bg_z4..bg_z8` at indices 26–30, V 45 / F 1, resident caps, demo/full RLE
  caps (≤400 KB / ≤750 KB) and per-background ≤120 KB, then repeats the same
  accounting on the 31 committed `.zsp` files. Manifest and on-disk totals
  agree (`89,866` / `62,956` / `8,228`).
- It builds `undtool.nix` and requires `--validate-assets` rc 0 on the full
  manifest. Non-vacuity: a mutated manifest copy (`A eel00 ... 0,7`) is
  rejected with `invalid: ledger mismatch`; an over-cap budget copy
  (`bg_z4 ... 200000`) is rejected by the same cap guard; committed
  `assets.man` stays byte-identical.
- `tests/m14_zone_bind_test.zig` (test-only) decodes each expected background
  directly and pins `ensureBackgroundZone`: dock/default and Z1 → `bg_a`,
  Z2 → `bg_b`, Z3 → `bg_c`, Z4..Z8 → `bg_z4..bg_z8`, boss(D) → `bg_d`, all
  through one resident pixel buffer and back to Z1. `art_test`'s
  `background_one_resident_slot` case is also required from the nested log.
- Art golden pin `0x8e103355` and SHA-256 values for `art_fight.golden` plus
  all 16 terminal `dump_grid_*.golden` fixtures are pinned; the nested M9/M12
  gates still byte-compare them. Mutated copies fail the same pins and the
  committed goldens stay byte-identical.
- P19: no committed Python, bytecode or SVG/converter file under the example
  and no scripting-runtime invocation in the tier.

**Style sign-off (attestation).** I checked the five new backgrounds against
the demo `bg_a`–`bg_d` set side-by-side as a 3×3 contact sheet (demo top row +
Z2/Z3 shapes, new Z4–Z8 following). All five are 640×300 `crispEdges`, use
flat banded depth with ≤8 source palette colours, and contain no
gradient/opacity/text/filter/image elements. Rendered with `+antialias`, the
unique-colour counts are `bg_z4` 7, `bg_z5` 8, `bg_z6` 8, `bg_z7` 7,
`bg_z8` 7. They reuse the locked palette families and band structure of the
demo set (kelp greens pair with `bg_c`, shelf/rust ambers with `bg_d`, wreck
blue-greys with `bg_b`, hollow magenta/violet with `bg_c`, trench steel blues
with `bg_a`/`bg_b`). No style drift found; style set signed off.

Contact sheet: `.superpowers/sdd/2026-11-12-undersanded-m14-t234-assets-plan/m14-style-contact-sheet.png`
(local evidence, git-ignored), 996×486, SHA-256
`59736ceb928603cc2f9dc55fabecfeff07883fb535ce96577b053680daa08b0a`.

| New background | SVG SHA-256 (prefix) | `.zsp` SHA-256 (prefix) | Colours | Encoded |
| :--- | :--- | :--- | --: | --: |
| `bg_z4` | `7d3081a7c2babed5` | `35fcffa33364f9a0` | 7 | 8,228 B |
| `bg_z5` | `3b62fb914e85965c` | `7989284843afd227` | 8 | 4,110 B |
| `bg_z6` | `9847375ba2aa8fbf` | `fe618e6e6eda02c3` | 8 | 3,608 B |
| `bg_z7` | `e92796cab1085c01` | `0d764bb72ef0b8fb` | 7 | 6,700 B |
| `bg_z8` | `6cada948531c3c70` | `fd28ac369a909547` | 7 | 4,264 B |

Demo comparison SVG SHA-256 prefixes: `bg_a` `a8ee87d1240813bb`, `bg_b`
`b08fe07db5bb9b1f`, `bg_c` `8cb6fafbadb671ab`, `bg_d`
`2dd24773bdb0af93`.

**Evidence.** `ZIG=/tmp/seed151_build/zig1_5_clean`, native only (no
Wine/X11 gate), fresh `OUT`:
`TIER_M14 PASS 103 passed / 0 failed` both from the repository root
(`/tmp/m14_t3_root`) and from `/tmp` (`/tmp/m14_t3_tmp`). Nested:
`TIER_M13 PASS 158/0`, `TIER_M12 PASS 164/0`, `TIER_M10 PASS 77/0`,
`M13_SIM PASS 107/0`.

### M15 amendment review (M14 Task 4)

Reviewed `2026-11-12-undersanded-m15-balance-plan.md` against the landed M14
code/assets and spec §21.3/§35/§36/§38 (P15/P20/P35) at HEAD `4a43a2a3`. No
plan, spec, code, test, or asset file is edited. Verdict: **amendment
required** — dead-day detection is defined well enough to implement, but the
plan does not require per-zone encounter telemetry, per-material income, or the
M14 regression tier, so a full run could claim "no dead days" and "no
unobtainable material" without proving per-zone availability or source coverage.

**M14 delta (no sim input change).** M14 changed no `data.z98`, encounter rows,
zone assignment, RNG, save, phase, or content. It added `bg_z4..bg_z8` (A
indices 26–30), 33 T2–T4 V rows (ids 20–52), and changed only the visual
zone→background binding (`assets.bgIndexForZone`). The M15 simulator must derive
availability from `tables.rows(zone, phase)` plus `world.available` /
`encounter.apportion`, never from the asset ledger. The only M15 impact is
regression scope: M14's asset gates must stay green after tuning.

**Amendment 1 — Task 1 `FullReport`: per-zone encounter telemetry (add).** For
every zone `0..7` (Z1–Z8) and the one-time boss route `8`, report per phase:
`encounters` (fights entered), `empty_pool_phases` (NO_ROW / safe Rest at that
node), `phases_spent`, `common`/`named`/`rare` encounter counts,
`rare_reachable_locked` (a rare row in the authored pool is not
`world.available`, or `world.rareChance == 0` while a rare row is otherwise
available), `material_income[1..7]` (refined materials), and
`part_income[1..13]` (gross parts from fights). Compute availability through the
same `encounter.apportion` / `world.available` path the expedition uses, so
respawn/lockout/release semantics cannot diverge. Task 1 policy unit tests add
one empty-phase zone, one reachable-but-locked rare, and one zone with no
material income.

**Amendment 2 — Task 1 dead-day algorithm pinned (add).** A dead day is a phase
where `for every Z1–Z8 zone z: encounter.apportion(w, z) returns n == 0 or sum(weights) == 0`.
All Z1–Z8 stay in the denominator even if the policy avoids them; travel itself
is not an opportunity and no dock action (Rest/Refine/Depart) is. The boss route
counts only while the boss is actually available (gate open, not yet defeated);
it never masks a dead day. Tests cover: current zone empty + another reachable
zone non-empty → not a dead day; every reachable zone empty → dead day;
Rest/Refine/Depart-only → dead day. Task 4's hand-traced manufactured fixture
remains the non-vacuity check.

**Amendment 3 — Tasks 1/2 materials: per-material income assertion (add).**
Report `material_income[1..7]` and `part_income[1..13]` separately; over the
≥16-seed sweep assert every material 1–7 has positive income; keystone parts
8–12 are report-only (never required) and are not indexed through
`World.materials`. Cross-check aggregate income to `economy_full.md` within the
stated tolerance and require at least one reachable per-zone source for each
material 1–7. This is the full-run counterpart to M13's static source-coverage
check.

**Amendment 4 — Tasks 0/2/4: M14 regression scope (add).** Task 0 baseline and
every post-tuning re-run in Task 2 must use `tier_m14_assets.sh` (which nests
`TIER_M13` → `TIER_M12` → `TIER_M10.1` → `TIER_M10` → … → `TIER_M1`), not
`TIER_M13` alone. Task 4's tier must nest `TIER_M14` and require `TIER_M14 PASS`
plus the nested `TIER_M13`/`TIER_M12`/`TIER_M10`/`M13_SIM` summaries. Record the
M14 baseline (`TIER_M14 PASS 103/0` on this branch) in Task 0. This satisfies
spec §36's regression rule for the asset milestone immediately before M15.

**Checked, no amendment needed.** §21.3 action gates (≤12/12/14/15), boss
feasibility (≥50% Hull150+Plate, ≥90% max Hull), S3 capture from the measured
policy+seed set, overkill/ascent per tier, common-random-numbers before/after,
and the "tuning only in data.z98 numbers" rule all match the landed sim/tier
(`sim.zig`, `sim_policy.zig`, `m13_sim_gate.sh`). M14's 31 A / 45 V / 1 F
ledger and 48-LUT accounting are asset-only and do not enter any M15 metric.

## M15 preflight (P36 rulings applied)

Plan amended and committed before execution. `P36` in spec §38 is the binding
record.

- **100%** = boat T3×5 + 12 cosmetics + Derelict defeated + all 52 journal
  entries unlocked + all 5 legends viewed. The simulator marks journal/legend
  viewing (no phase cost).
- **Release/Sell:** release rares; sell commons and Named. Both keep parts, so
  no recipe reservation changes the choice.
- **No censoring:** each sweep seed must reach 100% by real mechanics. A
  `days_cap` hit is incomplete and a STOP-present, never a median sample. At
  least one completed seed is explicit proof.
- **Time:** 1 cycle = 1 day = 2 phases; report days/cycles plus
  `field_phases`. Dead-day telemetry is phase-based.
- **Dead day:** every reachable Z1–Z8 has no opportunity (`n > 0` and
  `sum(weights) > 0`, same as `rollEncounter`); all Z1–Z8 stay in the
  denominator even if the policy avoids them; boss only while eligible and
  never masks a dead day.
- **Telemetry:** per zone/phase encounters, empty-pool phases, phases spent,
  common/named/rare, `rare_reachable_locked`, via `encounter.apportion` +
  `world.available`. Materials 1–7 and parts 8–12 use separate arrays.
- **Policy:** `AGGRESSIVE` highest-cost available zone, hunt to max, surface at
  Hull ≤25; `CASUAL` lowest-cost available zone, one fight, surface at Hull ≤50.
  Fixed dock pass: Refine → Upgrade → Craft → Buy → Select tool → Rest →
  Depart.
- **M14 regression:** Task 0 baseline and all post-tuning reruns use
  `tier_m14_assets.sh`; Task 4 nests `TIER_M14`.
- **Tuning:** `data.z98` only, with `fallback_rows.zig` / `defs_golden.txt`
  regenerated; stale M3 levers are not re-pulled (rare subdue 65, surge 25%).

## M15 Task 0 preflight — baseline + frozen contract

**Scope:** docs-only. This task changes `NOTES.md` only; no Task 1 code, no
`data.z98`, tests, assets, plan or spec edit. It records the M14 baseline, the
compiler md5, and freezes the contract the M15 simulator/tier must implement.
Commit subject `example(undersanded): M15 preflight`.

### Baseline and compiler

Command (fresh `OUT`, run from the worktree root; native test model only — no
Wine/X11 gate):

```
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m15_t0_base \
  sh examples/z98/undersanded/tests/tier_m14_assets.sh
```

Result: **`TIER_M14 PASS 103 passed / 0 failed`**, exit 0. Nested summaries:
`TIER_M13 PASS 158/0`, `TIER_M12 PASS 164/0`, `TIER_M10.1 PASS 133/0`,
`TIER_M10 PASS 77/0`, `M13_SIM PASS 107/0`.

- **Compiler:** `/tmp/seed151_build/zig1_5_clean` (seed v151), md5
  `a2fc81055dc1cb7a67099fe3934d22ee`, size 3,761,104 bytes.
- This `TIER_M14 PASS 103/0` is the regression baseline for Task 0 and for
  every post-tuning rerun in Task 2; Task 4 nests `TIER_M14` and must require
  this summary.

### Frozen completion check (100% set)

A seed is `completed` only when **all** of the following hold at the end of the
run, reached by real mechanics from `newGame`:

1. all five boat axes at **T3** (111 materials + Steel Fins ×2 spent);
2. all **12** cosmetics owned;
3. the **Derelict defeated** (Kill or Overkill);
4. all **52** journal entries unlocked;
5. all **5** legends viewed.

Journal `viewed` and legend viewing are UI actions with no phase cost; the
simulator marks them when it visits/reads them. No other content counter
substitutes. `completed` is independent of `days_cap`: a `days_cap` hit sets
`cap_hit` and leaves `completed = false` (STOP-present, never a median sample).

### Frozen Release/Sell policy

On every Subdue: **Release if the creature is a rare; Sell if it is a common or
Named.** Both choices keep the parts (`expedition.resolveSubdueChoice`); no
recipe reservation changes this policy. Rare release is the showcase loop.

### Frozen no-censor rule

Each sweep seed must reach 100% by real mechanics. A `days_cap` hit is
incomplete and a STOP-present, never a median sample. At least one completed
seed must be printed as explicit proof; every seed used in the S3 median must
complete. No silent censoring.

### Frozen policy table (binding)

Both policies use the §25.9 prepared fight policy; Subdue follows the
Release/Sell rule above; one dock economy pass per visit in the order
**Refine → Upgrade → Craft → Buy → Select tool → Rest → Depart** (refusals
skipped).

| | `POLICY_AGGRESSIVE` (0) | `POLICY_CASUAL` (1) |
| :--- | :--- | :--- |
| Zone choice | highest-cost Z1–Z8 with an available encounter (D only when gate open and undefeated) | lowest-cost Z1–Z8 with an available encounter |
| Hunt depth | hunt until `maxFights` exhausted or no encounter | hunt one fight then surface |
| Surface trigger | exhausted or `Hull <= 25` | `Hull <= 50` |
| Dock Rest | only when `Hull < 50` | Rest to full before departing |
| No-encounter phase | report empty phase, advance one phase, retry | same |

Never treat Rest (or any dock action/travel) as an encounter opportunity.

### Frozen dead-day algorithm

For each phase, a zone has an opportunity only when `encounter.apportion(w, z)`
returns `n > 0` **and** the sum of its returned weights is `> 0` (the same
predicate as `rollEncounter`). A rare-only pool with `rareChance == 0` or a full
rare lockout is therefore empty, not available. All Z1–Z8 stay in the
denominator even if the policy would avoid them. The boss route counts only
while the gate is open and the boss is undefeated, and never masks a dead day.
If every Z1–Z8 has no opportunity and the boss is not eligible, increment
`dead_days` and extend `max_gap_phases` (longest run with no reachable
encounter). A manufactured one-zone-empty trace must detect a dead day; current
zone empty + another zone non-empty is NOT a dead day.

### Frozen telemetry schema

Every telemetry count derives from `encounter.apportion` + `world.available`,
never `availableCount` alone or asset/manifest data. Per `zone[9] x phase[2]`
(zone 0–7 = Z1–Z8, zone 8 = boss; phase 0–1):

- `encounters`, `empty_pool_phases`, `phases_spent`
- `common`, `named`, `rare`
- `rare_reachable_locked` (rare row present but `world.available` false or
  `rareChance == 0`)

`empty_pool_phases` and the dead-day test use `n > 0 && sum(weights) > 0`.
Additional flat report fields: completion (`completed`, `cap_hit`, `days`,
`cycles`, `field_phases`, phase ledger dock/travel/fight/rest/refine/upgrade/
craft/buy); targets (`days_boat_max`, `days_cosmetics`, `days_100`, `hunts`,
`sales`, `rare_releases`); per-tier fight actions/ascent/overkill; boss
Hull150/Hull200 Armor kill rates (variants report-only); `dead_days`,
`max_gap_phases`. No floats and no arrays returned (D25).

### Frozen material vs part arrays

- `part_income[1..13]` — gross parts from fights (all part ids).
- `material_income[1..7]` — refined materials 1–7.
- `material_spent[1..7]` — materials 1–7 spent.
- Keystone parts 8–12 are **report-only** and are never indexed through
  `World.materials`; materials 1–7 and parts 8–12 use separate arrays.
- Over the ≥16-seed sweep, every material 1–7 must have positive income and at
  least one reachable per-zone source; cross-check aggregate income against
  `tests/fixtures/economy_full.md` within the stated tolerance.

### Frozen time units

1 cycle = 1 day = 2 phases (spec §5). Report both `cycles`/`days` and
`field_phases`; all pacing targets use days. Dead-day telemetry is phase-based.

### Frozen S3 / boss seed sets

- **S3 sweep:** both policies x **seeds 0–15** (32 runs) with a high
  `days_cap`. Every seed must reach 100%; any cap hit is STOP-present. S3 is
  the median days-to-100 **per policy** over that policy's completed seeds
  0–15, citing policy + seed set; it includes boss/journal/legends and
  boat/cosmetics. No other seed substitutes.
- **Boss rerun:** **seeds 0–15**, 200 fights per seed = 3,200 per
  `(Hull, variant)`, Steel Plate (`--tool 1`), Armor variant 0 is the gate:
  kill rate **≥50% at Hull 150 + Plate** and **≥90% at Hull 200 (max Hull)**.
  Variants 1–4 are report-only. M15 re-runs this after tuning.

### Source of truth + regeneration chain

`examples/z98/undersanded/data.z98` is the single source of truth for all M15
tuning. Only in-band numbers change (encounter weights, sale prices within
§21.3 bands, drop counts within §21.5); spec-fixed values and coupling are
untouched. Required chain after any `data.z98` edit:

1. Build the native tool (from the worktree root; `ZIG` as above):
   ```
   mkdir -p examples/z98/undersanded/out/native
   $ZIG -fsafe -W -osl --output-dir examples/z98/undersanded/out/native \
     examples/z98/undersanded/undtool_native.zig
   sh examples/z98/undersanded/out/native/build_target.sh linux \
     examples/z98/undersanded/out/native/undtool.nix
   ```
2. Regenerate the checked-in fallback (deterministic; never hand-edit):
   ```
   cd examples/z98/undersanded && ./out/native/undtool.nix --emit-fallback .
   ```
   Writes `examples/z98/undersanded/fallback_rows.zig`.
3. Regenerate the canonical dump golden (from the worktree root):
   ```
   examples/z98/undersanded/out/native/undtool.nix \
     --dump-defs examples/z98/undersanded/data.z98 \
     > examples/z98/undersanded/tests/fixtures/defs_golden.txt
   ```
4. Update affected content/balance tests to the new values **without weakening
   assertions** (`tests/tier_m6_data.sh`, `tests/data_content_test.zig`,
   `tests/data_load_test.zig`, `tests/m13_content_test.zig`, and any M13/M15
   balance fixture), then re-run `tests/m13_sim_gate.sh` /
   `tests/tier_m13_content.sh`.
5. Re-run **`tests/tier_m14_assets.sh`** after every tuning batch and record
   before/after in NOTES. Task 4 nests `TIER_M14`.

Generated-file chain (all derived from `data.z98`, committed, byte-checked):

- `examples/z98/undersanded/fallback_rows.zig` (`--emit-fallback`)
- `examples/z98/undersanded/tests/fixtures/defs_golden.txt` (`--dump-defs`)
- `examples/z98/undersanded/tests/fixtures/economy_full.md` (final economy
  mirror; Task 3)
- affected content/balance test expectations (values only; never weaken)

### M15 execution ruling P37 (user-approved A)

- Boss defeat (Kill or Overkill) sets `World.cosmetics_unlocked` bits for every
  `CosmeticRow.unlock == UNLOCK_DERELICT` (Derelict Cog, Trench Mark, Boss
  Sigil). This is the only approved runtime gameplay change in M15.
- The full-run policy uses the P38 prepared expedition policy (zone safety
  band, unseen/needed target preference, boss readiness, per-zone counter tool,
  explicit legends read, per-phase telemetry). This is tooling only.
- `legends_viewed` is an explicit no-cost read, not a silent completion side
  effect.

### M15 prepared-policy corrections P39 (user-approved B)

- Dock order: **Craft → Refine → Upgrade → Buy → Select tool → Rest → Depart**.
  Craft first so tool recipes are not consumed by refining.
- Tool recipes count as goal-aware needs; missing tool parts are prioritized.
- If the current creature's Subdue table contains a needed part, take Subdue
  even when kill is shorter (covers Tunisteel → Steel Fins).
- Boss readiness uses current `World.hull >= 150`, not `hullMax`.
- Dead-day accounting starts at the first Hunt. Pre-Hunt phases are exempt and
  tracked as `startup_dead_exempt`; every post-Hunt phase is sampled.

### M15 completion-policy ruling P40 (user-approved 1A + 2A)

- **AGGRESSIVE** rests at dock until current Hull reaches `min(150, hullMax)`
  before every departure. It is the mandatory completion and S3 policy; every
  AGGRESSIVE seed must reach 100%.
- **CASUAL** is a report-only control. Its one-fight-per-trip pacing is
  intentionally slow and does not gate S3 or the tier.
- `snapshotMaterials` reads only `World.materials[1..7]`.
- Add the missing negative dead-day fixture: current zone empty + another zone
  non-empty is NOT a dead day.

### M15 diagnostic-only pass

Approved to locate the AGGRESSIVE completion blocker without tuning or behavior
change. Add report fields for: missing journal def ids, unowned tool ids,
materials/parts below remaining upgrade/tool needs, current boat tiers, and the
first unmet completion condition. Run one AGGRESSIVE seed far enough to identify
the blocker; no Task 2 tuning.

### M15 target-rotation ruling P41 (user-approved)

- If a missing journal def is available in an eligible Z1–Z8 with positive
  opportunity, choose such a zone with the fewest recorded encounters for that
  zone and current phase. Rotate by `zone+phase`; do not camp one rare phase
  (seed 0 camped Z8 day while Z4 day/Z8 night stayed unseen).
- If no missing journal target is currently available, use needed upgrade/tool
  drops, then cost order.
- If a missing def's zone is blocked by the safety band, prioritize the
  parts/tools that raise the band.
- No gameplay/data changes; Task 2 remains unstarted.

### M15 normal-route ruling P42 (user-approved B)

- M15 no longer proves 100% completion. 100% is theoretically possible and
  recorded as unproven.
- AGGRESSIVE is the primary normal-route policy; CASUAL is report-only.
- S3 = median days-to-boat-T3; 12 cosmetics and boss are reported separately.
- `days_cap` is valid; report the milestone reached and first unmet condition.
- No `completed=1` gate. Dead-day, material-income, fight-length, boss, and M14
  regression gates remain.
- Task 1 simulator/tooling is accepted as-is; no more policy changes.

## M15 Task 2 — normal-route balance measurement (P42) — HARD STOP

**Status:** BLOCKED. No `data.z98` tuning; no simulator-policy or runtime
change. AGGRESSIVE cannot reach boat T3 for policy reasons (not data), so the
S3 boat-T3 target is not measurable. Per the P42/Task-2 ruling this is a HARD
STOP, not a tuning task.

**Environment.** Compiler `/tmp/seed151_build/zig1_5_clean` (md5
`a2fc81055dc1cb7a67099fe3934d22ee`). Native tool built from this tree
(`undtool_native.zig` -> `undtool.nix`). Runs:
`undtool.nix --sim-full --policy <0|1> --seed <0..15> --days-cap 10000 --report ...`
plus one AGGRESSIVE seed-0 probe at `--days-cap 50000`.

**Result (seeds 0–15, high cap).**
- AGGRESSIVE: **0/16 reach boat T3**; all 16 `cap_hit=1`,
  `first_unmet=1` (boat). Boat is `3,2,3,3,3` on 13/16 seeds (Speed stuck T2)
  and `3,0,3,3,3` on 3/16. Steel Fins (`part id=9`) income is 0 on 13/16.
  Seed 0 at 50,000 days is unchanged: `boat_t3=0`, `upgrade=14`, `craft=5`,
  `journal=36`, `cosmetics=9`, `boss=0` — a policy fixed point, not a cap.
- CASUAL (report-only): **16/16 complete**. Median days-to-boat-T3
  **562.5 d** (253–1387); median days-to-12-cosmetics and completion
  **1956 d** (1402–7155). These are reported only, not S3.
- Dead days 0 and `max_gap_phases=0` in all 32 runs. Material income 1–7 is
  positive in aggregate (AGGRESSIVE Glass id 7 = 2324 with 3 zero-income seed
  runs; CASUAL all positive). Keystones 8–12 report-only.
- §17 boat prior ≈21 d: AGGRESSIVE unmeasurable; CASUAL 562.5 d (~26.8×),
  outside ±15%. Cosmetics ≈73 d: CASUAL 1956 d. 100% remains theoretical.

**Root cause (policy, not data).** `simfull.chooseZone` gives any available
missing-journal def absolute priority (`simfull.zig:804–828`) and never falls
through to needed-upgrade/tool targeting while one exists. The only Steel Fins
source is Tunisteel (def 6, Z2 day-only), whose journal entry is already
unlocked, so Z2 is never selected and Speed T3 cannot be bought. CASUAL's
lowest-cost route keeps visiting Z1/Z2, obtains the fins, and completes 16/16,
proving the rows/prices/drops are sufficient. Patching the policy or tuning
data to compensate is explicitly out of scope.

**Gate status.** `TIER_M14` is **FAIL 96/7** at this HEAD, but solely from the
nested `quality_smells.sh` LOC check on accepted Task-1 files: `expedition.zig`
613, `simfull.zig` 1232, `boss_test.zig` 653, `simfull_test.zig` 933 (all >600;
the other 3 fail lines are the M13/M12/M101/M10 cascade). `M13_SIM PASS 107/0`,
the boss gate (Hull150 2975/3200 = 92.9%, Hull200 3200/3200 = 100%), and all
M14 asset pins/non-vacuity checks pass. Task 2 edited none of those files; the
gate was green (`TIER_M14 PASS 103/0`) before Task 1 added them. Restoring
green needs a LOC split or a grandfather-list ruling, not a Task-2 edit.

**Files unchanged:** `data.z98`, `fallback_rows.zig`,
`tests/fixtures/defs_golden.txt`, content/balance tests, simulator policy,
runtime gameplay. Task-2 detail:
`.superpowers/sdd/2026-11-12-undersanded-m15-balance-plan/task-2-report.md`.

### M15 measured-result ruling P43 (user-approved)

- CASUAL seeds 0–15: **16/16 completed 100%**; boat-T3 median **562.5 days**
  (253–1387); 100% median **1956 days**.
- These measured medians are the S3 baseline and replace the §17 fast-run
  estimates as gates.
- AGGRESSIVE is report-only (0/16 boat T3; policy limitation).
- Over-LOC files are split, not grandfathered: `simfull.zig`,
  `simfull_test.zig`, `boss_test.zig`, `expedition.zig`.

## M15 Task 3 — S3 playtime target + economy close (P43)

**Status:** COMPLETE. S3 is recorded from the accepted P43 measurement. No
`data.z98` tuning, no simulator/runtime policy change, no 100% rework.

**Environment.** Compiler `/tmp/seed151_build/zig1_5_clean` (md5
`a2fc81055dc1cb7a67099fe3934d22ee`); native `undtool.nix` rebuilt from this
tree at HEAD `497e3f3b`. Sweep:
`undtool.nix --sim-full --policy <0|1> --seed <0..15> --days-cap 10000 --report ...`.

**S3 result (CASUAL, seeds 0–15).** 16/16 completed 100%; boat-T3 median
**562.5 days** (range **253–1387**); 100% median **1956 days** (range
**1402–7155**); dead days **0**, `max_gap_phases=0` on every run. S3 is the
measured CASUAL median; the §17 ~21-day boat, ~73-day cosmetics, and ~3-month
100% figures remain historical planning priors, not gates.

| Seed | Boat T3 (d) | 100% (d) |
| --: | --: | --: |
| 0 | 340 | 3672 |
| 1 | 325 | 7155 |
| 2 | 730 | 2281 |
| 3 | 452 | 2628 |
| 4 | 281 | 1938 |
| 5 | 1387 | 1974 |
| 6 | 596 | 1686 |
| 7 | 762 | 1564 |
| 8 | 1105 | 1634 |
| 9 | 253 | 1402 |
| 10 | 906 | 2024 |
| 11 | 604 | 2450 |
| 12 | 970 | 2339 |
| 13 | 393 | 1884 |
| 14 | 529 | 1602 |
| 15 | 390 | 1923 |

**AGGRESSIVE (report-only).** 0/16 reach boat T3; all 16 `cap_hit=1` at the
10,000-day cap, with cosmetics 6 or 9. Steel Fins (part 9) income is 0 on 13/16
seeds. This is a policy limitation, not a data failure; AGGRESSIVE is not an S3
source or gate.

**Economy close (CASUAL, seeds 0–15).** Every completed run spends exactly the
§17 boat total: **111 materials + Steel Fins ×2**. Aggregate material spend over
16 runs is **1,776 = 16 × 111** (ids 1–7: 304, 96, 336, 416, 416, 80, 128).
Steel Fins income is positive on all 16 seeds (2–14; aggregate 78). Measured
aggregate material income is positive for every material 1–7 with zero
zero-income seed runs: id 1 27,891 · id 2 21,062 · id 3 21,336 · id 4 8,261 ·
id 5 17,128 · id 6 5,561 · id 7 2,667. Keystone parts 8–12 are report-only.

**CASUAL completed trace, seed 0 (verbatim):**
```
sim-full policy=1 seed=0 completed=1 cap_hit=0 days=3672 cycles=3672 field_phases=7345
ledger dock=551 travel=4272 fight=24 rest=1499 refine=967 upgrade=15 craft=5 buy=12
targets boat_t3=1 cosmetics=12 journal=52 legends=5 boss=1 days_boat_max=340 days_cosmetics=3672 days_100=3672 hunts=551 sales=367 rare_releases=53
dead dead_days=0 max_gap_phases=0
material id=1 income=2726 spent=19
material id=2 income=2543 spent=6
material id=3 income=2117 spent=21
material id=4 income=580 spent=26
material id=5 income=1776 spent=26
material id=6 income=521 spent=5
material id=7 income=172 spent=8
part id=9 income=14
tier id=1 fights=247 actions=2281 ascents=4 overkills=0
tier id=2 fights=22 actions=293 ascents=3 overkills=0
tier id=3 fights=36 actions=521 ascents=0 overkills=0
tier id=4 fights=246 actions=3416 ascents=17 overkills=0
diagnostics first_unmet=0 boat_tiers=3,3,3,3,3 missing_journal_count=0 missing_journal= unowned_tool_count=2 unowned_tools=5,6 short_part_count=5 short_parts=1:0:2,3:0:1,5:0:1,7:0:2,8:0:1
```

**§21.3 gates + boss Armor rerun (recorded).** Prepared M13_SIM worst-seed
actions: T2 max **12** (≤12), T3 max **14** (≤14), T4 max **15** (≤15); ascent
≤15%, bar-switch checks pass. Boss Armor: Hull 150 + Steel Plate
**2975/3200 = 92.9%** (≥50%); Hull 200 **3200/3200 = 100%** (≥90%). Variants
1–4 report-only. No gate changed.

**Verification.**
- `data_content_test` PASS · `economy_test` PASS · `economy_walk_test` PASS ·
  `m13_content_test` PASS.
- `quality_smells.sh` **PASS 8/0** (11 grandfathered warnings).
- `TIER_M14` **PASS 103/0**; nested `TIER_M13` **158/0**, `TIER_M12` **164/0**,
  `TIER_M10.1` **133/0**, `TIER_M10` **77/0**, `M13_SIM` **107/0**.

**Files changed:** `tests/fixtures/economy_full.md`, the spec (§17/§21.3/§36,
S3 row, §39), and this NOTES ledger. No product/runtime/data changes.

### M16 amendment review (M15 Task 5)

Reviewed `2026-11-12-undersanded-m16-win98-ship-plan.md` against the landed
M15 project at HEAD `39c990b8`, spec §18/§31/§32/§33/§34/§35/§36/§38
(P13/P36/P43), and this NOTES ledger. No plan, spec, code, data, asset, test,
or product file is edited. Verdict: **amendment required** — the RC staging
list is not the landed launchable set, the manual page count is stale, the
exact import assertion contradicts the landed static WINMM audio path, the
CD read-only "path shown once" behavior is not implemented, and the ship tier
does not pin the preceding M15 regression tier.

**Amendment 1 — RC artifacts: `sample.txt` and the audio WAVs are missing.**
The plan's RC list (`:7`) and `release/` File Structure (`:23`) name the exes,
`data.z98`, `assets/out/*.zsp`, `assets.man`, `manual/*.html`, and README. The
landed launch path additionally requires:

- **`sample.txt` beside both exes.** `app.zig:149-157` reads it before any
  boot and exits 1 with "sample.txt missing beside the exe"; `build.sh:106-107`
  stages it; `tier_m12_audio.sh:406-408` already asserts it in the product
  staging set. A staged RC without it cannot reach the dock, so Task 3's full
  loop gate is unreachable.
- **`assets/audio/{ambient,hit,subdue,kill,bosskill}.wav`.** `audio.zig:19-33`
  loads every cue from `<exe>/assets/audio/`; `build.sh:110-113` stages the
  tree and asserts `ambient.wav`; `tier_m12_audio.sh:406-408` lists all five.
  Omitting them is non-fatal but silent, which fails the §31/M16 ambient and
  cue attestations.

Required: pin the exact staged layout `release/under.exe`,
`release/undtool.exe`, `release/data.z98`, `release/sample.txt`,
`release/assets/assets.man` (loader joins `assets/assets.man` at
`assets.zig:476,538`), `release/assets/out/*.zsp`,
`release/assets/audio/*.wav`, `release/manual/*.html`, `release/README`.
Alternatively Task 2 must explicitly retire the M1 sample/probe read
(`app.zig:149-164`, which also writes `probe_out.txt` on every launch) from
the release entry instead of shipping `sample.txt`.

**Amendment 2 — manual is pages 1–9 + Legends, not 1–8.** Plan `:24` says one
mechanic per page + Legends; Task 2 `:47` says "numbered pages 1–8 + Legends".
Spec §18 defines **nine** pages (page 9 = Journal & Speed), and the landed
`data.z98:279-310` ships `manual.1..9` plus `legend.1..5`
(`data.z98:314-318`); the §7.1 page map sends JOURNAL to page 9. Required:
Task 2 generates and diffs pages 1–9 + Legends against all `manual.1..9` and
`legend.1..5`, and cites §18; otherwise the manual/embedded diff test either
drops page 9 or fails.

**Amendment 3 — exact KERNEL32/USER32/GDI32 imports conflict with landed
WINMM audio.** Spec §0.3/§36 (M16 row, `:2009`) and plan `:32,55` require
**exactly** KERNEL32/USER32/GDI32, rejecting WINMM. The landed product links
`-lwinmm` (`build.sh:64,77`), and `sf/src/std_dsound_pal.zig:185-190,660`
declares static `waveOut*` externs as the no-DirectSound fallback.
`tier_m12_audio.sh:376-379` explicitly requires both exes to import WINMM.
Built at this HEAD with
`ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/m16_review_out sh
examples/z98/undersanded/build.sh` (BUILD OK); `objdump -p` shows both
`under.exe` and `undtool.exe` importing exactly
`GDI32.dll/KERNEL32.dll/USER32.dll/WINMM.DLL`, and the current 9x gate passes
only because it whitelists WINMM.

Required: choose and record one direction before Task 4:
(a) keep the three-DLL set — load the `waveOut*` fallback dynamically from
`winmm.dll` (or drop the fallback), remove `-lwinmm`, and update
`tier_m12_audio.sh`'s WINMM assertions; or
(b) amend spec §0.3/§36 and the plan to allow WINMM as a fourth static import
with an explicit `waveOut*` allow-list and operator sign-off.

Do not rewrite the shared `scripts/win32_cross/check_win9x_imports.sh` 9x
profile to an exact set: it gates 17 example test-probe scripts, and z9play already asserts
its own exact `KERNEL32+WINMM` set in `tier_win9x.sh:168-171` /
`tier_flac.sh:657-660` (the better precedent). Add a dedicated strict profile
or assert the exact set inside `tier_m16_ship.sh`. Note that
`MsgWaitForMultipleObjectsEx` is already in `USER32_ALL`
(`check_win9x_imports.sh:35`), so the plan's "add it" item is already done.

**Amendment 4 — CD read-only fallback does not show the redirected path.**
Spec §32 requires the read-only fallback directory and its path "shown once";
Task 3 `:51` makes this mandatory. The landed code only computes and creates
it: `paths.zig:15,167-177` returns `C:\WINDOWS\TEMP\UNDERSAN\`, but the GUI
boot (`loop_gfx.zig:237` onward) renders no path/notice, and no screen string
carries it; only the console diagnostics print `writable_dir`
(`app.zig:174-186`). The plan has no task to add this because it says
"Everything already built". Required: add a Task 2 item that surfaces the
redirect once in `under.exe` (boot notice and/or a logged line with an
explicit accepted log-only rule), or amend spec §32 / Task 3 to make the
log-only record the agreed evidence.

**Amendment 5 — Task 0/Task 4 must pin the M15 regression tier.** Task 0
(`:39`) requires every tier green M1–M15, and Task 4 (`:56`) says "RC battery",
but no task names the immediately preceding tier. `tier_m15_balance.sh`
exists and nests `TIER_M14` → `TIER_M13` → `TIER_M12` → `TIER_M10.1` →
`TIER_M10` → … → `TIER_M1` (Task 4 report: `TIER_M15 PASS 40/0`). Required:
Task 0 records `tier_m15_balance.sh` as the baseline, and `tier_m16_ship.sh`
invokes it and requires `TIER_M15 PASS` plus the nested
`TIER_M14`/`TIER_M13`/`TIER_M12`/`TIER_M10.1`/`TIER_M10`/`M13_SIM` summaries,
matching the §36 regression rule and the M15 amendment pattern for M14.

**Checked, no amendment needed.** The crash trio is correctly identified as
work: the landed `app.zig:54-75` writes only `crash.dmp` + `crash.log`, so
Task 1's `crashstate.dat`, best-effort guard, `@stderrWrite`, and error-screen
copy are the right §33 delta. The 256-colour item is testable: `gfxPxAttach`
returning null logs the reason and stays cell (`app.zig:214`), and Task 3
exercises it. The save rollback path is already Win9x-correct —
`persist.zig:130-159` deletes a stale `save.bak` before the `MoveFileA` rename
— so the FAT32 multi-save hardware test is the right gate, not a code change.
The `--perf` p50/p95/p99 evidence path exists (`README`, `loop_gfx`), matching
§33/§35. The DX7 prerequisite statement is absent from today's README but Task
2 explicitly adds it, so it is planned work, not a scope gap. `release/` and
`manual/` do not exist at HEAD; Task 2 creates them, so their absence is
expected. The native-tier vs operator-hardware split matches spec §26/§34.

### M16 hardware-first reorder (user-authorized, P44)

The M16 plan is reordered so the real Win9x build is proven before any ship
artifacts. This supersedes the task order above; the five amendment findings
remain applicable where they touch later tasks.

**New order.** Task 0 preflight; Task 1 generate the git-ignored
`lin_bin/undersanded_m16_kit/`; Task 2 operator OWC/MSVC compile gate; Task 3
operator launch/play gate; only then Task 4 crash UX, Task 5 manual/release,
Task 6 full operator session, Task 7 ship tier/close.

**Kit gate.** The kit carries emitted C/H, support/runtime files, generated
OWC/MSVC build scripts plus wrappers for `user32`/`gdi32`/`winmm` and the GUI
subsystem, `data.z98`, `sample.txt`, `assets/assets.man`, `assets/out/*.zsp`,
all five `assets/audio/*.wav`, and README. OWC 1.9 static-CRT and MSVC 6
static-CRT are both attempted; at least one must produce `under.exe`. Both
failing, or any launch/play failure, is a HARD STOP. No crash/manual/release/
CD/tier work before the hardware gate passes.

**Resolved amendments.** Manual is pages 1–9 + Legends. Exact static import
set is KERNEL32/USER32/GDI32/WINMM; WINMM is the static `waveOut*` fallback,
and static DDRAW/DSOUND stay rejected. The CD fallback path must be shown once
in `under.exe` at Task 5. `tier_m16_ship.sh` nests `tier_m15_balance.sh` and
requires the M15/M14/M13/M12/M10.1/M10/M13_SIM summaries. The ship tier uses a
dedicated strict import assertion; the shared 9x profile is not rewritten.

## M16 Task 0 preflight — baseline + frozen hardware-first contract

**Scope:** docs-only. This task changes `NOTES.md` only; no code, `data.z98`,
tests, assets, plan or spec edit. It records the M15 baseline, the compiler
md5, and git state, then freezes the hardware-first order, kit contents, import
set, manual scope, RC layout, and operator evidence shapes that Tasks 1–7 must
implement. Commit subject `example(undersanded): M16 preflight`.

### Baseline and compiler

Command (fresh `OUT`, run from the worktree root; native test model only — no
Wine/X11 gate):

```
rm -rf /tmp/m16_t0_base && ZIG=/tmp/seed151_build/zig1_5_clean \
  OUT=/tmp/m16_t0_base sh examples/z98/undersanded/tests/tier_m15_balance.sh
```

Result: **`TIER_M15 PASS 40 passed / 0 failed`**, exit 0. Nested summaries:
`TIER_M14 PASS 103/0`, `TIER_M13 PASS 158/0`, `TIER_M12 PASS 164/0`,
`TIER_M10.1 PASS 133/0`, `TIER_M10 PASS 77/0`, `M13_SIM PASS 107/0`.

- **Compiler:** `/tmp/seed151_build/zig1_5_clean` (seed v151), md5
  `a2fc81055dc1cb7a67099fe3934d22ee`, size 3,761,104 bytes.
- **Git state:** branch `undersanded/m16`, HEAD
  `75f0b73f39fd47974c3ad35b4352d4e57a765f21`
  (`docs(undersanded): M16 hardware-first reorder (P44)`), working tree clean.
- This `TIER_M15 PASS 40/0` is the M16 regression baseline; `tier_m16_ship.sh`
  must nest `tier_m15_balance.sh` and require `TIER_M15 PASS` plus the nested
  M14/M13/M12/M10.1/M10/M13_SIM summaries above.

### Frozen hardware-first order (P44)

No Task 4–7 work starts until Task 2 (compile), Task 3 (first launch/play),
and Task 3a (hardware UX/perf/audio repair) are recorded PASS on real
Win98SE/64 MB. Compile or launch failure is a **HARD STOP**: capture exact
errors, fix the compiler/kit, retry. Order:

1. **Task 0** — this preflight (baseline + frozen contract).
2. **Task 1** — generate the git-ignored `lin_bin/undersanded_m16_kit/`.
3. **Task 2** — operator OWC/MSVC6 compile gate (real hardware).
4. **Task 3** — operator first launch/play pass (real hardware; findings feed 3a).
5. **Task 3a** — hardware UX/perf/audio repair (P45); rerun Task 3 evidence.
6. **Task 4** — crash UX (`crash_probe.zig` + §33 trio).
7. **Task 5** — manual HTML + release staging.
8. **Task 6** — full Win98SE operator session.
9. **Task 7** — `tier_m16_ship.sh` + close + retrospective.

### Frozen kit contents

`lin_bin/undersanded_m16_kit/` is git-ignored; the generator script is
committed. The kit must contain:

- emitted C/H for the GUI entry (`under.exe`) and, optionally, the CUI
  `undtool.exe`;
- compiler-generated `build_owc_crt.bat` / `build_target_crt.bat` plus kit
  wrappers needed to link `user32`, `gdi32`, `winmm` and the GUI subsystem;
- `data.z98`, `sample.txt`, `assets/assets.man`, `assets/out/*.zsp`,
  `assets/audio/{ambient,hit,subdue,kill,bosskill}.wav`;
- `README.txt` with exact OWC/MSVC commands, expected output, and the DX7
  runtime prerequisite.

Build-tool gate: OWC 1.9 static-CRT and MSVC 6 static-CRT are both attempted;
at least one must produce/launch `under.exe`; both failing is a HARD STOP. GUI
no-CRT OWC is unsupported — use static CRT.

### Frozen import set

Final exact set is **`KERNEL32`, `USER32`, `GDI32`, `WINMM`**. `WINMM` is the
static `waveOut*` fallback; DirectDraw/DirectSound stay dynamically loaded.
Static `DDRAW.DLL`/`DSOUND.DLL` are rejected. `MsgWaitForMultipleObjectsEx`
must remain in USER32 — verify, do not re-add. The ship tier uses a dedicated
strict import assertion for both exes; the shared 9x profile is not rewritten.

### Frozen manual scope

HTML 4.0 pages **1–9 + Legends**, diffed against embedded `manual.1..9` and
`legend.1..5`. Page 9 is Journal & Speed (§18); do not truncate to 1–8.

### Frozen RC layout

`release/under.exe`, `release/undtool.exe`, `release/data.z98`,
`release/sample.txt`, `release/assets/assets.man`,
`release/assets/out/*.zsp`, `release/assets/audio/*.wav`,
`release/manual/*.html`, `release/README`. `sample.txt` and all five WAVs are
mandatory — without them the launch path exits before the dock or plays silent.
The CD read-only fallback path (`C:\WINDOWS\TEMP\UNDERSAN\`) must be shown once
in `under.exe` at Task 5.

### Frozen operator evidence shapes

Every hardware item is recorded as attested evidence in NOTES (exact command,
result, and observed behaviour); a missing item is a STOP-present, not a pass.

- **Task 2 compile:** exact OWC and/or MSVC commands, exact errors (if any),
  and the produced exe path/size. At least one toolchain produces `under.exe`.
- **Task 3 launch/play:** fresh boot → dock → map → travel → one fight →
  save/restore → exit; any crash or launch failure is a HARD STOP.
- **Task 6 full session:** full loop fresh → boss → score → continue; CD
  read-only run; alt-tab pause/silence; ambient gapless; save/restore across
  reboot; idle CPU; working set; deliberate trap; 256-colour desktop; DX7
  prerequisite; 2nd/3rd/4th save on FAT32; ≥1 h soak; `--perf` numbers or an
  explicit waiver.

## M16 hardware UX/perf repair (P45, user-authorized option 1)

The first real hardware play pass is **not shippable** as-is:

- cell screens (dock/map/node/submenus) render as a white terminal while the
  art fight uses the dark game palette;
- transitions feel laggy; the cell path emits per-character glyph blits;
- minimize/restore leaves a black window;
- idle CPU is reported around 50%;
- no ambient or cue is audible even though `assets/audio/*.wav` are staged.

These are hardware-polish defects, not content or gameplay changes. Task 3a is
inserted after Task 3 and must pass before Task 4 crash UX / Task 5 manual+CD /
Task 6 operator session / Task 7 ship.

**Task 3a binding repair (P45; P46 rework supersedes):**

1. Force `THEME_DARK` for the game window after `gfxOpen`. Render top-level
   dock/map/node pages with the resident zone background where practical and a
   dark body panel; journal/help/submenus use readable dark panels. Cell mode
   remains the `<16bpp`/px-failure fallback. Window-only; terminal dumps and
   existing goldens stay unchanged.
2. Idle redraw only on input, animation, focus change, or surface restore. Add
   idle wake/frame counters to `--perf`; batch cell text or route cell screens
   through the px page path. Target idle CPU near 0–5% and input-to-screen
   <100 ms on the P4.
3. On focus gained, restore px and cell surfaces and force one full repaint,
   including the pause overlay. Do not auto-resume audio.
4. Pass the real window HWND to `audioOpen`/`SetCooperativeLevel`; log
   device-open/WAV-load/play failures once. Verify ambient + one cue on
   hardware.
5. Operator rerun records idle CPU, transition latency, dark-page consistency,
   minimize/restore, and audible ambient/cue. Task 3 is PASS only after this
   rerun.

## M16 Task 3a rework (P46, user-authorized)

The second hardware pass (kit rebuilt from first Task 3a code) showed:

- The zone background is only a **16 px header**; the body from y=16 is filled
  with near-black `C_BG=0x0861`, so the background is effectively hidden.
- Lag is **overall**, not fight-only: every key has a perceptible delay.
  Current pipeline is all-at-once: game state updates, then one full page/fight
  frame is built and presented; audio is consumed before that draw.
- WAV analysis: ambient RMS 5792/32768, peak 22937; hit/subdue/kill/bosskill
  are non-zero too. `errors.log` had no audio failures, so open/load/play
  succeeded. Ambient is too quiet/drone-like or masked; expected cues are
  ambient loop, hit, subdue, kill, bosskill (kill/bosskill only on outcomes).
- `render_art` already tracks dirty rects and `renderScreen(full=false)` exists,
  but `loop_gfx` always requests full and presents full. Page path redraws all
  30 rows (~2,400 per-cell glyph calls). Fight path re-renders full art and
  presents full every action.

**P46 binding rework (supersedes first Task 3a pass; review waits):**

1. **Option A presentation.** Top-level dock/map/node: full-screen resident
   zone background; no opaque full-body text box; transparent glyphs with a
   dark 1px shadow/wash for readability. Journal/help/submenus keep solid dark
   readable panels. Cell fallback remains for `<16bpp`/px failure.
2. **Dirty-first/progressive frame job.** On input, first present a cheap
   feedback region (row 29/status, pressed button/key, caret/selection, or
   title). Then render only dirty page rows / fight widgets. Full-page
   transitions stage background/title/footer first, then body rows in bounded
   chunks while polling input; a new **game** key cancels/restarts the job.
   Non-game events (key-up, mouse-move, resize, paint) must be drained and
   ignored, never abort a chunk. Hardware symptom of the bug: only rows 1–7
   paint, so dock options and map Z6–Z8/D are missing. Never block input
   behind the full frame.
3. **Fight dirty render.** First fight frame full; after that use
   `renderScreen(full=false)` + `dirtyRects`, present only changed rects. Boss
   sprite only on phase/variant change; bars/log/buttons dirty as they change.
   Page path diffs the 80×30 Screen rows and presents dirty bands.
4. **Batched text.** Add a pure glyph-run helper (one call per row/run) so a
   full page is not ~2,400 per-cell calls; route page/art text through it
   without changing terminal output.
5. **Perf split.** `--perf` gains separate page text, art paint, dirty present,
   full present fields; the existing `perf frames=...` line and its golden stay
   byte-identical. Target input-to-first-pixel <100 ms and idle CPU 0–5%.
6. **Audio.** Keep real HWND and one-shot failure logs; add one ambient-start
   success log. Replace **only** `assets/audio/ambient.wav` with a
   CC0/public-domain track (URL, license, SHA256 recorded). Other WAVs/audio
   data unchanged. Verify ambient + hit + Kill on hardware.

No save-format, RNG, phase, gameplay, or other audio-data change. The first
Task 3a commit is a superseded implementation pass; Task 3a review happens only
after this rework, full gate, kit rebuild, and operator rerun.

### Ambient replacement provenance (P46)

Only `assets/audio/ambient.wav` changed (all other WAV/audio data untouched).
The prior ambient was a 90 s low-level drone; the replacement is a 30 s melodic
loop so ambient is noticed on hardware.

- URL: generated from public-domain Greensleeves (traditional English tune,
  public domain); synthesized locally, no external recording.
- License: CC0-1.0 (public-domain dedication; the underlying composition is
  public domain).
- Format: RIFF/WAVE PCM, 16-bit, mono, 22050 Hz, 661500 samples (30.0 s).
- Peak 27556 / mean |sample| 6646 (clearly audible; old RMS 5792 drone).
- SHA256: f0bbbcae12410b09767b3cc1b157a30b35178d39a47d6489c7b897026cedf11b
- Loop: pad voices are exact integer multiples of 1/30 Hz so the pad is
  periodic across the file boundary; the melody rests at both ends.

## M16 partial closeout (user-authorized, 2026-12-01)

M16 is **partial**, not complete and not shipped. The user chose to pause the
remaining ship/cosmetic work so the shared stdlib paint/present fix can take
priority.

- Landed: preflight; Win9x hardware kit; D28 workaround; P45/P46 Task 3a
  presentation/rendering/event/restore/audio/perf work; CC0 ambient.
- Merged: `undersanded/m16` at `bcd81a62` into `zig1_start` (merge commit in
  git history).
- Hardware compile/play and the P46 pass were exercised out-of-band. The
  formal Task 2/Task 3 records and Task 3a operator-rerun sign-off are not
  committed.
- Deferred: Task 4 crash UX; Task 5 manual/release/CD; Task 6 full operator
  session; Task 7 ship tier/final sign-off.
- Therefore: no `release/` candidate, no CD, no M16 pass, and no release claim.
  The merged build is development evidence only.
- Remaining M16 ship/cosmetic work is deferred to a future milestone/plan.
  Priority is the standalone stdlib paint/present plan; app-level performance
  tracking stays in the existing example-performance program.

## Stdlib paint/present preflight (Task 0, 2026-12-01)

Baseline for the standalone stdlib paint/present plan
(`docs/superpowers/plans/2026-12-01-z98-stdlib-paint-present-plan.md`, spec
`docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md`).
Docs/baseline only; no stdlib or app source change.

### Repo state

- Branch `stdlib/paint-present`; BASE `fcc1112c` (`zig1_start` = `de2efc98`
  M16 partial closeout + committed plan/spec docs). `de2efc98` confirmed an
  ancestor of HEAD (`git merge-base --is-ancestor de2efc98 HEAD`).
- Compiler rebuilt from the committed seed (the old `/tmp/seed151_build` was
  cleaned):
  `bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/seed151_build`
  - seed archive md5 `76c12fc49d4e584841233601bfbe658d`
  - `/tmp/seed151_build/zig1_5_clean` md5 `a2fc81055dc1cb7a67099fe3934d22ee`
    (seed v151 fixed point; two-hop closure hop1 == hop2)
  - `lib/` 65 modules; **it does not contain `std_gfx_px*.zig`**.
- Host GUI evidence tools present: `Xvfb`, `wine`/`wineboot`/`wineserver`,
  `import`, `identify`, `convert`, `i686-w64-mingw32-gcc`.

### Direct-consumer baseline commands (run from repo root)

Cell tiers (plan-exact):

```sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/gfx_demo/tests/tier_gfx.sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/z9edit/tests/tier_edit.sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

UnderSanded px drivers (the plan's Task 3 snippet omits `-I sf/src`; see the
include-path finding below):

```sh
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/stdpaint_t3
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px_core" examples/z98/undersanded/tests/px_core_test.zig
sh "$OUT/px_core/build_target.sh" linux "$OUT/px_core/px_core_test"
"$OUT/px_core/px_core_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/art" examples/z98/undersanded/tests/art_test.zig
sh "$OUT/art/build_target.sh" linux "$OUT/art/art_test"
"$OUT/art/art_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/perf" examples/z98/undersanded/tests/perf_test.zig
sh "$OUT/perf/build_target.sh" linux "$OUT/perf/perf_test"
"$OUT/perf/perf_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px" examples/z98/undersanded/tests/px_test.zig
sh "$OUT/px/build_target.sh" linux "$OUT/px/px_test"
"$OUT/px/px_test"
```

Include-path finding: `examples/z98/undersanded/{assets,render_art,zsp}.zig`
and the four drivers import `std_gfx_px_core.zig` by bare name, but neither
the seed archive `lib/` nor `build_from_seed.sh`'s `lib/` copy set contains
`std_gfx_px*.zig` (both carry the 65-module std set). Without `-I sf/src`,
`art_test`/`perf_test`/`px_test` fail at BASE with `error[3048]: could not
resolve imported file 'std_gfx_px_core.zig'` (`px_core_test` is unaffected: it
imports the repo-relative `../../../../sf/src/std_gfx_px_core.zig`). Task 0.2
must freeze `-I sf/src` (or an equivalent lib-dir) into the driver commands;
do not rely on an augmented `/tmp` compiler lib.

### Baseline evidence (run 2026-12-01)

Evidence scratch dirs were `/tmp/preflight_*`; logs/artifacts are not committed.

- `tier_gfx.sh`: **25 passed, 0 failed** (`TIER_GFX PASS`); headless grid.txt
  md5 `ef5f8632fa1212a792020cbe1352e0f5` matches golden; windowed backend
  `gfx: backend=ddraw` (Blt hr=0x0); Xvfb screenshots saved; Wine RSS
  11,400 kB (evidence only).
- `tier_edit.sh`: **38 passed, 0 failed** (`TIER_EDIT PASS`); lexer dump md5
  `dcc81009e9a36c86e4d90e104c439871` identical 3x; compile max RSS 5,964 KiB.
- `tier_edit_gui.sh`: **68 passed, 0 failed** (`TIER_EDIT_GUI PASS`);
  `--smoke` save bytes md5 `974243c97df614039f01da3b86c67b3c` identical 2x and
  in all three themes; backend `gfx: backend=ddraw`; compile max RSS
  7,716 KiB; Wine RSS recorded (evidence only).
- UnderSanded native drivers (`-fsafe -W -osl -I sf/src`, `build_target.sh
  linux`): `px_core_test` PASS (10 cases), `art_test` PASS (34 cases),
  `perf_test` PASS (8 cases), `px_test` PASS (6 cases).
  - art-fight 640x480 565 checksum `0x8e103355` == `tests/fixtures/art_fight.golden`.
  - perf shape line `perf frames=4 p50=2ms p95=4ms p99=4ms` ==
    `tests/fixtures/perf_log.golden`.
- Hardware `--perf` numbers: **none committed.** The M16 hardware session is
  out-of-band (M16 partial closeout: formal Task 2/3 records and the Task 3a
  operator rerun sign-off are not committed). Only the native perf shape line
  above is a repo baseline; authoritative P4/Win98 latency/backend remains the
  operator's hardware evidence.

### Testing policy (frozen for this plan)

- During implementation run **only the direct consumers** of the changed
  library: the three cell tiers above (tier_gfx / tier_edit / tier_edit_gui)
  and the four UnderSanded native px drivers (px_core_test / art_test /
  perf_test / px_test). Byte/pixel goldens must stay identical.
- Do **not** run the full milestone chains (`TIER_M1`–`TIER_M15`) during tasks;
  they cover indirect content/save/audio/balance, not the paint/present
  contract.
- Full `scripts/stdlib/verify_stdlib.sh`, seed rebuild/rotation
  (`scripts/seed/archive_seed.sh`), and the measured closeout record are
  **closeout-only**. Operator P4/Win98 evidence is authoritative; Wine/Xvfb is
  evidence-only.

## Stdlib paint/present API/refactor gate (Task 0.2, 2026-12-01)

Docs-only API/refactor gate for the standalone stdlib paint/present plan. No
product code changed. Binding detail is spec §10
(`docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md`); the
frozen commands/metrics are plan Task 0.2 Step 4 and spec §10.6.

### Frozen API decisions

- Cell force present: new additive `gfxRequestPresent(g: *Gfx) void`. Existing
  cell signatures unchanged. `gfxEndFrame` presents when
  `frame_dirty or present_forced or first_present`; a clean frame releases the
  DD back DC and skips only the driver present. The pump forces on focus
  gained/resize; `gfxCellRestore` forces on every windowed call.
- Cell text: keep the atlas and batch at run level. Snapshot the 1bpp mask
  atlas with `GetDIBits` at open/theme rebuild, compose one opaque 32bpp BI_RGB
  run DIB, and issue one `StretchDIBits` per run. `paletteRgb` is COLORREF
  `0x00BBGGRR`, so DIB pixels are written `[B,G,R,0]` (not raw COLORREF), the
  same BGR order as the existing 24bpp `pxGdiPresent565` expansion. Byte
  identity is by construction; per-glyph atlas fallback stays.
- px fill/blit: `pxCoreFill` uses aligned `u32` pair span rows; `pxCoreBlitPart`
  scans each row for `s.key` and row-copies key-free rows. `Sprite` and all old
  APIs unchanged; `storePixel` and the per-glyph blits stay.
- px glyph run: new `GlyphFont` + `pxCoreGlyphRun`/`pxCoreGlyphRunT`
  (single-color; app keeps shadow-then-foreground order) and wrapper
  `gfxPxGlyphRun*`. Input shape is font table, glyph stride, first char, count,
  w/h. Blank glyphs and wholly-outside glyphs are skipped; `glyph_run_cells`
  counts only visible non-blank cells (solid runs pre-fill bg, then write fg,
  so output stays per-glyph byte-identical). Counter semantics are frozen in
  spec §10.2.
- px present: new `PxRect` + pure `pxCoreCoalesceRects` (touching-only merge,
  cap 33 = 32 dirty + log band; >33 -> one full rect) + `gfxPxPresentRects`.
  The log band may merge into the union; present order does not affect pixel
  output. `gfxPxNeedsFullRepaint` stays authoritative (the caller keeps its
  check and clears it after a full present).
- DD-vs-GDI: DD-first for every DD primary; remove the bind-time
  `!pxPrimaryIs565` gate. GDI only after a real DD present failure or missing
  primary; one-time `gfxPx: backend=gdi` transition log. `pxPrimaryIs565` is
  retained for diagnostics but is not the predicate.

### Frozen refactors

No file splits; no helper removed. Core owns pure pixel math/counters, wrapper
owns lock/present/backend, PAL owns Windows/GDI/DD plus the cell atlas/run
compositor, `std_gfx` owns the cell grid/public API. Apps change only call
sites: UnderSanded glyph runs and one present-union call; z9edit needs no change
because the pump forces on focus/resize.

### Frozen priority order

1. px span fill + row/span blit (audit ranks 1–2).
2. cell present skip/force + clear/fill cleanup (audit ranks 3, 8).
3. cell run text (audit rank 4).
4. px glyph run + present coalescing + DD-first (audit ranks 5–7).
5. direct-consumer API adoption.
6. direct-consumer runner + app perf tracking.
7. closeout (full stdlib gate + seed rotation).

### Frozen command correction

Every UnderSanded native driver command must pass `-I sf/src`; the original plan
Task 3 snippet omitted it and fails at BASE because the seed `lib/` lacks
`std_gfx_px*.zig` (Task 0 concern C1). Cell tiers do not need `-I sf/src`. The
exact block is plan Task 0.2 Step 4. Frozen work-count/byte assertions are spec
§10.6 (px fill/blit row counters, cell present/text `GfxWork`, px glyph-run
counts, coalesce cases, `art_test` `renderPage` run counts). Runner contract:
`ZIG` and `OUT` are required; the script resolves the repo root itself; exact
repo-root and `/tmp` invocations are plan Task 6 Step 2, and the closeout
invocation is plan Task 7 Step 3. No STOP-present:
0.1 did not invalidate scope or require app-side optimization.

## Stdlib paint/present Ruling B + test plumbing freeze (2026-12-01)

Operator ruling B: the cell product library has no timer and no implicit
startup force. `gfxEndFrame` presents iff
`frame_dirty || present_forced || first_present`; `gfxRequestPresent` is the
only explicit force. The Wine held-frame black issue is fixed test-only in the
z9edit `--theme-paint` path: its hold loop pumps `gfxPollEvent` and calls
`gfxRequestPresent` on each held frame before the tier screenshot. Normal
z9edit behavior is unchanged and the theme-pixel assertions stay gated.

Also frozen: cell-tier commands run from the worktree root with `ROOT="$PWD"`
and first refresh `/tmp/seed151_build/lib/` from `sf/src/std_gfx.zig` +
`sf/src/std_gfx_pal.zig` (R2/R3). `gfxFillRect` tiny-rect text matches existing
behavior: `fg != bg` emits 1 background + 4 borders except when `pw <= 2` or
`ph <= 2`, where only the background fill (1) is emitted; `fill_calls` counts
what is actually emitted (R4). Task 7 closeout verifies the rotated seed `lib/`
md5 of `std_gfx.zig`, `std_gfx_pal.zig`, `std_gfx_px.zig`, and
`std_gfx_px_core.zig` against `sf/src/` (R6). The Task 6 runner performs the
lib refresh and exports its resolved `ROOT`.

## Stdlib paint/present Task 3 review rulings (2026-12-01)

Append-only operator rulings after the Task 3 review. The Task 3 implementation
commit `a642144e` is not amended; the fix is a new commit.

- **IR1 — pixel identity target.** Accept the Win98 `SYSTEM_FIXED_FONT`
  non-antialiased target assumption. Keep the sharp 1bpp-mask run path. Full
  Wine screenshots may differ from the old color-atlas AA path (observed AE
  1240/2929/2945 in the text area; distinct colors 83/191/256 -> 7/12/13); that
  difference is **not** a gate. The gates remain the asserted theme cells, save
  bytes, lexer md5, grid identity, and operator Win98 hardware sign-off. Spec
  §6.3, §9, §10.1, §10.6 Task 3, and §10.7, plan Review Focus / Task 3
  Expected / Task 7 Step 6, and this NOTES section record the ruling.
- **IR2 — forced fallback.** Add the test-only
  `Z98_GFX_FORCE_TEXT_FALLBACK=1` switch (read once at open, exact `"1"`,
  default off) that makes `drawTextRun` decline and use the existing per-glyph
  atlas loop. `gfx_demo --text-test` detects the same switch and asserts
  `text_runs == 0`, `text_uploads == 0`, `text_glyph_blits == 2*len` (80 for
  40 characters), `text_bg_fills == 0`, and grid identity. Normal behavior is
  unchanged. Run-vs-fallback pixel equality is not required under IR1.
- **M1 — snapshot orientation.** The 1bpp mask snapshot is now bottom-up
  (positive `biHeight`) so old drivers cannot flip it; the run compositor
  flips the top-down atlas row when indexing the snapshot. Failed snapshots
  still fall back safely.
- **M2 — grid compare bound.** `gfx_demo --text-test` no longer truncates the
  windowed grid to fit a fixed buffer: the buffer is sized to
  `ROWS*(COLS+1)` and a larger dump fails explicitly instead of comparing only
  a prefix.
- **Task 7 closeout.** Record the operator Win98 hardware sign-off for the
  non-AA `SYSTEM_FIXED_FONT` text target; record the accepted Wine
  full-screenshot AA difference (IR1) as non-gating.

## Stdlib paint/present Task 6 — direct-consumer runner + app perf tracking (2026-12-01)

- **Runner.** `scripts/stdlib/run_gfx_consumers.sh` requires only `ZIG` and
  `OUT`; it resolves the repo root from its own path and `cd`s there, so a
  `/tmp` invocation still builds the worktree sources. The pre-cell step copies
  the changed `sf/src/std_gfx*.zig` files into `<exe_dir>/lib/` (the compiler's
  sibling lib). It runs only the Task 5 consumers: the three cell tiers with
  `ROOT=<resolved root> ZIG=$ZIG OUT=$OUT`, then px `px_core_test`,
  `art_test`, `perf_test`, `px_test` emitted with `-I sf/src` into
  `$OUT/{px_core,art,perf,px}`, linked with each `build_target.sh`, and run.
  Any `FAIL -` line or nonzero consumer exit fails the runner; it prints
  `DIRECT_CONSUMERS PASS|FAIL` with a per-consumer summary.
- **Both invocations PASS** with seed `/tmp/seed151_build/zig1_5_clean` and
  `OUT=/tmp/stdpaint_t6`: repo root and absolute-path `/tmp` both report
  `DIRECT_CONSUMERS PASS`, 7/7 consumers. Cell: tier_gfx 28/0, tier_edit 38/0,
  tier_edit_gui 68/0. px: px_core_test 19/0, art_test 35/0, perf_test 8/0,
  px_test 6/0; px_test prints `art_fight_checksum=0x8e103355` and
  `perf_shape=perf frames=4 p50=2ms p95=4ms p99=4ms`.
- **App perf tracking (separate plan).**
  `docs/superpowers/plans/2026-11-17-example-performance-program.md` Phase 7 /
  Task 20 records the tracking-only entry. Baseline fields are the three
  `perf` lines (`format`, `formatIdle`, `formatSplit`), the `art_test`
  glyph-run counters, present path/counts, and the px integrity pins; operator
  metrics come from real-Win98 `under.exe --perf` `errors.log` lines plus
  backend identity and responsiveness. This is explicitly separate from the
  stdlib paint/present plan: no app optimization, no dirty-collection/paint-
  policy change, and no stdlib behavior change.
- **Ruling C (future/separate).** The same performance program records the
  operator-directed future architecture entry: a separate plan must converge
  usage on ONE DDraw-facing API (shared/deduped DDraw binding or
  `std_gfx`/`std_ddraw` convergence) so users are not confused between
  `std_gfx`'s internal DirectDraw and the public `std_ddraw`. It is not
  implemented here and this plan makes no `std_ddraw` code changes.

## Stdlib paint/present Task 7 — closeout + seed v152 (2026-12-02)

- **Gate/runner.** Reused the closeout compiler
  `/tmp/stdpaint_close/zig1_5_clean` md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (hop1 == hop2, fixed point unchanged).
  Full gate: `STDLIB GATE OK` (377/0 fixtures, 10/0 crosscheck). Direct
  consumers: `DIRECT_CONSUMERS PASS`, 7/7 (tier_gfx 28/0, tier_edit 38/0,
  tier_edit_gui 68/0; px_core_test/art_test/perf_test/px_test PASS;
  `art_fight_checksum=0x8e103355`).
- **Packaging fix.** `scripts/seed/archive_seed.sh` now packages every current
  `sf/src/std*.zig` dynamically in `LC_ALL=C` sorted order instead of the
  stale 65-name hard-coded list (commit `5032fc1d`). The generated
  `SEED_README.txt` count/inventory is dynamic.
- **Seed v152.** Rotated 2026-12-02 at packaging base HEAD `5032fc1d`; archive
  md5 `a3a6af0c319677cef3da10f9e32893f6`; Win9x zip md5
  `dd0b3ab6f11335283fdfb3f6efdb78c8`; `gen/` 48 `.c` + 49 `.h`
  (12,953,676 bytes); `lib/` 69 std files; `lib/manifest.md5` md5
  `a0e77db16ab7ef9cb4623fc81bed8247`; fixed point unchanged at
  `a2fc81055dc1cb7a67099fe3934d22ee`; reason `stdlib paint/present`.
- **R6 / full lib check.** The archive's `std_gfx.zig`, `std_gfx_pal.zig`,
  `std_gfx_px.zig`, and `std_gfx_px_core.zig` are byte-identical to `sf/src/`.
  The archive and Win9x zip libs each match the exact current `sf/src`
  `std*.zig` set (69 files, all byte-identical), including
  `std_audio.zig` (`032685f52aa76eef3fcb9d787b7fbcfa`),
  `std_audio_core.zig` (`67b1cbb29885b49fae25cb39805863e9`),
  `std_gfx_px.zig` (`6a629578e5d1fbf65fc35591d5365055`), and
  `std_gfx_px_core.zig` (`bb417243e168e5641fda21ef62c55252`).
- **Pins.** All 8 emission pins re-measured unchanged (the added audio/px
  modules are not imported by those programs; the changed gfx modules are not
  on their import paths).
- **Hardware sign-off still required.** Operator Win98 hardware check of the
  non-AA `SYSTEM_FIXED_FONT` text target. Wine full-screenshot AA differences
  are accepted per IR1 and are not a gate.

## Stdlib paint/present follow-up — non-565 px present fix (2026-12-02)

- **Hardware evidence (P4/Win98, 1024x768).** A 16-bit primary normal run
  works. A 24/32-bit primary normal run fails: black/white, duplicated/garbled
  output, and an unresponsive system. The cell fallback
  (`Z98_GFX_SOFTWARE=1`) at 32-bit works. The OWC 1.9 `under.exe` under Wine at
  24-bit is healthy and responsive (LORE->DOCK, WM_CLOSE rc=0), so the
  app/OWC/audio are not the cause.
- **Root cause.** `IDirectDrawSurface7::Blt` is a blitter, not a format
  converter; it does not reliably convert 565 -> 24/32bpp. The old library used
  GDI for non-565 primaries. The paint/present plan removed that format gate
  (spec §10.3) and armed DD for every primary, which is what failed at 24/32-bit.
  16-bit (565 -> 565) still works.
- **Fix.** Restore the format gate: `bind` and `gfxPxRestore` set
  `fallback = no primary or !pxPrimaryIs565(primary)`. DD remains for 565
  primaries and still falls back to GDI on a real DD failure. Bind logs exactly
  one `gfxPx: backend=gdi|ddraw`; `g_fallback_logged` is seeded from the bind
  fallback so a non-565 primary does not log twice while a 565 DD failure still
  logs the one-time transition. `pxGdiPresent565` now expands 565 -> a 32bpp
  BI_RGB BGRX bottom-up DIB (two `u32` stores per iteration plus an odd tail)
  and presents 1:1 with `SetDIBitsToDevice`, falling back to `StretchDIBits`.
  No seed rotation in this follow-up; that is a separate closeout step.

## Stdlib paint/present non-565 GDI fix rotation — seed v153 (2026-12-02)

- **Gate/runner.** Closeout compiler `/tmp/pxfix_close/zig1_5_clean` md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (hop1 == hop2, fixed point unchanged).
  Full gate: `STDLIB GATE OK` (377/0 fixtures, 10/0 crosscheck). Direct
  consumers: `DIRECT_CONSUMERS PASS`, 7/7 (tier_gfx 28/0, tier_edit 38/0,
  tier_edit_gui 68/0; px_core_test/art_test/perf_test/px_test PASS;
  `art_fight_checksum=0x8e103355`).
- **Seed v153.** Rotated 2026-12-02 at packaging base HEAD `69c75571`; archive
  md5 `bf5bb7eba01b86cb561f6a96af46da91`; Win9x zip md5
  `1424ad18abcde358e023d3656bf88e9d`; `gen/` 48 `.c` + 49 `.h`
  (12,953,676 bytes); `lib/` 69 std files; `lib/manifest.md5` md5
  `aca9e7cd3938ac6994a979c68d4e5f95`; fixed point unchanged at
  `a2fc81055dc1cb7a67099fe3934d22ee`; reason
  `stdlib paint/present non-565 GDI fix`.
- **R6 / full lib check.** The archive and Win9x zip `lib/` each contain
  exactly the current `sf/src/std*.zig` set (69 files, all byte-identical).
  The four gfx files are byte-identical: `std_gfx.zig`
  (`6ba7ac557955750e36ad942a4049df57`), `std_gfx_pal.zig`
  (`11a5265e2b98856753eafd8a6c252d93`), `std_gfx_px.zig`
  (`8028c96643add979879081455235bf07`), `std_gfx_px_core.zig`
  (`98cf731617bedb3d38148d1a37c72b96`).
- **Pins.** All 8 emission pins re-measured unchanged (the changed gfx
  modules are not on the four programs' import paths).
