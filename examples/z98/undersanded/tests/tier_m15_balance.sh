#!/bin/sh
# tier_m15_balance.sh — UNDERSANDED M15 full-game balance acceptance tier
# (plan 2026-11-12-undersanded-m15-balance-plan Task 4; spec §17, §21.3,
# §21.5, §26, §38 P36/P43).
#
# FAST, native only (no Wine/X11 gate):
#   * nest tier_m14_assets.sh and require TIER_M14 PASS plus the nested M13,
#     M12, M10 and M13_SIM summaries
#   * build undtool.nix and drive --sim-full (CASUAL policy 1 seeds 0–15,
#     days-cap 10000): require 16/16 completed=1 with cap_hit=0; record the
#     boat-T3 and 100% medians (S3: 562.5 d / 1956 d) and the max-gap
#   * run AGGRESSIVE (policy 0) seeds 0–15 report-only (0/16 boat T3) and
#     require its dead-day telemetry is still clean
#   * build/run simfull_test: the 30-day hand trace, the manufactured
#     post-Hunt dead day and the current-zone-empty/other-nonempty negative
#     must still be detected
#   * per-zone telemetry: all 18 zone/phase rows per run and Z1–Z8 each
#     exercised; every material 1–7 positive income on every CASUAL seed;
#     Steel Fins (part 9) positive; keystones 8–12 report-only; the nested
#     M13 source-coverage cases prove no material is unobtainable
#   * fight gates ≤12/12/14/15 (nested M3 T1 table + nested M13_SIM T2–T4
#     rows); boss Armor ≥50% at Hull150 and ≥90% at max Hull (nested
#     M13_SIM variant 0)
#   * non-vacuity: report, zone, rows and boss copies mutated in $OUT must
#     fail the same gate functions; committed data/fallback stay unchanged
#
# Env: ZIG       compiler (default /tmp/seed151_build/zig1_5_clean)
#      OUT       scratch dir (default /tmp/undersanded_m15_balance_tier)
#      M14_TIER  nested M14 tier path override
#
# Run from anywhere (paths resolved from this script); fresh OUT each run.
# Exits non-zero on any failure and prints
# `TIER_M15 PASS <n> passed / <m> failed`.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UNDDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$UNDDIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
OUT="${OUT:-/tmp/undersanded_m15_balance_tier}"
TESTS="examples/z98/undersanded/tests"
DATA="$UNDDIR/data.z98"
FALLBACK="$UNDDIR/fallback_rows.zig"
M14_TIER="${M14_TIER:-$SCRIPT_DIR/tier_m14_assets.sh}"
SEEDS="0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15"
DAYS_CAP=10000

PASSES=0
FAILS=0
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
indent() { while IFS= read -r line; do printf '       %s\n' "$line"; done; }

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/seed.tgz /tmp/seed151_build"
    exit 1
fi
if [ ! -f "$M14_TIER" ] || [ ! -f "$DATA" ] || [ ! -f "$FALLBACK" ]; then
    echo "FAIL: M15 input missing ($M14_TIER, $DATA, $FALLBACK)"
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/casual" "$OUT/agg" "$OUT/mut" "$OUT/native"
cd "$ROOT" || exit 1

is_num() {
    case "${1:-}" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}
field() {
    key="$1"
    line="$2"
    printf '%s\n' "$line" | sed -n "s/.* $key=\([0-9-][0-9]*\).*/\1/p"
}
hash_of() { sha256sum "$1" | cut -d' ' -f1; }
DATA_SHA_BEFORE="$(hash_of "$DATA")"
FALLBACK_SHA_BEFORE="$(hash_of "$FALLBACK")"

# ---------------------------------------------------------------------------
# FAST 1: nested M14 (which nests M13 -> M12 -> M10.1 -> M10 -> ... -> M1)
# ---------------------------------------------------------------------------
echo "== FAST: M14 regression (tier_m14_assets.sh) =="
M14LOG="$OUT/m14.log"
if ZIG="$ZIG" OUT="$OUT/m14" sh "$M14_TIER" >"$M14LOG" 2>&1; then
    pass_case "tier_m14_assets.sh green (M14 + M13 -> M1)"
