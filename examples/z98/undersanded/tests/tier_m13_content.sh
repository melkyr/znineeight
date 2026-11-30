#!/bin/sh
# tier_m13_content.sh — UNDERSANDED M13 full-roster content acceptance tier
# (plan 2026-11-12-undersanded-m13-t234-content-plan Task 6; spec §21, §25.2,
# §25.6, §25.9, §25.10, §38 P33/P34).
#
# FAST, native only (no Wine gate):
#   * nest tier_m12_audio.sh and require TIER_M12 PASS plus the nested
#     TIER_M10.1 and TIER_M10 summaries (no prior tier regression)
#   * build/run the M13 content drivers (m13_content_test, data_content_test,
#     data_load_test, content_test, sim_policy_test, sim_test) and the affected
#     Task 1/Task 3 drivers (ruletest_test, tools_test, grudge_test,
#     journal_test, nav_test, help_test) with -fsafe -W -osl +
#     build_target.sh linux; assert exact PASS lines, rc 0, no `FAIL - ` line,
#     and every M13 case name by name (roster/ledger/rules/keystones/grudges/
#     encounters/text, 52-row load, fallback parity, source coverage)
#   * build undtool_native.zig and byte-compare `--dump-defs data.z98` with the
#     committed defs_golden.txt; assert 52 creature rows, dump determinism, and
#     a missing arg exits 2
#   * run `--emit-fallback` twice: output must be deterministic and
#     byte-identical to the checked-in fallback_rows.zig (loaded/fallback
#     parity); a mutated COPY of a committed golden/fallback must be rejected
#     by the same cmp (non-vacuity; committed files are never modified)
#   * run the prepared M13.1 sim gate (tests/m13_sim_gate.sh) and require
#     M13_SIM PASS (all T2-T4 rows + boss feasibility + bar rule)
#
# Env: ZIG       compiler (default /tmp/seed151_build/zig1_5_clean)
#      OUT       scratch dir (default /tmp/undersanded_m13_content_tier)
#      M12_TIER  nested M12 tier path override
#      SIM_GATE  prepared M13 sim gate path override
#
# Run from anywhere (paths resolved from this script). Exits non-zero on any
# FAST failure and prints `TIER_M13 PASS <n> passed / <m> failed`.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UNDDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$UNDDIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
OUT="${OUT:-/tmp/undersanded_m13_content_tier}"
TESTS="examples/z98/undersanded/tests"
FIXTURES="$UNDDIR/tests/fixtures"
DATA="$UNDDIR/data.z98"
DEFS_GOLDEN="$FIXTURES/defs_golden.txt"
FALLBACK="$UNDDIR/fallback_rows.zig"
M12_TIER="${M12_TIER:-$SCRIPT_DIR/tier_m12_audio.sh}"
SIM_GATE="${SIM_GATE:-$SCRIPT_DIR/m13_sim_gate.sh}"

PASSES=0
FAILS=0
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
indent() { while IFS= read -r line; do printf '       %s\n' "$line"; done; }

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/seed151_build"
    exit 1
fi
if [ ! -f "$DATA" ] || [ ! -f "$DEFS_GOLDEN" ] || [ ! -f "$FALLBACK" ]; then
    echo "FAIL: M13 input missing ($DATA, $DEFS_GOLDEN, $FALLBACK)"
    exit 1
fi
if [ ! -f "$M12_TIER" ] || [ ! -f "$SIM_GATE" ]; then
    echo "FAIL: M13 gate missing ($M12_TIER, $SIM_GATE)"
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"
cd "$ROOT" || exit 1

# ---------------------------------------------------------------------------
# FAST 1: nested M12 tier (M12 -> M10.1 -> M10 -> ... -> M1)
# ---------------------------------------------------------------------------
echo "== FAST: M12 regression (tier_m12_audio.sh) =="
M12LOG="$OUT/tier_m12.log"
if ZIG="$ZIG" OUT="$OUT/m12" sh "$M12_TIER" >"$M12LOG" 2>&1; then
    pass_case "tier_m12_audio.sh green (M12 + M10.1 -> M1)"
else
    fail_case "tier_m12_audio.sh failed (see $M12LOG)"
fi
tail -10 "$M12LOG" | indent
if grep -q '^TIER_M12 PASS ' "$M12LOG" && ! grep -q '^TIER_M12 FAIL ' "$M12LOG"; then
    pass_case "tier_m12_audio summary PASS"
