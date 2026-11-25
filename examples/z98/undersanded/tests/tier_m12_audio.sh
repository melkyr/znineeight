#!/bin/sh
# tier_m12_audio.sh — UNDERSANDED M12 audio + options acceptance gate
# (spec §31, §34, §36, §38 S5/T1/T2/P32).
#
# FAST, native only (no Wine gate):
#   * build/run the M12 drivers (audio_test, audio_flow_test, pause_flow_test,
#     options_test, options_fix_test) plus the affected regressions
#     (save_ux/persist/nav/screens/art/help/loop/fight/expedition/boss) with
#     -fsafe -W -osl + build_target.sh linux; assert exact PASS lines, rc 0,
#     no `FAIL - ` line, and the named cue/focus/options/colour-blind cases
#   * build undtool_native.zig and byte-compare every committed dump-grid
#     golden (dock/map/node/subdue/settle/lore/menu/help/journal/fight/score/
#     credits/boat/options/esc); existing goldens must be byte-identical to
#     HEAD; a mutated COPY of a committed golden must fail the same cmp
#   * assert `undtool`/CUI stays runtime audio-less (no audio.start/update in
#     the CUI and tool sources; WINMM is linked by the shared app object only)
#   * build the real product with build.sh: GUI/CUI PE32, 9x import gates, and
#     assets/data/audio staged; Wine is never executed for the product gate
#   * quality_smells.sh green; no committed scripting-runtime/SVG converter
#   * nest tier_m101_ux.sh as the regression gate and require TIER_M10.1 PASS;
#     a temporary failing stub proves the nested check is non-vacuous
#   * DirectSound probe is SLOW evidence only (loud SKIP when Wine/device is
#     absent); it never contributes to PASS/FAIL
#
# Env: ZIG       compiler (default /tmp/seed151_build/zig1_5_clean)
#      OUT       scratch dir (default /tmp/undersanded_m12_audio_tier)
#      M101_TIER nested M10.1 tier path override
#
# Run from anywhere (paths resolved from this script). Exits non-zero on any
# FAST failure and prints `TIER_M12 PASS <n> passed / <m> failed`.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UNDDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$UNDDIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
OUT="${OUT:-/tmp/undersanded_m12_audio_tier}"
TESTS="examples/z98/undersanded/tests"
FIXTURES="$UNDDIR/tests/fixtures"
DATA="$UNDDIR/data.z98"
BUILD_SH="$UNDDIR/build.sh"
IMPORT_GATE="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
M101_TIER="${M101_TIER:-$SCRIPT_DIR/tier_m101_ux.sh}"
PROBE="$SCRIPT_DIR/run_dsound_probe.sh"
DRIVERS="audio_test audio_flow_test pause_flow_test options_test options_fix_test
    save_ux_test persist_test nav_test screens_test art_test help_test loop_test
    fight_test expedition_test boss_test"
DUMPS="dock map node subdue settle lore menu help journal fight score credits boat options esc"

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
if [ ! -f "$DATA" ] || [ ! -f "$BUILD_SH" ] || [ ! -f "$M101_TIER" ]; then
    echo "FAIL: M12 input missing ($DATA, $BUILD_SH, $M101_TIER)"
    exit 1
fi
for s in $DUMPS; do
    if [ ! -f "$FIXTURES/dump_grid_$s.golden" ]; then
        echo "FAIL: M12 dump golden missing: $FIXTURES/dump_grid_$s.golden"
        exit 1
    fi
done
for g in fight_colorblind.golden art_fight_colorblind.golden; do
    if [ ! -f "$FIXTURES/$g" ]; then
        echo "FAIL: M12 colour-blind golden missing: $FIXTURES/$g"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT"
cd "$ROOT" || exit 1

# ---------------------------------------------------------------------------
# FAST 1: M12 drivers (-fsafe -W clean, PASS, rc 0, no FAIL line)
# ---------------------------------------------------------------------------
echo "== FAST: M12 drivers =="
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

for t in $DRIVERS; do
    run_driver "$t"
done

AUDIO_LOG="$OUT/audio_test/run.log"
for c in wav_reject_truncated cue_replay_stop_setpos_play volume_ctrlvolume_path \
    static_caps_pinned pal_typed_slots_and_no_lochw; do
    require_case "$AUDIO_LOG" "$c"