else
    fail_case "tier_m14_assets.sh failed (see $M14LOG)"
fi
tail -16 "$M14LOG" | indent
if grep -q '^TIER_M14 PASS ' "$M14LOG" && ! grep -q '^TIER_M14 FAIL ' "$M14LOG"; then
    pass_case "tier_m14_assets summary PASS"
else
    fail_case "tier_m14_assets summary missing/FAIL"
fi
if grep -q '^[[:space:]]*FAIL - ' "$M14LOG"; then
    fail_case "tier_m14_assets reported a FAIL line"
else
    pass_case "tier_m14_assets reports no failing-case lines"
fi

M13LOG="$OUT/m14/tier_m13.log"
M12LOG="$OUT/m14/m13/tier_m12.log"
M10LOG="$OUT/m14/m13/m12/m101/tier_m10.log"
if [ -f "$M13LOG" ] && grep -q '^TIER_M13 PASS ' "$M13LOG" \
    && ! grep -q '^TIER_M13 FAIL ' "$M13LOG"; then
    pass_case "nested tier_m13_content summary PASS"
else
    fail_case "nested tier_m13_content summary missing/FAIL (see $M13LOG)"
fi
if [ -f "$M12LOG" ] && grep -q '^TIER_M12 PASS ' "$M12LOG" \
    && ! grep -q '^TIER_M12 FAIL ' "$M12LOG"; then
    pass_case "nested tier_m12_audio summary PASS"
else
    fail_case "nested tier_m12_audio summary missing/FAIL (see $M12LOG)"
fi
if [ -f "$M10LOG" ] && grep -q '^TIER_M10 PASS ' "$M10LOG" \
    && ! grep -q '^TIER_M10 FAIL ' "$M10LOG"; then
    pass_case "nested tier_m10_assets summary PASS"
else
    fail_case "nested tier_m10_assets summary missing/FAIL (see $M10LOG)"
fi
if [ -f "$M13LOG" ] && grep -q 'M13_SIM PASS ' "$M13LOG" \
    && ! grep -q 'M13_SIM FAIL ' "$M13LOG"; then
    pass_case "nested M13_SIM summary PASS"
else
    fail_case "nested M13_SIM summary missing/FAIL"
fi

# Nested source-coverage evidence: every material 1–7 has a T2–T4 source and
# the named keystones stay named-drop-only.
DATA_CONTENT_LOG="$OUT/m14/m13/data_content_test/run.log"
M13_CONTENT_LOG="$OUT/m14/m13/m13_content_test/run.log"
for spec in \
    "$DATA_CONTENT_LOG|material_sources_t2_t4_deep_rare_each_band|nested material sources cover materials 1–7" \
    "$M13_CONTENT_LOG|keystones_10_12_named_drop_only|nested keystones 10–12 named-drop-only"; do
    log="${spec%%|*}"
    rest="${spec#*|}"
    case_name="${rest%%|*}"
    label="${rest#*|}"
    if [ -f "$log" ] && grep -qx "ok - $case_name" "$log"; then
        pass_case "$label"
    else
        fail_case "$label missing/failed (see $log)"
    fi
done

# ---------------------------------------------------------------------------
# FAST 2: native undtool.nix
# ---------------------------------------------------------------------------
echo "== FAST: native undtool =="
NATIVE="$OUT/native"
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

