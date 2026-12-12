# undersanded M14 — Tier-2–4 assets — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Art for the full game: 33 T2–T4 recolors using the frozen family→base map, the 5 new zone backgrounds (`bg_z4`–`bg_z8`), full-game resident-budget + disk budget met with on-demand background loading verified. No new bases, no new creature overlays.

**Architecture:** Same M10 policy (palette locked, SVG→`.ZSP` via **transitory uncommitted** conversion, Z98 `--validate-assets`, manifest). No committed converter (P19). **Frozen family→base map (spec §21.1):** Eel→eel00, Tuna→tuna00, Crab→crab00, Jelly→jelly00, Ray→ray00, Angler→angler00, Kelp→crab00, Squid→squid00, Barnacle→barn00, Wrasse→wrasse00, Perch→tuna00, Anemone singletons→anem00. **No new bases anywhere in T2–T4**; a rare's "unique silhouette" is its family-base recolor (D1 recolor-only; boat cosmetic overlays are separate). Backgrounds load on demand in `assets.zig`; only the current zone's decoded pixel buffer is resident.

**Tech Stack:** Z98 validator + decoder, M9 blit path; transitory (uncommitted) conversion at authoring time only.

**Spec:** `docs/superpowers/specs/2026-11-12-undersanded-design.md` §30 (palette, pipeline, background rules, manifest), §35 (resident sprite arena; per-bg ≤120 KB encoded; disk RLE demo ≤400 KB / full ≤750 KB), §21.1/§21.6, §36 (M14 row), §38 P35.

**Sequence:** PREVIOUS: `2026-11-12-undersanded-m13-t234-content-plan.md`. NEXT: `2026-11-12-undersanded-m15-balance-plan.md`.

## Global Constraints

**Test model (spec §26, binding):** tiers run natively — `undtool.nix` (COMMAND.COM-analogue console) + native test drivers are the FAST gate; Wine/DD7/DSound probes are SLOW evidence only, never the gate; operator hardware is M16-only. Logic goldens must be runnable in CI without Wine.

As prior. Palette still locked (§30 anchors — no new hexes). 8.3 names (`bg_z4`…`bg_z8`). Background discipline: banded depth, ≤8 unique colours, flat areas, ≤120 KB encoded each. Style set must still hold across **all** assets after the additions (side-by-side review).

**Exact full-game ledger (binding):** **31 A rows** (26 existing + `bg_z4..bg_z8` appended at A indices 26–30; existing indices unchanged) + **45 V rows** (12 existing + 33 rows for def ids 20–52) + `F font8x16` = 1. There are **48 recolor LUTs total**: 45 V LUTs + 3 boat-paint LUTs. Do not call the 48 a count of V rows.

**Resident budget formula (binding; D2):** `resident_indexed = sum(w*h over non-bg A rows) + max(w*h over all bg A rows)`; `all_lut_bytes = 512*(A_COUNT+V_COUNT) + 3*512`; `resident_total = resident_indexed + all_lut_bytes`. Assert `resident_indexed <= 1,382,400` and `resident_total <= 2,097,152`. The old "sum every A row" formula is retired because a full 10-background set is over the cap while only one background is resident.

**Demo/full disk accounting:** demo = the original 26 A names; full = all 31 A names. Both encoded totals are computed from the one full manifest. Assert demo ≤400 KB and full ≤750 KB.

## File Structure

- `examples/z98/undersanded/assets/` — +`bg_z4.svg`…`bg_z8.svg`, their `.zsp` outputs, `assets.man` A/V rows.
- `examples/z98/undersanded/assets.zig` — `A_COUNT=31`, `V_COUNT=45`, append `bg_z4..bg_z8` to `A_NAMES` at 26–30, extend `isBackgroundA`, map zone 3–7 → `bg_z4..bg_z8`; loader stays I/O-free for renderers.
- `examples/z98/undersanded/loop_gfx.zig` — already calls `assets.ensureBackgroundZone(g.exp.zone)`; only touch if ordering changes.
- `examples/z98/undersanded/validate_assets.zig` — exact 31 A / 45 V / F ledger, resident budget formula, def coverage 1–52.
- `examples/z98/undersanded/tests/validate_assets_test.zig`, `tests/assets_golden_test.zig`, `tests/art_test.zig` — extend ledger/background matrix; no weakening.
- `examples/z98/undersanded/tests/tier_m10_assets.sh` — update exact counts/budget values and keep P19/Python checks.
- `examples/z98/undersanded/tests/tier_m13_content.sh` — unchanged; M14 tier nests it.
- `examples/z98/undersanded/tests/tier_m14_assets.sh` — new full-game tier (pure Z98/shell; assert no Python).

