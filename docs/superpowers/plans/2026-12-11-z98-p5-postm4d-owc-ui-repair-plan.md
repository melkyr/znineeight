# Z98 P5 Post-M4D OWC and UI/X Repair Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Repair the OWC compile/startup blockers and the shared UI/X substrate so the M4D apps are usable, then freeze seed v177 and regenerate the kit.

**Architecture:** Investigation first, then fixes. Task 1I and Task 2I reproduce and explain the OWC failures without landing a fix. The operator stops after both reports. Task 1F fixes the shared Windows binding. Task 2F either fixes the compiler emitter and adds a corpus/gate, or lands the approved workaround plus a documented compiler defect and repro. UI work is then split into shared substrate tasks, one v177 freeze, and app tasks.

**Tech Stack:** Z98/Zig subset, C89 emitter, stdlib fixtures, Windows cross-build scripts, Wine/Xvfb evidence, solarized UI theme.

**Spec:** `docs/superpowers/specs/2026-12-11-z98-p5-postm4d-owc-ui-repair-design.md`

## Global Constraints

- Operator is sole authority; plan text is the only authorization.
- Task 1I and Task 2I must complete before any fix. A mandatory operator stop follows Task 2I.
- Task 2BI is investigation-only. The mandatory stop after Task 2BI is complete; the operator authorized Task 2BF for this execution. Do not start Task 3 until Task 2BF is complete and reviewed.
- Existing handled OWC `.exe` files must be used under Wine to reproduce runtime failures.
- No OWC compiler installation is assumed. Generated-C, local C89/MinGW, static PE/C checks, and Wine are local evidence; OWC/hardware remains operator evidence.
- One seed freeze only: **v177**, after all compiler/stdlib changes.
- UI scope covers all affected apps. Known affected set: `z98gem`, `z98irc`, `z98print`, `Undersanded`, and `z9edit` (shared-PAL input regression). Task 9 must inventory every one of the 17 kit apps and record z9edit separately; if any additional app imports `std_ui`, `common/ui_gfx`, or `common/ui_geom` and needs repair, STOP for a plan amendment. No affected app may be excluded.
- Default theme is **solarized**; white remains available. Theme and grid persistence are required.
- Any post-fix gate must rebuild `/tmp/p5post_owc_ui/zig1_5_clean` from `release/seed/zig1-seed.tgz` with the current `sf/src`; the Task 0 binary is baseline only and must not be reused after source changes.
- If Task 2I concludes a workaround exists, document a new defect in `examples/compiler_defects.md` and add a repro under `repro/compiler_defects/` for a separate compiler-only fix.
- No Python/sed/awk source rewrites. Use `edit`/`fastedit`.
- No destructive git operations, no push, no hardware/live-service claim.
- Existing dirty files are not to be mixed into these tasks unless explicitly named.
- Preserve Z98 restrictions: fixed buffers, no hidden heap, no generic/trait/method abstractions, no RAII rewrite, no unapproved compiler workaround.

## Review Focus

- **OWC runtime crash:** existing `.exe` crashes under Wine must be reproduced and explained, not inferred only from generated C.
- **Compiler defect boundary:** if the fix is avoidable, the compiler defect and repro must still be recorded; do not hide it in app code.
- **Literal emission:** no generated C string literal may exceed 65535 bytes. Task 2F fixes the main quoted-literal path; Task 2BI must determine whether every emitted-literal path, including `emitNameBlob`, needs a universal fix.
- **Win32 declaration order:** `Shell_NotifyIconA` must not be hand-declared before `<shellapi.h>` on Windows.
- **Live UI input:** tests must exercise real PAL mapping, not only injected `UiEvent`s.
- **Readability:** normal text must be legible on the default solarized theme.
- **Geometry:** no unpainted remainder, no off-screen controls at 640×480, no resize mismatch.
- **Interaction:** wheel, focus, scrollback, picker, TOFU modal, progress, and cancel must work in the app.

---

### Task 0: Preflight and evidence baseline

**Files:**
- Read: `release/seed/CHANGELOG.md`, `scripts/stdlib/expected_dirs.txt`, `lin_bin/p5_all_kit/src/`
- Create: `/tmp/p5post_owc_ui/` work area
- Report: `.superpowers/sdd/2026-12-11-z98-p5-postm4d-owc-ui-repair-plan/task-0-report.md`

**Interfaces:**
- Consumes: current repo at `b6280e71` or successor
- Produces: `ZIG=/tmp/p5post_owc_ui/zig1_5_clean`, baseline artifact inventory, evidence rules

- [ ] **Step 1: Record git and seed baseline**

Run:
```bash
git rev-parse HEAD
git status --short
grep -n 'v176' release/seed/CHANGELOG.md
```

Expected: v176 is current; this plan and its spec are committed before Task 0; dirty files are only the three known doc/kit files or their committed successors. If the plan/spec are still untracked, STOP and commit them first.

Record `git diff` for the three dirty files. No later task may stage those pre-existing hunks without an operator checkpoint.

- [ ] **Step 2: Build the work compiler from the v176 seed**

Run:
```bash
mkdir -p /tmp/p5post_owc_ui
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5post_owc_ui
```

Expected: fixed point `1a42993a219f5f402bd906503ba814d5`.

- [ ] **Step 3: Inventory OWC artifacts**

Run:
```bash
find lin_bin/p5_all_kit/src -maxdepth 2 \
  \( -name 00.txt -o -name owc_error.txt -o -name '*.err' -o -name prog.exe \) \
  -print | LC_ALL=C sort
```

Expected: all 17 app directories; record which have compiled `.exe` and which have `00.txt`/`owc_error.txt`.

- [ ] **Step 4: Record local toolchain**

Run:
```bash
command -v wcc386 || true
command -v wlink || true
command -v wine || true
command -v xvfb-run || true
command -v objdump || true
```
Expected: Wine, Xvfb, and object tools exist; `wcc386`/`wlink` may be absent.