# ---------------------------------------------------------------------------
# Gate predicates (also reused by the mutation checks below).
# ---------------------------------------------------------------------------
casual_report_ok() {
    f="$1"
    [ -f "$f" ] || { echo "report missing"; return 1; }
    sim="$(grep -m1 '^sim-full ' "$f")"
    [ -n "$sim" ] || { echo "no sim-full line"; return 1; }
    [ "$(field policy "$sim")" = "1" ] || { echo "policy != 1"; return 1; }
    [ "$(field completed "$sim")" = "1" ] || { echo "completed != 1"; return 1; }
    [ "$(field cap_hit "$sim")" = "0" ] || { echo "cap_hit != 0"; return 1; }
    tgt="$(grep -m1 '^targets ' "$f")"
    [ -n "$tgt" ] || { echo "no targets line"; return 1; }
    [ "$(field boat_t3 "$tgt")" = "1" ] || { echo "boat_t3 != 1"; return 1; }
    [ "$(field cosmetics "$tgt")" = "12" ] || { echo "cosmetics != 12"; return 1; }
    [ "$(field journal "$tgt")" = "52" ] || { echo "journal != 52"; return 1; }
    [ "$(field legends "$tgt")" = "5" ] || { echo "legends != 5"; return 1; }
    [ "$(field boss "$tgt")" = "1" ] || { echo "boss != 1"; return 1; }
    dead="$(grep -m1 '^dead ' "$f")"
    [ -n "$dead" ] || { echo "no dead line"; return 1; }
    [ "$(field dead_days "$dead")" = "0" ] || { echo "dead_days != 0"; return 1; }
    id=1
    while [ "$id" -le 7 ]; do
        ml="$(grep -m1 "^material id=$id " "$f")"
        [ -n "$ml" ] || { echo "material $id missing"; return 1; }
        inc="$(field income "$ml")"
        if ! is_num "$inc" || [ "$inc" -le 0 ]; then
            echo "material $id income not positive"
            return 1
        fi
        id=$((id + 1))
    done
    p9="$(grep -m1 '^part id=9 ' "$f")"
    inc="$(field income "$p9")"
    if ! is_num "$inc" || [ "$inc" -le 0 ]; then
        echo "Steel Fins (part 9) income not positive"
        return 1
    fi
    return 0
}

part_lines_ok() {
    f="$1"
    id=1
    while [ "$id" -le 13 ]; do
        grep -q "^part id=$id " "$f" || return 1
        id=$((id + 1))
    done
    return 0
}

zone_telemetry_ok() {
    f="$1"
    [ -f "$f" ] || return 1
    rows="$(grep -c '^zone ' "$f")"
    [ "$rows" -eq 18 ] || return 1
    z=1
    while [ "$z" -le 9 ]; do
        [ "$(grep -c "^zone z=$z phase=0 " "$f")" -eq 1 ] || return 1
        [ "$(grep -c "^zone z=$z phase=1 " "$f")" -eq 1 ] || return 1
        z=$((z + 1))
    done
    z=1
    while [ "$z" -le 8 ]; do
        sum=0
        p=0
        while [ "$p" -le 1 ]; do
            line="$(grep -m1 "^zone z=$z phase=$p " "$f")"
            v="$(field phases_spent "$line")"
            is_num "$v" || return 1
            sum=$((sum + v))
            p=$((p + 1))
        done
        [ "$sum" -gt 0 ] || return 1
        z=$((z + 1))
    done
    return 0
}

t1_gate_ok() {
    f="$1"
    [ -f "$f" ] || return 1
    n=0
    while read -r tok acts rare rest; do
        [ "$tok" = "token" ] && continue
        is_num "$acts" || return 1
        n=$((n + 1))
        [ "$acts" -le 12 ] || return 1
        case "$tok" in
            anemoniacus|freezing_perch)
                is_num "$rare" || return 1
                [ "$rare" -le 12000 ] || return 1
                ;;
        esac
    done <"$f"
    [ "$n" -eq 5 ] || return 1
    return 0
}

tier_rows_ok() {
    f="$1"
    [ -f "$f" ] || return 1
    t2=0
    t3=0
    t4=0
    while read -r idx tier rest; do
        case "$tier" in
            T2|T3|T4) : ;;
            *) continue ;;
        esac
        wa="$(printf '%s\n' "$rest" | sed -n 's/^tool=[^ ]* worst_actions=\([0-9][0-9]*\).*/\1/p')"
        is_num "$wa" || return 1
        case "$tier" in
            T2)
                t2=$((t2 + 1))
                [ "$wa" -le 12 ] || return 1
                ;;
            T3)
                t3=$((t3 + 1))
                [ "$wa" -le 14 ] || return 1
                ;;
            T4)
                t4=$((t4 + 1))
                [ "$wa" -le 15 ] || return 1
                ;;
        esac
    done <"$f"
    [ "$t2" -gt 0 ] && [ "$t3" -gt 0 ] && [ "$t4" -gt 0 ] || return 1
    return 0
}

