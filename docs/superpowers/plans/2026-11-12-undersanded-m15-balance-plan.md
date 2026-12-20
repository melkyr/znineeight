# undersanded M15 — full-game balance pass — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Record the **proven 100% run** via the CASUAL policy, and measure normal-route economy, calendar pacing, playtime (S3), per-tier fights, and boss feasibility. AGGRESSIVE is report-only.

**Architecture:** Extend the sim tooling into a pure **full-run simulator** that drives the real `world` / `expedition` / `dock` / `fight` / `boss` paths with a prepared player policy. The simulator reports gameplay telemetry and phase ledgers; tuning lands in `data.z98` numbers only, with generated fallback/goldens regenerated.

**Tech Stack:** `undtool` extensions (Z98); `economy_full.md` (M5/M13) as the arithmetic mirror; NOTES.md ledger.

**Spec:** `docs/superpowers/specs/2026-11-12-undersanded-design.md` §17 (economy targets), §21.3 (fight-length gates), §21.5 (economy rules), §5/§12 (calendar pacing), §25.9 (prepared fight policy), §36 (M15 row), §38 P36.

**Sequence:** PREVIOUS: `2026-11-12-undersanded-m14-t234-assets-plan.md`. NEXT: `2026-11-12-undersanded-m16-win98-ship-plan.md`.

## Global Constraints

**Test model (spec §26, binding):** native tiers — `undtool.nix` + native drivers are the FAST gate; Wine/DD7/DSound are SLOW evidence only; operator hardware is M16-only. No Wine/X11 gate.

**100% definition (proven by CASUAL, P43).** A run is complete only when all of these are true:
- all five boat axes at T3 (111 materials + Steel Fins ×2 spent);
- all 12 cosmetics owned;
- the Derelict defeated (Kill or Overkill);
- all 52 journal entries unlocked;
- all 5 legends viewed.
Journal `viewed` and legend viewing are UI actions with no phase cost; the simulator marks them when it visits/reads them. **P43:** CASUAL seed sweep 0–15 completed 16/16 at 100%; median 1956 days. The completion is proven; AGGRESSIVE remains report-only.

**Release/Sell policy (binding).** On every Subdue: **Release if the creature is a rare; Sell if it is a common or Named.** Both choices keep the parts (`expedition.resolveSubdueChoice`); no recipe reservation changes this policy. Rare release is the showcase loop.

**Policy roles (P43).** CASUAL is the completion/S3 policy: 16/16 seeds completed 100%; boat-T3 median 562.5 days, 100% median 1956 days. AGGRESSIVE is report-only (0/16 boat T3; its target priority is documented as a policy limitation, not a data failure). `days_cap` is valid for report-only runs.

**Time units.** 1 cycle = 1 day = 2 phases (spec §5). Report both `cycles`/`days` and `field_phases`; all pacing targets use days. Dead-day telemetry is phase-based.

**Pace is sacred.** Targets: boat max ~12–15 hunts / ~3 in-game weeks focused; cosmetics ≈88 sales / ~73 days; full 100% ≈3 in-game months (§17). Fight length gates ≤12 T1/T2, ≤14 T3, ≤15 T4 (P20). Boss feasibility ≥50% at Hull 150+Plate, ≥90% at max Hull (Armor gate; other variants report-only).

**No dead days.** A dead day is a phase where **every reachable Z1–Z8 zone has no available encounter row**. All Z1–Z8 are in the denominator even if the policy would avoid them; policy route choice must not hide availability. The boss route counts only when gate open and not defeated; it never masks a dead day. Travel and dock actions are not opportunities.

**Tuning surface.** `data.z98` numbers only (encounter weights, sale prices within §21.3 bands, drop counts within §21.5). Any content edit requires regenerating `fallback_rows.zig`, `defs_golden.txt`, and affected content tests. Spec-fixed values (respawn triples, subdue bases, surge restore 25%, global damage, coupling) are not tuned. Never tune coupling to compensate.

**Regression.** Task 0 and every post-tuning re-run use `tests/tier_m14_assets.sh` (nests M13 → M12 → M10.1 → M10 → … → M1), not `TIER_M13` alone. Task 4 nests `TIER_M14` and requires its PASS summaries. Baseline is `TIER_M14 PASS 103/0`.

