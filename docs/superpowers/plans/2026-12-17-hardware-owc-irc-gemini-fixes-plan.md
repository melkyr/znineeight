# OWC/C89 + IRC/Gemini/Print Hardware Fix Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: investigation/fix tasks and seed v181/kit handoff landed; real OWC/Win98 hardware retest remains operator-side/unclaimed and is accepted as pending under this ruling.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the C89 emission defect that blocks OWC builds, add strict C89 verification, fix IRC outgoing-message visibility and help/command discoverability, fix Gemini TOFU accept/post-accept feedback, and add F1 help to IRC, Gemini, and z98print. Rotate seed **v181** and regenerate the P5 source/prebuilt kit for real OWC/Win98 retest.

**Architecture:** Preflight/evidence snapshot (Pre0), then **investigation tasks** for every bug in the C89/OWC family (repro + root cause + blast radius + cause grouping), then an I3 unified cross-review/amendment analysis, then an operator **I→F decision gate** choosing one or several compiler fix tasks, then full compiler verification/seed v181 freeze, then app UX fixes, then kit/docs/verification. This plan takes precedence over the paused P5M5 XML/stdlib plan; P5M5's future seed target becomes **v182** after this plan lands.

**Tech Stack:** Z98 compiler (`sf/src/c89_emit.zig`, `lower.zig`), existing strict C89/OWC compiler gates, OWC 1.9, app tiers (`tier_irc.sh`, `tier_gem.sh`, `tier_print.sh`), `std_ui`/`common/ui_replay`, `scripts/win32_cross/prepare_p5_all_kit.sh`, seed archive scripts.

**Spec/inputs:** Hardware logs under `lin_bin/p5_all_kit/src/*/00.txt`, `examples/z98/z98irc/*`, `examples/z98/z98gem/*`, `examples/z98/z98print/*`, `examples/P5M5UI.txt` cross-app F1 conventions, repo AGENTS fastedit/verification rules.

## Global Constraints

- Operator is sole authority; only this plan's actions are authorized; no adjacent fixes, no silent option choices, no scope creep. HARD STOP-present on contradictions, unexpected failures, or newly discovered defects outside the plan.
- Use `fastedit` after immediate `read` for source edits (`docs/sf/AGENTS.md` §X.7); bottom-to-top for multiple edits. Stage only task files; never stage preserve-only dirty work.
- Preserve existing dirty baseline unless operator resolution is recorded: `lin_bin/README.md`, `lin_bin/cookbook.md`, untracked P5M5 plan/spec and earlier untracked plans. Current baseline HEAD `d717218d` (parent `99a24f5b`); verify Pre0.
- P5M5 XML/stdlib work is paused; this plan goes first. Seed for this plan: **v181**. P5M5 future seed target: **v182** after v181 freezes.
- C89 emitter output must be valid ISO C89 for OWC 1.9, not merely GCC-accepted. GCC/MinGW `-std=c89 -Wall` accepts mixed declarations as an extension. Existing `scripts/compiler/gate_strict_c89.sh` (`gcc -std=c89 -pedantic -Werror=declaration-after-statement -fsyntax-only`) is the canonical strict gate; **reuse/extend it**, do not create a divergent parallel gate. `-pedantic-errors` is not globally usable because `zig_compat.h` uses `long long`; Pre0 confirms exact flags.
- Strict generated-C checks must cover **`-osw -ffast`** output matching the kit (and `-fsafe` where applicable); `check_owc_generated_c.sh` currently dumps `-osw --dump-c89` without `-ffast`, so it can miss the failing path.
- No compiler behavior changes beyond defects confirmed by the I tasks and explicitly authorized by the operator at the I→F gate. No TLS/protocol/unrelated example/gate-pin/P5M5 stdlib changes in this plan.
- Every bug in the described family must first get a minimal repro, root-cause trace, and blast-radius analysis in I tasks. After I reports, the operator decides whether shared causes are fixed in one F task or distinct causes are split into multiple F tasks; unsigned/unruled bugs are not fixed.
- Verification includes fast/safe where applicable, app tier replay/goldens, existing compiler gates, full stdlib/corpus/frozen comparison where compiler/source changes occur, seed closure, kit manifest/import/check_logs, `git diff --check`; unexpected movers/pins/shapes = STOP-present, operator approval required for any expected pin/golden movement. Durable `repro/mi_matrix/c89_*_xmod/` fixtures promoted from I repros are intentional corpus additions; `scripts/corpus/frozen_1124.txt` and all existing 1124 frozen entries must remain unchanged; F tasks/F5 compare new corpus counts with additions accounted separately.
- `z98print`/`z98wall` currently lack `00.txt` OWC logs; do not claim they passed until all 17 apps have logs or explicit operator status. `.build/logs/*.log` are MinGW/no-CRT evidence only, not OWC evidence.

## Current Findings