boss_gate_ok() {
    f="$1"
    [ -f "$f" ] || return 1
    h150=""
    h200=""
    while IFS= read -r line; do
        case "$line" in
            "hull=150 variant=0 "*)
                h150="$(printf '%s\n' "$line" | sed -n 's/.*rate_pm=\([0-9][0-9]*\).*/\1/p')"
                ;;
            "hull=200 variant=0 "*)
                h200="$(printf '%s\n' "$line" | sed -n 's/.*rate_pm=\([0-9][0-9]*\).*/\1/p')"
                ;;
        esac
    done <"$f"
    is_num "$h150" && is_num "$h200" || return 1
    [ "$h150" -ge 500 ] || return 1
    [ "$h200" -ge 900 ] || return 1
    return 0
}

median_of() {
    f="$1"
    n="$(wc -l <"$f" | tr -d ' ')"
    sort -n "$f" >"$f.sorted"
    if [ $((n % 2)) -eq 1 ]; then
        sed -n "$(((n + 1) / 2))p" "$f.sorted"
    else
        a="$(sed -n "$((n / 2))p" "$f.sorted")"
        b="$(sed -n "$((n / 2 + 1))p" "$f.sorted")"
        awk -v a="$a" -v b="$b" \
            'BEGIN { s = a + b; if (s % 2 == 0) printf "%d\n", s / 2; else printf "%.1f\n", s / 2 }'
    fi
}

# ---------------------------------------------------------------------------
# FAST 3: simulated dead-day fixtures (hand trace, manufactured, negative)
# ---------------------------------------------------------------------------
echo "== FAST: simfull dead-day fixtures =="
SF="$OUT/simfull_test"
mkdir -p "$SF"
if "$ZIG" -fsafe -W -osl --output-dir "$SF" \
    "$TESTS/simfull_test.zig" >"$SF/zig.log" 2>&1; then
    pass_case "simfull_test -fsafe -W compile clean"
    if sh "$SF/build_target.sh" linux "$SF/simfull_test" >"$SF/build.log" 2>&1; then
        pass_case "simfull_test built natively (build_target.sh linux)"
        timeout 180 "$SF/simfull_test" >"$SF/run.log" 2>&1
        rc=$?
        indent <"$SF/run.log"
        if [ "$rc" -eq 0 ] && grep -qx "simfull_test PASS" "$SF/run.log" \
            && ! grep -q '^FAIL - ' "$SF/run.log"; then
            pass_case "simfull_test PASS (exit 0)"
            for c in hand_trace_30_day post_hunt_dead_day \
                empty_zone_startup_exempt current_zone_empty_not_dead; do
                if grep -qx "ok - $c" "$SF/run.log"; then
                    pass_case "simfull dead-day case: $c"
                else
                    fail_case "simfull dead-day case: $c missing/failed"
                fi
            done
        else
            fail_case "simfull_test did not pass (rc=$rc; see $SF/run.log)"
        fi
    else
        fail_case "simfull_test native link failed (see $SF/build.log)"
        tail -20 "$SF/build.log" | indent
    fi
else
    fail_case "simfull_test -fsafe -W compile failed (see $SF/zig.log)"
    tail -20 "$SF/zig.log" | indent
fi