## Review Focus

- Background budget blowouts → Z98 validator hard-fails >120 KB encoded; resident + full disk accounting both asserted.
- Resident-set leaks (two backgrounds resident → arena overrun) → one-buffer identity + hashes across dock→Z1→…→Z8→boss.
- Recolor mapping errors (wrong ramp for family/variant) → exact Task 0 matrix + validator V ledger; every target ramp is in the base's allowed list and `to_ramp != from_ramp`.
- Style drift in new SVGs → side-by-side review sign-off with the M10 set (attestation + evidence recorded in NOTES).
- Zone→background binding off-by-one (Z4↔bg_z4 … Z8↔bg_z8, D↔bg_d, dock↔bg_dock) → binding test.
- Full ledger drift (A 31 / V 45 / F 1) → validator + M10 tier + M14 tier all pin the same counts.

---

### Task 0: Preflight — matrix, ledger, budget

- [ ] From the M13 ledger compute the **exact 33-row matrix**: every def id 20–52 → base silhouette, `from_ramp` (the base header ramp), and `to_ramp` (one allowed non-identity ramp; no new base, no new overlay). Record the full matrix in `NOTES.md`; STOP if any row cannot be expressed.
- [ ] Pin the full ledger (31 A / 45 V / 1 F; A indices 26–30 are `bg_z4..bg_z8`), the 48-LUT accounting (45 V + 3 paint), the resident budget formula, and demo/full subsets. Confirm baseline `TIER_M13 PASS 158/0`.
- [ ] Record the P35 rulings (D1 recolor-only, D2 resident budget, D3 Task 0 matrix) and the exact file list. No asset pixels/code changes in this task. Commit `example(undersanded): M14 preflight`.

### Task 1: Backgrounds `bg_z4`–`bg_z8` + A ledger + resident budget

- [ ] Author 5 SVGs (640×300, banded, ≤8 colours) per §30 discipline + §21.6 zone identity (Kelp Basin, The Shelf, Wreck Line, The Hollow, The Trench). Convert (transitory) + validate.
- [ ] Append A rows at indices 26–30; update `assets.zig`, `validate_assets.zig`, validator/golden tests, and `tier_m10_assets.sh` to the temporary 31 A / 12 V state; switch the validator/tier to the resident budget formula; update `art_test` one-resident matrix to include zones 3–7.
- [ ] Run `TIER_M10` and the focused tests. Commit `example(undersanded): Z4-Z8 backgrounds + resident budget`.

### Task 2: T2–T4 recolors + final manifest

- [ ] Add exactly 33 V rows (`id20`…`id52`) using the Task 0 matrix; no new pixels. Set `V_COUNT=45`; extend `EXPECTED_V`, `def_count` coverage to ids 1–52, and the runtime/validator ledger tests; update `tier_m10_assets.sh` to final 31 A / 45 V / 1 F and 48-LUT accounting.
- [ ] Run `TIER_M10`, `TIER_M13`, and focused tests; verify every def 20–52 resolves via `spriteForDef` and every target ramp is allowed. Commit `example(undersanded): T2-T4 recolors`.

### Task 3: `tier_m14_assets.sh`

- [ ] Tier: full-manifest validation; resident budget; demo/full disk accounting; zone-binding test; one-resident matrix; ledger 31/45/1; goldens that must not drift (art/terminal) unchanged; M10 tier updated values; style sign-off recorded (NOTES attestation + side-by-side evidence). Nest `TIER_M13`. Non-vacuous; run from root and `/tmp`. Commit `example(undersanded): M14 assets tier`.

**Gate:** full-game asset budget met; on-demand background loading verified; style set holds; no new base/overlay.

### Task 4: Next-milestone amendment review (M15)

- [ ] Read `2026-11-12-undersanded-m15-balance-plan.md`; judge sim/telemetry sufficiency for full-run balance (per-zone encounter metrics, dead-day detection). Amendment or "no amendment needed" in NOTES.md.
