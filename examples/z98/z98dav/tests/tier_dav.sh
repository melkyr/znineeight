#!/bin/sh
# tier_dav.sh -- recorded native/Win9x gate for examples/z98/z98dav (A1+A2).
#
# Builds the production z98dav CLI/commander and the recorded drivers
# (tests/dav_test.zig, tests/commander_test.zig) with the frozen seed v183 (P5M5 post-audit stdlib batch)
# compiler. Runs the recorded-transport drivers (mock_http + fixtures, no live
# socket/DNS/TLS) covering CLI args/exit codes, Basic auth/password redaction,
# directory URL redirect, listing/GET/PUT/MKCOL/DELETE/MOVE, streaming,
# traversal/percent-encoded href, 8.3 collision names, 401/412, missing creds,
# tty-only progress, 1000-entry listing/peak metrics, and the dual-pane
# commander layout/keys/modals/queue/conflict/cancel/retry/traversal/error
# states plus semantic token-grid goldens under both -ffast and -fsafe.
# Also checks the built CLI's error/exit/redaction behavior and runs the guarded
# no-CRT Win9x cross-build + closed-world import gate when MinGW is present.
#
# Env: ZIG  seed v183 (P5M5 post-audit stdlib batch)-built zig1_5_clean (default /tmp/a0_seed/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m5_a1_dav)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/a0_seed/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m5_a1_dav}"
ENTRY="examples/z98/z98dav/main.zig"
TEST="examples/z98/z98dav/tests/dav_test.zig"
CMD_TEST="examples/z98/z98dav/tests/commander_test.zig"
FIX="$APP_DIR/tests/fixtures"
GOLDEN="$FIX/golden"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98dav.exe"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_dav summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_DAV FAIL"
        exit 1
    fi
    echo "TIER_DAV PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v183 (P5M5 post-audit stdlib batch): bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/a0_seed"
    exit 1
fi
for tool in grep file; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/test" "$OUT/bin" "$OUT/case"
cd "$ROOT" || exit 1

# --- Build the recorded-transport driver -----------------------------------
echo "== build dav_test =="
if ! "$ZIG" -fsafe -o "$OUT/test" "$TEST" >"$OUT/test.zig.log" 2>&1; then
    fail_case "dav_test zig compile (see $OUT/test.zig.log)"
    tail -40 "$OUT/test.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/test/build_target.sh" linux "$OUT/test/dav_test" >"$OUT/test.link.log" 2>&1; then
    fail_case "dav_test native link (see $OUT/test.link.log)"
    tail -40 "$OUT/test.link.log" | sed 's/^/       /'
    finish
fi
pass_case "dav_test built"

# --- Build the CLI ----------------------------------------------------------
echo "== build z98dav =="
if ! "$ZIG" -fsafe -o "$OUT/bin" "$ENTRY" >"$OUT/app.zig.log" 2>&1; then
    fail_case "z98dav zig compile (see $OUT/app.zig.log)"
    tail -40 "$OUT/app.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98dav" >"$OUT/app.link.log" 2>&1; then
    fail_case "z98dav native link (see $OUT/app.link.log)"
    tail -40 "$OUT/app.link.log" | sed 's/^/       /'
    finish
fi
APP="$OUT/bin/z98dav"
pass_case "z98dav built"

# --- Recorded driver --------------------------------------------------------
echo "== recorded transport/CLI tests =="
if ( cd "$OUT/case" && "$OUT/test/dav_test" "$FIX" ) >"$OUT/dav_test.out" 2>&1 \
    && grep -Fxq "dav_test ok" "$OUT/dav_test.out"; then
    pass_case "dav_test: $(grep -c '^ok   - ' "$OUT/dav_test.out") checks"
else
    fail_case "dav_test (see $OUT/dav_test.out)"
    tail -80 "$OUT/dav_test.out" | sed 's/^/       /'
    finish
