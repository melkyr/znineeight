# Undersanded M13.1 — Playability & Balance — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the 33 T2–T4 fights gateable by a **prepared player** — one who equips the row's counter tool and chooses kill vs subdue — without removing any creature, behavior, mechanic, or identity; only if prepared play still fails do we rebalance rows inside §21.3 or add player-side content.

**Architecture:** Add a pure `sim_policy.zig` that owns route choice (kill/subdue), counter-tool selection, phase awareness, and Shell/Brine behavior; `sim.zig` consumes it and sets the counter tool; `undtool --sim` exposes `--prepared` and the gate runs it. The gate keeps the P33 action/ascent caps and boss checks, but measures the prepared policy and applies bar-switch only to subdue outcomes. Content is untouched in Tasks 1–2; Task 3 is a STOP-present residual report; content changes/additions happen only in Task 4 after explicit approval.

**Tech Stack:** Z98 → C89 `-fsafe`; native `undtool.nix` sim gate; existing §25.9 resolver; no Wine/X11 in FAST gates.

**Spec:** `docs/superpowers/specs/2026-11-12-undersanded-design.md` §21.3, §25.9, §36, §38 P34. Predecessor: `2026-11-12-undersanded-m13-t234-content-plan.md` Tasks 0–4 (committed) and Task 5 WIP.

## Global Constraints

- **No cuts:** keep all 33 T2–T4 rows, names, stats bands, Shell/Phasing/Ink/Decoy/Discharge/Thrash/Despair, keystones, legends, journal entries, encounter tables.
- **Prepared-player policy is the gate:** the player equips the row's `counter_tool` when present, otherwise Steel Plate; the policy chooses kill vs subdue from estimated actions, not a fixed path.
- **Counter tools are mandatory:** Brine Net vs Shell/Phasing, Lure vs decoy, Sonar vs ink, Pressure Hook vs flee, Coral Shield vs discharge, Electric Gland vs high attack, Steel Plate for boss/generic.
- **Action/ascent gates stay P33:** T2 ≤12 / T3 ≤14 / T4 ≤15 actions; ascent ≤150pm; boss Hull150 ≥50%, Hull200 ≥90% with Plate.
- **Bar-switch semantics:** `bar-switch >0` is required only for fights that end in subdue or creature/player flee; pure kill/overkill fights are exempt. Shell+Brine subdue still must switch.
- **No save/RNG/phase/audio changes:** sim/tooling and, if approved, content data only; no version bump.
- **No player-damage creep:** Strike 15–25 / Restrain 10–18 stay global. Add player-side content only if it does not raise raw damage; prefer counter effects/weak points.
- **Add content only after approval:** Task 3 reports residual rows and exact proposed changes; Task 4 edits only what the user approves.
- **Native only:** `undtool.nix` + `tests/m13_sim_gate.sh`; Wine/DD7/DSound remain evidence-only.

## File Structure

- `examples/z98/undersanded/sim_policy.zig` — new pure policy: tool selection, kill/subdue route, Shell/Phasing/Brine, thresholds.
- `examples/z98/undersanded/sim.zig` — consume `sim_policy`; `--prepared` option; set `fight.tool` from the row's `counter_tool`.
- `examples/z98/undersanded/undtool.zig` — `--prepared`; keep `--tool` override and existing `--sim` format.
- `examples/z98/undersanded/tests/sim_policy_test.zig` — native policy tests.
- `examples/z98/undersanded/tests/m13_sim_gate.sh` — prepared gate; bar rule; per-row report.
- `examples/z98/undersanded/NOTES.md` — M13.1 preflight, baseline, residual table, final numbers.
- `docs/superpowers/specs/2026-11-12-undersanded-design.md` — §21.3/§25.9/§36/§38 P34.
- `docs/superpowers/plans/2026-11-12-undersanded-m13-t234-content-plan.md` — Task 5 superseded note.

## Review Focus

- **Counter tool actually equipped** — every T2–T4 row gets `cdef.counter_tool`, not Plate; a missing/zero counter falls back to Plate and is reported.
- **Shell/Brine** — Shell+Brine must use the subdue path (bar switch); Shell without Brine uses Strike-only kill; neither is cut.
- **Kill/subdue choice** — the chosen path is deterministic from current stats and does not silently change rare loot rules; report both paths.
- **Phasing/Ink/Decoy** — Phase turns Restrain; Lure/Sonar suppress their effects; no new misses.
- **Bar metric** — pure kill/overkill does not fail `bar-switch`; subdue/flee still must switch.
- **Residual honesty** — Task 3 STOPs with exact rows/numbers; no hidden row nerf, no gate relaxation, no mechanic removal.
- **Content additions** — if approved, they are counterplay/weak points, not raw player damage; M5/M6/M15 budgets stay coherent.

---

### Task 0: Preflight and policy freeze

**Files:**
- Modify: `examples/z98/undersanded/NOTES.md`
- Test: `TIER_M12` baseline

**Interfaces:**
- Consumes: existing `sim.zig`, `m13_sim_gate.sh`, WIP policy correction.
- Produces: recorded policy table and baseline for Tasks 1–2.