- 15 `src/<app>/00.txt` OWC no-crt logs: 8 failed with 20 `Error! E*` each — `z98arch`, `z98gem`, `z98irc`, `z98res`, `z98sky`, `z98time`, `z98tls`, `z98up`; 7 built `prog.exe` — `qrtool`, `tls_demo`, `z98clip`, `z98drop`, `z98shot`, `z98view`, `z98zip`. No `00.txt` for `z98print`/`z98wall`.
- Failure: `std_sntp_<hash>.c:1321` has `unsigned int _k = 0;` inside `while (_i < ...)` after statements. C89 forbids declaration after statement; OWC 1.9 reports `E1077 Missing '}'` plus cascading errors. Source shape: `sf/src/std_sntp.zig` `queryBest` `var samples: [MAX_QUERY_SERVERS]SntpSample = undefined;` where `SntpSample` has `server: [64]u8`. Emitter locus: `sf/src/c89_emit.zig:9040-9138`, `.undefined_const` aggregate array-of-struct field-array zeroing (`arrLoopDeclSignedK`).
- Why GCC/MinGW passed: `cross_nocrt.sh` uses `-std=c89 -Wall` without strict declaration-order erroring; GCC treats mixed declarations as an extension. OWC is strict. Existing `scripts/compiler/gate_strict_c89.sh` exists but was not part of kit generation/verification and `check_owc_generated_c.sh` did not compile `-ffast` output.
- IRC: `examples/z98/z98irc/ui.zig:594-666` sends `PRIVMSG`/`ACTION` via `irc.send` but never appends own message to ring; servers do not echo without `echo-message`. `HINT_TEXT` line 34 lacks Enter/help commands; no F1 help; no `/list`/321/322/323.
- Gemini: modal Enter wiring exists (`ui.zig:276-304,543-548`; replay accept event), but `transport.zig:421` `statusSync` omits `g_error`, synchronous `fetch` blocks repaint, no pre-fetch/error feedback, no F1 help; existing tier checks pin persistence but not post-accept body render.
- z98print: no F1 key-map overlay; static hint at `app.zig:1622`.

---

## Task Pre0: Preflight, evidence snapshot, OWC/C89 audit, and baseline lock

**Files:**
- Create: `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/I0-report.md` and snapshot directory `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/owc-logs-baseline/` (report/evidence copies only; no product edits)
- Read/audit: `lin_bin/p5_all_kit/src/*/00.txt`, `lin_bin/p5_all_kit/.build/logs/*`, `sf/src/c89_emit.zig`, `lower.zig`, `c89_plan.zig`, `emit_support.zig`, generated C under `lin_bin/p5_all_kit/src/*`, existing IRC/Gemini/z98print UI/tests, `scripts/compiler/gate_strict_c89.sh`, `scripts/compiler/check_owc_generated_c.sh`, `scripts/compiler/gate_owc_conventions.sh`, `scripts/win32_cross/*`, `examples/build_target.sh`.

**Interfaces:**
- Consumes: dirty baseline state, OWC/MinGW log inventory, current seed v180, paused P5M5 plan.
- Produces: I0 report with exact log snapshot location/hashes, confirmed emitter/C89 audit, existing-gate inventory and exact flags, per-file dirty/untracked doc disposition, app log inventory, operator decisions/STOP list.