fi
if grep -Eq '^METRIC z98dav_listing_bytes value=[0-9]+ .* PASS$' "$OUT/dav_test.out" \
    && grep -Eq '^METRIC z98dav_peak value=[0-9]+ .* PASS$' "$OUT/dav_test.out"; then
    pass_case "dav_test: 1000-entry listing/peak metrics PASS"
    grep -E '^METRIC ' "$OUT/dav_test.out" | sed 's/^/       /'
else
    fail_case "dav_test: missing/failed metrics (see $OUT/dav_test.out)"
    grep -E '^METRIC ' "$OUT/dav_test.out" | sed 's/^/       /'
fi

# --- Built CLI argument/exit/redaction checks ------------------------------
echo "== built CLI args/exit/redaction =="
C="$OUT/case"
PWSECRET='SHELLSECRETPW'
if ( cd "$C" && "$APP" >"$C/noargs.out" 2>"$C/noargs.err" ); then
    fail_case "no args expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ] && [ ! -s "$C/noargs.out" ] && [ -s "$C/noargs.err" ]; then
        pass_case "no args -> exit 2, error on stderr"
    else
        fail_case "no args (rc=$RC; out=$(wc -c <"$C/noargs.out"), err=$(wc -c <"$C/noargs.err"))"
    fi
fi
if ( cd "$C" && "$APP" ls --recursive --url http://example.test/dav/ --cred missing.cred "" \
    >"$C/rec.out" 2>"$C/rec.err" ); then
    fail_case "--recursive expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ] && grep -q "recursive" "$C/rec.err"; then
        pass_case "--recursive rejected as usage error"
    else
        fail_case "--recursive (rc=$RC; see $C/rec.err)"
    fi
fi
printf '[dav]\nurl=ftp://example.test/dav/\nuser=alice\npass=%s\n' "$PWSECRET" >"$C/badurl.cred"
if ( cd "$C" && "$APP" ls --cred badurl.cred "" >"$C/badurl.out" 2>"$C/badurl.err" ); then
    fail_case "bad URL expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ] \
        && ! grep -Fq "$PWSECRET" "$C/badurl.out" \
        && ! grep -Fq "$PWSECRET" "$C/badurl.err"; then
        pass_case "credential redaction: password absent from stdout+stderr (rc=$RC)"
    else
        fail_case "credential redaction/bad URL (rc=$RC; see $C/badurl.out/$C/badurl.err)"
    fi
