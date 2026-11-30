#!/bin/sh
# m13_sim_gate.sh — UNDERSANDED M13.1 prepared-player sim gate
# (plan 2026-11-25-undersanded-m13.1-playability-balance-plan Task 2; spec
# §15, §21.3, §25.9, §38 P34).
#
# FAST, native only. Builds undtool.nix, runs the prepared policy driver, and
# drives the extended §25.9 sim:
#
#   * sim_policy_test: -fsafe -W compile + native link + PASS required.
#   * every T2–T4 row (ids 20–52 = load-order indices 19–51) at --sim 200,
#     seeds 0–15, with the pinned loadouts and --prepared (the row's authored
#     counter tool, else Steel Plate 1). No forced --tool override:
#       T2 Hull125 / Speed12 / Precision10
#       T3 Hull150 / Speed15 / Precision15
#       T4 Hull200 / Speed19 / Precision25
#     Gates (worst seed for action average and ascent, as the sim reports):
#       actions_avg <= 12 T2 / 14 T3 / 15 T4
#       ascent_pm <= 150 (15%)
#       bar_switch_pct > 0 only for a seed whose 200-fight aggregate has
#         subdue + fled > 0; pure kill/overkill seeds are exempt and reported
#     Per-row output includes the expected counter tool from the authored
#     counter_tool (1..7, else Steel Plate 1).
#
#   * boss feasibility: def 18 (The Derelict), Hull150 and Hull200, Speed15,
#     Precision15, steel Plate --tool 1 (NOT prepared); seeds 0–15. Kill+
#     Overkill count as defeat. Gates: >=50% at Hull150, >=90% at Hull200.
#     All five Phase-2 variants (0..4) at both hulls are report-only evidence.
#
# Env: ZIG  compiler (default /tmp/seed151_build/zig1_5_clean)
#      OUT  scratch dir (default /tmp/undersanded_m13_sim_gate)
#
# Run from anywhere (paths resolved from this script). Exits non-zero on any
# gate failure and prints `M13_SIM PASS <n> passed / <m> failed`.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
OUT="${OUT:-/tmp/undersanded_m13_sim_gate}"
SIM_HEADER="defs actions=steps ascent=hull0 bars=switches prompt=modal"
SEEDS="0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15"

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

rm -rf "$OUT"
mkdir -p "$OUT/native"
cd "$ROOT" || exit 1

# ---------------------------------------------------------------------------
# Build the native gate runner.
# ---------------------------------------------------------------------------
NIX="$OUT/native/undtool.nix"
NIX_OK=0
if "$ZIG" -fsafe -W -osl --output-dir "$OUT/native" \
    examples/z98/undersanded/undtool_native.zig >"$OUT/undtool_compile.log" 2>&1; then
    pass_case "undtool_native.zig -fsafe -W compile clean"
    if sh "$OUT/native/build_target.sh" linux "$NIX" >"$OUT/undtool_link.log" 2>&1; then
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

# ---------------------------------------------------------------------------
# Prepared policy driver: -fsafe -W clean, native link, PASS required.
# ---------------------------------------------------------------------------
echo "== FAST: sim_policy_test =="
PT="$OUT/sim_policy_test"
mkdir -p "$PT"
if "$ZIG" -fsafe -W -osl --output-dir "$PT" \
    examples/z98/undersanded/tests/sim_policy_test.zig >"$PT/zig.log" 2>&1; then
    pass_case "sim_policy_test -fsafe -W compile clean"
    if sh "$PT/build_target.sh" linux "$PT/sim_policy_test" >"$PT/build.log" 2>&1; then
        pass_case "sim_policy_test built natively (build_target.sh linux)"
        timeout 180 "$PT/sim_policy_test" >"$PT/run.log" 2>&1
        PT_RC=$?
        sed 's/^/       /' "$PT/run.log"
        if [ "$PT_RC" -eq 0 ] && grep -qx "sim_policy_test PASS" "$PT/run.log"; then
            PT_CASES="$(grep -c '^ok - ' "$PT/run.log")"
            pass_case "sim_policy_test PASS (exit 0; $PT_CASES cases)"
        else
            fail_case "sim_policy_test did not pass (rc=$PT_RC; see $PT/run.log)"
        fi
    else
        fail_case "sim_policy_test native link failed (see $PT/build.log)"
        tail -20 "$PT/build.log" | indent
    fi