# ---------------------------------------------------------------------------
# FAST 4: CASUAL sweep 0–15 (completion/S3 policy)
# ---------------------------------------------------------------------------
echo "== FAST: CASUAL seeds 0–15 (--sim-full, days-cap $DAYS_CAP) =="
CASUAL_OK=0
CASUAL_ZONE_OK=0
CASUAL_PART_OK=0
MAX_GAP=0
: >"$OUT/casual_boat_days.txt"
: >"$OUT/casual_100_days.txt"
if [ "$NIX_OK" -eq 1 ]; then
    for s in $SEEDS; do
        LOG="$OUT/casual/s$s.txt"
        timeout 300 "$NIX" --sim-full --policy 1 --seed "$s" \
            --days-cap "$DAYS_CAP" --report "$LOG" \
            >"$OUT/casual/s$s.err" 2>&1
        rc=$?
        if [ "$rc" -ne 0 ] || [ ! -f "$LOG" ]; then
            fail_case "CASUAL seed $s exited $rc / missing report"
            continue
        fi
        if reason="$(casual_report_ok "$LOG")"; then
            CASUAL_OK=$((CASUAL_OK + 1))
        else
            fail_case "CASUAL seed $s gate failed: $reason"
        fi
        if zone_telemetry_ok "$LOG"; then
            CASUAL_ZONE_OK=$((CASUAL_ZONE_OK + 1))
        else
            fail_case "CASUAL seed $s per-zone telemetry incomplete"
        fi
        if part_lines_ok "$LOG"; then
            CASUAL_PART_OK=$((CASUAL_PART_OK + 1))
        else
            fail_case "CASUAL seed $s part telemetry incomplete"
        fi
        tgt="$(grep -m1 '^targets ' "$LOG")"
        dead="$(grep -m1 '^dead ' "$LOG")"
        field days_boat_max "$tgt" >>"$OUT/casual_boat_days.txt"
        field days_100 "$tgt" >>"$OUT/casual_100_days.txt"
        gap="$(field max_gap_phases "$dead")"
        if is_num "$gap" && [ "$gap" -gt "$MAX_GAP" ]; then
            MAX_GAP="$gap"
        fi
    done
else
    for s in $SEEDS; do
        fail_case "CASUAL seed $s skipped (undtool.nix did not build)"
    done
fi

if [ "$CASUAL_OK" -eq 16 ]; then
    pass_case "CASUAL 16/16 completed=1 cap_hit=0 (S3 completion proven)"
else
    fail_case "CASUAL completion only $CASUAL_OK/16"
fi
if [ "$CASUAL_ZONE_OK" -eq 16 ]; then
    pass_case "per-zone telemetry present on all 16 CASUAL seeds (18 rows; Z1–Z8 exercised)"
else
    fail_case "per-zone telemetry incomplete on $((16 - CASUAL_ZONE_OK))/16 CASUAL seeds"
fi
if [ "$CASUAL_PART_OK" -eq 16 ]; then
    pass_case "part telemetry present (ids 1–13; keystones 8–12 report-only)"
else
    fail_case "part telemetry incomplete on $((16 - CASUAL_PART_OK))/16 CASUAL seeds"
fi

BOAT_MED="$(median_of "$OUT/casual_boat_days.txt")"
C100_MED="$(median_of "$OUT/casual_100_days.txt")"
BOAT_MIN="$(sort -n "$OUT/casual_boat_days.txt" | sed -n '1p')"
BOAT_MAX="$(sort -n "$OUT/casual_boat_days.txt" | sed -n '$p')"
C100_MIN="$(sort -n "$OUT/casual_100_days.txt" | sed -n '1p')"
C100_MAX="$(sort -n "$OUT/casual_100_days.txt" | sed -n '$p')"
if [ "$BOAT_MED" = "562.5" ]; then
    pass_case "CASUAL boat-T3 median 562.5 days recorded (S3)"
else
    fail_case "CASUAL boat-T3 median expected 562.5, got $BOAT_MED"
fi
if [ "$C100_MED" = "1956" ]; then
    pass_case "CASUAL 100% median 1956 days recorded (S3)"
else
    fail_case "CASUAL 100% median expected 1956, got $C100_MED"
fi

for id in 1 2 3 4 5 6 7; do
    total="$(awk -v want="$id" '$1 == "material" && $2 == "id=" want {
        for (i = 3; i <= NF; i += 1) if ($i ~ /^income=/) { split($i, a, "="); s += a[2] }
    } END { print s + 0 }' "$OUT"/casual/s*.txt)"
    printf 'material %s total_income=%s\n' "$id" "$total"
