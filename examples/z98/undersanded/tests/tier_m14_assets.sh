#!/bin/sh
# tier_m14_assets.sh — UNDERSANDED M14 full-game asset acceptance tier
# (plan 2026-11-12-undersanded-m14-t234-assets-plan Task 3; spec §21.1/§21.6,
# §30, §35, §36 M14, §38 P35).
#
# FAST, native only (no Wine/X11 gate):
#   * nest tier_m13_content.sh (M13 -> M12 -> M10.1 -> M10 -> M9 -> ... -> M1)
#     and require TIER_M13 PASS plus the nested TIER_M12/TIER_M10 summaries
#   * pin the updated TIER_M10 exact values: 31 A / 45 V / 1 F, resident
#     indexed 360,240, LUTs 40,448, resident total 400,688, full A RLE 89,866,
#     demo subset 62,956, largest background 8,228 B (bg_z4)
#   * parse the committed assets.man as shell text: exact A-name order with
#     bg_z4..bg_z8 at indices 26-30, V/F counts, resident budget, demo/full
#     encoded totals and caps, then repeat the accounting on the committed
#     `.zsp` files (demo <=400 KB, full <=750 KB, each background <=120 KB)
#   * build undtool.nix and require `--validate-assets` rc 0 on the full
#     manifest; a mutated manifest copy must be rejected (non-vacuity)
#   * compile/run m14_zone_bind_test: dock/default->bg_a, Z1->bg_a, Z2->bg_b,
#     Z3->bg_c, Z4..Z8->bg_z4..bg_z8, boss(D)->bg_d, all through one resident
#     background buffer; pin art_test's one-resident case from the nested log
#   * pin the art golden (`0x8e103355`) and all 16 terminal dump-golden hashes;
#     copies mutated in /tmp must fail the same checks (committed files stay
#     byte-identical)
#   * P19: no committed Python/bytecode/SVG-converter file under the example
#     and no scripting-runtime invocation in this tier
#   * non-vacuity: a manifest copy is rejected by the validator, a budget copy
#     fails the same cap guard, and golden copies fail the pinned checks
#
# Env: ZIG       compiler (default /tmp/seed151_build/zig1_5_clean)
#      OUT       scratch dir (default /tmp/undersanded_m14_assets_tier)
#      M13_TIER  nested M13 tier path override
#
# Run from anywhere (paths resolved from this script); fresh OUT each run.
# Exits non-zero on any failure and prints
# `TIER_M14 PASS <n> passed / <m> failed`.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UNDDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$UNDDIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
OUT="${OUT:-/tmp/undersanded_m14_assets_tier}"
TESTS="examples/z98/undersanded/tests"
MANIFEST="$UNDDIR/assets/assets.man"
ASSET_OUT="$UNDDIR/assets/out"
FIXTURES="$UNDDIR/tests/fixtures"
ART_GOLDEN="$FIXTURES/art_fight.golden"
M13_TIER="${M13_TIER:-$SCRIPT_DIR/tier_m13_content.sh}"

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
if [ ! -f "$MANIFEST" ] || [ ! -d "$ASSET_OUT" ] \
    || [ ! -f "$ART_GOLDEN" ] || [ ! -f "$M13_TIER" ]; then
    echo "FAIL: M14 asset input missing ($MANIFEST, $ASSET_OUT, $ART_GOLDEN, $M13_TIER)"
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"
cp "$MANIFEST" "$OUT/assets.man.orig"
cd "$ROOT" || exit 1

# ---------------------------------------------------------------------------
# FAST 1: nested M13 (which nests M12 -> M10.1 -> M10 -> M9 -> ... -> M1)
# ---------------------------------------------------------------------------
echo "== FAST: M13 regression (tier_m13_content.sh) =="
M13LOG="$OUT/tier_m13.log"
if ZIG="$ZIG" OUT="$OUT/m13" FIXTURES="$FIXTURES" sh "$M13_TIER" \
    >"$M13LOG" 2>&1; then
    pass_case "tier_m13_content.sh green (M13 + M12 -> M1)"