- [ ] **Step 1:** Record HEAD/branch/status; snapshot existing OWC evidence (`src/*/00.txt`, `src/*/*.err`, `.build/logs`, manifest/hashes) into `owc-logs-baseline/` because `prepare_p5_all_kit.sh` runs `rm -rf "$KIT"`. Do not edit/revert baseline files.
- [ ] **Step 2:** Verify 8-failed/7-built/no-log `z98print`+`z98wall` inventory; classify all 17 `.build/logs/*.log` as MinGW-only passing evidence (not OWC). Audit generated C and reproduce `std_sntp` declaration-order failure with `scripts/compiler/gate_strict_c89.sh` and a targeted `-osw -ffast` dump/compile. Confirm exact gate flags; note `-pedantic-errors` fails baseline on `long long`, so use existing `-pedantic -Werror=declaration-after-statement` (or Pre0-proven superset) and report it.
- [ ] **Step 3:** Initial inventory of `c89_emit.zig`/`c89_plan.zig`/`emit_support.zig` and generated C for suspected declaration-order/aggregate-zero-init hazards: `.undefined_const` struct-with-array-field (known), nested struct/array fields, slice/optional/tagged-union/union/tuple/error_union fields/elements, multidim/zero-length arrays, arrays of structs, loop/block zeroing, and any emitted-C declarations. This is only the candidate list feeding I1/I2; full per-bug repro, root cause, and blast radius belongs in the I tasks.
- [ ] **Step 4:** Inventory `scripts/compiler/gate_strict_c89.sh`, `scripts/compiler/check_owc_generated_c.sh`, `scripts/compiler/gate_owc_conventions.sh`, and existing compiler/stdlib gates. `gate_strict_c89.sh` currently emits `-osw` default `-fsafe` and uses host gcc without `-I <dumpdir>`, which cannot strict-compile Windows-prelude app dumps; Pre0 must validate and pin the exact cross-compiler/include invocation (expected `i686-w64-mingw32-gcc -std=c89 -pedantic -Werror=declaration-after-statement -fsyntax-only -I <dumpdir>` plus the same Win32 defines/includes as `cross_nocrt.sh`) on `-osw -ffast` and `-osw -fsafe` app dumps, and prove it rejects current bad `std_sntp` C. F1/F5 must extend/reuse `gate_strict_c89.sh` (no parallel divergent gate) for this `-ffast`/`-fsafe` sweep. Record whether `check_owc_generated_c.sh` must be updated to dump/check `-osw -ffast` (and retain `-fsafe`); Pre0 must make that explicit, not "as needed". Record all future `v181`→`v182` P5M5 doc occurrences (`grep -n 'v181'` on P5M5 plan/spec).
- [ ] **Step 5:** Record per-file operator disposition for all baseline dirty/untracked docs: modified `lin_bin/README.md`, `lin_bin/cookbook.md`; untracked `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md`, `2026-12-16-compiler-defects-f-plan.md`, `2026-12-17-p5m5-wireup-plan.md`, `docs/superpowers/specs/2026-12-17-p5m5-wireup-design.md`, and this plan. State whether P5M5 plan/spec edits are staged/committed or left untracked; never stage earlier unrelated untracked plans. Record version/precedence: this plan takes seed **v181**; P5M5 remains paused targeting **v182**. If lin_bin docs or P5M5 disposition is unresolved, STOP before F5 edits/staging.
- [ ] **Step 6:** Write I0 report. STOP-present if baseline/gate/evidence contradictions appear or if the initial candidate inventory cannot be handed to I1/I2.

---

## Phase I — Family Investigation (no fixes)

**Purpose:** For every bug in the described C89/OWC family, create a minimal repro, identify root cause, map blast radius, and determine whether causes are shared or distinct. These tasks do not edit compiler/source/docs/seed/kit or commit; only workspace reports/repro artifacts under `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/`. No F task starts until the I→F decision gate is ruled.

## Task I1: Declaration-order (C89 mixed declaration) family investigation

**Files:**
- Create: `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/I1-report.md`
- Create repro artifacts: `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/repros/I1/<case>/` (minimal `main.zig`, emitted C excerpt/path, exact commands/outputs)
- Read: Pre0 report/snapshot, `sf/src/c89_emit.zig`, `lower.zig`, `c89_plan.zig`, generated `-osw -ffast`/`-osw -fsafe` C, strict gate script.

**Interfaces:**
- Consumes: Pre0 evidence and candidate inventory; current seed/compiler.
- Produces: per-bug repro + root-cause trace + blast-radius table + shared/distinct-cause grouping + proposed F-task split for all declaration-order bugs (including known `std_sntp` `_k` placement and every other declaration-order candidate from Pre0/current dumps/emitter).

- [ ] **Step 1:** Enumerate every declaration-order bug candidate from Pre0/current 17 app dumps/emitter. For each, create a minimal repro in `repros/I1/<case>/` (minimum `queryBest`-style struct-with-array-field `_k`; slice/optional fields before array; multiple array fields/redefinition; zero-length array field; any other declaration-after-statement site). Dump with `-osw -ffast` and `-osw -fsafe`, compile strictly with the Pre0-pinned invocation, and record RED/GREEN/control outputs.
- [ ] **Step 2:** Trace every repro to its exact lower/LIR/emitter path and line(s). Determine whether all share one root cause (e.g., declaration placement in nested `.undefined_const` aggregate loops) or whether any have distinct causes; record source file:line, emitted-C excerpt, and causal chain.
- [ ] **Step 3:** Map blast radius per bug/cause: affected shapes (fields/elements/arrays/nesting/modes), all 17 app generated C (`-ffast`/`-fsafe`), kit source, corpus/frozen/examples impact, and gate coverage gaps. Flag any latent/unexercised shape.
- [ ] **Step 4:** Write `I1-report.md` with a row per bug: repro path, command, expected vs actual, root cause, blast radius, shared-cause group, and proposed F-task split. STOP-present if any bug has unknown cause, contradictory repro, or ambiguous blast radius. No source edits/fixes/commits.

## Task I2: Aggregate zero-init / invalid-C family investigation

**Files:**
- Create: `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/I2-report.md`
- Create repro artifacts: `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/repros/I2/<case>/` (minimal `main.zig`, emitted C, commands/outputs)
- Read: Pre0 report/snapshot, `sf/src/c89_emit.zig`, `lower.zig`, generated fast/safe C, previous `repro/mi_matrix/EXPECTED_FAIL.md` residual records.