- [ ] **Step 5: Write preflight report**

Record baseline counts (112/111/17/94, 444 dirs), OWC artifact map, toolchain limits, and exact evidence commands in the report.

---

### Task 1I: OWC compile-failure investigation

**Files:**
- Read: `sf/src/std_win32_shell.zig`, generated headers under `lin_bin/p5_all_kit/src/*/`
- Read: `00.txt`, `*.err`, `scripts/stdlib/check_win32_bindings.sh`
- Report: `.superpowers/sdd/2026-12-11-z98-p5-postm4d-owc-ui-repair-plan/task-1I-report.md`
- No product source edits.

**Interfaces:**
- Consumes: Task 0 inventory
- Produces: compile root-cause verdict, affected-app list, ladder of similar declaration-order issues

- [ ] **Step 1: Reproduce the compile failure from evidence**

Inspect:
```bash
sed -n '1,10p' lin_bin/p5_all_kit/src/z98wall/std_win32_shell_*.h
sed -n '1,12p' lin_bin/p5_all_kit/src/z98wall/std_resident_*.h
sed -n '1,12p' lin_bin/p5_all_kit/src/z98wall/std_shell_*.h
grep -n 'Shell_NotifyIconA' sf/src/std_win32_shell.zig lin_bin/p5_all_kit/src/z98wall/*
```

Expected: hand prototype precedes `<shellapi.h>` in affected translation units.

- [ ] **Step 2: Explain the `z98shot` control**

Inspect `z98shot` generated header order and confirm it includes system headers first.

- [ ] **Step 3: Ladder similar Win32 declarations**

Search shared binding modules for hand-written externs that could precede authoritative system headers.

- [ ] **Step 4: Write verdict**

Report must state: shared-source fix, generated-header regeneration, no kit-header patching, gate updates. No fix commit in this task.

---

### Task 2I: OWC runtime-crash investigation and compiler decision

**Files:**
- Read: existing `lin_bin/p5_all_kit/src/<app>/prog.exe`
- Read: `sf/src/std_pq_test.zig`, generated `std_pq_test_*.c`, emitted app C/H
- Report: `.superpowers/sdd/2026-12-11-z98-p5-postm4d-owc-ui-repair-plan/task-2I-report.md`
- No product/source/doc edits. The D39 entry and `repro/compiler_defects/D39_owc_long_literal/` are created in Task 2F only after the operator stop.

**Interfaces:**
- Consumes: Task 0 work compiler, Task 1I report
- Produces: Wine crash evidence, root-cause verdict, compiler/workaround decision, and a recommendation for Task 2F (no repro/defect record created here)

- [ ] **Step 1: Run existing OWC `.exe` files under Wine**

For each available crash app, run:
```bash
KIT=/workspace/znineeight/lin_bin/p5_all_kit/src
APPS="z98arch z98irc z98print z98sky z98up z98tls z98wall"
for app in $APPS; do
  exe="$KIT/$app/prog.exe"
  [ -f "$exe" ] || { echo "$app=no-exe" >> /tmp/p5post_owc_ui/owc-runtime.txt; continue; }
  WINEARCH=win32 WINEPREFIX=/tmp/p5post_owc_ui/wine WINEDEBUG=-all \
    xvfb-run -a timeout 20s wine "$exe" \
    > /tmp/p5post_owc_ui/$app-out.txt 2> /tmp/p5post_owc_ui/$app-err.txt
  echo "$app rc=$?" >> /tmp/p5post_owc_ui/owc-runtime.txt
done
```

Expected: reproduce or record why the environment cannot reproduce. Do not treat a Wine failure unrelated to the app as proof.

- [ ] **Step 2: Map the crash site**

Run once per app that produced a crash log:
```bash
objdump -d "$KIT/$app/prog.exe" | grep -n -B4 -A8 'int3'
```

Expected: `pal_trap` site and reported EIP mapping.

- [ ] **Step 3: Measure literal truncation**

Compute literal lengths in `std_pq_test.zig` and compare with PE data segments. Record the exact four oversized literals and their `length - 65535` data presence.

- [ ] **Step 4: Ladder similar literals**

Search emitted C for string literals above 65535 bytes and list every affected module/app. Include generated module initializers that decode them at startup.

- [ ] **Step 5: Decide compiler vs workaround**

Write one verdict:
- compiler fix required;
- workaround possible without compiler change;
- mixed.

If a workaround is possible, recommend the new `D39` entry and the minimal `repro/compiler_defects/D39_owc_long_literal/` repro, but do not create them in this task. They are created in Task 2F after the operator stop. Do not land a fix in this task.

- [ ] **Step 6: Present stop evidence**

Report the Wine evidence, generated-C evidence, recommended defect/repro path, and recommended Task 2F branch.

---

### Task STOP: Mandatory operator review

**Files:** none
**Interfaces:** Consumes Task 1I and Task 2I reports.

- [ ] **Step 1: Stop here**

Present both reports to the operator. Do not start Task 1F or Task 2F until the operator explicitly approves the branch.

---

### Task 1F: OWC compile fix

**Files:**
- Modify: `sf/src/std_win32_shell.zig`
- Modify: `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-design.md`
- Modify: `docs/superpowers/specs/2026-12-04-z98-owc-abi-investigation.md`
- Modify: `scripts/stdlib/check_win32_bindings.sh` if the gate needs the new rule
- Create: `scripts/compiler/check_shellapi_order.sh`
- Test: `repro/mi_matrix/win_postm4d_shell_binding_xmod/main.zig`, `NOTES.md` (Windows-only, not pinned)

**Interfaces:**
- Consumes: Task 1I verdict
- Produces: generated headers that include `<shellapi.h>` before any declaration on Windows

