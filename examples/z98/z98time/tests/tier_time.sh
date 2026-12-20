#!/bin/sh
# tier_time.sh -- focused gate for examples/z98/z98time (P5-M1 Task 9).
#
# Builds the app with a seed-built zig1, then exercises only deterministic
# host paths:
#   - --status with a missing state and with a valid state;
#   - no args / unknown mode / extra args / missing --set-manual value -> rc2;
#   - state write then read (--set-manual under a settimeofday interposer that
#     does NOT touch the host clock, then --status);
#   - --query with an empty server list -> rc1 and with extra args -> rc2;
#   - --set-manual malformed / invalid-calendar / out-of-range -> rc2 with no
#     state file written;
#   - --ensure approximate -> rc5 with allow_approximate=true, and invalid ->
#     rc1 with allow_approximate=false (empty server list, no network);
#   - a read-only exe-directory simulation with TEMP redirected: config, probe,
#     state read/write all fall back to TEMP with no subdirectory created.
#
# No live network and no host clock mutation. Win98 live-network / SetSystemTime
# cases are recorded PENDING, never PASS.
#
# POSIX sh + coreutils + a 32-bit host C compiler for the no-op settimeofday
# interposer. Run from anywhere (paths resolved from this script).
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m1_std_fix/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m1_time)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m1_std_fix/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m1_time}"
ENTRY="examples/z98/z98time/main.zig"

PASSES=0
FAILS=0
PENDINGS=0
RO_EXE=""

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
pending_case() { echo "PENDING - $1"; PENDINGS=$((PENDINGS + 1)); }

restore_ro() {
    if [ -n "$RO_EXE" ] && [ -d "$RO_EXE" ]; then
        chmod 755 "$RO_EXE" 2>/dev/null || true
    fi
}