- [ ] Record current HEAD, compiler md5, `TIER_M12 PASS 164/0`, and the current WIP files in NOTES.
- [ ] Freeze the prepared policy table: tool per row, Shell+Brine vs Shell-only, Phasing, Ink/Lure/Sonar, flee/Hook, discharge/Shield; kill/subdue estimate; bar rule.
- [ ] Record that no content rows are edited in Tasks 0–2.
- [ ] Commit `example(undersanded): M13.1 preflight`.

### Task 1: Prepared policy engine

**Files:**
- Create: `examples/z98/undersanded/sim_policy.zig`
- Create: `examples/z98/undersanded/tests/sim_policy_test.zig`
- Modify: `examples/z98/undersanded/sim.zig`, `examples/z98/undersanded/undtool.zig`

**Interfaces:**
- Consumes: `def.CreatureDef`, `def.GameState`, `fight`, `world`, `boss`.
- Produces: `pub fn counterTool(cdef: *const def.CreatureDef) i32`; `pub fn choose(s: *const def.GameState, cdef: *const def.CreatureDef) def.Action`; `pub fn path(s: *const def.GameState, cdef: *const def.CreatureDef) i32` (0 subdue, 1 kill).

- [ ] Write failing tests: Shell+Brine→subdue (Restrain/Strike mix, bar possible); Shell without Brine→Strike; Phasing Phase→Restrain, Solid→HP split; `counterTool` mapping; kill chosen when estimated kill actions are at least 3 fewer than subdue; subdue retained otherwise.
- [ ] Implement `sim_policy.zig` with integer cost estimates (`hp/2/20 + res*100/(14*resist)` vs `hp/20`; no floats), tool checks, and `choose`.
- [ ] Add `--prepared` to `undtool`; `sim.runSimDefOptions` sets `fight.tool` from `counterTool` when prepared and `--tool` is 0; explicit `--tool` still wins; existing default `--sim` output remains byte-identical.
- [ ] Run `sim_policy_test`, `sim_test`, and `TIER_M12`. Commit `example(undersanded): prepared sim policy`.

### Task 2: Prepared gate

**Files:**
- Modify: `examples/z98/undersanded/tests/m13_sim_gate.sh`
- Modify: `examples/z98/undersanded/NOTES.md`

**Interfaces:**
- Consumes: Task 1 `--prepared`; existing row list/loadouts.
- Produces: prepared per-row table and pass/fail; no content changes.

- [ ] Change the gate to run `--prepared` with pinned Hull/Speed/Precision; add per-row tool evidence.
- [ ] Apply bar-switch `>0` only when the 200-fight aggregate has `subdue+fled > 0`; pure kill/overkill rows are exempt and reported.
- [ ] Keep action/ascent and boss gates unchanged; record prepared numbers in NOTES.
- [ ] Run `TIER_M12` and the prepared gate. If all 33 rows + boss pass, commit `example(undersanded): M13.1 prepared gate` and go to Task 5. If any row fails, commit only the gate/policy work if it is independently green, then STOP-present the exact residual table and proposed row/content changes.

### Task 3: Residual proposal (STOP-present)

**Files:**
- Modify: `examples/z98/undersanded/NOTES.md` only
- No content edits

**Interfaces:**
- Consumes: Task 2 residual table.
- Produces: exact per-row proposal for approval; no code.

- [ ] For each failing row, report current stats/mechanics, prepared-policy numbers, and the smallest change that meets the gate:
  - within §21.3 stat reduction; and/or
  - counterplay content addition (weak-point/counter bonus, tool upgrade, new tool) with its cross-milestone cost.
- [ ] STOP. Do not edit `data.z98`, `tables_t1.zig`, tools, or economy until the user approves the proposal.
- [ ] Commit `docs(undersanded): M13.1 residual proposal`.

### Task 4: Approved content balance or additions

**Files:**
- Modify: `examples/z98/undersanded/data.z98`, `examples/z98/undersanded/NOTES.md`
- If approved additions: `tables_t1.zig`, `data_schema.zig`, M5/M6/M15 plans, spec amendments

**Interfaces:**
- Consumes: approved Task 3 proposal only.
- Produces: passing prepared gate and playable rows; no cuts.

- [ ] Apply only the approved row/content changes; keep mechanics and identity.
- [ ] If adding content, add counterplay (not raw player damage) and update schema/economy/spec by the approved plan.
- [ ] Run the full prepared gate, `TIER_M12`, and a manual playtest of T2/T3/T4 with the recommended counters; record action counts.
- [ ] Commit `example(undersanded): M13.1 balance pass`.

### Task 5: M13 completion handoff

**Files:**
- Modify: `examples/z98/undersanded/NOTES.md`
- Test: full gate

**Interfaces:**
- Consumes: Task 2 or Task 4 passing gate.
- Produces: M13 final numbers and M14 review input.

- [ ] Run `TIER_M12` and the prepared gate; record final 33-row table and boss numbers.
- [ ] Append M14 amendment notes: row counters, any new tool/weak-point schema, T4 asset recolors.
- [ ] STOP-present the completed M13.1 gate for sign-off before M13 Task 6/M14.

**Gate:** prepared policy passes all 33 rows and boss; mechanics intact; no content cut; no save/RNG/phase/audio change; manual playtest recorded.

---