**Interfaces:**
- Consumes: Pre0 evidence + I1 cause/grouping (do not duplicate overlapping repros; cross-reference).
- Produces: per-bug repro + root-cause trace + blast-radius table + shared/distinct-cause grouping + proposed F-task split for every aggregate zero-init bug (confirmed and latent shapes).

- [ ] **Step 1:** Enumerate every aggregate zero-init bug shape in the family: nested struct field `field = 0`; nested array field / array-of-slices-or-optionals field `field[_k] = 0`; union/tuple/error_union/tagged_union struct fields and array elements falling into scalar `= 0`; zero-length/multidim/nested combinations; plus semantic payload zeroing gaps noted in Pre0. For each, create minimal repro in `repros/I2/<case>/`; dump `-osw -ffast` and `-osw -fsafe`; strict-compile and record actual output vs expected.
- [ ] **Step 2:** Trace each repro to exact lower/LIR/emitter branch and source line. Determine shared cause (same `.undefined_const` struct-field/aggregate arm) vs distinct causes; record causal chain and any previously documented `EXPECTED_FAIL.md` residual mapping.
- [ ] **Step 3:** Map blast radius per bug/cause: shapes/paths, all 17 app generated C in fast/safe, kit source, corpus/frozen/examples, gate coverage, and any latent unexercised shape. State which are compile-invalid vs semantic-only gaps.
- [ ] **Step 4:** Write `I2-report.md` with per-bug rows (repro, command, expected/actual, root cause, blast radius, cause group, proposed F-task split) and STOP-present on unknown cause/ambiguous scope. No source edits/fixes/commits.

## Task I3: Unified I1/I2 cross-review and amendment analysis

**Files:**
- Create: `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/I3-report.md`
- Create optional verification artifacts: `.superpowers/sdd/2026-12-17-hardware-owc-irc-gemini-fixes/repros/I3/<case>/` (only if needed to resolve a contradiction; no new fixes)
- Read: Pre0/I0 report, I1/I2 reports and repro artifacts, `sf/src/c89_emit.zig`, `lower.zig`, `repro/mi_matrix/EXPECTED_FAIL.md`, current plan and baseline dirty/untracked state.

**Interfaces:**
- Consumes: Pre0 evidence + I1/I2 reports/repros + current plan; I2 STOP-present cross-task discrepancy and G2 scope questions.
- Produces: unified cross-review of I1/I2 (independent verification of both reports against primary artifacts/source), reconciled defect/cause/blast-radius matrix, resolution of contradictions/overlaps, amendment options for I1 report correction and F-task split/sequencing, and explicit operator decision list. No source edits/fixes/commits.

- [ ] **Step 1:** Re-read and independently review I1 and I2 reports against their primary artifacts/source; verify key claims: 17-app fast/safe sweeps, repro coverage/outcomes, cause loci (`c89_emit.zig` `.undefined_const` arm/helper lines), `EXPECTED_FAIL.md` mapping, gate gaps, and corpus/frozen/examples impact including the cross-task `repro/mi_matrix/stdlib_sntp_parse_xmod` discrepancy.
- [ ] **Step 2:** Unify the defect/cause inventory and resolve or clearly flag all contradictions/overlaps: G1 declaration-order vs G2-a/b/c compile-invalid aggregate zero-init and G2-d semantic tagged-union payload gap; nested-array overlapping G1+G2-c shape; shared `_k`/field-loop locus; duplicate/missing repros; identify any unresolved unknown or missing artifact.
- [ ] **Step 3:** Analyze amendment/decision options for operator: (a) how to correct I1 blast-radius/report (addendum vs edit, exact scope); (b) F-task split vs unified aggregate-zeroing rewrite, sequencing and overlap between G1/G2; (c) expected generated-C/frozen/examples movements and gate/fixture requirements for each option; (d) proposed exact plan/ledger amendment text for operator review (do not apply edits).
- [ ] **Step 4:** Write `I3-report.md` with review verdicts, unified matrix, contradiction resolutions, ranked options/recommendations, risks, and STOP-present operator decision checklist. No source edits/fixes/commits; return to operator before any plan amendment or F dispatch.

## I→F Decision Gate

- Controller and operator review I1/I2/I3 reports (and any further I split if the reports reveal additional independent cause groups). No F dispatch occurs before this ruling.
- Operator decides **one or several F tasks** covering the confirmed cause groups (for example shared-cause bugs in one F1, independent causes split into F1a/F1b/F1c). Each authorized F task must name its exact bug list/repros, source loci, durable fixture/gate scope, and verification requirements.
- If causes are shared, the operator may authorize one F task; if causes differ, separate F tasks are required unless operator explicitly rules otherwise. Unauthorized/uncertain bugs remain unresolved/STOP-present. Record the gate ruling in the ledger before dispatch.