else
    fail_case "sim_policy_test -fsafe -W compile failed (see $PT/zig.log)"
    tail -20 "$PT/zig.log" | indent
fi

# ---------------------------------------------------------------------------
# Per-row counter-tool evidence from the authored data.z98 rows. The sim uses
# the compiled fallback generated from this same file, so the expected tool is
# the authored counter_tool in 1..7, otherwise Steel Plate (1).
# ---------------------------------------------------------------------------
DEFS_DUMP="$OUT/defs.txt"
DEFS_OK=0
if [ "$NIX_OK" -eq 1 ]; then
    if "$NIX" --dump-defs examples/z98/undersanded/data.z98 \
        >"$DEFS_DUMP" 2>"$OUT/defs.log"; then
        pass_case "data.z98 dump for per-row counter-tool evidence"
        DEFS_OK=1
    else
        fail_case "data.z98 dump failed (see $OUT/defs.log)"
    fi
fi

# Expected prepared counter tool for a load-order index.
row_tool() {
    idx="$1"
    if [ "$DEFS_OK" -ne 1 ]; then
        printf '?'
        return
    fi
    line="$(sed -n "$((idx + 3))p" "$DEFS_DUMP")"
    ct="$(printf '%s\n' "$line" | sed -n 's/.*counter_tool=\([0-9-]*\).*/\1/p')"
    if [ -z "$ct" ]; then
        printf '?'
        return
    fi
    if [ "$ct" -ge 1 ] && [ "$ct" -le 7 ]; then
        printf '%s' "$ct"
    else
        printf '1'
    fi
}

# Extract an unsigned decimal field from one sim report line.
sim_field() {
    printf '%s\n' "$1" | sed -n "s/.* $2=\([0-9][0-9]*\).*/\1/p"
}
# Extract the outcomes=sub:kill:over:fled:ascents quintet.
outcomes_field() {
    printf '%s\n' "$1" | sed -n 's/.* outcomes=\([0-9][0-9]*:[0-9][0-9]*:[0-9][0-9]*:[0-9][0-9]*:[0-9][0-9]*\).*/\1/p'
}