done
for id in 8 9 10 11 12 13; do
    total="$(awk -v want="$id" '$1 == "part" && $2 == "id=" want {
        for (i = 3; i <= NF; i += 1) if ($i ~ /^income=/) { split($i, a, "="); s += a[2] }
    } END { print s + 0 }' "$OUT"/casual/s*.txt)"
    printf 'part %s total_income=%s\n' "$id" "$total"
done | indent
pass_case "keystones 8–12 and part 13 report-only (not gated)"
if is_num "$MAX_GAP"; then
    pass_case "CASUAL max_gap_phases reported (worst=$MAX_GAP)"
else
    fail_case "CASUAL max_gap_phases missing/unparsable"
fi

# ---------------------------------------------------------------------------
# FAST 5: AGGRESSIVE sweep 0–15 (report-only control)
# ---------------------------------------------------------------------------
echo "== FAST: AGGRESSIVE seeds 0–15 (report-only) =="
AGG_OK=0
AGG_T3=0
AGG_CAP=0
AGG_DEAD_BAD=0
AGG_GAP=0
if [ "$NIX_OK" -eq 1 ]; then
    for s in $SEEDS; do
        LOG="$OUT/agg/s$s.txt"
        timeout 300 "$NIX" --sim-full --policy 0 --seed "$s" \
            --days-cap "$DAYS_CAP" --report "$LOG" \
            >"$OUT/agg/s$s.err" 2>&1
        rc=$?
        if [ "$rc" -ne 0 ] || [ ! -f "$LOG" ]; then
            fail_case "AGGRESSIVE seed $s exited $rc / missing report"
            continue
        fi
        sim="$(grep -m1 '^sim-full ' "$LOG")"
        tgt="$(grep -m1 '^targets ' "$LOG")"
        dead="$(grep -m1 '^dead ' "$LOG")"
        if [ -z "$sim" ] || [ -z "$tgt" ] || [ -z "$dead" ]; then
            fail_case "AGGRESSIVE seed $s malformed report"
            continue
        fi
        AGG_OK=$((AGG_OK + 1))
        [ "$(field boat_t3 "$tgt")" = "1" ] && AGG_T3=$((AGG_T3 + 1))
        [ "$(field cap_hit "$sim")" = "1" ] && AGG_CAP=$((AGG_CAP + 1))
        dd="$(field dead_days "$dead")"
        [ "$dd" = "0" ] || AGG_DEAD_BAD=$((AGG_DEAD_BAD + 1))
        gap="$(field max_gap_phases "$dead")"
        if is_num "$gap" && [ "$gap" -gt "$AGG_GAP" ]; then
            AGG_GAP="$gap"
        fi
    done
else
    for s in $SEEDS; do
        fail_case "AGGRESSIVE seed $s skipped (undtool.nix did not build)"
    done
fi
if [ "$AGG_OK" -eq 16 ]; then
    pass_case "AGGRESSIVE report-only: $AGG_T3/16 boat T3, $AGG_CAP/16 cap_hit (not gated)"
else
    fail_case "AGGRESSIVE only $AGG_OK/16 usable reports"
fi
if [ "$AGG_DEAD_BAD" -eq 0 ]; then
    pass_case "AGGRESSIVE dead days 0 on all 16 seeds (max_gap=$AGG_GAP)"
else
    fail_case "AGGRESSIVE dead days nonzero on $AGG_DEAD_BAD/16 seeds"
fi

# ---------------------------------------------------------------------------
# FAST 6: fight gates (nested M3 T1 table + nested M13_SIM T2–T4 rows) and
# boss Armor gates (nested M13_SIM variant 0).
# ---------------------------------------------------------------------------
echo "== FAST: fight + boss gates from nested evidence =="
T1TAB="$(find "$OUT/m14" -type f -name sim_table.txt -print 2>/dev/null | sed -n '1p')"
ROWS="$(find "$OUT/m14" -type f -name rows.txt -path '*sim_gate*' -print 2>/dev/null | sed -n '1p')"
BOSS="$(find "$OUT/m14" -type f -name boss.txt -path '*sim_gate*' -print 2>/dev/null | sed -n '1p')"