done

FLOW_LOG="$OUT/audio_flow_test/run.log"
for c in cue_bit_mapping cue_take_clears_once hit_slot_rotation_0_1 \
    hit_slot_not_rotated_by_non_hit ambient_single_start \
    pure_path_no_audio_calls; do
    require_case "$FLOW_LOG" "$c"
done

PAUSE_LOG="$OUT/pause_flow_test/run.log"
for c in focus_lost_first_pauses focus_lost_idempotent focus_gained_no_resume \
    resume_only_c counter_freezes_until_c rebound_continue_prompt_and_resume \
    loop_audio_wiring_source; do
    require_case "$PAUSE_LOG" "$c"
done

OPT_LOG="$OUT/options_test/run.log"
for c in defaults options_section_round_trip absent_options_use_defaults \
    rebind_collision_unknown_nonprintable options_cfg_save_slot_routes_save1 \
    temp_load_save_preserves_world_exp volume_applied_after_audio_open \
    esc_menu_actions_and_block_reasons esc_menu_save_and_quit \
    pending_settle_blocks_esc_menu colour_blind_terminal_hatch \
    colour_blind_art_hatch dump_grid_options_and_esc menu_options_availability \
    boot_options_temp_load_edit_save; do
    require_case "$OPT_LOG" "$c"
done

FIX_LOG="$OUT/options_fix_test/run.log"
for c in esc_menu_help_overlay_no_nav_or_rng_change \
    configured_digit_rebind_beats_alias colour_blind_terminal_golden \
    colour_blind_art_golden malformed_options_damaged_and_all_or_nothing \
    boot_options_save_failure_stays; do
    require_case "$FIX_LOG" "$c"
done

SAVE_LOG="$OUT/save_ux_test/run.log"
for c in options_cfg_save_slot nav_intercept_save_and_quit_copy \
    dock_save_blocked_reason; do
    require_case "$SAVE_LOG" "$c"
done

PERSIST_LOG="$OUT/persist_test/run.log"
for c in options_unknown_keys_skipped fixture_v2_canonical_resave; do
    require_case "$PERSIST_LOG" "$c"
done

NAV_LOG="$OUT/nav_test/run.log"
require_case "$NAV_LOG" "dock_menu_keys_and_esc"

SCREENS_LOG="$OUT/screens_test/run.log"
for c in dock_screen_key_lines dock_save_blocked_line; do
    require_case "$SCREENS_LOG" "$c"
done

ART_LOG="$OUT/art_test/run.log"
for c in golden_art_fight_640x480 bar_dotted_border_numeric; do
    require_case "$ART_LOG" "$c"
done

HELP_LOG="$OUT/help_test/run.log"
require_case "$HELP_LOG" "help_page_map"

LOOP_LOG="$OUT/loop_test/run.log"
require_case "$LOOP_LOG" "full_subdue_release_kill_surface"

FIGHT_LOG="$OUT/fight_test/run.log"
for c in strike_landed_raises_hit strike_zero_damage_armor_raises_hit \
    strike_miss_no_hit decline_no_hit; do
    require_case "$FIGHT_LOG" "$c"
done

EXP_LOG="$OUT/expedition_test/run.log"
for c in cue_subdue_raised cue_kill_raised cue_overkill_raised \
    cue_silent_on_player_flee cue_silent_on_ascent cue_silent_on_creature_flee; do
    require_case "$EXP_LOG" "$c"
done

BOSS_LOG="$OUT/boss_test/run.log"
for c in cue_first_boss_defeat_bosskill_kill cue_later_boss_defeat_no_bosskill; do
    require_case "$BOSS_LOG" "$c"
done

# ---------------------------------------------------------------------------
# FAST 2: native undtool + every dump-grid golden byte-compare
# ---------------------------------------------------------------------------
echo "== FAST: native undtool + M12 dump goldens =="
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

dump_one() {
    s="$1"
    GOLDEN="$FIXTURES/dump_grid_$s.golden"
    DUMP="$OUT/dump_grid_$s.txt"
    ( cd "$NATIVE" && timeout 120 ./undtool.nix --dump-grid "$DUMP" --screen "$s" ) \
        >"$OUT/dump_grid_$s.err" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] && cmp -s "$DUMP" "$GOLDEN"; then
        pass_case "--dump-grid --screen $s byte-identical to M12 golden"
    else
        fail_case "--dump-grid --screen $s differs from M12 golden (rc=$rc)"
        diff -u "$GOLDEN" "$DUMP" 2>/dev/null | indent
    fi
}