- [ ] **Step 1: Write the failing generated-C check**

Create `scripts/compiler/check_shellapi_order.sh` that inspects emitted headers for `std_win32_shell` and fails if a hand `Shell_NotifyIconA` prototype appears before `<shellapi.h>` on Windows. Add the Windows-only fixture `repro/mi_matrix/win_postm4d_shell_binding_xmod/main.zig` (imports `std_shell_pal`, prints `shell binding ok`) and `NOTES.md`.

- [ ] **Step 2: Verify it fails**

Run the check against the current emitted C; expected: failure.

- [ ] **Step 3: Fix the injection**

On `_WIN32`, include `<shellapi.h>` and omit the hand prototype. Off-Windows, keep the fallback prototype. Do not change the Zig ABI.

- [ ] **Step 4: Update docs/gate**

Record the invariant in binding docs and add the gate check.

- [ ] **Step 5: Run checks**

Run binding gate, generated-header order check, native/MinGW shell build, and `z98shot` regression.

- [ ] **Step 6: Commit**

```bash
git add sf/src/std_win32_shell.zig docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-design.md docs/superpowers/specs/2026-12-04-z98-owc-abi-investigation.md scripts/stdlib/check_win32_bindings.sh scripts/compiler/check_shellapi_order.sh repro/mi_matrix/win_postm4d_shell_binding_xmod
git commit -m "fix(std): order shellapi declaration for OWC"
```

---

### Task 2F: OWC runtime/compiler fix or approved workaround

**Files:**
- If compiler branch: `sf/src/c89_emit.zig`
- If workaround branch: `sf/src/std_pq_test.zig`
- Create: `repro/mi_matrix/stdlib_owc_literal_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`
- Create: `scripts/compiler/check_c_string_literal_len.sh`
- Workaround branch only: modify `examples/compiler_defects.md`; create `repro/compiler_defects/D39_owc_long_literal/`
- Test: compiler emit gates

**Interfaces:**
- Consumes: Task 2I verdict and operator branch decision
- Produces: no generated literal above 65535 bytes, or documented workaround plus repro; mi_matrix corpus fixture

- [ ] **Step 1: Write the failing corpus fixture**

Create `repro/mi_matrix/stdlib_owc_literal_xmod` with `main.zig` that emits a large string literal, byte-exact `expected.txt`, `expected.rc`, `NOTES.md`, and a generated-C length assertion. The pinned fixture must pass `run_fixtures.sh`'s golden requirements.

- [ ] **Step 2: Verify it fails under the current emitter**

Run the focused fixture or compiler check; expected: oversized literal reported.

- [ ] **Step 3: Apply the approved branch**

Compiler branch: chunk emitted literals in 4096-byte adjacent C89 pieces. Workaround branch: split/lazy-load the oversized stdlib data, append D39 to `examples/compiler_defects.md`, create `repro/compiler_defects/D39_owc_long_literal/`, and document why the compiler change is deferred.

- [ ] **Step 4: Add gates**

Add generated-C literal-length gate and run it over all affected apps. Confirm exact byte equality.

- [ ] **Step 5: Run compiler gates**

Run emit support, Win compat, focused compiler fixtures, and the new corpus repro.

- [ ] **Step 6: Commit**

```bash
# Compiler branch
git add sf/src/c89_emit.zig repro/mi_matrix/stdlib_owc_literal_xmod scripts/stdlib/expected_dirs.txt scripts/compiler/check_c_string_literal_len.sh
git commit -m "fix(std): bound emitted C string literals"
```

For the workaround branch, commit only the files changed:
```bash
git add sf/src/std_pq_test.zig repro/mi_matrix/stdlib_owc_literal_xmod scripts/stdlib/expected_dirs.txt scripts/compiler/check_c_string_literal_len.sh examples/compiler_defects.md repro/compiler_defects/D39_owc_long_literal
git commit -m "fix(std): avoid oversized OWC literals"
```
The compiler branch must not create or commit `examples/compiler_defects.md`/`repro/compiler_defects/D39_owc_long_literal`.

---

### Task 2BI: Universal literal-emission blast radius

**Files:**
- Read: `sf/src/c89_emit.zig`, all emitted C/H under `/tmp/p5post_owc_ui/`
- Read: `scripts/compiler/check_c_string_literal_len.sh`, `repro/mi_matrix/stdlib_owc_literal_xmod/`
- Read: Task 2I report and Task 2F report
- Report: `.superpowers/sdd/2026-12-11-z98-p5-postm4d-owc-ui-repair-plan/task-2BI-report.md`
- No product/stdlib/doc edits, no fix, no commit.

**Interfaces:**
- Consumes: Task 2F compiler branch; Task 2I root cause
- Produces: universal-literal blast radius, feasibility verdict, exact 2BF file/function scope, and stop evidence

- [ ] **Step 1: Inventory every emitted-literal path**

Search `sf/src/c89_emit.zig` for `emitCStringLiteralEx`, `emitCStringLiteral`, `emitCStringBytes`, `emitNameBlob`, and any direct quoted-literal writes. Record each path, its escaping mode, and whether it is currently chunked.

- [ ] **Step 2: Measure the current corpus**

Scan emitted C from all 17 kit apps and the compiler fixtures. Record maximum literal-token length and every path that can still exceed 65535. Specifically analyze `emitNameBlob` with large enum/struct member-name sets and count how close current apps come to the limit.

- [ ] **Step 3: Assess universal chunking feasibility**

For each unchunked path, determine whether adjacent C89 literal concatenation preserves exact bytes, name-blob offset/length arrays, escaping, const context, ABI, and OWC behavior. Record test/gate impact.

- [ ] **Step 4: State blast radius and recommendation**

List exact compiler functions, fixtures, gates, app emission, kit regeneration, and v177 interactions. Give one verdict: universal fix feasible now, feasible with named risks, or not feasible. Recommend whether Task 2BF should be dispatched. Do not implement.