### I3 cross-review record and operator I→F gate ruling (2026-12-17)

- I3 report (`I3-report.md`) independently verified I1/I2 causes, repro outcomes, 17-app fast/safe sweeps, kit split, `EXPECTED_FAIL.md` mapping, and gate gaps. I1 blast-radius addendum approved and appended to `I1-report.md`: G1 non-app corpus movers = **5** (frozen: `examples/z98/mud_server`, `repro/mi_matrix/stdlib_layout_align8_xmod`; non-frozen: `repro/mi_matrix/stdlib_sntp_parse_xmod`, `examples/z98/z9git`, `repro/mi_matrix/stdlib_time_sync_gate_xmod`); total G1 emitted-C movers = **15** (10 apps + 5 corpus), 2 frozen; `gate_lower_depth.sh` `mud_server` fast pin moves; safe pins unchanged.
- I2 negative I2-shape claim confirmed: no existing compile-invalid G2-a/b/c corpus hits; only existing G2-d tag-only hit is frozen `examples/z98/game_of_life` (2 sites); `game_of_life` fast pin moves if G2-d fixed. Pre-existing unrelated pinned-cross strict failures (`mkdir` arity in `stdlib_state_rollback_xmod`/`stdlib_dir_iter_xmod`/`stdlib_time_sync_gate_xmod`; convention probes in frozen `callconv_cdecl_fnptr_xmod`/`callconv_stdcall_fnptr_xmod`) are known baseline exclusions, not G1/G2; do not fix them.
- **Operator ruling: S1 approved.** Authorized F-task split and sequence:
  - **F1a (G1):** declaration-order fix only in `c89_emit.zig` `.undefined_const` struct-field/field-array arm (`9080-9133` / `arrLoopDeclSignedK` placement at `9085` / `5426-5429`). Covers I1 G1-a..f and DAS part of G1-g; hold combined `nested_array_field_after_scalar` durable fixture until F1b.
  - **F1b (G2-a/b/c):** compile-invalid aggregate zero-init fix only; use explicit per-kind valid destination handling/zeroing that preserves existing valid scalar/slice/optional field emission C; handle dead zero-length loops without invalid assignments. Covers all 19 I2 compile-invalid repros plus G1-g residual after F1a. Any movement beyond expected/none requires operator ruling; functional behavior must remain semantically identical.
  - **F1c (G2-d):** authorized now. Fix tagged-union array payload zeroing (byte-zero whole element/array or equivalent payload-zeroing with valid C89 and block-start declarations) and add durable emitted-C/runtime assertion because no compile error detects the semantic gap. Existing frozen `examples/z98/game_of_life` C/pin movement is allowed only if behavior remains semantically/runtime correct (payloadless Cell; verify runtime equivalence).
- **Operator ruling — expected movements/pins:** approve only if semantically and runtime correct; if behavior could change, HARD STOP-present. Frozen `frozen_1124` list stays unchanged; new `repro/mi_matrix/c89_*_xmod/` fixtures are intentional corpus additions accounted separately. Authorized expected movers subject to correctness verification: G1 15 movers (10 apps + 5 corpus above; 2 frozen), `gate_lower_depth.sh` fast pin `mud_server`; G2-d `game_of_life` + fast pin if semantically/runtime correct; F1b expected no existing movers (explicit per-kind route). Safe pins expected unchanged.
- **Operator ruling — gates/fixtures authorized:** extend/reuse `scripts/compiler/gate_strict_c89.sh` for pinned cross-compiler/include strict `-osw -ffast` and `-osw -fsafe` sweeps (preserve existing host-gcc caller path or update caller in same authorized task; no parallel strict gate); update `scripts/compiler/check_owc_generated_c.sh` explicit two-mode dump/check contract; promote authorized repros from I1/I2 under `repro/mi_matrix/c89_*_xmod/` (all authorized bug shapes; G1-g combined after F1b); update stale `repro/mi_matrix/EXPECTED_FAIL.md` residual sections as part of F1b/F1c; handle pre-existing `mkdir`/`callconv` strict failures as documented known exclusions, not fixes. All six gate/fixture items authorized.
- **Operator ruling — baseline/docs:** `lin_bin` is an untracked drop folder; `lin_bin/README.md`/`cookbook.md` are not a preserve-only baseline blocker and final update/cleanup (including removing irrelevant reader content) belongs to end/F5; P5M5 plan/spec staging/commit disposition remains pending before F5.
- Gate ruling recorded before dispatch; **no F dispatch yet** (stop after amendment/compression per operator).

## Task F1*: Fix C89/OWC emitter defect(s) authorized by I-gate (one or more F tasks)