else
    fail_case "tier_m12_audio summary missing/FAIL"
fi
M12_M101LOG="$OUT/m12/tier_m101.log"
if [ -f "$M12_M101LOG" ] \
    && grep -q '^TIER_M10\.1 PASS ' "$M12_M101LOG" \
    && ! grep -q '^TIER_M10\.1 FAIL ' "$M12_M101LOG"; then
    pass_case "nested tier_m101_ux summary PASS"
else
    fail_case "nested tier_m101_ux summary missing/FAIL (see $M12_M101LOG)"
fi
M12_M10LOG="$OUT/m12/m101/tier_m10.log"
if [ -f "$M12_M10LOG" ] \
    && grep -q '^TIER_M10 PASS ' "$M12_M10LOG" \
    && ! grep -q '^TIER_M10 FAIL ' "$M12_M10LOG"; then
    pass_case "nested tier_m10_assets summary PASS"
else
    fail_case "nested tier_m10_assets summary missing/FAIL (see $M12_M10LOG)"
fi
if grep -q '^[[:space:]]*FAIL - ' "$M12LOG"; then
    fail_case "tier_m12_audio reported a FAIL line"
else
    pass_case "tier_m12_audio reports no failing-case lines"
fi

# ---------------------------------------------------------------------------
# FAST 2: M13 content + policy drivers (-fsafe -W clean, PASS, rc 0, no FAIL)
# ---------------------------------------------------------------------------
echo "== FAST: M13 content and policy drivers =="
run_driver() {
    t="$1"
    td="$OUT/$t"
    mkdir -p "$td"
    if ! "$ZIG" -fsafe -W -osl --output-dir "$td" "$TESTS/$t.zig" \
        >"$td/zig.log" 2>&1; then
        fail_case "$t -fsafe -W compile failed (see $td/zig.log)"
        tail -20 "$td/zig.log" | indent
        return
    fi
    pass_case "$t -fsafe -W compile clean"
    if ! sh "$td/build_target.sh" linux "$td/$t" >"$td/build.log" 2>&1; then
        fail_case "$t native link failed (see $td/build.log)"
        tail -20 "$td/build.log" | indent
        return
    fi
    pass_case "$t built natively (build_target.sh linux)"
    timeout 300 "$td/$t" >"$td/run.log" 2>&1
    rc=$?
    indent <"$td/run.log"
    if [ "$rc" -eq 0 ] && grep -qx "$t PASS" "$td/run.log" \
        && ! grep -q '^FAIL - ' "$td/run.log"; then
        cases="$(grep -c '^ok - ' "$td/run.log")"
        pass_case "$t PASS (exit 0; $cases cases)"
    else
        fail_case "$t did not pass (rc=$rc; see $td/run.log)"
    fi
}

require_case() {
    log="$1"
    case_name="$2"
    if [ -f "$log" ] && grep -qx "ok - $case_name" "$log"; then
        pass_case "$(basename "$(dirname "$log")"): $case_name"
    else
        fail_case "$(basename "$(dirname "$log")"): $case_name missing/failed"
    fi
}

DRIVERS="m13_content_test data_content_test data_load_test content_test
    sim_policy_test sim_test ruletest_test tools_test grudge_test
    journal_test nav_test help_test"
for t in $DRIVERS; do
    run_driver "$t"
done

M13_LOG="$OUT/m13_content_test/run.log"
for c in roster_52_ids_20_52_load_order rows_match_ledger_scalars \
    rules_match_ledger rule_budget_52_with_oneshots_beyond_31 \
    keystones_10_12_named_drop_only grudge_fields_match_ledger \
    unique_rares_each_t2_t3_t4_band behavior_budget_one_signature_pressure \
    names_unique_ascii_max24 z4_z8_encounter_tables text_keys_92; do
    require_case "$M13_LOG" "$c"
done