# Run one prepared T2–T4 row across seeds. Gates worst-seed actions/ascent and
# requires bar-switch > 0 only on seeds whose 200-fight aggregate has
# subdue + fled > 0 (pure kill/overkill seeds are exempt and reported).
run_row() {
    idx="$1"
    if [ "$idx" -le 29 ]; then
        tier="T2"
        alimit=12
        hull=125
        spd=12
        prec=10
    elif [ "$idx" -le 40 ]; then
        tier="T3"
        alimit=14
        hull=150
        spd=15
        prec=15
    else
        tier="T4"
        alimit=15
        hull=200
        spd=19
        prec=25
    fi
    tool="$(row_tool "$idx")"

    worst_actions=-1
    worst_ascent=-1
    min_switch=-1
    bar_required=0
    row_subdue=0
    row_kill=0
    row_overkill=0
    row_fled=0
    row_ascents=0
    row_bad=0
    for seed in $SEEDS; do
        LOG="$OUT/row_${idx}_seed${seed}.log"
        timeout 180 "$NIX" --sim 200 --def "$idx" --seed "$seed" \
            --hull "$hull" --speed "$spd" --precision "$prec" --prepared \
            >"$LOG" 2>&1
        RC=$?
        if [ "$RC" -ne 0 ]; then
            row_bad=1
            fail_case "row $idx $tier seed $seed exited $RC"
            continue
        fi
        HEADER="$(sed -n '1p' "$LOG")"
        if [ "$HEADER" != "$SIM_HEADER" ]; then
            row_bad=1
            fail_case "row $idx $tier seed $seed header mismatch"
            continue
        fi
        REPORT="$(sed -n '2p' "$LOG")"
        case "$REPORT" in
            "sim creature="*" fights=200 "*) : ;;
            *)
                row_bad=1
                fail_case "row $idx $tier seed $seed malformed report"
                continue
                ;;
        esac
        A="$(sim_field "$REPORT" actions_avg)"
        AS="$(sim_field "$REPORT" ascent_pm)"
        SW="$(sim_field "$REPORT" bar_switch_pct)"
        OUTCOMES="$(outcomes_field "$REPORT")"
        if [ -z "$A" ] || [ -z "$AS" ] || [ -z "$SW" ] || [ -z "$OUTCOMES" ]; then
            row_bad=1
            fail_case "row $idx $tier seed $seed missing fields"
            continue
        fi
        SUB="$(printf '%s\n' "$OUTCOMES" | cut -d: -f1)"
        KILL="$(printf '%s\n' "$OUTCOMES" | cut -d: -f2)"
        OVER="$(printf '%s\n' "$OUTCOMES" | cut -d: -f3)"
        FLED="$(printf '%s\n' "$OUTCOMES" | cut -d: -f4)"
        ASC="$(printf '%s\n' "$OUTCOMES" | cut -d: -f5)"
        row_subdue=$((row_subdue + SUB))
        row_kill=$((row_kill + KILL))
        row_overkill=$((row_overkill + OVER))
        row_fled=$((row_fled + FLED))
        row_ascents=$((row_ascents + ASC))
        if [ "$A" -gt "$worst_actions" ]; then worst_actions="$A"; fi
        if [ "$AS" -gt "$worst_ascent" ]; then worst_ascent="$AS"; fi
        if [ $((SUB + FLED)) -gt 0 ]; then
            bar_required=1
            if [ "$min_switch" -lt 0 ] || [ "$SW" -lt "$min_switch" ]; then
                min_switch="$SW"
            fi
        fi
    done

    if [ "$row_bad" -ne 0 ]; then
        fail_case "row $idx $tier incomplete seed set"
        return
    fi

    if [ "$worst_actions" -le "$alimit" ]; then
        pass_case "row $idx $tier tool $tool actions $worst_actions <= $alimit"
    else
        fail_case "row $idx $tier tool $tool actions $worst_actions > $alimit"
    fi
    if [ "$worst_ascent" -le 150 ]; then
        pass_case "row $idx $tier tool $tool ascent ${worst_ascent}pm <= 150pm"
    else
        fail_case "row $idx $tier tool $tool ascent ${worst_ascent}pm > 150pm"
    fi
    if [ "$bar_required" -eq 0 ]; then
        bar_text="-"
        pass_case "row $idx $tier tool $tool bar-switch exempt (no subdue/fled; pure kill/overkill)"
    else
        bar_text="$min_switch"
        if [ "$min_switch" -gt 0 ]; then
            pass_case "row $idx $tier tool $tool bar-switch ${min_switch}% > 0 (subdue/fled)"
        else
            fail_case "row $idx $tier tool $tool bar-switch ${min_switch}% (want >0; subdue/fled)"
        fi
    fi
    printf '%s %s tool=%s worst_actions=%s worst_ascent_pm=%s min_bar_switch_pct=%s bar_required=%s outcomes=%s:%s:%s:%s:%s\n' \
        "$idx" "$tier" "$tool" "$worst_actions" "$worst_ascent" "$bar_text" \
        "$bar_required" "$row_subdue" "$row_kill" "$row_overkill" "$row_fled" \
        "$row_ascents" >>"$OUT/rows.txt"
}

# ---------------------------------------------------------------------------
# Per-tier rows: ids 20–52 = load-order indices 19–51.
# ---------------------------------------------------------------------------
echo "== FAST: T2–T4 prepared rows (--prepared, 200 fights x seeds 0–15, pinned loadouts) =="
: >"$OUT/rows.txt"
if [ "$NIX_OK" -eq 1 ]; then
    idx=19
    while [ "$idx" -le 51 ]; do
        run_row "$idx"
        idx=$((idx + 1))
    done
else
    idx=19
    while [ "$idx" -le 51 ]; do
        fail_case "row $idx skipped (undtool.nix did not build)"
        idx=$((idx + 1))
    done
fi
echo "   per-row table (idx tier tool worst_actions worst_ascent_pm min_bar_switch_pct bar_required outcomes=sub:kill:over:fled:asc):"
sed 's/^/       /' "$OUT/rows.txt"