**No changes** to save format, RNG semantics, phase rules, audio, or general runtime gameplay code. New code is limited to `simfull.zig`, `undtool.zig` flags, tests, fixture/economy mirror, and the M15 tier. **One approved runtime exception (P37):** a boss defeat must unlock the three cosmetics whose `CosmeticRow.unlock == UNLOCK_DERELICT` (condition 4) by setting their bits in `World.cosmetics_unlocked`; nothing else in runtime changes. The simulator uses the **prepared expedition policy** in P38 and the P39 corrections; both are tooling, not gameplay. Startup phase handling is P39-B.

## File Structure

- `examples/z98/undersanded/simfull.zig` — pure full-run policy simulator.
- `examples/z98/undersanded/simfull_report.zig` — `FullReport`, init, diagnostics, report helpers.
- `examples/z98/undersanded/undtool.zig` — `--sim-full`, `--policy`, `--seed`, `--days-cap`, `--report` dispatch.
- `examples/z98/undersanded/tests/simfull_test.zig` — policy, dead-day, telemetry, completion fixtures; imports shared fixtures.
- `examples/z98/undersanded/tests/simfull_fixtures.zig` — shared test fixtures/helpers.
- `examples/z98/undersanded/tests/boss_cosmetic_test.zig` — P37 boss-cosmetic cases imported by `boss_test`.
- `examples/z98/undersanded/expedition_cosmetics.zig` — boss/Z cosmetics unlock helper split out of `expedition`.
- `examples/z98/undersanded/tests/tier_m15_balance.sh` — native tier; nests `tier_m14_assets.sh`.
- `examples/z98/undersanded/data.z98` — tuning surface only.
- `examples/z98/undersanded/fallback_rows.zig` — regenerated after any content edit.
- `examples/z98/undersanded/tests/fixtures/defs_golden.txt` — regenerated with the fallback.
- `examples/z98/undersanded/tests/fixtures/economy_full.md` — final economy mirror.
- Affected content/balance tests — update values only, never weaken assertions.

## Review Focus

- A dumb policy manufactures dead days / slow pacing → exact policy table + 30-day hand trace + second policy control.
- Telemetry computed by a second approximation → must call `encounter.apportion` and `world.available`; never infer from asset/manifest data.
- Cap hits treated as completion → `completed` flag, cap-hit STOP, no censored median.
- Economy double-counts (Cargo on every line, refine yield twice) → sim totals vs `economy_full.md`.
- Tuning breaks M3/M13/M14 gates → re-run nested tier after every batch.
- Boss gate regresses after tuning → exact Armor rerun at Hull 150/200.
- Material accounting mixes materials and parts → separate arrays; 1–7 vs 8–12.

---

### Task 0: Preflight

- [ ] Re-run the M14 baseline: `TIER_M14 PASS 103/0` (nested M13/M12/M10/M1); record it and the compiler md5 in NOTES.md.
- [ ] Freeze in NOTES: 100% set, Release/Sell policy, no-censor rule, policy table, dead-day algorithm, telemetry schema, material vs part arrays, day/phase conversion, generated files, and the exact S3/boss seed sets.
- [ ] Confirm `data.z98` is the source of truth and list the regeneration chain (`--emit-fallback`, `--dump-defs`, content/balance tests).
- [ ] Commit `example(undersanded): M15 preflight`.

### Task 1: Full-run simulator

**Interfaces:**
- `pub const POLICY_AGGRESSIVE: i32 = 0;` `pub const POLICY_CASUAL: i32 = 1;`
- `pub fn simFull(days_cap: i32, seed: u32, policy: i32, out: *FullReport) void;`
- `FullReport` flat, explicit fields; no floats, no arrays returned (D25).