if [ -n "$T1TAB" ] && t1_gate_ok "$T1TAB"; then
    pass_case "T1 fight gate actions ≤12 (nested M3 sim table)"
else
    fail_case "T1 fight gate failed/missing (table=${T1TAB:-none})"
fi
if [ -n "$ROWS" ] && tier_rows_ok "$ROWS"; then
    pass_case "T2/T3/T4 fight gates ≤12/14/15 (nested M13_SIM rows)"
else
    fail_case "T2/T3/T4 fight gates failed/missing (rows=${ROWS:-none})"
fi
if [ -n "$BOSS" ] && boss_gate_ok "$BOSS"; then
    pass_case "boss Armor ≥50% Hull150 / ≥90% Hull200 (nested M13_SIM)"
else
    fail_case "boss Armor gates failed/missing (boss=${BOSS:-none})"
fi
if [ -n "$ROWS" ]; then
    echo "   nested M13_SIM rows (idx tier tool worst_actions ...):"
    sed 's/^/       /' "$ROWS"
fi
if [ -n "$BOSS" ]; then
    echo "   nested M13_SIM boss rates (variant 0 gates; variants 1–4 report-only):"
    sed 's/^/       /' "$BOSS"
fi

# ---------------------------------------------------------------------------
# FAST 7: non-vacuity — mutate copies in $OUT and prove the same gate fails.
# Committed data/fallback are only hashed, never edited.
# ---------------------------------------------------------------------------
echo "== FAST: non-vacuity mutation checks =="
ORIG="$OUT/casual/s0.txt"
if [ -f "$ORIG" ] && casual_report_ok "$ORIG" >/dev/null; then
    pass_case "non-vacuity baseline: CASUAL seed 0 passes the report gate"
else
    fail_case "non-vacuity baseline: CASUAL seed 0 does not pass the report gate"
fi

MUT="$OUT/mut/report.completed.txt"
sed 's/ completed=1 / completed=0 /' "$ORIG" >"$MUT" 2>/dev/null
if [ ! -s "$MUT" ] || cmp -s "$MUT" "$ORIG"; then
    fail_case "non-vacuity: completed mutation did not change the copy"
elif casual_report_ok "$MUT" >/dev/null; then
    fail_case "non-vacuity: report gate accepted completed=0"
else
    pass_case "non-vacuity: report gate rejects a mutated completed=0 copy"
fi

MUT="$OUT/mut/report.dead.txt"
sed 's/^dead dead_days=0 /dead dead_days=1 /' "$ORIG" >"$MUT" 2>/dev/null
if [ ! -s "$MUT" ] || cmp -s "$MUT" "$ORIG"; then
    fail_case "non-vacuity: dead-day mutation did not change the copy"
elif casual_report_ok "$MUT" >/dev/null; then
    fail_case "non-vacuity: report gate accepted dead_days=1"
else
    pass_case "non-vacuity: report gate rejects a mutated dead_days=1 copy"
fi

MUT="$OUT/mut/report.material.txt"
sed 's/^material id=1 income=[0-9][0-9]* /material id=1 income=0 /' "$ORIG" >"$MUT" 2>/dev/null
if [ ! -s "$MUT" ] || cmp -s "$MUT" "$ORIG"; then
    fail_case "non-vacuity: material mutation did not change the copy"
elif casual_report_ok "$MUT" >/dev/null; then
    fail_case "non-vacuity: report gate accepted zero material income"
else
    pass_case "non-vacuity: report gate rejects a zero-income material copy"
fi

MUT="$OUT/mut/report.zone.txt"
grep -v '^zone z=1 phase=0 ' "$ORIG" >"$MUT" 2>/dev/null
if [ ! -s "$MUT" ] || cmp -s "$MUT" "$ORIG"; then
    fail_case "non-vacuity: zone-row mutation did not change the copy"
elif zone_telemetry_ok "$MUT"; then
    fail_case "non-vacuity: zone telemetry gate accepted a missing zone row"
else
    pass_case "non-vacuity: zone telemetry gate rejects a missing zone/phase row"
fi

