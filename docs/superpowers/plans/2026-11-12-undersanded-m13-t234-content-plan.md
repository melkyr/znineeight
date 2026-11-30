# undersanded M13 — Tier-2–4 content — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The full-game roster: exactly **33 T2–T4 rows** (5 commons + 1 Named + 5 rares per tier), total **52** creatures (ids 20–52, load-order indices 19–51 after the boss at index 18); Z4–Z8 encounter tables; named keystones and grudges; journal entries 20–52, legends 3–5, zone flavour 4–8; material-source re-derivation; full roster loads and every T2–T4 row passes the per-tier sim gates.

**Architecture:** M13 is **not data-only**. First enable the runtime/schema surfaces that landed M12 code still lacks (96-bit one-shot rule mask, text vocabulary, keystone ownership, grudge value, fallback accessors, sim loadout/boss policy, journal paging and Legends view), then author the content against the frozen schema. Rows append after the Derelict; existing def_index order never changes.

**Tech Stack:** Z98 → C89 `-fsafe`; extended M3 sim harness (`undtool --sim` with loadout and boss modes); M5 economy fixture; native FAST gate only.

**Spec:** `docs/superpowers/specs/2026-11-12-undersanded-design.md` §12 (zone ladder), §17/§21.5 (economy re-derive), §18 (journal/legends), §21 (whole content model), §25.1–§25.10 (capacities, rule VM, text vocabulary), §36 (M13 row), §38 P33.

**Sequence:** PREVIOUS: `2026-11-12-undersanded-m12-audio-options-plan.md`. NEXT: `2026-11-12-undersanded-m14-t234-assets-plan.md`.

## Global Constraints

**Test model (spec §26, binding):** tiers run natively — `undtool.nix` (COMMAND.COM-analogue console) plus native test drivers are the FAST gate; Wine/DD7/DSound probes are SLOW evidence only, never the gate; operator hardware is M16-only.

- **Exact roster (P33):** 33 new rows = T2 11 (5 commons + 1 Named + 5 rares), T3 11, T4 11. Total 52. New ids 20–52; load-order indices 19–51 appended after the boss at index 18. No reorder, no insertion.
- **Capacities (spec §25.1, never resize):** MAX_CREATURES 56, MAX_ZONES 12, MAX_RULES 96, MAX_ENCOUNTER 24, MAX_PARTS 14, MAX_MATERIALS 10, MAX_TOOLS 8, MAX_COSMETICS 12, MAX_DROP_LINES 6, MAX_TEXT_KEYS 256, MAX_TEXT_BYTES 48 KiB. 52 total creatures leaves 4 spare.
- **Stat scaling (§21.3):** HP T2 100–180 / T3 140–200 / T4 180–220; Resolve 70–150 / 90–150 / 100–150; Attack commons 6–9, rares 9–12; subdue 95/80/60/−1; sale 20–80 / 30–90 / 40–100; respawn triples unchanged. Damage ranges never creep.
- **Behavior composition (§21.4):** existing effect vocabulary only; at least one bar-switch pressure per creature; at most one signature trick beyond it; Named = unique keystone drop + family grudge (P10 run scope).
- **Zone assignment (§21.6):** Z4 T2 commons + Named; Z5 T2 rares; Z6 T3 commons + Named; Z7 T3 rares; Z8 T4 commons + Named + rares. Named are day-weighted in their band's commons zone; rares bleed at ≤10% into that commons zone.
- **Keystones (P33):** 9 base parts stay; new Named use ids 10, 11, 12 (unique per Named); `MAX_PARTS=14`; keystones are drop-only, never tool/upgrade costs; §17 111+2 economy unchanged. `items.isKeystone` / `partName` / Cargo / Hoard must recognise 8–12.
- **Text (P33):** journal entries `journal.20..52` (one per new creature; boss stays `journal.19`); legends `legend.1..5` (2 T1 + 3 Named); zone flavour `zone.4..8`; total `[text]` count **92** (51 current + 33 journal + 5 zone + 3 legend). Journal list pages 19 entries; `[`/`]` change page; header `Page n/N`; `1-9/a-j` select within the page. `NAV_LEGENDS=29`, opened with `[L]` from the Journal list; `Esc` returns to the Journal.
- **Rule mask (P33):** `FightState.rule_consumed` becomes `[3]u32` (96 bits); `behavior.ruleFire` indexes word/bit; `fight.zig` resets it; `ruletest` covers indices 31/32/95. Fight state is not saved, so no save bump.
- **Sims (P33):** every one of the 33 rows at 200 fights, seeds 0–15, fixed loadouts: T2 Hull125/Speed12/Precision10 + Steel Plate; T3 Hull150/Speed15/Precision15 + Steel Plate; T4 Hull200/Speed19/Precision25 + Steel Plate. Gates: ≤12 actions T2, ≤14 T3, ≤15 T4; ascent ≤15%; bar-switch >0. Boss feasibility: Hull150 and Hull200, Speed15, Precision15, Steel Plate; Armor variant (Hull dominates H>P>C>O>S); kill+overkill ≥50% at Hull150 and ≥90% at Hull200. All five variants are report-only evidence.
- **Material coverage:** every material 1–7 has at least one T2–T4 source; Luminescence and Glass each keep at least one rare source in every T2–T4 band. T1 remains globally reachable; boat cost stays 111 materials + Steel Fins ×2.
- **No save bump, no RNG/phase/audio change:** new defs fit the existing masks; content stays `format=2`.