CONTENT_LOG="$OUT/data_content_test/run.log"
for c in shipped_data_loads shipped_data_validates_clean defs_52 rules_52 \
    tools_7 upgrades_15 cosmetics_12 \
    encounters_z1_day_sum_100 encounters_z1_night_sum_100 \
    encounters_z2_day_sum_100 encounters_z2_night_sum_100 \
    encounters_z3_day_sum_100 encounters_z3_night_sum_100 \
    encounters_z4_day_sum_100 encounters_z4_night_sum_100 \
    encounters_z5_day_sum_100 encounters_z5_night_sum_100 \
    encounters_z6_day_sum_100 encounters_z6_night_sum_100 \
    encounters_z7_day_sum_100 encounters_z7_night_sum_100 \
    encounters_z8_day_sum_100 encounters_z8_night_sum_100 \
    encounters_z4_z8_phases_populated text_count_92 zones_12_cost_ladder \
    zone8_boss_only boss_row_fields material_sources_t2_t4_deep_rare_each_band \
    manual_1_present_nonempty; do
    require_case "$CONTENT_LOG" "$c"
done

LOAD_LOG="$OUT/data_load_test/run.log"
for c in load_data_matches_fallback text_paragraphs_and_hash_prose \
    text_crlf_strips_cr text_two_space_continuation \
    text_duplicate_key_rejected fallback_rows_all_zones \
    text_wide_vocabulary_accepted text_journal_57_rejected \
    text_legend_6_rejected rule_badref_records_line \
    dump_defs_golden_byte_exact reject_unknown_section_line \
    reject_unknown_key_line reject_non_format2_header_line \
    bad_field_leaves_tables_untouched override_visible_only_after_install; do
    require_case "$LOAD_LOG" "$c"
done

BASE_CONTENT_LOG="$OUT/content_test/run.log"
for c in creature_names_nonempty_unique_24 creature_masks_match_s14_2 \
    creature_drops_match_s14_4 boss_row_pins_s14_2_fields \
    creature_scalars_match_s14_2 tools_match_s10 upgrades_match_s11 \
    cosmetics_match_s11 encounters_match_s13 zones_and_zone_d_match_s12 \
    tables_size_within_budget; do
    require_case "$BASE_CONTENT_LOG" "$c"
done

POLICY_LOG="$OUT/sim_policy_test/run.log"
for c in counter_tool_mapping loadout_tool_kinds shell_brine_subdue \
    shell_without_brine_strike lure_equip_then_effect sonar_equip_then_effect \
    phasing_phase_solid kill_subdue_boundary resist_guard modal_attempt \
    default_sim_unchanged; do
    require_case "$POLICY_LOG" "$c"
done

SIM_LOG="$OUT/sim_test/run.log"
for c in default_shell_base default_phasing_base prepared_policy modal_attempt \
    option_defaults_preserve hull_loadout integer_math; do
    require_case "$SIM_LOG" "$c"
done

TOOLS_LOG="$OUT/tools_test/run.log"
for c in plate_negates_armor_60_to_100 brine_net_ignores_shell_50_to_100 \
    coral_shield_electric_eel_discharge_zero pressure_hook_blocks_flee \
    speed_precision_loadout_applied; do
    require_case "$TOOLS_LOG" "$c"
done

GRUDGE_LOG="$OUT/grudge_test/run.log"
for c in grudge_res_raises_res_and_max grudge_armor_30_plate_100 \
    non_grudge_family_unaffected game_start_fight_applies_grudge; do
    require_case "$GRUDGE_LOG" "$c"
done

JOURNAL_LOG="$OUT/journal_test/run.log"
for c in zone_flavour_render content_text_keys legends_view_all_five; do
    require_case "$JOURNAL_LOG" "$c"
done

NAV_LOG="$OUT/nav_test/run.log"
require_case "$NAV_LOG" "journal_paging_legends"

HELP_LOG="$OUT/help_test/run.log"
require_case "$HELP_LOG" "help_page_map"

# ---------------------------------------------------------------------------
# FAST 3: native undtool, 52-row dump golden, fallback parity + non-vacuity
# ---------------------------------------------------------------------------
echo "== FAST: native undtool + 52-row defs golden + fallback parity =="
NATIVE="$OUT/native"
mkdir -p "$NATIVE"
NATIVE="$(cd "$NATIVE" && pwd)"
NIX="$NATIVE/undtool.nix"
NIX_OK=0
if "$ZIG" -fsafe -W -osl --output-dir "$NATIVE" \
    examples/z98/undersanded/undtool_native.zig >"$OUT/undtool_compile.log" 2>&1; then
    pass_case "undtool_native.zig -fsafe -W compile clean"
    if sh "$NATIVE/build_target.sh" linux "$NIX" >"$OUT/undtool_link.log" 2>&1; then
        pass_case "undtool.nix built natively (build_target.sh linux)"
        NIX_OK=1
    else
        fail_case "undtool.nix native link failed (see $OUT/undtool_link.log)"
        tail -20 "$OUT/undtool_link.log" | indent
    fi