**Files:**
- Modify: source loci for the authorized cause group(s) (`sf/src/c89_emit.zig` and only other files explicitly named by I-gate/F-task ruling; no unrelated compiler changes)
- Create: durable regression fixtures/gates under `repro/mi_matrix/c89_*_xmod/` and gate scripts only for the authorized bugs (promote minimal repros from `.superpowers/sdd/.../repros/I*/`; expected corpus additions, frozen_1124 unchanged)
- Modify/extend existing gates only as authorized by Pre0/I-gate: `scripts/compiler/gate_strict_c89.sh` cross-compiler/include `-osw -ffast`+`-fsafe` sweep (no parallel gate); `scripts/compiler/check_owc_generated_c.sh` explicit two-mode dump/check contract. No app changes in these tasks.

**Interfaces:**
- Consumes: accepted I1/I2 reports + operator I→F cause-group/F-task ruling; Pre0-pinned strict gate invocation; existing compiler fixture/gate conventions.
- Produces: one or more separately committed RED→GREEN fixes, each mapping to its authorized bug list/repros; strict verification on `-osw -ffast` and `-osw -fsafe` app dumps; no unrelated generated-C movement. A single final seed freeze is done in F1-Z after all F1* tasks complete.

- [ ] **Step 1:** For each authorized bug/repro in this F task, promote/retain the minimal fixture and add RED strict compile/gate test; dump `-osw -ffast` and compile strictly with Pre0-pinned invocation; record exact pre-fix failure.
- [ ] **Step 2:** Implement the minimal emitter/lowering fix for this task's authorized cause group only; preserve existing semantics/temp naming and fast/safe behavior; do not combine unrelated causes unless the I→F ruling authorized it.
- [ ] **Step 3:** Add/complete fixtures/gate for every bug in this F task; dump all affected app outputs in `-osw -ffast` and `-osw -fsafe`; verify no declaration-after-statement/invalid aggregate zero-init remains for the authorized shapes and no unrelated generated C/corpus/frozen movement; run focused tests and `git diff --check`. STOP on unexpected movement or unresolved repro.
- [ ] **Step 4:** Commit task files: `fix(c89): <authorized cause-group>`; report per-bug RED/GREEN evidence and blast-radius check. Repeat as separate F1a/F1b/... tasks if I→F gate authorized multiple cause groups.

## Task F1-Z: Full compiler verification and seed v181 freeze (after all F1* fix tasks)

**Files:**
- Modify: release seed files/changelog, `docs/sf/QUICK_REF.md` seed-v181 notes; report/ledger only for verification artifacts; no app/stdlib changes.

**Interfaces:**
- Consumes: all authorized F1* fix task commits; Pre0 evidence snapshot/gate contract; existing compiler/test scripts.
- Produces: full compiler/gate verification evidence and a clean committed seed **v181** before F2 app work.

- [ ] **Step 1:** Build from seed; require closure verdict (`hop1==hop2` or moving-point `hop2==hop3` as printed), record fixed point. Run full verification:
  - strict C89 generated-C checks via extended `gate_strict_c89.sh` on all 17 app `-osw -ffast` dumps and `-osw -fsafe` dumps using Pre0-pinned cross-compiler/include invocation
  - `check_owc_generated_c.sh` (Pre0-pinned mode), `gate_owc_conventions.sh`, `gate_compiler_defects.sh`, `gate_lower_depth.sh` (8 pins), `gate_warn_clean.sh`, `scripts/check_emit_support.sh`
  - `verify_stdlib.sh` (478 + crosscheck) + applicable safe-mode gates (`run_crypto_safe.sh`, `run_ecc_safe.sh`, `run_gpa_safe.sh`, `run_phase33_safe.sh`); corpus/frozen comparison accounting for expected new fixtures separately and confirming all existing 1124 frozen entries unchanged
  - `git diff --check`; STOP on unexpected movement or any failing app-path generated C; operator approval for any expected pin/golden movement.
- [ ] **Step 2:** Rotate and commit seed **v181** in order: `archive_seed.sh <zig1> <gen_dir> release/seed/zig1-seed.tgz --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip`; verify archive/zip md5s, CHANGELOG, gcc-only rebuild closure, post-rotation checks; update only seed-v181 notes in `docs/sf/QUICK_REF.md`; commit seed/files (or separate `chore(seed): rotate v181` commit) so HEAD has a clean committed v181 seed before F2 starts. Report all evidence; STOP if closure/md5/gates differ.

## Task F2: IRC local echo, help, `/list`, and shared F1 contract

**Files:**
- Modify: `examples/z98/z98irc/ui.zig`, `client.zig`, `main.zig` if CLI/help routing requires; tests/README/WIN98; `examples/z98/common/ui_replay.zig` (shared F1 constant only)
- Reuse existing ring/typing/flood logic; no new backend primitive.