## File Structure

- `examples/z98/undersanded/data.z98` — 33 creature rows, rules, drops, Z4–Z8 encounters, journal/legend/zone text.
- `examples/z98/undersanded/def.zig` — `rule_consumed: [3]u32`; `NAV_LEGENDS=29`.
- `examples/z98/undersanded/behavior.zig`, `fight.zig`, `ruletest.zig` — 96-bit one-shot mask and tests.
- `examples/z98/undersanded/items.zig`, `render_term.zig`, `expedition.zig`, `boss.zig` — keystone ids 8–12, names, Cargo/Hoard skip.
- `examples/z98/undersanded/fight_rules.zig` — ARMOR grudge uses `cdef.grudge_value` (Tunisteel stays 30).
- `examples/z98/undersanded/data_schema.zig` — journal 1–56, legend 1–5 vocabulary.
- `examples/z98/undersanded/journal.zig`, `nav.zig`, `render_term.zig` — paging, `NAV_LEGENDS`, `[L]`, legend render, key map.
- `examples/z98/undersanded/creatures_t1.zig`, `tables_t1.zig`, `fallback_rows.zig`, `data_fallback.zig` — index all DEFS; fallback zones 0–11; regenerate fallback.
- `examples/z98/undersanded/sim.zig`, `undtool.zig` — `--def`, loadout flags, boss mode/variant; token table stays 5 for replay.
- `examples/z98/undersanded/tests/` — `m13_content_test.zig`, updated `data_load_test`, `data_content_test`, `content_test`, `bind_test`, `fight_test`, `ui_test`, `world_test`, `encounter_test`, `journal_test`, `nav_test`, `screens_test`, `sim_test`; `tier_m13_content.sh`.
- `examples/z98/undersanded/tests/fixtures/economy_full.md`, `defs_golden.txt`, new journal/legend goldens.
- `examples/z98/undersanded/NOTES.md` — authoring ledger and recorded sim numbers.

## Review Focus

- Stat-band and sale/respawn violations → content test keyed by the Task 0 ledger and zone band, not a generic schema tier field.
- Behavior-budget violations (two signature tricks, no bar-switch pressure) → content test plus sim bar-switch per row.
- Rule budget: 7 shipped rules + authored rows must stay ≤96; one-shot rows beyond index 31 must fire via the 96-bit mask.
- Keystones: unique ids 10–12, drop-only, never refined, never Cargo/Hoard primary, names resolved.
- Text/UI: 52 journal keys and 5 legends reachable; no dead `legend.*`; paging preserves selection/viewed state.
- Encounter tables: weights sum to 100 per zone/phase; Named day-weighted; rare bleed ≤10%; `MAX_ENCOUNTER` 24 per bucket.
- Material sources: every material 1–7 has a T2–T4 source; Lum/Glass rare source in each band.
- Fallback parity: loaded `data.z98` == generated fallback for every table field; zones 3–8 are not empty in fallback.
- Sims: all 33 rows, all five boss variants report, no representative-only escape.

---

### Task 0: Preflight

- [ ] Baseline `TIER_M12 PASS 164/0` and record compiler md5. Draft the authoring ledger in NOTES.md: 33 rows, exact ids 20–52 and load-order indices 19–51; per-tier 5 commons + 1 Named + 5 rares; names ≤24 ASCII; family/role/zone/phase; stats, subdue, sale, respawn; keystones 10–12; grudge family/kind/value; counter_tool; rule count; material-source table; text count 92; 5 legends; sim loadouts. STOP-present the complete ledger (names, ids, zones, keystones, legend decision) before authoring. Commit `example(undersanded): M13 preflight`.