else
    fail_case "tier_m13_content.sh failed (see $M13LOG)"
fi
tail -12 "$M13LOG" | indent
if grep -q '^TIER_M13 PASS ' "$M13LOG" && ! grep -q '^TIER_M13 FAIL ' "$M13LOG"; then
    pass_case "tier_m13_content summary PASS"
else
    fail_case "tier_m13_content summary missing/FAIL"
fi
if grep -q '^[[:space:]]*FAIL - ' "$M13LOG"; then
    fail_case "tier_m13_content reported a FAIL line"
else
    pass_case "tier_m13_content reports no failing-case lines"
fi
if grep -q 'M13_SIM PASS ' "$M13LOG" && ! grep -q 'M13_SIM FAIL ' "$M13LOG"; then
    pass_case "nested M13_SIM summary PASS"
else
    fail_case "nested M13_SIM summary missing/FAIL"
fi

M12LOG="$OUT/m13/tier_m12.log"
if [ -f "$M12LOG" ] && grep -q '^TIER_M12 PASS ' "$M12LOG" \
    && ! grep -q '^TIER_M12 FAIL ' "$M12LOG"; then
    pass_case "nested tier_m12_audio summary PASS"
else
    fail_case "nested tier_m12_audio summary missing/FAIL (see $M12LOG)"
fi
M101LOG="$OUT/m13/m12/tier_m101.log"
if [ -f "$M101LOG" ] && grep -q '^TIER_M10\.1 PASS ' "$M101LOG" \
    && ! grep -q '^TIER_M10\.1 FAIL ' "$M101LOG"; then
    pass_case "nested tier_m101_ux summary PASS"
else
    fail_case "nested tier_m101_ux summary missing/FAIL (see $M101LOG)"
fi
M10LOG="$OUT/m13/m12/m101/tier_m10.log"
if [ -f "$M10LOG" ] && grep -q '^TIER_M10 PASS ' "$M10LOG" \
    && ! grep -q '^TIER_M10 FAIL ' "$M10LOG"; then
    pass_case "nested tier_m10_assets summary PASS"
else
    fail_case "nested tier_m10_assets summary missing/FAIL (see $M10LOG)"
fi
if [ -f "$M10LOG" ] && grep -q '^FAIL - ' "$M10LOG"; then
    fail_case "nested tier_m10_assets reported a FAIL line"
else
    pass_case "nested tier_m10_assets reports no failing-case lines"
fi

require_line() {
    log="$1"
    line="$2"
    label="$3"
    if [ -f "$log" ] && grep -qxF "$line" "$log"; then
        pass_case "$label"
    else
        fail_case "$label"
    fi
}

# Updated TIER_M10 exact values (M14 final ledger/budget).
for spec in \
    "ok   - A rows = 31|TIER_M10 pins 31 A rows" \
    "ok   - V rows = 45|TIER_M10 pins 45 V rows" \
    "ok   - F rows = 1|TIER_M10 pins 1 F row" \
    "ok   - resident indexed bytes (non-bg + largest bg) = 360240|TIER_M10 pins resident indexed 360240" \
    "ok   - LUT bytes (512*(A+V)+3*512) = 40448|TIER_M10 pins LUT bytes 40448" \
    "ok   - resident indexed + LUT bytes = 400688|TIER_M10 pins resident total 400688" \
    "ok   - manifest A encoded total = 89866|TIER_M10 pins full A encoded 89866" \
    "ok   - demo A encoded total (original 26) = 62956|TIER_M10 pins demo A encoded 62956" \
    "ok   - largest background encoded = 8228|TIER_M10 pins largest background 8228" \
    "ok   - largest background name = bg_z4|TIER_M10 pins largest background bg_z4" \
    "ok   - on-disk RLE total = 89866|TIER_M10 pins on-disk full RLE 89866" \
    "ok   - on-disk demo RLE total (original 26) = 62956|TIER_M10 pins on-disk demo RLE 62956"; do
    line="${spec%%|*}"
    label="${spec#*|}"
    require_line "$M10LOG" "$line" "$label"