---

### Task STOP2: Mandatory operator review of Task 2BI

**Files:** none
**Interfaces:** Consumes Task 2BI report.

- [ ] **Step 1: Stop here**

Present the Task 2BI report. Do not start Task 2BF or Task 3 until the operator decides whether to dispatch a second fix task.

---

### Task 2BF: Universal emitted-literal chunking

**Files:**
- Modify: `sf/src/c89_emit.zig`
- Modify: `scripts/compiler/check_c_string_literal_len.sh`
- Create: `repro/mi_matrix/stdlib_owc_nameblob_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt` (445 -> 446)
- Test: compiler emit gates, print fixtures, discovery pin

**Interfaces:**
- Consumes: Task 2BI report §4.2
- Produces: every emitted C string literal token is <=4096 emitted bytes, including name blobs and aggregate printer names

- [ ] **Step 1: Write the failing fixture**

Create `stdlib_owc_nameblob_xmod` with an enum/error set whose member names sum above 4096 bytes and a struct field name above 4096 bytes. Assert exact `{}` output and deterministic bytes. Pin the fixture.

- [ ] **Step 2: Verify RED**

Update `check_c_string_literal_len.sh` to enforce every emitted C string literal token <=4096 bytes. Run it on the pre-2BF compiler output; expected: oversized name-blob/field-name token reported.

- [ ] **Step 3: Implement universal chunking**

Add one escape-aware streaming literal writer in `sf/src/c89_emit.zig` with shared `chunk_len`. Route `emitCStringLiteralEx`, `emitNameBlob`, and the three `emitAggPrinterDef` name sites through it. Insert `" "` only when crossing the 4096 emitted-byte boundary. Preserve exact bytes, offsets, escaping, const context, and ABI; do not touch `emitNameOffLen`.

- [ ] **Step 4: Verify GREEN and byte identity**

Run the new fixture, `stdlib_print_enum_errset_xmod`, `stdlib_print_aggregate_xmod`, `stdlib_owc_literal_xmod`, the literal-length gate over affected apps/self-emit, strict-C89, win-compat, OWC-conventions, and the 4-MD5 byte-identical check. Expected: all pass; max token <=4096; current-corpus emission byte-identical.

- [ ] **Step 5: Commit**

```bash
git add sf/src/c89_emit.zig scripts/compiler/check_c_string_literal_len.sh repro/mi_matrix/stdlib_owc_nameblob_xmod scripts/stdlib/expected_dirs.txt
git commit -m "fix(std): chunk all emitted C literals"
```

Do not create D39/repro, do not edit `std_pq_test` or UI files, and do not start Task 3.

---

### Task 3: `std_pq_test` startup hardening

**Files:**
- Modify: `sf/src/std_pq_test.zig`
- Modify: `sf/src/std_rootca.zig` if test data is still pulled into production startup
- Test: `repro/mi_matrix/stdlib_pq_test_registry_xmod/`

**Interfaces:**
- Consumes: Task 2F literal handling
- Produces: invalid/truncated KAT data fails cleanly; production startup does not decode unused large vectors

- [ ] **Step 1: Write failing malformed-vector tests**

Add cases for invalid hex nibble, truncation, and wrong decoded length. Expected: clean error, no trap.

- [ ] **Step 2: Harden `hexNibble` and `hexDecode`**

Validate ranges and return error/length. Do not use subtraction fallback for invalid bytes.

- [ ] **Step 3: Reduce startup exposure**

Lazy-decode or move KAT data so production module init does not decode all test vectors. Preserve KAT accessors.

- [ ] **Step 4: Run focused fixtures and safe gate**

Run the registry, ML-KEM, ML-DSA, SLH-DSA, and rootca fixtures plus safe gates.

- [ ] **Step 5: Commit**

```bash
git add sf/src/std_pq_test.zig sf/src/std_rootca.zig repro/mi_matrix/stdlib_pq_test_registry_xmod
git commit -m "fix(std): harden PQ test vector decoding"
```

Commit only the files actually changed.

---

### Task 4: OWC generated-C verification

**Files:**
- Create: `scripts/compiler/check_owc_generated_c.sh`
- Read: emitted C/H under `/tmp/p5post_owc_ui/`
- Report: `.superpowers/sdd/2026-12-11-z98-p5-postm4d-owc-ui-repair-plan/task-4-report.md`

**Interfaces:**
- Consumes: Task 1F, Task 2F, Task 3
- Produces: generated-C evidence for all affected apps

- [ ] **Step 1: Rebuild the work compiler and emit all 17 apps**

Rebuild from the current `sf/src`; do not reuse the Task 0 binary:
```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5post_owc_ui
```
Emit these 17 app entries with `/tmp/p5post_owc_ui/zig1_5_clean`: `z98time`, `qrtool`, `z98res`, `z98drop`, `z98shot`, `z98view`, `z98wall`, `z98zip`, `z98tls`, `tls_demo`, `z98arch`, `z98sky`, `z98up`, `z98clip`, `z98gem`, `z98irc`, `z98print`.

- [ ] **Step 2: Check literal lengths**

Run the new gate over all emitted C; expected: zero literals >65535 bytes.

- [ ] **Step 3: Check shell header order**

Inspect the shell consumers and assert `<shellapi.h>` precedes any declaration on Windows.

- [ ] **Step 4: Compile generated C locally**

Build with local C89/MinGW flags and record any toolchain limits.

- [ ] **Step 5: Record OWC operator handoff**

State that OWC compile/run remains operator evidence and list exact files to test.

- [ ] **Step 6: Commit**

```bash
git add scripts/compiler/check_owc_generated_c.sh
git commit -m "test(build): gate generated C for OWC"
```

---

### Task 5: GFX geometry and full-surface clear