fi
if ( cd "$C" && "$APP" ls --url http://example.test/dav/ "" >"$C/nocred.out" 2>"$C/nocred.err" ); then
    fail_case "missing creds expected exit 3"
else
    RC=$?
    if [ "$RC" -eq 3 ] && grep -q "credentials" "$C/nocred.err"; then
        pass_case "missing creds -> exit 3"
    else
        fail_case "missing creds (rc=$RC; see $C/nocred.err)"
    fi
fi

# --- Commander token-grid/replay tests (fast + safe) -----------------------
echo "== commander fast/safe token-grid/replay =="
for MODE in fast safe; do
    BIN_DIR="$OUT/cmd_$MODE"
    CASE_DIR="$OUT/cmd_case_$MODE"
    mkdir -p "$BIN_DIR" "$CASE_DIR"
    if ! "$ZIG" "-f$MODE" -I examples/z98/common/tests/stubs -o "$BIN_DIR" "$CMD_TEST" >"$OUT/cmd_$MODE.zig.log" 2>&1; then
        fail_case "commander_test zig compile $MODE (see $OUT/cmd_$MODE.zig.log)"
        tail -40 "$OUT/cmd_$MODE.zig.log" | sed 's/^/       /'
        finish
    fi
    if ! sh "$BIN_DIR/build_target.sh" linux "$BIN_DIR/commander_test" >"$OUT/cmd_$MODE.link.log" 2>&1; then
        fail_case "commander_test native link $MODE (see $OUT/cmd_$MODE.link.log)"
        tail -40 "$OUT/cmd_$MODE.link.log" | sed 's/^/       /'
        finish
    fi
    if ( cd "$CASE_DIR" && timeout 90 "$BIN_DIR/commander_test" "$FIX" ) >"$OUT/commander_$MODE.out" 2>&1 \
        && grep -Fxq "commander_test ok" "$OUT/commander_$MODE.out"; then
        pass_case "commander_test [$MODE]: $(grep -c '^ok   - ' "$OUT/commander_$MODE.out") checks"
    else
        fail_case "commander_test [$MODE] (see $OUT/commander_$MODE.out)"
        grep '^FAIL' "$OUT/commander_$MODE.out" | sed 's/^/       /'
        tail -20 "$OUT/commander_$MODE.out" | sed 's/^/       /'
        finish
    fi
    if grep -Eq '^METRIC z98dav_commander_listing_bytes value=[0-9]+ .* PASS$' "$OUT/commander_$MODE.out" \
        && grep -Eq '^METRIC z98dav_commander_queue_bytes value=[0-9]+ .* PASS$' "$OUT/commander_$MODE.out" \
        && grep -Eq '^METRIC z98dav_commander_peak value=[0-9]+ .* PASS$' "$OUT/commander_$MODE.out" \
        && grep -Eq '^METRIC z98dav_commander_listing_ms value=[0-9]+ .* PASS$' "$OUT/commander_$MODE.out"; then
        pass_case "commander [$MODE]: listing/queue/peak/perf metrics PASS"
        grep -E '^METRIC ' "$OUT/commander_$MODE.out" | sed 's/^/       /'
    else
        fail_case "commander [$MODE]: missing/failed metrics (see $OUT/commander_$MODE.out)"
        grep -E '^METRIC ' "$OUT/commander_$MODE.out" | sed 's/^/       /'
        finish
    fi
done
GOLD_OK=1
for GF in main.screen main.tokens help.screen help.tokens; do
    if ! cmp -s "$OUT/cmd_case_safe/$GF" "$OUT/cmd_case_fast/$GF"; then
        fail_case "commander token-grid fast/safe mismatch: $GF"
        GOLD_OK=0
    fi
    if [ ! -f "$GOLDEN/$GF" ]; then
        fail_case "missing commander golden: $GF"
        GOLD_OK=0
    elif ! cmp -s "$OUT/cmd_case_safe/$GF" "$GOLDEN/$GF"; then
        fail_case "commander golden mismatch: $GF"
        GOLD_OK=0
    fi
done
if [ "$GOLD_OK" -eq 1 ]; then
    pass_case "commander token-grid goldens fast/safe byte-identical (main/help screen+tokens)"
fi

# --- Guarded no-CRT Win9x build + import gate ------------------------------
echo "== no-CRT Win9x build =="
if command -v i686-w64-mingw32-gcc >/dev/null 2>&1 \
    && command -v i686-w64-mingw32-objdump >/dev/null 2>&1; then
    if ! ROOT="$ROOT" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
        bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$OUT/cross.log" 2>&1; then
        fail_case "no-CRT cross-build (see $OUT/cross.log)"
        tail -30 "$OUT/cross.log" | sed 's/^/       /'
    else
        FILEOUT="$(file "$EXE" 2>/dev/null)"
        case "$FILEOUT" in
            *PE32*Intel\ 80386*) pass_case "cross: $FILEOUT" ;;
            *) fail_case "cross: not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
        esac
        if bash "$CHECK" "$EXE" 9x >"$OUT/gate.log" 2>&1; then
            pass_case "Win9x import gate PASS"
        else
            fail_case "Win9x import gate (see $OUT/gate.log)"
            tail -30 "$OUT/gate.log" | sed 's/^/       /'
        fi
    fi
else
    echo "       (mingw cross toolchain not found; skipping cross-build smoke)"
fi

finish