done

M9_ART_LOG="$OUT/m13/m12/m101/m10/m9/art_test/run.log"
require_case() {
    log="$1"
    case_name="$2"
    if [ -f "$log" ] && grep -qx "ok - $case_name" "$log"; then
        pass_case "$(basename "$(dirname "$log")"): $case_name"
    else
        fail_case "$(basename "$(dirname "$log")"): $case_name missing/failed"
    fi
}
for c in assets_manifest_decode_31a_12v background_one_resident_slot \
    assets_missing_fallback_deterministic assets_malformed_v_manifest_falls_back \
    golden_art_fight_640x480; do
    require_case "$M9_ART_LOG" "$c"
done

# ---------------------------------------------------------------------------
# FAST 2: assets.man ledger + resident budget + demo/full disk accounting
# ---------------------------------------------------------------------------
echo "== FAST: assets.man ledger + resident/disk budgets =="
is_num() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}
is_kind() {
    case "$1" in
        creature|bg|boat|overlay) return 0 ;;
        *) return 1 ;;
    esac
}
is_demo_a() {
    case "$1" in
        eel00|tuna00|crab00|jelly00|barn00|anem00|ray00|squid00|angler00|wrasse00|boss00) return 0 ;;
        bg_a|bg_b|bg_c|bg_d|bg_dock) return 0 ;;
        boat00) return 0 ;;
        fig_merm|fig_angl|fig_krak|flag_pen|flag_ref|flag_trn) return 0 ;;
        dec_barn|dec_sqid|dec_boss) return 0 ;;
        *) return 1 ;;
    esac
}

A_ROWS=0
V_ROWS=0
F_ROWS=0
OTHER_ROWS=0
NON_BG_INDEXED=0
BG_AREA_MAX=0
A_ENC_TOTAL=0
DEMO_A_ENC_TOTAL=0
BG_MAX=0
BG_MAX_NAME=""
A_NAMES=""
A_TAIL=""

while IFS=' ' read -r tag f1 f2 f3 f4 f5 f6 extra; do
    case "$tag" in
        A)
            A_ROWS=$((A_ROWS + 1))
            if [ -n "${extra:-}" ] || ! is_kind "${f2:-}" \
                || ! is_num "${f3:-}" || ! is_num "${f4:-}" \
                || ! is_num "${f5:-}" || [ -z "${f6:-}" ]; then
                OTHER_ROWS=$((OTHER_ROWS + 1))
                continue
            fi
            AREA=$((f3 * f4))
            if [ "$f2" = "bg" ]; then
                if [ "$AREA" -gt "$BG_AREA_MAX" ]; then
                    BG_AREA_MAX=$AREA
                fi
            else
                NON_BG_INDEXED=$((NON_BG_INDEXED + AREA))
            fi
            A_ENC_TOTAL=$((A_ENC_TOTAL + f5))
            if is_demo_a "$f1"; then
                DEMO_A_ENC_TOTAL=$((DEMO_A_ENC_TOTAL + f5))
            fi
            if [ "$f2" = "bg" ] && [ "$f5" -gt "$BG_MAX" ]; then
                BG_MAX=$f5
                BG_MAX_NAME=$f1
            fi
            A_NAMES="${A_NAMES}${f1}
"
            IDX=$((A_ROWS - 1))
            if [ "$IDX" -ge 26 ] && [ "$IDX" -le 30 ]; then
                A_TAIL="${A_TAIL}${IDX} ${f1}