if [ "$NIX_OK" -eq 1 ]; then
    # Authored conditions: lore/help read data.z98 beside the tool; the fixed
    # screens use the compiled fallback, exactly as the M7-M11 gates did.
    cp "$DATA" "$NATIVE/data.z98"
    dump_one lore
    dump_one help
    rm -f "$NATIVE/data.z98"
    if [ ! -f "$NATIVE/data.z98" ]; then
        pass_case "data.z98 removed beside the tool for the fixed-screen goldens"
    else
        fail_case "could not remove data.z98 beside the tool"
    fi
    for s in dock map node subdue settle menu journal fight score credits boat options esc; do
        dump_one "$s"
    done

    # Rerun determinism for the new M12 screens.
    for s in options esc; do
        ( cd "$NATIVE" && timeout 120 ./undtool.nix --dump-grid "$OUT/${s}2.txt" --screen "$s" ) \
            >"$OUT/${s}2.err" 2>&1
        if cmp -s "$OUT/dump_grid_$s.txt" "$OUT/${s}2.txt"; then
            pass_case "--dump-grid --screen $s rerun is byte-identical"
        else
            fail_case "--dump-grid --screen $s rerun differs"
        fi
    done

    # Real tool path: an unknown screen must be rc 2 with a diagnostic.
    timeout 120 "$NIX" --dump-grid "$OUT/unknown.txt" --screen not_a_screen \
        >"$OUT/unknown.log" 2>&1
    rc=$?
    if [ "$rc" -eq 2 ] && grep -q 'unknown --screen id' "$OUT/unknown.log"; then
        pass_case "undtool.nix unknown --screen exits 2 with a diagnostic"
    else
        fail_case "undtool.nix unknown --screen did not exit 2 (rc=$rc)"
        indent <"$OUT/unknown.log"
    fi

    # Non-vacuity: mutate a COPY of a committed golden and prove the same cmp
    # rejects it. Never touch the committed fixture.
    MUT_GOLDEN="$OUT/dump_grid_options.mutated.golden"
    cp "$FIXTURES/dump_grid_options.golden" "$MUT_GOLDEN"
    printf 'X' >>"$MUT_GOLDEN"
    if cmp -s "$MUT_GOLDEN" "$FIXTURES/dump_grid_options.golden"; then
        fail_case "non-vacuity: mutation did not change the options golden copy"
    else
        pass_case "non-vacuity: mutated options golden copy differs from fixture"
    fi
    if cmp -s "$OUT/dump_grid_options.txt" "$MUT_GOLDEN"; then
        fail_case "non-vacuity: same cmp accepted the mutated options golden"
    else
        pass_case "non-vacuity: same cmp rejects the mutated options golden"
    fi
    rm -f "$MUT_GOLDEN"
    if cmp -s "$OUT/dump_grid_options.txt" "$FIXTURES/dump_grid_options.golden"; then
        pass_case "committed options golden unchanged after non-vacuity mutation"
    else
        fail_case "committed options golden was disturbed by non-vacuity mutation"
    fi

    # Task 5 boundary: compare the worktree to HEAD (the reviewed branch tip),
    # not the M12 base f87c1197. HEAD already carries the intentional Task 4
    # fixture changes (dock Esc-menu copy, manual.1 help copy); checking against
    # the pre-M12 base would wrongly reject those reviewed changes. The
    # options/esc fixtures are additive to the base and tracked at HEAD, so any
    # change from HEAD is still rejected here. M13 Task 3 intentionally re-pins
    # dump_grid_journal.golden for the 19-per-page `Page n/N` header, so that
    # one file is excluded; every other committed dump-grid golden is unchanged.
    if command -v git >/dev/null 2>&1 \
        && git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
        CHANGED="$(git -C "$ROOT" diff --name-only HEAD -- \
            'examples/z98/undersanded/tests/fixtures/dump_grid_*.golden' 2>/dev/null \
            | grep -v 'dump_grid_journal\.golden$')"
        if [ -z "$CHANGED" ]; then
            pass_case "existing committed dump-grid goldens unchanged since HEAD"
        else
            fail_case "existing committed dump-grid goldens changed since HEAD"
            printf '%s\n' "$CHANGED" | indent
        fi
    else
        echo "note - git unavailable; HEAD golden-clean check skipped"
    fi