**Policy table (binding, P38 prepared expedition policy + P39 corrections):**
- Both: fight policy = §25.9 prepared; Subdue → Release rare / Sell common+Named; economy pass at dock in order **Craft → Refine → Upgrade → Buy → Select tool → Rest → Depart**; one pass per visit; refusals skipped; max 1 dock economy pass per visit. Craft first so tool recipes are not consumed by refining.
- **Zone safety band:** `zoneBand(0..2)=1`, `(3..4)=2`, `(5..6)=3`, `(7)=4`; a zone is eligible only when `zoneBand <= min(boat[Hull]+1, 4)`.
- **Goal-aware target (P41):** if any missing journal def is available in an eligible Z1–Z8 with a positive-weight opportunity, choose such a zone with the **fewest recorded encounters for that zone and the current phase** (rotation keyed by `zone+phase`, never by the zone total; never camp one rare phase). If no missing journal target is currently available, use a zone with a drop needed by a remaining upgrade/tool, then cost order. Tool recipes count as needs. If a missing def's zone is blocked by the safety band, prioritize the needed parts/tools to raise the band. Boss only when gate open, boss undefeated, **current `world.hull >= 150`**, all non-boss journal entries unlocked, and all five axes T3.
- **Needed subdue:** when the current creature's Subdue table contains a part the player still needs and stock is below need, take the Subdue route (Attempt on modal), even if kill is shorter. This covers Tunisteel → Steel Fins.
- `AGGRESSIVE`: highest `travelCostForZone` among eligible target zones; hunt until `maxFights` exhausted or no encounter; surface when exhausted or `Hull <= 25`; at dock rest until current Hull reaches `min(150, hullMax)` before every departure. Report-only (0/16 boat T3).
- `CASUAL`: lowest `travelCostForZone` among eligible target zones; hunt one fight then surface; surface when `Hull <= 50`; rest at dock to full before departing. This is the completion/S3 policy (16/16, boat-T3 median 562.5 d, 100% median 1956 d).
- **Tool:** boss → Steel Plate; otherwise the counter tool of the first available target in the chosen zone (fallback Steel Plate).
- **Legends:** perform an explicit no-cost legends read at the first dock; it is not inferred from journal completion.
- **Startup exemption (P39-B):** dead-day accounting starts at the first Hunt. Phases before the first Hunt are not counted; if any had no opportunity, record `startup_dead_exempt=1`.
- **Phase sampling:** evaluate opportunity/dead-day/empty-pool for every Z1–Z8 on every phase transition after the first Hunt, not only at dock or current node.
- If no zone has an encounter: report an empty phase, advance one phase, retry; never treat Rest as an opportunity.

**Report fields:**
- Completion: `completed`, `cap_hit`, `days`, `cycles`, `field_phases`, phase ledger (dock/travel/fight/rest/refine/upgrade/craft/buy).
- Targets: `days_boat_max`, `days_cosmetics`, `days_100`, `hunts`, `sales`, `rare_releases`.
- Fight: per-tier actions/ascent/overkill; boss Hull150/Hull200 Armor kill rates; variants report-only.
- Telemetry arrays per `zone[9] × phase[2]`: `encounters`, `empty_pool_phases`, `phases_spent`, `common`, `named`, `rare`, `rare_reachable_locked` (rare row present but `world.available` false or `rareChance == 0`).
- Materials: `part_income[1..13]` gross parts from fights; `material_income[1..7]` refined materials; `material_spent[1..7]`; keystones 8–12 report-only. No indexing `World.materials` at 8+.
- Dead days: `dead_days`, `max_gap_phases` (longest run with no reachable encounter).
- **Diagnostic-only fields (approved):** missing journal def ids, missing unowned tool ids, missing material stock vs remaining upgrade/tool needs, current boat tiers, and the first unmet completion condition. These are report-only; no behavior or gate change.
- Every telemetry count derives from `encounter.apportion` + `world.available`, not `availableCount` alone. `empty_pool_phases` and the dead-day test use `n > 0 && sum(weights) > 0`.

**Dead-day algorithm:** after the first Hunt, for each phase a zone has an opportunity only when `encounter.apportion(w,z)` returns `n > 0` **and** the sum of its returned weights is `> 0` (the same predicate as `rollEncounter`). A rare-only pool with `rareChance == 0` or a full rare lockout is therefore empty, not available. If every Z1–Z8 has no opportunity and boss is not eligible, increment `dead_days`. Pre-first-Hunt phases are exempt (P39-B) and tracked by `startup_dead_exempt`. A manufactured one-zone-empty trace must detect a dead day; current zone empty + another zone non-empty is NOT a dead day.