finish() {
    restore_ro
    echo
    echo "== tier_time summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_TIME FAIL"
        exit 1
    fi
    echo "TIER_TIME PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m1_std_fix"
    exit 1
fi
for tool in cc gcc timeout file; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT/cases" "$OUT/bin" "$OUT/no_settime.so"
mkdir -p "$OUT/bin" "$OUT/cases"
cd "$ROOT" || exit 1

# --- Build the native app ---------------------------------------------------
echo "== build z98time with the seed compiler =="
if ! "$ZIG" -ffast -o "$OUT/bin" "$ENTRY" >"$OUT/zig.log" 2>&1; then
    echo "FAIL: zig compile (see $OUT/zig.log)"
    tail -40 "$OUT/zig.log" | sed 's/^/       /'
    FAILS=$((FAILS + 1))
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98time" >"$OUT/build.log" 2>&1; then
    echo "FAIL: native link (see $OUT/build.log)"
    tail -40 "$OUT/build.log" | sed 's/^/       /'
    FAILS=$((FAILS + 1))
    finish
fi
PROG="$OUT/bin/z98time"
if [ -x "$PROG" ]; then
    pass_case "Linux build produced $PROG (-ffast)"
else
    fail_case "Linux build did not produce $PROG"
    finish
fi

# --- No-host-clock settimeofday interposer ----------------------------------
# The app's positive --set-manual path calls std_time.setWallClockUnix. On the
# Linux build that is settimeofday(2). This shim returns success without
# touching the host clock, so the focused tier can exercise the app's state
# write/read path deterministically and still obey "no host clock set".
cat > "$OUT/no_settime.c" <<'EOF'
int settimeofday(const void *tv, const void *tz) {
    (void)tv;
    (void)tz;
    return 0;
}
EOF
if ! cc -m32 -shared -fPIC -o "$OUT/no_settime.so" "$OUT/no_settime.c" >"$OUT/shim.log" 2>&1; then
    echo "FAIL: could not build the 32-bit settimeofday interposer (see $OUT/shim.log)"
    tail -20 "$OUT/shim.log" | sed 's/^/       /'
    FAILS=$((FAILS + 1))
    finish
fi
SHIM="$OUT/no_settime.so"
pass_case "built no-host-clock settimeofday interposer"

# --- 1. --status with a missing state ---------------------------------------
D="$OUT/cases/status_missing"
mkdir -p "$D"
printf '[time]\nfloor=0\n' > "$D/z98time.ini"
( cd "$D" && "$PROG" --status ) >"$D/out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && grep -q '^last_good=none$' "$D/out" && \
   grep -q '^source=none$' "$D/out" && grep -q '^status=ready$' "$D/out"; then
    pass_case "--status missing state: last_good=none, source=none, status=ready, rc0"
else
    fail_case "--status missing state (rc=$RC)"
    sed 's/^/       /' "$D/out" | head -10
fi
if [ ! -e "$D/z98time.st" ]; then
    pass_case "--status missing state did not create a state file"
else
    fail_case "--status missing state created z98time.st"
fi

# --- 2. Argument contract ----------------------------------------------------
arg_fail=0
for args in "" "--bogus" "--set-manual" "--status extra" "--ensure extra"; do
    ( cd "$D" && "$PROG" $args ) >"$D/arg.out" 2>&1
    rc=$?
    if [ "$rc" -ne 2 ]; then
        echo "       args [$args] -> rc=$rc (want 2)"
        arg_fail=1
    fi
done
if [ "$arg_fail" -eq 0 ]; then
    pass_case "invalid args / missing mode value -> rc2"
else
    fail_case "argument contract"
fi

# --- 3. State write then read ------------------------------------------------
D="$OUT/cases/state_rw"
mkdir -p "$D"
printf '[time]\nfloor=0\n' > "$D/z98time.ini"
( cd "$D" && LD_PRELOAD="$SHIM" "$PROG" --set-manual 1970-01-02T00:00:00Z ) >"$D/set.out" 2>&1
SET_RC=$?
if [ "$SET_RC" -eq 0 ] && [ -f "$D/z98time.st" ] && \
   grep -q '^version=1$' "$D/z98time.st" && grep -q '^source=manual$' "$D/z98time.st" && \
   grep -q '^\[crc32\]$' "$D/z98time.st" && grep -q '^hash=0x' "$D/z98time.st"; then
    pass_case "--set-manual wrote a CRC-guarded state file (host clock untouched by shim)"
else
    fail_case "--set-manual state write (rc=$SET_RC)"
    sed 's/^/       /' "$D/set.out" | head -10
    sed 's/^/       /' "$D/z98time.st" 2>/dev/null | head -10
fi
( cd "$D" && "$PROG" --status ) >"$D/status.out" 2>&1
RC=$?
if [ "$RC" -eq 5 ] && grep -q '^last_good=86400$' "$D/status.out" && \
   grep -q '^source=manual$' "$D/status.out" && grep -q '^status=approximate$' "$D/status.out"; then
    pass_case "--status read valid state: last_good=86400, source=manual, status=approximate, rc5"
else
    fail_case "--status valid state read (rc=$RC)"
    sed 's/^/       /' "$D/status.out" | head -10
fi

# --- 4. --query argument and no-server contract ------------------------------
( cd "$D" && "$PROG" --query extra ) >"$D/query_arg.out" 2>&1
RC=$?
if [ "$RC" -eq 2 ]; then
    pass_case "--query with extra args -> rc2"
else
    fail_case "--query with extra args (rc=$RC, want 2)"
fi
Q="$OUT/cases/query_noserver"
mkdir -p "$Q"
printf '[time]\nservers=\ntimeout_ms=100\n' > "$Q/z98time.ini"
( cd "$Q" && timeout 10 "$PROG" --query ) >"$Q/out" 2>&1
RC=$?
if [ "$RC" -eq 1 ] && grep -q 'query failed' "$Q/out"; then
    pass_case "--query with an empty server list -> rc1 (no network)"
else
    fail_case "--query with an empty server list (rc=$RC, want 1)"
    sed 's/^/       /' "$Q/out" | head -10
fi

# --- 5. --set-manual rejection (no clock set, no state) ---------------------
D="$OUT/cases/manual_reject"
mkdir -p "$D"
printf '[time]\nfloor=0\n' > "$D/z98time.ini"
reject_fail=0
for bad in \
    "not-a-date" \
    "2026-13-01T00:00:00Z" \
    "2026-02-30T00:00:00Z" \
    "2026-01-01T24:00:00Z" \
    "2026-01-01T00:60:00Z" \
    "1969-12-31T23:59:59Z" \
    "2038-01-19T03:14:08Z" \
    "2026-01-01T00:00:00"; do
    ( cd "$D" && LD_PRELOAD="$SHIM" "$PROG" --set-manual "$bad" ) >"$D/out" 2>&1
    rc=$?
    if [ "$rc" -ne 2 ]; then
        echo "       --set-manual [$bad] -> rc=$rc (want 2)"
        reject_fail=1
    fi
done
if [ "$reject_fail" -eq 0 ]; then
    pass_case "--set-manual malformed / invalid-calendar / out-of-range -> rc2"
else
    fail_case "--set-manual rejection cases"
fi
if [ ! -e "$D/z98time.st" ]; then
    pass_case "--set-manual rejection wrote no state file"
else
    fail_case "--set-manual rejection wrote z98time.st"
fi

# --- 6. --ensure approximate (rc5) and invalid (rc1), no network -----------
D="$OUT/cases/ensure_approx"
mkdir -p "$D"
printf '[time]\nfloor=0\n' > "$D/z98time.ini"
( cd "$D" && LD_PRELOAD="$SHIM" "$PROG" --set-manual 1970-01-02T00:00:00Z ) >/dev/null 2>&1
printf '[time]\nfloor=2147483647\nslack=1\ntimeout_ms=100\nservers=\nallow_approximate=true\n' > "$D/z98time.ini"
( cd "$D" && timeout 10 "$PROG" --ensure ) >"$D/approx.out" 2>&1
RC=$?
if [ "$RC" -eq 5 ] && grep -q '^ensure=approximate$' "$D/approx.out"; then
    pass_case "--ensure approximate with allow_approximate=true -> rc5"
else
    fail_case "--ensure approximate (rc=$RC, want 5)"
    sed 's/^/       /' "$D/approx.out" | head -10
fi
printf '[time]\nfloor=2147483647\nslack=1\ntimeout_ms=100\nservers=\nallow_approximate=false\n' > "$D/z98time.ini"
( cd "$D" && timeout 10 "$PROG" --ensure ) >"$D/invalid.out" 2>&1
RC=$?
if [ "$RC" -eq 1 ] && grep -q '^ensure=invalid$' "$D/invalid.out"; then
    pass_case "--ensure invalid without the override -> rc1 (network failure mapped to invalid)"
else
    fail_case "--ensure invalid (rc=$RC, want 1)"
    sed 's/^/       /' "$D/invalid.out" | head -10
fi

# --- 7. Read-only exe dir -> TEMP fallback ----------------------------------
D="$OUT/cases/ro_fallback"
mkdir -p "$D/exe" "$D/temp"
printf '[time]\nfloor=0\n' > "$D/temp/z98time.ini"
RO_EXE="$D/exe"
chmod 555 "$RO_EXE"
( cd "$RO_EXE" && TEMP="$D/temp" LD_PRELOAD="$SHIM" "$PROG" --set-manual 1970-01-02T00:00:00Z ) >"$D/set.out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && [ -f "$D/temp/z98time.st" ] && [ ! -e "$RO_EXE/z98time.st" ] && \
   [ ! -e "$RO_EXE/z98time.ini" ] && [ ! -e "$RO_EXE/z98probe.tmp" ] && \
   [ ! -e "$D/temp/z98probe.tmp" ]; then
    pass_case "read-only exe dir -> TEMP state write, no subdirectory/residue"
else
    fail_case "read-only exe dir TEMP fallback write (rc=$RC)"
    sed 's/^/       /' "$D/set.out" | head -10
    ls -a "$RO_EXE" "$D/temp" 2>/dev/null | sed 's/^/       /'
fi
( cd "$RO_EXE" && TEMP="$D/temp" "$PROG" --status ) >"$D/status.out" 2>&1
RC=$?
if [ "$RC" -eq 5 ] && grep -q '^last_good=86400$' "$D/status.out" && \
   grep -q '^source=manual$' "$D/status.out"; then
    pass_case "read-only exe dir -> TEMP state read"
else
    fail_case "read-only exe dir TEMP fallback read (rc=$RC)"
    sed 's/^/       /' "$D/status.out" | head -10
fi
chmod 755 "$RO_EXE"
RO_EXE=""

# --- 8. Recorded real-hardware / live-network cases -------------------------
pending_case "Win98 live-network SNTP --query/--ensure rescue (real network)"
pending_case "Win98 SetSystemTime host-clock mutation for --set-manual / SNTP success"
pending_case "Win98 dead-CMOS -> SNTP -> --status operator checklist"

finish