**Files:**
- Read: `sf/src/std_gfx.zig`, `sf/src/std_gfx_pal.zig`
- Modify: `sf/src/std_gfx.zig`, `sf/src/std_gfx_pal.zig`, `sf/src/std_ui.zig`
- Modify: `sf/docs/std_lib/gfx.md`
- Create: `examples/z98/common/ui_geom.zig`
- Create/Test: `examples/z98/common/tests/ui_geom_test.zig`
- Modify/Test: `examples/z98/common/tests/tier_ui_gfx.sh`

**Interfaces:**
- Consumes: Task 4
- Produces: `Geom { cols, rows, cw, ch, rem_w, rem_h }`; `uiGeomFit`; full-surface clear

- [ ] **Step 1: Amend `gfx.md` from source truth**

Correct focus, clean-frame skip, text glyph range, full-surface clear, sizing and scroll.

- [ ] **Step 2: Write failing geometry tests**

Assert `rem_w < cw`, `rem_h < ch`, 80×25 minimum, and work-area fit.

- [ ] **Step 3: Implement full-surface clear and `uiGeomFit`**

Clear the whole offscreen/back bitmap in `sf/src/std_gfx.zig` with PAL support as needed; derive cells from `gfxCharSize`; clamp to work area.

- [ ] **Step 4: Use identical grid in PAL and `std_ui`**

Fix resize and hit-testing to use the same `cols/rows`; update `sf/src/std_ui.zig` if needed.

- [ ] **Step 5: Run UI geometry and band tests**

Run the native `ui_geom_test` with the fresh compiler, then:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t5 bash examples/z98/common/tests/tier_ui_gfx.sh
```
Also run the `Z98_GFX_SOFTWARE=1` parity case.

- [ ] **Step 6: Commit**

```bash
git add sf/src/std_gfx.zig sf/src/std_gfx_pal.zig sf/src/std_ui.zig sf/docs/std_lib/gfx.md examples/z98/common/ui_geom.zig examples/z98/common/tests/ui_geom_test.zig examples/z98/common/tests/tier_ui_gfx.sh
git commit -m "feat(gfx): fit client geometry and clear full surface"
```

---

### Task 6: UI colour and solarized theme

**Files:**
- Modify: `examples/z98/common/ui_gfx.zig`
- Modify: `examples/z98/common/tests/ui_gfx_test.zig`
- Modify: `sf/src/std_ui.zig` if token validation belongs there
- Create: `examples/z98/common/ui_settings.zig`
- Create/Test: `examples/z98/common/tests/ui_settings_test.zig`
- Modify: `examples/z98/common/tests/tier_common.sh`
- Modify: `sf/docs/std_lib/ui.md`

**Interfaces:**
- Consumes: Task 5
- Produces: semantic token→palette map, solarized default, token range validation

- [ ] **Step 1: Write failing contrast/token tests**

Assert normal text is legible on panel/surface/field/alt; assert unknown token is rejected.

- [ ] **Step 2: Replace unconditional identity mapping**

Replace the unconditional identity mapping with a theme-aware mapping: solarized keeps identity; white remaps so normal text remains legible on panel/surface/field/alt. Token 15 (`bright`) stays reserved and is never used by app chrome.

- [ ] **Step 3: Make solarized default**

Set theme before first draw; keep white optional; force full repaint on switch.

- [ ] **Step 4: Add theme/grid persistence**

Create `examples/z98/common/ui_settings.zig` with:
```zig
pub const Settings = struct { theme: gfx.Theme, cols: u16, rows: u16 };
pub fn load(path: []const u8, out: *Settings) bool;
pub fn save(path: []const u8, s: *const Settings) bool;
```
Use `std_state.readTextState`/`writeTextState`; body format is `theme=solarized|white\ncols=<u16>\nrows=<u16>\n`; cap 512 bytes; defaults are solarized and 100×40.

- [ ] **Step 5: Run token/theme gates**

Add `ui_settings_test` to `examples/z98/common/tests/tier_common.sh`; run:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t6 bash examples/z98/common/tests/tier_common.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t6 bash examples/z98/common/tests/tier_ui_gfx.sh
```
Also run theme independence and the raw-index grep gate.

- [ ] **Step 6: Commit**

```bash
git add examples/z98/common/ui_gfx.zig examples/z98/common/tests/ui_gfx_test.zig examples/z98/common/ui_settings.zig examples/z98/common/tests/ui_settings_test.zig examples/z98/common/tests/tier_common.sh sf/src/std_ui.zig sf/docs/std_lib/ui.md
git commit -m "feat(ui): map semantic tokens to solarized"
```

---

### Task 7: Raw input, wheel, focus and resize contracts

**Files:**
- Modify: `sf/src/std_gfx_pal.zig`
- Modify: `sf/src/std_ui.zig`
- Create/Test: `examples/z98/common/tests/ui_event_test.zig`
- Modify/Test: `examples/z98/common/tests/tier_ui_gfx.sh`
- Modify: `examples/z98/z9edit/ui.zig`, `examples/z98/z9edit/main.zig`, `examples/z98/z9edit/tests/tier_edit_gui.sh`

**Interfaces:**
- Consumes: Task 6
- Produces: `.key` for modified keys, `.char` for unmodified printable, cursor wheel coords, focus preservation, z9edit Ctrl commands via key code

- [ ] **Step 1: Write failing raw-event tests**

Map `WM_KEYDOWN` with Ctrl/Alt, `WM_MOUSEWHEEL` at a pane, focus loss/regain, and resize.

- [ ] **Step 2: Fix modifier mapping**

In PAL, set `ch = 0` for Ctrl/Alt modified printable keys; add Alt from `GetKeyState(VK_MENU)` and handle `WM_SYSKEYDOWN`; unmodified printable keys remain `.char`. Update `z9edit/ui.zig` so Ctrl commands derive from `ev.code` when `ev.ch == 0`, preserving injected `ch` compatibility. Add a Windows/Wine `--ctrl-test` that drives Ctrl+S/Q/Z/C/X/V/A through `uiStep`.