else
    fail_case "undtool_native.zig compile failed (see $OUT/undtool_compile.log)"
    tail -20 "$OUT/undtool_compile.log" | indent
fi

if [ "$NIX_OK" -eq 1 ]; then
    timeout 120 "$NIX" --dump-defs "$DATA" >"$OUT/defs1.txt" 2>"$OUT/defs1.err"
    DEFS_RC=$?
    DEFS_ROWS="$(grep -c '^id=.*name_len=' "$OUT/defs1.txt" || true)"
    if [ "$DEFS_RC" -eq 0 ] && [ "$DEFS_ROWS" -eq 52 ]; then
        pass_case "--dump-defs data.z98 exits 0 with the full 52-row roster"
    else
        fail_case "--dump-defs data.z98 did not load 52 rows (rc=$DEFS_RC, rows=$DEFS_ROWS)"
        sed 's/^/       /' "$OUT/defs1.err"
    fi
    if cmp -s "$OUT/defs1.txt" "$DEFS_GOLDEN"; then
        pass_case "--dump-defs data.z98 byte-identical to defs_golden.txt"
    else
        fail_case "--dump-defs data.z98 differs from defs_golden.txt"
        diff -u "$DEFS_GOLDEN" "$OUT/defs1.txt" 2>/dev/null | indent
    fi
    timeout 120 "$NIX" --dump-defs "$DATA" >"$OUT/defs2.txt" 2>"$OUT/defs2.err"
    DEFS2_RC=$?
    if [ "$DEFS2_RC" -eq 0 ] && cmp -s "$OUT/defs1.txt" "$OUT/defs2.txt"; then
        pass_case "--dump-defs rerun is byte-identical"
    else
        fail_case "--dump-defs rerun differs (rc=$DEFS2_RC)"
    fi
    timeout 120 "$NIX" --dump-defs >"$OUT/defs_missing.out" \
        2>"$OUT/defs_missing.err" </dev/null
    MISSING_RC=$?
    if [ "$MISSING_RC" -eq 2 ] \
        && grep -qF -- '--dump-defs needs a file path' "$OUT/defs_missing.err"; then
        pass_case "--dump-defs missing arg exits 2 with the path diagnostic"
    else
        fail_case "--dump-defs missing arg did not exit 2 with a diagnostic (rc=$MISSING_RC)"
    fi

    # --emit-fallback reads data.z98 beside the tool, exactly as M9 did.
    cp "$DATA" "$NATIVE/data.z98"
    EMIT_A="$OUT/fallback_a"
    EMIT_B="$OUT/fallback_b"
    mkdir -p "$EMIT_A" "$EMIT_B"
    if ( cd "$NATIVE" && timeout 120 ./undtool.nix --emit-fallback "$EMIT_A" ) \
        >"$OUT/fallback_a.err" 2>&1; then
        pass_case "--emit-fallback ran natively"
    else
        fail_case "--emit-fallback failed (see $OUT/fallback_a.err)"
        indent <"$OUT/fallback_a.err"
    fi
    if ( cd "$NATIVE" && timeout 120 ./undtool.nix --emit-fallback "$EMIT_B" ) \
        >"$OUT/fallback_b.err" 2>&1; then
        pass_case "--emit-fallback rerun ran natively"
    else
        fail_case "--emit-fallback rerun failed (see $OUT/fallback_b.err)"
        indent <"$OUT/fallback_b.err"
    fi
    rm -f "$NATIVE/data.z98"

    if cmp -s "$EMIT_A/fallback_rows.zig" "$EMIT_B/fallback_rows.zig"; then
        pass_case "--emit-fallback output is deterministic (two runs byte-identical)"
    else
        fail_case "--emit-fallback output differs between runs"
    fi
    if cmp -s "$EMIT_A/fallback_rows.zig" "$FALLBACK"; then
        pass_case "--emit-fallback byte-identical to checked-in fallback_rows.zig"
    else
        fail_case "--emit-fallback drifted from checked-in fallback_rows.zig"
        diff -u "$FALLBACK" "$EMIT_A/fallback_rows.zig" 2>/dev/null | indent
    fi

    # Non-vacuity: mutate COPIES of the committed golden/fallback and prove the
    # same cmp rejects them; the committed fixtures must stay byte-identical.
    MUT_GOLDEN="$OUT/defs_golden.mutated.txt"
    cp "$DEFS_GOLDEN" "$MUT_GOLDEN"
    printf 'X' >>"$MUT_GOLDEN"
    if cmp -s "$MUT_GOLDEN" "$OUT/defs1.txt"; then
        fail_case "non-vacuity: same cmp accepted the mutated defs golden"
    else
        pass_case "non-vacuity: same cmp rejects the mutated defs golden copy"
    fi
    if cmp -s "$DEFS_GOLDEN" "$OUT/defs1.txt"; then
        pass_case "committed defs golden unchanged after non-vacuity mutation"
    else
        fail_case "committed defs golden was disturbed by non-vacuity mutation"
    fi
    rm -f "$MUT_GOLDEN"

    MUT_FALLBACK="$OUT/fallback_rows.mutated.zig"
    cp "$FALLBACK" "$MUT_FALLBACK"
    printf '// mutated copy\n' >>"$MUT_FALLBACK"
    if cmp -s "$MUT_FALLBACK" "$EMIT_A/fallback_rows.zig"; then
        fail_case "non-vacuity: same cmp accepted the mutated fallback copy"
    else
        pass_case "non-vacuity: same cmp rejects the mutated fallback copy"
    fi
    if cmp -s "$FALLBACK" "$EMIT_A/fallback_rows.zig"; then
        pass_case "committed fallback_rows.zig unchanged after non-vacuity mutation"
    else
        fail_case "committed fallback_rows.zig was disturbed by non-vacuity mutation"
    fi
    rm -f "$MUT_FALLBACK"