**Interfaces:**
- Consumes: F1-Z committed seed v181; existing `irc.Client` ring/send; `std_ui` modal/input; shared F1 contract below.
- Produces: IRC local echo/help/list and shared F1 key contract used also by Gemini/z98print.
- **Shared F1/help contract (F2 defines it; F3/F4 reuse):** add `pub const KEY_F1: u16 = 0x70` (Windows VK_F1; raw/recorded key event code 112, no remap needed) in `examples/z98/common/ui_replay.zig`; each app implements a focus-trapped help modal/overlay using existing `std_ui` widgets/modal or app overlay, opened by `KEY_F1`, closed by F1/Esc/Enter, with a full key map, CLI/slash commands, and the 16-token colour legend (`surface/panel/text/muted/field/ok/warn/status/alt/link/accent2/accent3/accent4/select/attention/bright`). No change to paused P5M5 `std_ui` stdlib. Tests use key event code 112 and assert focus trap/close/content.
- **IRC echo policy:** successful `PRIVMSG` appends own message once with own nick, `.chat`, `now_ms`; `/me`/`ACTION` appends once with `.action`; failed/flood-denied send appends nothing. Do not negotiate `echo-message`; server-originated own-nick messages are rendered normally (no client-side suppression); tests pin ring count/message content. `/help` opens the same F1 help overlay (no system-line duplicate) and tests assert identical open state/content; `/list` sends `LIST` and parses 321/322/323 into bounded system lines; hint includes `Enter send`, `F1 help`, `/commands`.

- [ ] **Step 1:** Add RED replay/client tests: send `hello` → ring count +1 with own nick/text; `/me` action echo; failed/flood-denied no echo; server own-nick message rendered normally; F1 opens/closes (F1/Esc/Enter) help with key map/commands/legend; `/help` opens same overlay; `/list` request and bounded 321/322/323 output; existing history/flood/scroll retained.
- [ ] **Step 2:** Implement shared `KEY_F1` constant/help contract and IRC local echo/help/list; keep wire send path unchanged. Update HINT_TEXT/README/WIN98; update explicit expected hint string in `examples/z98/z98irc/tests/tier_irc.sh` if changed (deliberate).
- [ ] **Step 3:** Update tier/replay goldens deliberately; run `tier_irc.sh` under v181, no-CRT import gate, and strict generated-C gate for production/replay (`-ffast`/`-fsafe` as applicable). STOP on unintended ring/screen changes.
- [ ] **Step 4:** Commit: `fix(z98irc): echo sent messages and add help/list`.

## Task F3: Gemini TOFU accept/render visibility and F1 help

**Files:**
- Modify: `examples/z98/z98gem/ui.zig`, `transport.zig`, tests/README/WIN98.

**Interfaces:**
- Consumes: F1-Z committed seed v181; shared F1 contract (`common/ui_replay.zig`); existing `std_ui` modal/default-button path (`Enter` → `onModalOk` → `acceptPending`), `common/ui_replay`, `tier_gem.sh` flight; F1 help conventions.
- Produces: F1 help overlay (same contract, Gemini-specific key map + colour legend); visible connection/fetch/error feedback; visible `F1 help` discoverability; deterministic replay test for Enter accept → pin/fetch/body and pre-fetch repaint; confirmed post-accept fix if needed.

- [ ] **Step 1:** Add RED replay tests for exact path: unknown host → TOFU new-cert modal → `key` Enter (default Accept) → pin persisted/findable → second connection/fetch invoked → response body rendered; failure after accept displays `g_error` visibly; Cancel/Esc behavior; F1 help open/close/content/legend; visible `F1 help` hint/status assertion. Add a replay harness paint/status assertion proving the pre-fetch status/notice is set and drawn before `ensureTime`/`openConnection` blocks (e.g. hook/paint counter or recorded status-before-open). Verify pin file/CWD assumptions.
- [ ] **Step 2:** Implement explicit feedback interface: before synchronous `ensureTime`/`openConnection` in `fetch`, set status/notice (e.g. `connecting <host>` / `fetching`) and call existing `ui.layoutAndDraw(time.ticksMs())` so it paints; extend `ui.setStatusInfo`/add status-error field so `statusSync` visibly includes `g_error` (not `"none"`); surface failure reason in status/notice and **add** visible status/notice `F1 help` discoverability (no existing F1 text). Inspect/fix only confirmed post-accept defects (pin add/save/find/fetch state); do not change TLS/protocol policy speculatively.
- [ ] **Step 3:** Implement shared-contract F1 help overlay; update README/WIN98; run `tier_gem.sh` under v181, no-CRT import gate, strict generated-C gate; if live/Wine run still blank, record exact displayed status/error and STOP-present for scoped follow-up.
- [ ] **Step 4:** Commit: `fix(z98gem): surface TOFU fetch state and add help`.

## Task F4: z98print F1 help overlay

**Files:**
- Modify: `examples/z98/z98print/*` UI/help path and tests, README/WIN98 as applicable; shared `common/ui_replay.zig` F1 constant already defined by F2.