- [ ] **Step 3: Fix wheel coordinates**

Set pane/cell coordinates from cursor position.

- [ ] **Step 4: Fix focus regain and resize**

Preserve focus on focus-in target 0; use actual grid consistently.

- [ ] **Step 5: Run Wine/Xvfb raw replay**

Add `ui_event_test` to `examples/z98/common/tests/tier_ui_gfx.sh`; run:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t7 bash examples/z98/common/tests/tier_ui_gfx.sh
```
Assert shortcuts, no text leakage, correct scroll target, focus token/caret, and no clipped panes. Run the z9edit Ctrl regression under Wine/Xvfb:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t7_z9edit bash examples/z98/z9edit/tests/tier_edit_gui.sh
```
Expected: `--ctrl-test` passes and all existing z9edit GUI checks remain green.

- [ ] **Step 6: Commit**

```bash
git add sf/src/std_gfx_pal.zig sf/src/std_ui.zig examples/z98/common/tests/ui_event_test.zig examples/z98/common/tests/tier_ui_gfx.sh examples/z98/z9edit/ui.zig examples/z98/z9edit/main.zig examples/z98/z9edit/tests/tier_edit_gui.sh
git commit -m "fix(ui): map raw input and focus events"
```

---

### Task 8: `std_ui` frames, lists, scrollbars and modal

**Files:**
- Modify: `sf/src/std_ui.zig`
- Modify: `repro/mi_matrix/stdlib_ui_xmod/` fixture/goldens
- Modify: `sf/docs/std_lib/ui.md`

**Interfaces:**
- Consumes: Task 7
- Produces: `UiBackend.rect` usage, proportional scrollbars, list follow, horizontal caret, splitter, clipboard, modal dim

- [ ] **Step 1: Write failing UI tests**

Cover frames, scrollbar thumb/content link, selected-row follow, caret horizontal scroll, splitter drag, modal Enter/Esc/dim, clipboard.

- [ ] **Step 2: Implement frames and gutters**

Use `UiBackend.rect` for one-pixel frames and one-cell gutters.

- [ ] **Step 3: Implement scrolling and caret**

Make `scroll_y/top_index` authoritative; keep caret visible; proportional thumb.

- [ ] **Step 4: Implement splitter and modal contracts**

Drag capture, focus trap, trust-decision data, background dim.

- [ ] **Step 5: Run token golden and event replay**

Run focused `stdlib_ui_xmod`, token dump, and raw event replay.

- [ ] **Step 6: Commit**

```bash
git add sf/src/std_ui.zig repro/mi_matrix/stdlib_ui_xmod sf/docs/std_lib/ui.md
git commit -m "feat(ui): add frames, scrollbars and modal contracts"
```

---

### Task 9: App-common UI integration

**Files:**
- Modify: `examples/z98/common/ui_gfx.zig`
- Create: `examples/z98/common/ui_replay.zig`
- Modify: `examples/z98/common/tests/tier_common.sh`
- Modify: `examples/z98/z98gem/main.zig`, `z98irc/main.zig`, `z98print/main.zig` only for shared wiring

**Interfaces:**
- Consumes: Tasks 5-8
- Produces: shared real-event replay parser, geometry/theme adapter wiring, affected-app inventory

- [ ] **Step 0: Inventory all 17 kit apps**

Inventory the 17 kit apps and record each as repaired or unaffected with evidence. Record `Undersanded` separately (Task 14) and `z9edit` separately (Task 7 shared-PAL regression); neither is one of the 17 kit apps. `z98gem`, `z98irc`, `z98print`, `Undersanded`, and `z9edit` are the known affected set. If any kit app imports `std_ui`, `common/ui_gfx`, or `common/ui_geom` and needs repair, STOP and present a plan amendment; do not add an unplanned app repair.

- [ ] **Step 1: Write failing common integration tests**

Assert real event records map correctly and theme/geometry are wired.

- [ ] **Step 2: Add shared `ui_replay`**

Move common event parsing/mapping; keep app dispatch local.

- [ ] **Step 3: Wire adapter and theme/geometry**

Use `ui_geom`, solarized default, `rect`, token validation, and `ui_settings` load/save with `ui_settings.ini` in each app's writable working directory. Persist theme and grid after a successful theme/resize change only.

- [ ] **Step 4: Remove duplicated replay parsers**

Delete per-app copies only where behaviour is identical.

- [ ] **Step 5: Run common and UI tiers**