"
            fi
            ;;
        V)
            V_ROWS=$((V_ROWS + 1))
            if [ -n "${extra:-}" ] || ! is_num "${f3:-}" || ! is_num "${f4:-}" \
                || [ -z "${f1:-}" ] || [ -z "${f2:-}" ]; then
                OTHER_ROWS=$((OTHER_ROWS + 1))
            fi
            ;;
        F)
            F_ROWS=$((F_ROWS + 1))
            if [ -n "${extra:-}" ] || [ "$f1" != "font8x16" ] \
                || [ "$f2" != "95" ] || [ "$f3" != "16" ]; then
                OTHER_ROWS=$((OTHER_ROWS + 1))
            fi
            ;;
        *)
            OTHER_ROWS=$((OTHER_ROWS + 1))
            ;;
    esac
done <"$MANIFEST"

EXPECTED_A_NAMES="eel00
tuna00
crab00
jelly00
barn00
anem00
ray00
squid00
angler00
wrasse00
boss00
bg_a
bg_b
bg_c
bg_d
bg_dock
boat00
fig_merm
fig_angl
fig_krak
flag_pen
flag_ref
flag_trn
dec_barn
dec_sqid
dec_boss
bg_z4
bg_z5
bg_z6
bg_z7
bg_z8
"
EXPECTED_A_TAIL="26 bg_z4
27 bg_z5
28 bg_z6
29 bg_z7
30 bg_z8
"

report_eq() {
    label="$1"
    got="$2"
    want="$3"
    if [ "$got" = "$want" ]; then
        pass_case "$label = $want"
    else
        fail_case "$label expected $want, got $got"
    fi
}
report_num() {
    label="$1"
    got="$2"
    want="$3"
    if [ "$got" -eq "$want" ] 2>/dev/null; then
        pass_case "$label = $want"
    else
        fail_case "$label expected $want, got $got"
    fi
}
report_cap() {
    label="$1"
    got="$2"
    cap="$3"
    if [ "$got" -le "$cap" ] 2>/dev/null; then
        pass_case "$label $got <= $cap B"
    else
        fail_case "$label $got > $cap B cap"
    fi
}

report_num "A rows" "$A_ROWS" 31
report_num "V rows" "$V_ROWS" 45
report_num "F rows" "$F_ROWS" 1
report_num "other/blank manifest rows" "$OTHER_ROWS" 0
report_eq "A name ledger/order" "$A_NAMES" "$EXPECTED_A_NAMES"
report_eq "bg_z4..bg_z8 A indices" "$A_TAIL" "$EXPECTED_A_TAIL"

RESIDENT_INDEXED=$((NON_BG_INDEXED + BG_AREA_MAX))
LUT_BYTES=$((512 * (A_ROWS + V_ROWS) + 3 * 512))
RESIDENT_TOTAL=$((RESIDENT_INDEXED + LUT_BYTES))
RESIDENT_INDEXED_MAX=$((1382400))
ARENA_MAX=$((2 * 1024 * 1024))
BG_MAX_CAP=$((120 * 1024))
RLE_MAX=$((400 * 1024))
FULL_RLE_MAX=$((750 * 1024))

report_num "non-bg indexed bytes" "$NON_BG_INDEXED" 168240
report_num "largest background area" "$BG_AREA_MAX" 192000
report_num "resident indexed bytes (non-bg + largest bg)" "$RESIDENT_INDEXED" 360240
report_num "LUT bytes (512*(A+V)+3*512)" "$LUT_BYTES" 40448
report_num "resident indexed + LUT bytes" "$RESIDENT_TOTAL" 400688
report_num "manifest A encoded total" "$A_ENC_TOTAL" 89866
report_num "demo A encoded total (original 26)" "$DEMO_A_ENC_TOTAL" 62956
report_num "largest background encoded" "$BG_MAX" 8228
report_eq "largest background name" "$BG_MAX_NAME" "bg_z4"
report_cap "resident indexed" "$RESIDENT_INDEXED" "$RESIDENT_INDEXED_MAX"
report_cap "resident indexed + LUTs" "$RESIDENT_TOTAL" "$ARENA_MAX"
report_cap "each background encoded" "$BG_MAX" "$BG_MAX_CAP"
report_cap "demo RLE disk (manifest, original 26)" "$DEMO_A_ENC_TOTAL" "$RLE_MAX"
report_cap "full RLE disk (manifest)" "$A_ENC_TOTAL" "$FULL_RLE_MAX"

