> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# UNDERSANDED — full-game economy projection (spec §17, §21.5)

Projection only: no runtime numbers are defined here. The §17 boat table is
binding. The T2–T4 source rows are the M13 re-derivation; M15 measured pacing
(P43, below). The boat is global: **111 materials + Steel Fins ×2** across the
whole run.

## §17 boat completion — all five axes to T3

| Material | Total | Parts at E3 | T1 sources |
| :--- | --: | --: | :--- |
| Chitin | 19 | Shell Chip ×7 | all T1 commons |
| Steel Plate | 6 | Plate Scrap ×2 | Steel Tuna, Rust Tuna, Tunisteel |
| Gland | 21 | Gland Sac ×7 | Eel, Electric Eel, Mileel, Anemone |
| Luminescence | 5 | Glow Polyp ×3 | Lantern-Jelly, Ghost-Ray, Angler (rare) |
| Brine | 26 | Brine Vial ×9 | Brine Jelly; Lantern-Jelly, Ghost-Ray, Squid, Angler |
| Coral | 26 | Coral Bud ×9 | Kelp Crab, Barnacle; Coral Crab, Wrasse |
| Glass | 8 | Glass Pane ×4 | Squid, Wrasse (rare) |
| **Total** | **111** | **41 parts** + Steel Fins ×2 | |

Parts at E3 use the real yields (commons 3/part, deep 2/part, rounded up per
material): `ceil(19/3)+ceil(6/3)+ceil(21/3)+ceil(5/2)+ceil(26/3)+ceil(26/3)+
ceil(8/2) = 7+2+7+3+9+9+4 = 41`.

## Measured S3 and full-run close (M15 Task 3, P43)

**CASUAL, seeds 0–15, `--days-cap 10000`:** 16/16 runs completed 100%. S3 is
the measured CASUAL median, not a §17 planning prior:

| Quantity | Measured value |
| :--- | --: |
| Completed 100% | 16 / 16 |
| Boat T3 median (range) | **562.5 days** (253–1387) |
| 100% median (range) | **1956 days** (1402–7155) |
| Dead days / max gap phases | 0 / 0 |

**AGGRESSIVE is report-only:** 0/16 runs reach boat T3 at the 10,000-day cap
(boat state mostly `3,2,3,3,3`; Steel Fins income 0 on 13/16). This is a policy
limitation, not a data failure, and AGGRESSIVE is not an S3 source or gate.

**Arithmetic close (CASUAL, seeds 0–15).** Every completed run spends exactly
the §17 boat total: 111 materials + Steel Fins ×2. Aggregate spend over the 16
runs is 1,776 = 16 × 111 (ids 1–7: 304, 96, 336, 416, 416, 80, 128), and Steel
Fins (part 9) income is positive on every seed (2–14). Measured aggregate
material income is positive for every material 1–7 and zero seed-runs:
id 1 27,891 · id 2 21,062 · id 3 21,336 · id 4 8,261 · id 5 17,128 ·
id 6 5,561 · id 7 2,667. Keystone parts 8–12 are report-only and do not enter
the boat close.

## §21.5 full-game material sources (M13 re-derivation)

The boat cost stays fixed. Every material 1–7 keeps its T1 source above and
gains at least one T2–T4 source; no material becomes unobtainable. IDs are
creature ids 20–52; load-order indices are 19–51. The native
`material_sources_t2_t4_deep_rare_each_band` case derives this coverage from
the loaded `data.z98` rows and drop tables, not from this prose.

| Material | Part | T2 sources (Z4–Z5) | T3 sources (Z6–Z7) | T4 sources (Z8) |
| :--- | --: | :--- | :--- | :--- |
| Chitin | 1 | 20 Chitin Wrasse; 21 Kelp Jelly; 22 Sunken Barnacle; 24 Rust Ray; 25 Hollowmaw | 31 Trench Eel; 32 Abyssal Tuna; 33 Sunken Crab; 34 Hollow Jelly; 40 Bone Barnacle | 42 Hadal Eel; 43 Trench Tuna; 44 Hollow Crab; 51 Obsidian Barnacle |
| Steel Plate | 2 | 23 Coral Perch; 24 Rust Ray; 28 Glass Fang; 29 Trench Wrasse | 32 Abyssal Tuna; 35 Pale Squid; 38 Ember Angler | 43 Trench Tuna; 46 Pressure Perch; 51 Obsidian Barnacle |
| Gland | 3 | 25 Hollowmaw; 28 Glass Fang | 31 Trench Eel; 36 Gloomspine; 38 Ember Angler | 42 Hadal Eel; 45 Deep Jelly; 47 Duskcrown; 50 Sunless Angler |
| Brine | 4 | 21 Kelp Jelly; 23 Coral Perch; 27 Neon Veil-Jelly; 30 Sunken Ghost-Ray | 34 Hollow Jelly; 35 Pale Squid; 37 Void Ray; 39 Mirror Squid | 45 Deep Jelly; 46 Pressure Perch; 48 Starfall Ray; 49 Voidglass Squid |
| Coral | 5 | 20 Chitin Wrasse; 22 Sunken Barnacle; 26 Abyssal Kelp-Crab; 29 Trench Wrasse | 33 Sunken Crab; 36 Gloomspine; 40 Bone Barnacle; 41 Drowned Kelp | 44 Hollow Crab; 47 Duskcrown; 51 Obsidian Barnacle; 52 Trenchcrown |
| Luminescence | 6 | 27 Neon Veil-Jelly (rare); 30 Sunken Ghost-Ray (rare) | 37 Void Ray (rare); 41 Drowned Kelp (rare) | 48 Starfall Ray (rare); 50 Sunless Angler (rare); 52 Trenchcrown (rare) |
| Glass | 7 | 26 Abyssal Kelp-Crab (rare); 29 Trench Wrasse (rare) | 39 Mirror Squid (rare) | 49 Voidglass Squid (rare); 52 Trenchcrown (rare) |