- [ ] Apply the one approved runtime fix in `expedition.postFight` (boss defeat branch): set the `cosmetics_unlocked` bits for every `CosmeticRow.unlock == UNLOCK_DERELICT`. Add a boss-defeat test. Commit `fix(undersanded): unlock Derelict cosmetics on defeat`.
- [ ] Implement the P38/P39/P40/P41 prepared expedition policy: zone safety band, missing-journal zone rotation by fewest encounters, tool/upgrade needs, needed-keystone Subdue, current-Hull boss readiness, per-zone counter tool, explicit legends read, Craft-before-Refine, startup dead-day exemption, and per-phase telemetry sampling. AGGRESSIVE rests to `min(150, hullMax)` before every departure. Fix `snapshotMaterials` to read only 1–7; add the missing "current zone empty + another non-empty is not a dead day" fixture. No runtime gameplay changes beyond P37.
- [ ] Policy unit tests on a 30-day hand trace plus empty-zone, locked-rare, material-shortage, and cap-hit fixtures. Implement `simfull.zig` + `tests/simfull_test.zig`. PASS. Commit `example(undersanded): full-run simulator`.

### Task 2: Measure (normal route)

- [x] AGGRESSIVE seeds 0–15: report-only; 0/16 boat T3 at 10,000 days; seed 0 at 50,000 days also 0. Recorded as a policy limitation, no tuning.
- [x] CASUAL seeds 0–15: 16/16 completed 100%; boat-T3 median 562.5 days (253–1387); 100% median 1956 days.
- [x] No data tuning is performed under P43. The prior §17 fast-run estimates are retained as historical, not as gates.

### Task 2b: LOC split

- [ ] Split `simfull.zig` (1232) into `simfull.zig` + `simfull_report.zig`; `tests/simfull_test.zig` (933) into `simfull_test.zig` + `tests/simfull_fixtures.zig`; `tests/boss_test.zig` (653) into `boss_test.zig` + `tests/boss_cosmetic_test.zig`; `expedition.zig` (613) by moving the cosmetics-unlock helper to `expedition_cosmetics.zig`. Every non-grandfathered file ≤600 lines; behavior/goldens unchanged; `quality_smells.sh` passes. Commit `refactor(undersanded): split M15 LOC`.

### Task 3: S3 playtime target + arithmetic close

- [ ] S3 = measured CASUAL medians: boat T3 562.5 days, 100% 1956 days. Report AGGRESSIVE as a failed/report-only policy.
- [ ] `economy_full.md` matches sim within stated tolerance (111 materials + Steel Fins ×2; positive income for materials 1–7; keystones report-only).
- [ ] §21.3 per-tier action gates + boss Armor rerun recorded. Print the CASUAL completed trace; 100% is proven.
- [ ] Update S3 TBD disposition. Commit `example(undersanded): playtime target + economy close`.

### Task 4: `tier_m15_balance.sh`

- [ ] Nest `TIER_M14`; require `TIER_M14 PASS` plus nested M13/M12/M10/M13_SIM summaries.
- [ ] Run CASUAL seeds 0–15: 16/16 completed=1; record boat-T3 and 100% medians. Run AGGRESSIVE report-only. Dead days 0 and the hand-traced manufactured dead day must still be detected; current-zone-empty/other-nonempty is not dead.
- [ ] Per-zone telemetry present; every material 1–7 positive income; keystones report-only; no unobtainable source.
- [ ] CASUAL boat-T3 and 100% medians recorded; fight gates ≤12/12/14/15; boss ≥50%/≥90%; max-gap reported.
- [ ] Non-vacuous mutation checks. PASS. Commit `example(undersanded): M15 balance tier`.

**Gate:** CASUAL 100% completion proven on seeds 0–15; normal-route economy arithmetic closes; no dead days; no unobtainable material; S3 recorded.

### Task 5: Next-milestone amendment review (M16)

- [ ] Read `2026-11-12-undersanded-m16-win98-ship-plan.md`; judge release-candidate scope and artifact list. Amendment or "no amendment needed" in NOTES.md.