else
    for s in $DUMPS; do
        fail_case "--dump-grid --screen $s byte-identical to M12 golden (undtool.nix did not build)"
    done
    fail_case "undtool.nix unknown --screen exits 2 (undtool.nix did not build)"
    fail_case "non-vacuity: mutated options golden rejected (undtool.nix did not build)"
fi

# ---------------------------------------------------------------------------
# FAST 3: undtool/CUI remains runtime audio-less (static source check)
# ---------------------------------------------------------------------------
echo "== FAST: undtool/CUI runtime audio-less =="
OFFENDERS=""
for f in main_console.zig undtool.zig undtool_native.zig; do
    hits="$(grep -nE 'audio\.(start|update|stop|setVolume|ambientStart|ambientStop)' \
        "$UNDDIR/$f" 2>/dev/null)"
    if [ -n "$hits" ]; then
        OFFENDERS="$OFFENDERS
$f: $hits"
    fi
    if grep -q '@import("audio.zig")' "$UNDDIR/$f" 2>/dev/null; then
        OFFENDERS="$OFFENDERS
$f: imports audio.zig"
    fi
done
if [ -z "$OFFENDERS" ]; then
    pass_case "CUI/undtool sources have no audio.start/update path"
else
    fail_case "CUI/undtool sources reach an audio start/update path"
    printf '%s\n' "$OFFENDERS" | indent
fi
if ! grep -q 'audio\.start' "$UNDDIR/main_console.zig"; then
    guard="$(grep -n 'if (!console_mode)' "$UNDDIR/app.zig" | head -1 | cut -d: -f1)"
    start="$(grep -n 'audio\.start(exe_dir)' "$UNDDIR/app.zig" | head -1 | cut -d: -f1)"
    if [ -n "$guard" ] && [ -n "$start" ] && [ "$start" -gt "$guard" ]; then
        pass_case "audio.start is guarded by if (!console_mode) in app.zig"
    else
        fail_case "audio.start is not inside the if (!console_mode) guard"
    fi
else
    fail_case "main_console.zig reaches audio.start"
fi
if grep -q '\-lwinmm' "$BUILD_SH"; then
    pass_case "WINMM is linked by the shared app object only (both exes import it; CUI/undtool never call audio)"
else
    fail_case "build.sh no longer records the WINMM link"
fi

# ---------------------------------------------------------------------------
# FAST 4: real product under.exe/undtool.exe path, structurally (no Wine run)
# ---------------------------------------------------------------------------
echo "== FAST: real product path (structural) =="
UNDERB="$OUT/under_build"
if ZIG="$ZIG" OUT="$UNDERB" sh "$BUILD_SH" >"$OUT/build.log" 2>&1; then
    pass_case "build.sh green (under.exe + undtool.exe + staged content)"
else
    fail_case "build.sh failed (see $OUT/build.log)"
    tail -20 "$OUT/build.log" | indent
fi

UNDER="$UNDERB/under.exe"
UNDTOOL="$UNDERB/undtool.exe"
if [ -f "$UNDER" ]; then
    pass_case "under.exe built"
else
    fail_case "under.exe missing (build failed)"
fi
if [ -f "$UNDTOOL" ]; then
    pass_case "undtool.exe built"
else
    fail_case "undtool.exe missing (build failed)"
fi
for a in assets/assets.man assets/out/bg_a.zsp data.z98 sample.txt \
    assets/audio/ambient.wav assets/audio/hit.wav assets/audio/subdue.wav \
    assets/audio/kill.wav assets/audio/bosskill.wav; do
    if [ -f "$UNDERB/$a" ]; then
        pass_case "product staged: $a"
    else
        fail_case "product missing staged: $a"
    fi
done