Run:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t9_common bash examples/z98/common/tests/tier_common.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t9_gfx bash examples/z98/common/tests/tier_ui_gfx.sh
```

- [ ] **Step 6: Commit**

```bash
git add examples/z98/common examples/z98/z98gem/main.zig examples/z98/z98irc/main.zig examples/z98/z98print/main.zig
git commit -m "feat(ui): share replay and theme adapters"
```

---

### Task 10: Part A gate and seed v177

**Files:**
- Modify: `scripts/stdlib/check_win32_bindings.sh` if counts change
- Read/verify: `scripts/stdlib/expected_dirs.txt` (Task 2F owns the new pin)
- Modify: seed docs and release artifacts
- Test: full stdlib, safe gates, crosscheck, emit, generated-C OWC gate

**Interfaces:**
- Consumes: Tasks 1F-9
- Produces: seed v177; 446 fixture dirs (Task 2F adds `stdlib_owc_literal_xmod`; Task 2BF adds `stdlib_owc_nameblob_xmod`)

- [ ] **Step 1: Verify planned counts**

Run:
```bash
find sf/src -maxdepth 1 -name 'std*.zig' | wc -l
find sf/src -maxdepth 1 -name 'std_*.zig' | wc -l
grep -c '@import("std_' sf/src/std.zig
grep -v '^#' scripts/stdlib/expected_dirs.txt | wc -l
```

Expected outputs in order: 112 std files, 111 `std_*.zig`, 17 re-exports, 446 pinned dirs. By-path is `111 - 17 = 94`; verify it separately. Task 2F owns the `stdlib_owc_literal_xmod` pin; Task 2BF owns the `stdlib_owc_nameblob_xmod` pin.

- [ ] **Step 2: Rebuild and run the full gate**

Rebuild from the current `sf/src`, then run the fixture gate, crosscheck, emit, binding, and safe gates. No `STDLIB GATE OK` until all pass.


- [ ] **Step 3: Run generated-C OWC checks**

Run Task 4/2F gates over all affected apps.

- [ ] **Step 4: Freeze seed v177**

Archive the compiler, generate Win9x zip and manifest, verify fixed point and lib byte-identity.

- [ ] **Step 5: Update docs**

Update README, STD_README, QUICK_REF, CHANGELOG, tech doc, and seed scripts.

- [ ] **Step 6: Commit**

Before staging `STD_README.MD`, obtain the operator checkpoint for its pre-existing dirty hunks; stage only task-authored seed edits.
```bash
git add scripts/stdlib/check_win32_bindings.sh README.md STD_README.MD docs/sf/QUICK_REF.md release/seed scripts/seed sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "chore(p5post): freeze stdlib and rotate seed v177"
```

Commit only the files actually changed.

---

### Task 11: `z98gem` UI/X

**Files:**
- Modify: `examples/z98/z98gem/main.zig`, `known.zig`, `README.md`, `WIN98.md`
- Modify: `examples/z98/z98gem/tests/`

**Interfaces:**
- Consumes: v177, Tasks 5-9
- Produces: usable Gemini UI

- [ ] **Step 1: Add failing event/screen tests**

Cover linked click/double-click, keyboard follow, long lines, bookmark/save feedback, title, TOFU modal fields.

- [ ] **Step 2: Implement link and selection behaviour**

Open links on click/double-click; keep selected rows visible.

- [ ] **Step 3: Implement long-line handling**

Wrap or provide horizontal scroll; never silently clip.

- [ ] **Step 4: Implement bookmark/save UI and TOFU modal**

Show host, fingerprint, first-seen, not-after; mismatch hard-blocks.

- [ ] **Step 5: Run gem tier and Wine checks**

Run:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t11 bash examples/z98/z98gem/tests/tier_gem.sh
```
Use real event replay, not synthetic-only input.

- [ ] **Step 6: Commit**

```bash
git add examples/z98/z98gem
git commit -m "example(p5post): finish Gemini UI"
```

---

### Task 12: `z98irc` UI/X

**Files:**
- Modify: `examples/z98/z98irc/main.zig`, `client.zig`, `README.md`, `WIN98.md`
- Modify: `examples/z98/z98irc/tests/`

**Interfaces:**
- Consumes: v177, Tasks 5-9
- Produces: usable IRC UI

- [ ] **Step 1: Add failing scroll/focus/tab tests**

Cover wheel, PageUp/End, auto-follow, scrollbar, tabs, splitter, Tab/Shift+Tab.

- [ ] **Step 2: Implement scrollback**

Preserve `top_index`; auto-follow only at bottom; clamp.

- [ ] **Step 3: Implement tabs/splitter/focus**

Make tabs selectable; splitter drag; completion only on unmodified Tab.

- [ ] **Step 4: Implement reconnect/send/fold**

Async backoff status, send-failure feedback, UTF-8 folding, long-line handling.

- [ ] **Step 5: Run IRC tier and Wine checks**

Run:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t12 bash examples/z98/z98irc/tests/tier_irc.sh
```
Use real event replay, not synthetic-only input.

- [ ] **Step 6: Commit**

```bash
git add examples/z98/z98irc
git commit -m "example(p5post): finish IRC UI"
```

---

### Task 13: `z98print` UI/X

**Files:**
- Modify: `examples/z98/z98print/main.zig`, `ipp_client.zig`, `README.md`, `WIN98.md`
- Modify: `examples/z98/z98print/tests/`

**Interfaces:**
- Consumes: v177, Tasks 5-9
- Produces: usable print picker and job flow

- [ ] **Step 1: Add failing picker/TOFU/progress tests**

Cover URL entry, printer selection, options, first/expired/mismatch TOFU, progress, Cancel-Job.

- [ ] **Step 2: Implement picker**

Add URL field, printer list callback, selected state, option controls.

- [ ] **Step 3: Implement TOFU modals**

Persist only on Accept; mismatch hard-blocks.

- [ ] **Step 4: Implement async print/progress/cancel**

Timer-driven state machine; progress bar; real Cancel-Job.

- [ ] **Step 5: Fix layout/errors**

Correct declaration order, labels, and status/error messages.

- [ ] **Step 6: Run print tier and Wine checks**

Run:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t13 bash examples/z98/z98print/tests/tier_print.sh
```
Use picker and TOFU replay, not synthetic-only input.

- [ ] **Step 7: Commit**

```bash
git add examples/z98/z98print
git commit -m "example(p5post): finish print picker and job UI"
```

---

### Task 14: Undersanded geometry adoption

**Files:**
- Modify: `examples/z98/undersanded/`
- Test: `examples/z98/undersanded/tests/`

**Interfaces:**
- Consumes: `ui_geom`, `gfxClear` fix
- Produces: letterbox geometry, full-surface clear

- [ ] **Step 1: Add failing band/letterbox test**

Assert fixed logical grid, centred margins, no unpainted remainder.

- [ ] **Step 2: Adopt `ui_geom`**

Use letterbox strategy; paint margins. Undersanded keeps its existing `options.cfg` persistence and fixed logical grid; do not introduce `ui_settings.ini` there.