### Sale-price ladder (spec §21.3)

| Tier band | Sale range | Common average | Rare average | Common sales for 2,100 |
| :--- | :--- | --: | --: | --: |
| T1 | 10–70 | 24 | ≈58 | ≈88 |
| T2 | 20–80 | 26 | 64 | ≈81 |
| T3 | 30–90 | 39 | 76 | ≈54 |
| T4 | 40–100 | 54 | 93 | ≈39 |

The T2–T4 envelope is **20–100 coins**. Sale prices rise with tier, so
cosmetic completion needs fewer common sales in late bands (≈88 at T1 →
≈39 at T4). Rare sales and Oxygen accelerate this. The old **≈3 in-game
months** full-100% figure is a historical §17 planning prior, not a gate; the
measured 100% median is **1956 days** (CASUAL, seeds 0–15, above).

### Hunt-count estimates by band

Historical §17 planning estimates, not sims and not gates (M15 measured S3
above). The boat needs 41 E3 parts / 111 materials. Authored subdue drops
average about 4.6–5.8 parts per hunt; the ranges add headroom for off-material
parts, E0–E4 expertise refining, and deep loss below E5.

| Band | Typical subdue parts | Boat hunts (111 materials) | Cosmetic common sales |
| :--- | --: | --: | --: |
| T1 | ~4.6 (3–6) | ~12–15 | ≈88 |
| T2 (Z4–Z5) | ~4.8 (3–7) | ~11–14 | ≈81 |
| T3 (Z6–Z7) | ~4.9 (4–7) | ~11–14 | ≈54 |
| T4 (Z8) | ~5.8 (4–8) | ~10–13 | ≈39 |

**Historical full-run estimate (not a gate):** ~11–14 hunts to max the boat
when the run mixes T2–T4 sources (T1 stays the tutorial fallback), plus ≈39–81
common sales for the 2,100-coin cosmetic set depending on the band mix. Dock
phases are additional; the measured S3 above (CASUAL median 562.5 d to boat T3,
1956 d to 100%) is the day-count result.

### Deep sources per band

Luminescence (Glow Polyp) and Glass (Glass Pane) stay rare-only. Each band
keeps at least one rare source (the source table above lists them all):

| Band | Luminescence rare sources | Glass rare sources |
| :--- | :--- | :--- |
| T2 (Z4–Z5) | Neon Veil-Jelly (27); Sunken Ghost-Ray (30) | Abyssal Kelp-Crab (26); Trench Wrasse (29) |
| T3 (Z6–Z7) | Void Ray (37); Drowned Kelp (41) | Mirror Squid (39) |
| T4 (Z8) | Starfall Ray (48); Sunless Angler (50); Trenchcrown (52) | Voidglass Squid (49); Trenchcrown (52) |

Deep parts remain renewable and are never tool/upgrade costs beyond the fixed
boat, so the §17 totals (111 + 2) close for a full run.

## Pacing summary (measured S3, P43)

| Quantity | Value |
| :--- | --: |
| Boat materials | 111 |
| Steel Fins | 2 |
| Parts at E3 | 41 |
| Cosmetics (coins) | 2,100 |
| CASUAL completion | 16/16 seeds |
| Boat T3 median (range) | **562.5 days** (253–1387) |
| 100% median (range) | **1956 days** (1402–7155) |
| Dead days / max gap | 0 / 0 |
| AGGRESSIVE boat T3 | 0/16, report-only |

The §17 fast-run priors (≈21-day boat, ≈73-day cosmetics, ≈3-month 100%) are
historical planning estimates, not gates. The measured CASUAL medians above are
the S3 target; AGGRESSIVE is report-only and not an S3 source.