**Interfaces:**
- Consumes: F1-Z committed seed v181; shared F1 contract; existing picker/TOFU/progress behavior unchanged.
- Produces: F1 full key-map/help overlay with colour legend, focus-trapped close, status/hint wording updated to advertise `F1 help`; replay/token-grid golden and docs.

- [ ] **Step 1:** Add RED replay/token-grid tests for F1 open/close (F1/Esc/Enter), key map/legend content, focus trap, and hint/status `F1 help` visibility.
- [ ] **Step 2:** Implement help overlay consistent with shared contract; do not alter printer/IPP/TOFU policies. Update static hint at `app.zig:1622` to include `F1 help`.
- [ ] **Step 3:** Run `tier_print.sh` under v181, no-CRT import gate, strict generated-C gate; update docs/goldens deliberately; commit: `feat(z98print): add F1 help overlay`.

## Task F5: Kit regeneration, docs, verification, and handoff

**Files:**
- Modify: `scripts/win32_cross/prepare_p5_all_kit.sh`, `lin_bin/README.md`, `lin_bin/cookbook.md`, `docs/sf/QUICK_REF.md`, app README/WIN98 as needed; amend P5M5 plan/spec seed target to **v182** (docs-only; P5M5 remains paused); report/ledger.
- Generated `lin_bin/p5_all_kit` is ignored; do not hand-edit generated files.

**Interfaces:**
- Consumes: F1-Z committed clean v181 seed; F2–F4 app changes; Pre0/I1/I2 evidence + OWC snapshot + dirty-doc disposition; existing kit/import/Wine/gate scripts.
- Produces: regenerated 17-app P5 kit from v181 with updated source/prebuilt/wrappers/C-H counts; old OWC logs preserved in snapshot, all 17 new OWC logs operator-produced or explicitly reported; docs updated; full verification evidence; P5M5 v182 docs amendment.

- [ ] **Step 1:** Apply Pre0 operator disposition for `lin_bin/README.md`/`cookbook.md` and P5M5 docs; preserve `owc-logs-baseline/` evidence. Update kit default `ZIG`/labels (all hardcoded v180/md5/date/count/label occurrences in `prepare_p5_all_kit.sh`, including header/README/cookbook strings and pinned counts) to the v181 fixed point; regenerate kit/source tree. Confirm 17 apps + wrappers + C/H counts from generator output; do not guess counts. Note: kit regeneration wipes old in-tree OWC logs; operator produces new logs in retest.
- [ ] **Step 2:** Run full verification: strict generated-C sweep via extended `gate_strict_c89.sh` over all 17 `-osw -ffast` app dumps and `-osw -fsafe` dumps using Pre0-pinned cross-compiler/include invocation; `check_owc_generated_c.sh` (Pre0-pinned mode), `gate_owc_conventions.sh`, `gate_compiler_defects.sh`, `gate_lower_depth.sh` (8 pins), `gate_warn_clean.sh`, `scripts/check_emit_support.sh`; stdlib 478+crosscheck + applicable safe-mode gates (`run_crypto_safe.sh`, `run_ecc_safe.sh`, `run_gpa_safe.sh`, `run_phase33_safe.sh`); corpus/frozen compare (expected new fixture additions only; existing frozen 1124 unchanged); app tiers (`tier_irc.sh`, `tier_gem.sh`, `tier_print.sh`, existing affected tiers); kit/import/check_logs; Wine smoke where available; `git diff --check`; STOP on unexpected movement or pin/golden movement without operator approval.
- [ ] **Step 3:** Run `grep -n 'v181' docs/superpowers/plans/2026-12-17-p5m5-wireup-plan.md docs/superpowers/specs/2026-12-17-p5m5-wireup-design.md`; update **all** seed-target occurrences to v182 (Architecture, S10, Phase A, design §7/plan references; no P5M5 execution/stdlib changes); verify diff only seed-target/doc text. Update F5-owned docs only (kit/app/help/P5M5-v182 sections; do not duplicate F1's seed-v181 QUICK_REF section) for local echo, `/help`/`/list`, F1 help in IRC/Gemini/z98print, seed v181, P5M5 v182; report operator OWC/Win98 retest checklist (all 17 logs including `z98print`/`z98wall`).
- [ ] **Step 4:** Commit task files with task-scoped message; final report/ledger; no P5M5 stdlib execution. STOP if any earlier untracked plan is staged or dirty baseline resolution was not followed.

**Execution recommendation:** Subagent-driven development: fresh implementer per task (Pre0 report-only, then I1/I2 investigation/repro reports, then I3 unified cross-review/amendment analysis, then operator I→F gate, then authorized F1* fixes, F1-Z seed freeze, F2–F5), independent task review after each, fix round if needed, final whole-branch review. No F dispatch before the I→F gate; stop-present on any ambiguity in cause grouping or scope.