FILES=0
DISK_TOTAL=0
DISK_DEMO_TOTAL=0
DISK_BG_MAX=0
DISK_BG_MAX_NAME=""
for f in "$ASSET_OUT"/*.zsp; do
    [ -f "$f" ] || continue
    FILES=$((FILES + 1))
    sz="$(wc -c <"$f")"
    DISK_TOTAL=$((DISK_TOTAL + sz))
    name="${f##*/}"
    name="${name%.zsp}"
    if is_demo_a "$name"; then
        DISK_DEMO_TOTAL=$((DISK_DEMO_TOTAL + sz))
    fi
    case "$name" in
        bg_a|bg_b|bg_c|bg_d|bg_dock|bg_z4|bg_z5|bg_z6|bg_z7|bg_z8)
            if [ "$sz" -gt "$DISK_BG_MAX" ]; then
                DISK_BG_MAX=$sz
                DISK_BG_MAX_NAME=$name
            fi
            ;;
    esac
done
report_num "committed .zsp files" "$FILES" 31
report_num "on-disk RLE total" "$DISK_TOTAL" 89866
report_num "on-disk demo RLE total (original 26)" "$DISK_DEMO_TOTAL" 62956
report_num "on-disk largest background" "$DISK_BG_MAX" 8228
report_eq "on-disk largest background name" "$DISK_BG_MAX_NAME" "bg_z4"
report_cap "on-disk demo RLE total" "$DISK_DEMO_TOTAL" "$RLE_MAX"
report_cap "on-disk full RLE total" "$DISK_TOTAL" "$FULL_RLE_MAX"
report_cap "on-disk each background" "$DISK_BG_MAX" "$BG_MAX_CAP"

# Same budget cap guard, reusable on a mutated manifest copy below.
budget_guard() {
    mf="$1"
    nbg=0
    bga=0
    bgenc=0
    aenc=0
    arows=0
    vrows=0
    while IFS=' ' read -r tag g1 g2 g3 g4 g5 rest; do
        case "$tag" in
            A)
                is_num "${g3:-}" || return 1
                is_num "${g4:-}" || return 1
                is_num "${g5:-}" || return 1
                arows=$((arows + 1))
                area=$((g3 * g4))
                aenc=$((aenc + g5))
                if [ "$g2" = "bg" ]; then
                    if [ "$area" -gt "$bga" ]; then bga=$area; fi
                    if [ "$g5" -gt "$bgenc" ]; then bgenc=$g5; fi
                else
                    nbg=$((nbg + area))
                fi
                ;;
            V)
                vrows=$((vrows + 1))
                ;;
        esac
    done <"$mf"
    [ "$arows" -eq 31 ] || return 1
    [ "$vrows" -eq 45 ] || return 1
    [ "$bgenc" -le "$BG_MAX_CAP" ] || return 1
    [ "$aenc" -le "$FULL_RLE_MAX" ] || return 1
    ri=$((nbg + bga))
    luts=$((512 * (arows + vrows) + 3 * 512))
    [ "$ri" -le "$RESIDENT_INDEXED_MAX" ] || return 1
    [ "$((ri + luts))" -le "$ARENA_MAX" ] || return 1
    return 0
}

if budget_guard "$MANIFEST"; then
    pass_case "budget guard accepts the committed manifest"
else
    fail_case "budget guard rejected the committed manifest"
fi