else
    for label in \
        "--dump-defs data.z98 exits 0 with the full 52-row roster" \
        "--dump-defs data.z98 byte-identical to defs_golden.txt" \
        "--dump-defs rerun is byte-identical" \
        "--dump-defs missing arg exits 2 with the path diagnostic" \
        "--emit-fallback ran natively" \
        "--emit-fallback rerun ran natively" \
        "--emit-fallback output is deterministic (two runs byte-identical)" \
        "--emit-fallback byte-identical to checked-in fallback_rows.zig" \
        "non-vacuity: same cmp rejects the mutated defs golden copy" \
        "committed defs golden unchanged after non-vacuity mutation" \
        "non-vacuity: same cmp rejects the mutated fallback copy" \
        "committed fallback_rows.zig unchanged after non-vacuity mutation"; do
        fail_case "$label (undtool.nix did not build)"
    done
fi

# ---------------------------------------------------------------------------
# FAST 4: prepared M13.1 sim gate (all T2-T4 rows + boss + bar rule)
# ---------------------------------------------------------------------------
echo "== FAST: M13 prepared sim gate (tests/m13_sim_gate.sh) =="
SIMLOG="$OUT/m13_sim_gate.log"
if ZIG="$ZIG" OUT="$OUT/sim_gate" sh "$SIM_GATE" >"$SIMLOG" 2>&1; then
    pass_case "m13_sim_gate.sh green (T2-T4 rows + boss feasibility)"
else
    fail_case "m13_sim_gate.sh failed (see $SIMLOG)"
fi
tail -25 "$SIMLOG" | indent
if grep -q '^M13_SIM PASS ' "$SIMLOG" && ! grep -q '^M13_SIM FAIL ' "$SIMLOG"; then
    pass_case "m13_sim_gate summary PASS"
else
    fail_case "m13_sim_gate summary missing/FAIL"
fi
if grep -q '^FAIL - ' "$SIMLOG"; then
    fail_case "m13_sim_gate reported a FAIL line"
else
    pass_case "m13_sim_gate reports no failing-case lines"
fi

echo
echo "== tier_m13_content summary: $PASSES passed, $FAILS failed =="
if [ "$FAILS" -ne 0 ]; then
    echo "TIER_M13 FAIL $PASSES passed / $FAILS failed"
    exit 1
fi
echo "TIER_M13 PASS $PASSES passed / $FAILS failed"
exit 0