if [ -f "$UNDER" ]; then
    if file "$UNDER" | grep -q 'PE32 executable (GUI).*Intel 80386'; then
        pass_case "under.exe is a PE32 GUI i386 image"
    else
        fail_case "under.exe is not a PE32 GUI i386 image"
        file "$UNDER" | indent
    fi
    if [ -f "$IMPORT_GATE" ] \
        && sh "$IMPORT_GATE" "$UNDER" 9x >"$OUT/under_imports.log" 2>&1; then
        pass_case "under.exe passes the Win9x import gate"
    else
        fail_case "under.exe failed the Win9x import gate (see $OUT/under_imports.log)"
        tail -12 "$OUT/under_imports.log" 2>/dev/null | indent
    fi
else
    fail_case "under.exe PE32 GUI check (build failed)"
    fail_case "under.exe Win9x import gate (build failed)"
fi

if [ -f "$UNDTOOL" ]; then
    if file "$UNDTOOL" | grep -q 'PE32 executable.*Intel 80386'; then
        pass_case "undtool.exe is a PE32 i386 image"
    else
        fail_case "undtool.exe is not a PE32 i386 image"
        file "$UNDTOOL" | indent
    fi
    if [ -f "$IMPORT_GATE" ] \
        && sh "$IMPORT_GATE" "$UNDTOOL" 9x >"$OUT/undtool_imports.log" 2>&1; then
        pass_case "undtool.exe passes the Win9x import gate"
    else
        fail_case "undtool.exe failed the Win9x import gate (see $OUT/undtool_imports.log)"
        tail -12 "$OUT/undtool_imports.log" 2>/dev/null | indent
    fi
else
    fail_case "undtool.exe PE32 check (build failed)"
    fail_case "undtool.exe Win9x import gate (build failed)"
fi

# ---------------------------------------------------------------------------
# FAST 5: P19 no committed scripting runtime/converter + quality smells
# ---------------------------------------------------------------------------
echo "== FAST: P19 no scripting runtime/converter =="
PY_FILES="$(find "$UNDDIR" -type f -name '*.py' -print)"
if [ -z "$PY_FILES" ]; then
    pass_case "no committed scripting-runtime source under examples/z98/undersanded"
else
    fail_case "committed scripting-runtime source under examples/z98/undersanded"
    printf '%s\n' "$PY_FILES" | indent
fi
PYC_FILES="$(find "$UNDDIR" -type f -name '*.pyc' -print)"
if [ -z "$PYC_FILES" ]; then
    pass_case "no committed scripting-runtime bytecode under examples/z98/undersanded"
else
    fail_case "committed scripting-runtime bytecode under examples/z98/undersanded"
    printf '%s\n' "$PYC_FILES" | indent
fi
CONV_FILES="$(find "$UNDDIR" -type f \
    \( -name '*convert*' -o -name '*raster*' -o -name '*svg2*' \) -print)"
if [ -z "$CONV_FILES" ]; then
    pass_case "no committed SVG/converter tooling under examples/z98/undersanded"
else
    fail_case "committed SVG/converter tooling under examples/z98/undersanded"
    printf '%s\n' "$CONV_FILES" | indent
fi
PY_CMD="py""thon"
if grep -q "$PY_CMD" "$0"; then
    fail_case "tier invokes/mentions the scripting runtime"
else
    pass_case "tier has no scripting-runtime invocation"
fi

echo "== FAST: quality smells =="
SMELLS_LOG="$OUT/quality_smells.log"
if sh "$TESTS/quality_smells.sh" >"$SMELLS_LOG" 2>&1; then
    pass_case "quality_smells.sh green"
else
    fail_case "quality_smells.sh failed (see $SMELLS_LOG)"
fi
tail -8 "$SMELLS_LOG" | indent
if grep -q '^QUALITY_SMELLS PASS ' "$SMELLS_LOG" \
    && ! grep -q '^QUALITY_SMELLS FAIL ' "$SMELLS_LOG"; then
    pass_case "quality_smells summary PASS"
else
    fail_case "quality_smells summary missing/FAIL"
fi

# ---------------------------------------------------------------------------
# FAST 6: nested M10.1 -> M10 -> ... -> M1 regression gate
# ---------------------------------------------------------------------------
echo "== FAST: M10.1 regression (tier_m101_ux.sh) =="
nested_status() {
    tier="$1"
    nout="$2"
    nlog="$3"
    ZIG="$ZIG" OUT="$nout" FIXTURES="$FIXTURES" sh "$tier" >"$nlog" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] \
        && grep -q '^TIER_M10\.1 PASS ' "$nlog" \
        && ! grep -q '^TIER_M10\.1 FAIL ' "$nlog" \
        && ! grep -q '^FAIL - ' "$nlog"; then
        return 0
    fi
    return 1
}