# ---------------------------------------------------------------------------
# FAST 3: native undtool --validate-assets + mutated-manifest non-vacuity
# ---------------------------------------------------------------------------
echo "== FAST: undtool --validate-assets =="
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
    timeout 120 "$NIX" --validate-assets "$MANIFEST" "$ASSET_OUT" \
        >"$OUT/validate_assets.log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] && ! grep -q 'undtool:' "$OUT/validate_assets.log"; then
        pass_case "undtool --validate-assets full manifest rc 0"
    else
        fail_case "undtool --validate-assets full manifest failed (rc=$rc)"
        indent <"$OUT/validate_assets.log"
    fi

    MUT_MAN="$OUT/assets.mutated.man"
    : >"$MUT_MAN"
    while IFS= read -r line; do
        case "$line" in
            "A eel00 creature 96 96 1586 0,6")
                printf '%s\n' "A eel00 creature 96 96 1586 0,7" >>"$MUT_MAN"
                ;;
            *)
                printf '%s\n' "$line" >>"$MUT_MAN"
                ;;
        esac
    done <"$MANIFEST"
    if cmp -s "$MUT_MAN" "$MANIFEST"; then
        fail_case "non-vacuity: mutated manifest copy did not change"
    else
        pass_case "non-vacuity: mutated manifest copy differs from committed ledger"
    fi
    timeout 120 "$NIX" --validate-assets "$MUT_MAN" "$ASSET_OUT" \
        >"$OUT/validate_assets_mutated.log" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ] \
        && grep -q 'invalid: ledger mismatch' "$OUT/validate_assets_mutated.log"; then
        pass_case "non-vacuity: validator rejects mutated manifest (rc=$rc)"
    else
        fail_case "non-vacuity: validator accepted mutated manifest (rc=$rc)"
        indent <"$OUT/validate_assets_mutated.log"
    fi

    MUT_BUDGET="$OUT/assets.budget.man"
    : >"$MUT_BUDGET"
    while IFS= read -r line; do
        case "$line" in
            "A bg_z4 bg 640 300 8228 1,3,12,15")
                printf '%s\n' "A bg_z4 bg 640 300 200000 1,3,12,15" >>"$MUT_BUDGET"
                ;;
            *)
                printf '%s\n' "$line" >>"$MUT_BUDGET"
                ;;
        esac
    done <"$MANIFEST"
    if cmp -s "$MUT_BUDGET" "$MANIFEST"; then
        fail_case "non-vacuity: mutated budget copy did not change"
    else
        pass_case "non-vacuity: mutated budget copy differs from committed manifest"
    fi
    if budget_guard "$MUT_BUDGET"; then
        fail_case "non-vacuity: budget guard accepted the over-cap copy"
    else
        pass_case "non-vacuity: budget guard rejects the over-cap copy"
    fi
else
    fail_case "undtool --validate-assets full manifest rc 0 (undtool.nix did not build)"
    fail_case "non-vacuity: validator rejects mutated manifest (undtool.nix did not build)"
    fail_case "non-vacuity: budget guard rejects the over-cap copy (undtool.nix did not build)"
fi
if cmp -s "$MANIFEST" "$OUT/assets.man.orig"; then
    pass_case "committed assets.man unchanged after non-vacuity copies"
else
    fail_case "committed assets.man was disturbed by non-vacuity copies"
fi