- [ ] **Step 3: Run Undersanded tests**

There is no aggregate Undersanded tier. Run the two relevant tiers with the fresh v177 work compiler:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/undersanded_m1 bash examples/z98/undersanded/tests/tier_m1_std.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/undersanded_m4 bash examples/z98/undersanded/tests/tier_m4_loop.sh
```
Compare token/gfx grid and record pass/skip evidence.

- [ ] **Step 4: Commit**

```bash
git add examples/z98/undersanded
git commit -m "example(p5post): fit Undersanded geometry"
```

---

### Task 15: Real UI tier expansion

**Files:**
- Modify: `examples/z98/common/tests/tier_ui_gfx.sh`
- Modify: `examples/z98/z98gem/tests/tier_gem.sh`
- Modify: `examples/z98/z98irc/tests/tier_irc.sh`
- Modify: `examples/z98/z98print/tests/tier_print.sh`
- Modify: `examples/z98/undersanded/tests/`
- Modify: `examples/z98/z9edit/tests/tier_edit_gui.sh`
- Create: fixtures for real event replay and TOFU/picker flows

**Interfaces:**
- Consumes: Tasks 11-14
- Produces: live PAL evidence, not synthetic-only tests

- [ ] **Step 1: Add raw event replay**

Exercise `WM_KEYDOWN`, `WM_MOUSEWHEEL`, focus, resize, splitter, scrollbar, clipboard.

- [ ] **Step 2: Add resolution matrix**

Run 640×480, 800×600, 1024×768; assert fit/clamp/no clipped controls.

- [ ] **Step 3: Add app-specific flows**

Gemini link/TOFU/title; IRC scroll/tabs/reconnect/send failure; print picker/TOFU/progress/cancel.

- [ ] **Step 4: Add token/contrast assertions**

Assert solarized legibility and theme independence.

- [ ] **Step 5: Run all tiers**

Run every tier with `ZIG=/tmp/p5post_owc_ui/zig1_5_clean` and a task-specific `OUT`:
```bash
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_common bash examples/z98/common/tests/tier_common.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_gfx bash examples/z98/common/tests/tier_ui_gfx.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_gem bash examples/z98/z98gem/tests/tier_gem.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_irc bash examples/z98/z98irc/tests/tier_irc.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_print bash examples/z98/z98print/tests/tier_print.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_und_m1 bash examples/z98/undersanded/tests/tier_m1_std.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_und_m4 bash examples/z98/undersanded/tests/tier_m4_loop.sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean OUT=/tmp/p5post_owc_ui/t15_z9edit bash examples/z98/z9edit/tests/tier_edit_gui.sh
```
No synthetic-only pass.

- [ ] **Step 6: Commit**

```bash
git add examples/z98/common/tests examples/z98/z98gem/tests examples/z98/z98irc/tests examples/z98/z98print/tests examples/z98/undersanded/tests examples/z98/z9edit/tests
git commit -m "test(p5post): replay real UI events"
```

---

### Task 16: Kit, docs, final review and operator stop

**Files:**
- Modify: `scripts/win32_cross/prepare_p5_all_kit.sh`
- Modify: `lin_bin/README.md`, `lin_bin/cookbook.md`
- Regenerate: `lin_bin/p5_all_kit/` (git-ignored; do not commit)
- Create: `docs/superpowers/specs/2026-12-11-z98-p5-postm4d-owc-ui-repair-final-review.md`

**Interfaces:**
- Consumes: v177 and all app changes
- Produces: regenerated kit, generated-C OWC gates, docs, final review

- [ ] **Step 1: Regenerate kit**

Run the all-milestones generator with the v177 compiler. Verify 17 apps and 17 prebuilt MinGW EXEs from `manifest.txt`. Count 102 app-specific wrappers: 96 M4-style `<app>_<toolchain>_<crt>.bat|sh` plus 6 z98time M2-style `<app>_<toolchain>_console_<crt>.bat|sh`. Verify the generated source tree is source-only. OWC `00.txt`/`.err` logs are evidence, not shippable artifacts; do not commit them. The regenerated kit remains git-ignored.

- [ ] **Step 2: Run generated-C OWC gate**

Run the literal-length and shell-header checks over all kit source apps.

- [ ] **Step 3: Run import and tier gates**

Run all app tiers, import gates, matrix, corpus, and credential hygiene.

- [ ] **Step 4: Update docs**

Update kit README/cookbook, seed docs, OWC limitations, and exact operator commands.

- [ ] **Step 5: Final review**

Dispatch independent whole-branch review. Fix Critical/Important findings only. Record deferred minors.

- [ ] **Step 6: Commit**

Before staging `scripts/win32_cross/prepare_p5_all_kit.sh`, obtain the operator checkpoint for its pre-existing dirty hunks; stage only task-authored changes.
```bash
git add scripts/win32_cross/prepare_p5_all_kit.sh lin_bin/README.md lin_bin/cookbook.md docs/superpowers/specs/2026-12-11-z98-p5-postm4d-owc-ui-repair-final-review.md
git commit -m "chore(p5post): add repaired OWC and UI kit"
```

- [ ] **Step 7: Stop for operator**

Present generated-C evidence, app tier evidence, kit location, and exact OWC/hardware/functional tests for the operator. Do not push.

---

## Execution handoff

Recommended: subagent-driven execution. Commit this plan and spec before Task 0. Tasks 1I/2I are investigation-only and must be reviewed before the first mandatory operator stop. Tasks 1F/2F are fixes. Task 2BI is investigation-only and must be reviewed before the second mandatory stop. Tasks 2BF and 3-16 proceed only after the operator settles the 2BI stop. Tasks 1F-16 are independent enough for per-task implementer/reviewer pairs, with the whole-branch final review in Task 16.