if [ -n "$T1TAB" ]; then
    MUT="$OUT/mut/m3_sim_table.txt"
    sed 's/^eel [0-9][0-9]* /eel 99 /' "$T1TAB" >"$MUT" 2>/dev/null
    if [ ! -s "$MUT" ] || cmp -s "$MUT" "$T1TAB"; then
        fail_case "non-vacuity: T1 table mutation did not change the copy"
    elif t1_gate_ok "$MUT"; then
        fail_case "non-vacuity: T1 fight gate accepted actions=99"
    else
        pass_case "non-vacuity: T1 fight gate rejects a mutated over-limit row"
    fi
fi

if [ -n "$ROWS" ]; then
    MUT="$OUT/mut/rows.txt"
    sed 's/ worst_actions=[0-9][0-9]*/ worst_actions=99/' "$ROWS" >"$MUT" 2>/dev/null
    if [ ! -s "$MUT" ] || cmp -s "$MUT" "$ROWS"; then
        fail_case "non-vacuity: rows mutation did not change the copy"
    elif tier_rows_ok "$MUT"; then
        fail_case "non-vacuity: T2–T4 fight gate accepted actions=99"
    else
        pass_case "non-vacuity: T2–T4 fight gate rejects a mutated over-limit row"
    fi
fi

if [ -n "$BOSS" ]; then
    MUT="$OUT/mut/boss.txt"
    sed 's/^hull=150 variant=0 defeats=[0-9][0-9]* total=[0-9][0-9]* rate_pm=[0-9][0-9]*/hull=150 variant=0 defeats=0 total=3200 rate_pm=0/' \
        "$BOSS" >"$MUT" 2>/dev/null
    if [ ! -s "$MUT" ] || cmp -s "$MUT" "$BOSS"; then
        fail_case "non-vacuity: boss mutation did not change the copy"
    elif boss_gate_ok "$MUT"; then
        fail_case "non-vacuity: boss gate accepted a 0% Hull150 copy"
    else
        pass_case "non-vacuity: boss gate rejects a mutated 0% Hull150 copy"
    fi
fi

DATA_SHA_AFTER="$(hash_of "$DATA")"
FALLBACK_SHA_AFTER="$(hash_of "$FALLBACK")"
if [ "$DATA_SHA_BEFORE" = "$DATA_SHA_AFTER" ]; then
    pass_case "committed data.z98 unchanged by the balance tier"
else
    fail_case "committed data.z98 changed during the balance tier"
fi
if [ "$FALLBACK_SHA_BEFORE" = "$FALLBACK_SHA_AFTER" ]; then
    pass_case "committed fallback_rows.zig unchanged by the balance tier"
else
    fail_case "committed fallback_rows.zig changed during the balance tier"
fi

# ---------------------------------------------------------------------------
# S3 / median summary (durable record next to the scratch OUT).
# ---------------------------------------------------------------------------
SUMMARY="$OUT/m15_balance_summary.txt"
{
    echo "policy=CASUAL seeds=0-15 completed=$CASUAL_OK/16 cap_hit=0"
    echo "s3_boat_t3_median_days=$BOAT_MED range=$BOAT_MIN-$BOAT_MAX"
    echo "s3_100_median_days=$C100_MED range=$C100_MIN-$C100_MAX"
    echo "casual_dead_days=0 max_gap_phases=$MAX_GAP"
    echo "aggressive_boat_t3=$AGG_T3/16 cap_hit=$AGG_CAP/16 dead_days=0 max_gap_phases=$AGG_GAP (report-only)"
    echo "fight_gates=T1<=12 T2<=12 T3<=14 T4<=15"
    echo "boss_armor=Hull150>=50% Hull200>=90%"
} >"$SUMMARY"
echo "== S3 / balance summary =="
indent <"$SUMMARY"

echo
echo "== tier_m15_balance summary: $PASSES passed, $FAILS failed =="
if [ "$FAILS" -ne 0 ]; then
    echo "TIER_M15 FAIL $PASSES passed / $FAILS failed"
    exit 1
fi
echo "TIER_M15 PASS $PASSES passed / $FAILS failed"
exit 0