# ---------------------------------------------------------------------------
# FAST 4: zone binding + one resident background (M14 helper + art_test)
# ---------------------------------------------------------------------------
echo "== FAST: zone binding + one resident background =="
ZONE_DIR="$OUT/m14_zone_bind_test"
mkdir -p "$ZONE_DIR"
if "$ZIG" -fsafe -W -osl --output-dir "$ZONE_DIR" \
    "$TESTS/m14_zone_bind_test.zig" >"$ZONE_DIR/zig.log" 2>&1; then
    pass_case "m14_zone_bind_test -fsafe -W compile clean"
    if sh "$ZONE_DIR/build_target.sh" linux "$ZONE_DIR/m14_zone_bind_test" \
        >"$ZONE_DIR/build.log" 2>&1; then
        pass_case "m14_zone_bind_test built natively (build_target.sh linux)"
        timeout 120 "$ZONE_DIR/m14_zone_bind_test" >"$ZONE_DIR/run.log" 2>&1
        rc=$?
        indent <"$ZONE_DIR/run.log"
        if [ "$rc" -eq 0 ] && grep -qx "m14_zone_bind_test PASS" "$ZONE_DIR/run.log" \
            && ! grep -q '^FAIL - ' "$ZONE_DIR/run.log"; then
            cases="$(grep -c '^ok - ' "$ZONE_DIR/run.log")"
            pass_case "m14_zone_bind_test PASS (exit 0; $cases cases)"
        else
            fail_case "m14_zone_bind_test did not pass (rc=$rc; see $ZONE_DIR/run.log)"
        fi
    else
        fail_case "m14_zone_bind_test native link failed (see $ZONE_DIR/build.log)"
        tail -20 "$ZONE_DIR/build.log" | indent
    fi
else
    fail_case "m14_zone_bind_test -fsafe -W compile failed (see $ZONE_DIR/zig.log)"
    tail -20 "$ZONE_DIR/zig.log" | indent
fi
for c in zone_bind_dock_default_bg_a zone_bind_z1_bg_a zone_bind_z2_bg_b \
    zone_bind_z3_bg_c zone_bind_z4_bg_z4 zone_bind_z5_bg_z5 \
    zone_bind_z6_bg_z6 zone_bind_z7_bg_z7 zone_bind_z8_bg_z8 \
    zone_bind_boss_bg_d zone_bind_one_resident_returns_z1; do
    require_case "$ZONE_DIR/run.log" "$c"
done

# ---------------------------------------------------------------------------
# FAST 5: art/terminal golden pins + mutated-copy non-vacuity
# ---------------------------------------------------------------------------
echo "== FAST: art/terminal golden pins =="
ART_PIN="$(head -n 1 "$ART_GOLDEN")"
if [ "$ART_PIN" = "0x8e103355" ]; then
    pass_case "art golden is the Task 6 re-pin 0x8e103355"
else
    fail_case "art golden is not 0x8e103355 (got $ART_PIN)"
fi

check_sha() {
    file="$1"
    want="$2"
    label="$3"
    if [ ! -f "$file" ]; then
        fail_case "$label (missing $file)"
        return
    fi
    got="$(sha256sum "$file" | cut -d' ' -f1)"
    if [ "$got" = "$want" ]; then
        pass_case "$label"
    else
        fail_case "$label expected $want, got $got"
    fi
}

check_sha "$ART_GOLDEN" \
    "41a7720e4173a2719a432ed89099ddedd65a0e931420b5e5e0cd6f01c50b68f7" \
    "art_fight.golden sha256 unchanged"
for spec in \
    "boat 793fec1ca6d53c17e35fc73256aafffd254afab5a528821013c09bed5d70323f" \
    "credits 101edd2ccbca80a29d063d08201ccbd99633444f80e84046c700e905fc755b27" \
    "dock a3474a389eb6c224d5e86acd03b44866f5d952d141247b1c0f3104f6ad989390" \
    "esc 14f2685512b9b604fb0d831f8bf94f961caed44d4f4760ff3b776663f0007fad" \
    "fight 7b68f8fc3dc70c381ee7e2a6fd003b176ac9d1dc75f3be7e130d7d7b4909c6bf" \
    "help e5e9a579b92e961f17fca66f84577e3c9c75f6f3ed48857f3c844f6428d0d816" \
    "journal 4e11d586784c5156e7781f50bd894ade6d6953b73408bdb091d8e4c4574941c3" \
    "legends f63c8b9e2d899575d496e57a5c01c46d334d2e3be333a071c68145bc33a6fd98" \
    "lore 7f054a90dc73ec5d06ace3a4bb5c84e298b53f731e61f32f83a57c2707bdff08" \
    "map 8cc061b910617b32a80a9017a9da9a5ef0e04f9b7fa48eb628e5f8d4d84a5c8e" \
    "menu f86f53b84ebe6e012028a4417b2ab7744e9ab561f3be3b1573cd7fed2b39f64b" \
    "node 342b3cb18e57230c2bfd65d7a96e2bcd4d2a94bfdf78ac50becec813f9ea8b94" \
    "options f1f31a7a9663249485e3ee7278c307960320f0de7b882d6cd2f3fa571eaf5881" \
    "score 1dc71ee78ab00324a99abf7e0bb82b35dc5bf645f209a19d6a3cc799c8a34bf5" \
    "settle b6b9186cdaa5b83b121a2bd15059a56061bcf71eceed3f6bac9ff8b09e38e834" \
    "subdue b719d161954eed433e3e31003847d3ab6cf77e74073d4802ca650c6c2f74e197"; do
    name="${spec%% *}"
    want="${spec#* }"
    check_sha "$FIXTURES/dump_grid_$name.golden" "$want" \
        "dump_grid_$name.golden sha256 unchanged"