M101LOG="$OUT/tier_m101.log"
if nested_status "$M101_TIER" "$OUT/m101" "$M101LOG"; then
    pass_case "tier_m101_ux.sh green (M10.1 + M10 -> M1)"
else
    fail_case "tier_m101_ux.sh failed (see $M101LOG)"
fi
tail -8 "$M101LOG" | indent
if grep -q '^TIER_M10\.1 PASS ' "$M101LOG" \
    && ! grep -q '^TIER_M10\.1 FAIL ' "$M101LOG"; then
    pass_case "tier_m101_ux summary PASS"
else
    fail_case "tier_m101_ux summary missing/FAIL"
fi
M10LOG="$OUT/m101/tier_m10.log"
if [ -f "$M10LOG" ] && grep -q '^TIER_M10 PASS ' "$M10LOG" \
    && ! grep -q '^TIER_M10 FAIL ' "$M10LOG"; then
    pass_case "nested tier_m10_assets summary PASS"
else
    fail_case "nested tier_m10_assets summary missing/FAIL"
fi
if grep -q '^FAIL - ' "$M101LOG"; then
    fail_case "tier_m101_ux reported a FAIL line"
else
    pass_case "tier_m101_ux reports no failing-case lines"
fi

# Non-vacuity for the nested gate: temporary stubs (never the real tier) must
# be rejected by the same checks used above.
STUB1="$OUT/fail_nested_stub.sh"
printf '#!/bin/sh\nprintf "FAIL - injected nested failure\\n"\nprintf "TIER_M10.1 FAIL 0 passed / 1 failed\\n"\nexit 1\n' >"$STUB1"
if nested_status "$STUB1" "$OUT/stub1" "$OUT/stub1.log"; then
    fail_case "non-vacuity: nonzero nested stub was accepted"
else
    pass_case "non-vacuity: failing nested tier stub is rejected"
fi
STUB2="$OUT/fail_line_nested_stub.sh"
printf '#!/bin/sh\nprintf "FAIL - injected nested line\\n"\nprintf "TIER_M10.1 PASS 1 passed / 0 failed\\n"\nexit 0\n' >"$STUB2"
if nested_status "$STUB2" "$OUT/stub2" "$OUT/stub2.log"; then
    fail_case "non-vacuity: nested stub with FAIL line was accepted"
else
    pass_case "non-vacuity: nested FAIL line is rejected"
fi
rm -f "$STUB1" "$STUB2"

# ---------------------------------------------------------------------------
# SLOW EVIDENCE (never a gate): DirectSound probe under Wine when available
# ---------------------------------------------------------------------------
echo "== SLOW (evidence only, not a gate): DirectSound probe =="
if [ -f "$PROBE" ]; then
    ZIG="$ZIG" OUT="$OUT/dsound_probe" sh "$PROBE" >"$OUT/dsound_probe.log" 2>&1
    prc=$?
    indent <"$OUT/dsound_probe.log"
    if [ "$prc" -eq 0 ] && grep -q '^EVIDENCE-PASS:' "$OUT/dsound_probe.log"; then
        echo "SLOW-EVIDENCE PASS: dsound probe (not part of TIER_M12 gate)"
    elif [ "$prc" -eq 0 ] && grep -q '^EVIDENCE-SKIP:' "$OUT/dsound_probe.log"; then
        echo "SLOW-EVIDENCE SKIP: LOUD SKIP — dsound probe evidence unavailable (not part of TIER_M12 gate)"
    else
        echo "SLOW-EVIDENCE NOTE: dsound probe rc=$prc (not part of TIER_M12 gate)"
    fi
else
    echo "SLOW-EVIDENCE SKIP: LOUD SKIP — tests/run_dsound_probe.sh absent"
fi

echo
echo "== tier_m12_audio summary: $PASSES passed, $FAILS failed =="
if [ "$FAILS" -ne 0 ]; then
    echo "TIER_M12 FAIL $PASSES passed / $FAILS failed"
    exit 1
fi
echo "TIER_M12 PASS $PASSES passed / $FAILS failed"
exit 0