# ---------------------------------------------------------------------------
# Boss feasibility and five-variant report-only evidence.
# ---------------------------------------------------------------------------
boss_variant() {
    hull="$1"
    variant="$2"
    total=0
    defeats=0
    bad=0
    for seed in $SEEDS; do
        LOG="$OUT/boss_h${hull}_v${variant}_seed${seed}.log"
        timeout 180 "$NIX" --sim 200 --def 18 --seed "$seed" \
            --hull "$hull" --speed 15 --precision 15 --tool 1 \
            --boss --variant "$variant" >"$LOG" 2>&1
        RC=$?
        if [ "$RC" -ne 0 ]; then
            bad=1
            fail_case "boss hull $hull variant $variant seed $seed exited $RC"
            continue
        fi
        HEADER="$(sed -n '1p' "$LOG")"
        if [ "$HEADER" != "$SIM_HEADER" ]; then
            bad=1
            fail_case "boss hull $hull variant $variant seed $seed header mismatch"
            continue
        fi
        REPORT="$(sed -n '2p' "$LOG")"
        OUTCOMES="$(outcomes_field "$REPORT")"
        if [ -z "$OUTCOMES" ]; then
            bad=1
            fail_case "boss hull $hull variant $variant seed $seed outcomes missing"
            continue
        fi
        KILL="$(printf '%s\n' "$OUTCOMES" | cut -d: -f2)"
        OVER="$(printf '%s\n' "$OUTCOMES" | cut -d: -f3)"
        total=$((total + 200))
        defeats=$((defeats + KILL + OVER))
    done
    BOSS_DEFEATS="$defeats"
    BOSS_TOTAL="$total"
    BOSS_BAD="$bad"
}

echo "== FAST: boss feasibility + five-variant evidence (Hull150/200, seeds 0–15) =="
: >"$OUT/boss.txt"
if [ "$NIX_OK" -eq 1 ]; then
    for hull in 150 200; do
        for variant in 0 1 2 3 4; do
            boss_variant "$hull" "$variant"
            if [ "$BOSS_BAD" -ne 0 ] || [ "$BOSS_TOTAL" -eq 0 ]; then
                fail_case "boss hull $hull variant $variant incomplete seed set"
                continue
            fi
            RATE_PM=$((BOSS_DEFEATS * 1000 / BOSS_TOTAL))
            printf 'hull=%s variant=%s defeats=%s total=%s rate_pm=%s\n' \
                "$hull" "$variant" "$BOSS_DEFEATS" "$BOSS_TOTAL" "$RATE_PM" \
                >>"$OUT/boss.txt"
            if [ "$variant" -eq 0 ]; then
                if [ "$hull" -eq 150 ]; then
                    if [ $((BOSS_DEFEATS * 100)) -ge $((BOSS_TOTAL * 50)) ]; then
                        pass_case "boss hull 150 armor defeats $BOSS_DEFEATS/$BOSS_TOTAL >= 50%"
                    else
                        fail_case "boss hull 150 armor defeats $BOSS_DEFEATS/$BOSS_TOTAL < 50%"
                    fi
                else
                    if [ $((BOSS_DEFEATS * 100)) -ge $((BOSS_TOTAL * 90)) ]; then
                        pass_case "boss hull 200 armor defeats $BOSS_DEFEATS/$BOSS_TOTAL >= 90%"
                    else
                        fail_case "boss hull 200 armor defeats $BOSS_DEFEATS/$BOSS_TOTAL < 90%"
                    fi
                fi
            fi
        done
    done
else
    fail_case "boss feasibility skipped (undtool.nix did not build)"
fi
echo "   boss report (variant 0 Armor gates; variants 1–4 report-only):"
sed 's/^/       /' "$OUT/boss.txt"

echo
echo "== m13_sim_gate summary: $PASSES passed, $FAILS failed =="
if [ "$FAILS" -ne 0 ]; then
    echo "M13_SIM FAIL $PASSES passed / $FAILS failed"
    exit 1
fi
echo "M13_SIM PASS $PASSES passed / $FAILS failed"
exit 0