done

MUT_ART="$OUT/art_fight.mutated.golden"
cp "$ART_GOLDEN" "$MUT_ART"
printf '0x00000000\n' >"$MUT_ART"
if [ "$(head -n 1 "$MUT_ART")" = "$ART_PIN" ]; then
    fail_case "non-vacuity: mutated art golden still matches the pin"
else
    pass_case "non-vacuity: mutated art golden copy fails the 0x8e103355 pin"
fi
if cmp -s "$ART_GOLDEN" "$MUT_ART"; then
    fail_case "non-vacuity: mutated art golden copy did not change"
else
    pass_case "non-vacuity: mutated art golden copy differs from committed fixture"
fi

MUT_TERM="$OUT/dump_grid_fight.mutated.golden"
cp "$FIXTURES/dump_grid_fight.golden" "$MUT_TERM"
printf 'X\n' >>"$MUT_TERM"
want_term="7b68f8fc3dc70c381ee7e2a6fd003b176ac9d1dc75f3be7e130d7d7b4909c6bf"
got_term="$(sha256sum "$MUT_TERM" | cut -d' ' -f1)"
if [ "$got_term" = "$want_term" ]; then
    fail_case "non-vacuity: mutated terminal golden still matches the pin"
else
    pass_case "non-vacuity: mutated terminal golden copy fails the sha256 pin"
fi
check_sha "$ART_GOLDEN" \
    "41a7720e4173a2719a432ed89099ddedd65a0e931420b5e5e0cd6f01c50b68f7" \
    "committed art golden unchanged after non-vacuity copy"
check_sha "$FIXTURES/dump_grid_fight.golden" "$want_term" \
    "committed fight terminal golden unchanged after non-vacuity copy"

# ---------------------------------------------------------------------------
# FAST 6: P19 tooling compliance + no scripting-runtime invocation
# ---------------------------------------------------------------------------
echo "== FAST: P19 no committed converter/Python =="
PY_FILES="$(find "$UNDDIR" -type f -name '*.py' -print)"
if [ -z "$PY_FILES" ]; then
    pass_case "no committed Python file under examples/z98/undersanded"
else
    fail_case "committed Python file(s) under examples/z98/undersanded"
    printf '%s\n' "$PY_FILES" | indent
fi
PYC_FILES="$(find "$UNDDIR" -type f -name '*.pyc' -print)"
if [ -z "$PYC_FILES" ]; then
    pass_case "no committed Python bytecode under examples/z98/undersanded"
else
    fail_case "committed Python bytecode under examples/z98/undersanded"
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

echo
echo "== tier_m14_assets summary: $PASSES passed, $FAILS failed =="
if [ "$FAILS" -ne 0 ]; then
    echo "TIER_M14 FAIL $PASSES passed / $FAILS failed"
    exit 1
fi
echo "TIER_M14 PASS $PASSES passed / $FAILS failed"
exit 0