### Task 1: Runtime and schema enablement

- [ ] `def.zig`: `rule_consumed: [3]u32`; `NAV_LEGENDS=29`. `behavior.ruleFire`: word/bit indexing for bits 0–95; `fight.zig` resets all three words; `ruletest` covers 31, 32, 95. `items.isKeystone` recognises 8–12 and `partName` names them; `fight_rules.effectiveArmorPct` uses `cdef.grudge_value` for `F_GRUDGE_ARMOR` (Tunisteel 30). `data_schema.textKeyKnown`: journal 1–56, legend 1–5. `creatures_t1.defAt` indexes `DEFS`; `tables_t1.fallbackRows` returns `fallback.ENCOUNTERS[zone][phase]` for all 12 zones; `data_fallback` remains all-zone. Add `--def N`, `--speed`, `--precision`, `--tool`, `--boss`, `--variant` plumbing in `undtool`/`sim` (execution in Task 5). Tests stay green with the 19-row prefix. Commit `example(undersanded): M13 runtime enablement`.

### Task 2: T2–T4 creature rows + rules

- [ ] Append 33 rows after index 18 per the ledger: T2 ids 20–30, T3 31–41, T4 42–52; never reorder. Add rules, drops, keystones 10–12, grudge rows/values, counter_tool. Regenerate `fallback_rows.zig` with `undtool --emit-fallback`; loaded and fallback agree for defs/rules. Update `defCount`/`DEFS` count assertions; add `m13_content_test.zig` pinning every scalar to the ledger, unique rares per band, behavior budget, keystones, grudge kinds/values, counter_tool. Keep T1 expectations pinned. Commit `example(undersanded): T2-T4 creature rows + rules`.

### Task 3: Z4–Z8 encounters + text + journal/legends UI

- [ ] Add Z4–Z8 weight rows (sum 100 per phase, Named day-weighted, rare bleed ≤10%). Author `journal.20..52`, `legend.3..5`, `zone.4..8`; total text 92. Update `data_load_test`/`data_content_test`/`defs_golden`. Journal list pages 19 per page with `[`/`]`, `Page n/N`; `1-9/a-j` select within the page; `[L]egends` opens `NAV_LEGENDS`; `renderLegends` shows all five entries; `Esc` returns. Update journal/nav/screens tests and goldens. Regenerate fallback again after encounters. Commit `example(undersanded): Z4-Z8 tables + T2-T4 text`.

### Task 4: Economy re-derivation + source coverage

- [ ] Update `tests/fixtures/economy_full.md`: full-game material-source table, sale ladder, hunt counts by band, 111+2 unchanged. Add source-coverage test (every material 1–7 has a T2–T4 source; Lum/Glass rare source in each band). Commit `example(undersanded): full-game economy re-derivation`.

### Task 5: Per-tier and boss sims

> **M13.1 inserted:** this task's naive-policy gate is superseded by
> `2026-11-25-undersanded-m13.1-playability-balance-plan.md`. Run M13.1
> Tasks 0–2 (prepared gate) before Task 6; use M13.1 Task 3/4 for any
> residual rows. No content/mechanic is cut.

- [ ] Run every T2–T4 row at `--sim 200`, seeds 0–15, with the pinned loadouts. Assert per-row action gates (T2 ≤12, T3 ≤14, T4 ≤15), ascent ≤15%, bar-switch >0. Add `--boss` policy: always Strike (Restrain disabled), `boss.startBoss`, Steel Plate active, Armor variant; Hull150 and Hull200; seeds 0–15; count kill+overkill. Gate ≥50% / ≥90%; record all five variants as report-only. Record numbers in NOTES. Commit `example(undersanded): tier sims`.

### Task 6: `tier_m13_content.sh`

- [ ] Tier nests `tier_m12_audio.sh`; includes Tasks 1–5 tests, full 52-row load, fallback parity, `--emit-fallback` byte-equal diff, source coverage, all count/golden checks, and the sim gates. Non-vacuous; native only. Run PASS. Commit `example(undersanded): M13 content tier`.

**Gate:** 52-row roster loads; all T2–T4 rows pass sim gates; boss feasibility passes; every material obtainable; goldens green; no prior tier regression.

### Task 7: Next-milestone amendment review (M14)

- [ ] Read `2026-11-12-undersanded-m14-t234-assets-plan.md`; verify the frozen family→base map and that every M13 row has a recolor/base assignment; record amendment or “no amendment needed” in NOTES.md.
