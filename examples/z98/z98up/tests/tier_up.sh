#!/bin/sh
# tier_up.sh -- focused gate for examples/z98/z98up (P5-M4C Task 12).
#
# Native recorded-transport gate (no live network):
#   - builds the up_test driver against common/mock_http.zig;
#   - asserts device/code shape, authorization_pending -> slow_down(+5 s) ->
#     success, access_denied, expired_token, refreshSession, the large
#     user_code banner, session-init Location, status query, 5xx status retry
#     on the same session, 256 KiB Content-Range alignment, resume after
#     restart, a fresh start, early file eligibility, state CRC/persistence,
#     quota text, QR BMPs, and refresh/client token redaction;
#   - builds z98up and checks --set-client / --paste-refresh-token / --forget,
#     plus early file rejection before any transport;
#   - guarded no-CRT Win9x cross-build + closed-world import gate.
#
# Real Win98 and live YouTube acceptance remain operator-only/PENDING.
#
# Env: ZIG  seed-built zig1_5_clean v173 (default /tmp/p5m4c_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4c_up)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4c_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4c_up}"
ENTRY="examples/z98/z98up/main.zig"
TEST="examples/z98/z98up/tests/up_test.zig"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98up.exe"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_up summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_UP FAIL"
        exit 1
    fi
    echo "TIER_UP PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v173: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4c_work"
    exit 1
fi
for tool in grep file timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/test" "$OUT/bin" "$OUT/cases"
cd "$ROOT" || exit 1

# --- Build the recorded-transport driver -----------------------------------
echo "== build up_test =="
if ! "$ZIG" -fsafe -o "$OUT/test" "$TEST" >"$OUT/test.zig.log" 2>&1; then
    fail_case "up_test zig compile (see $OUT/test.zig.log)"
    tail -40 "$OUT/test.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/test/build_target.sh" linux "$OUT/test/up_test" >"$OUT/test.link.log" 2>&1; then
    fail_case "up_test native link (see $OUT/test.link.log)"
    tail -40 "$OUT/test.link.log" | sed 's/^/       /'
    finish
fi
pass_case "up_test built"

echo "== recorded transport =="
mkdir -p "$OUT/case"
if "$OUT/test/up_test" "$FIX" "$OUT/case" >"$OUT/up_test.out" 2>&1 \
    && grep -Fxq "up_test ok" "$OUT/up_test.out"; then
    pass_case "up_test: $(grep -c '^ok - ' "$OUT/up_test.out") checks"
else
    fail_case "up_test (see $OUT/up_test.out)"
    tail -60 "$OUT/up_test.out" | sed 's/^/       /'
    finish
fi

# --- Build the CLI ---------------------------------------------------------
echo "== build z98up =="
if ! "$ZIG" -fsafe -o "$OUT/bin" "$ENTRY" >"$OUT/app.zig.log" 2>&1; then
    fail_case "z98up zig compile (see $OUT/app.zig.log)"
    tail -40 "$OUT/app.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98up" >"$OUT/app.link.log" 2>&1; then
    fail_case "z98up native link (see $OUT/app.link.log)"
    tail -40 "$OUT/app.link.log" | sed 's/^/       /'
    finish
fi
APP="$OUT/bin/z98up"
pass_case "z98up built"

# --- --set-client / --paste-refresh-token / --forget -----------------------
echo "== credentials =="
D="$OUT/cases/cred"
mkdir -p "$D"
if ( cd "$D" && "$APP" --set-client 'client-id:client-secret' >"$D/set.out" 2>&1 ) \
    && grep -Fxq "z98up: client saved" "$D/set.out" \
    && [ -f "$D/z98up.client" ]; then
    pass_case "--set-client wrote z98up.client"
else
    fail_case "--set-client (see $D/set.out)"
    sed 's/^/       /' "$D/set.out" | head -20
fi
if ( cd "$D" && "$APP" --paste-refresh-token 'refresh-token-value' >"$D/paste.out" 2>&1 ) \
    && grep -Fxq "z98up: refresh token saved" "$D/paste.out" \
    && [ -f "$D/z98up.cred" ]; then
    pass_case "--paste-refresh-token wrote z98up.cred"
else
    fail_case "--paste-refresh-token (see $D/paste.out)"
    sed 's/^/       /' "$D/paste.out" | head -20
fi
if ( cd "$D" && "$APP" --forget >"$D/forget.out" 2>&1 ) \
    && grep -Fxq "z98up: credentials forgotten" "$D/forget.out" \
    && [ ! -f "$D/z98up.client" ] && [ ! -f "$D/z98up.cred" ] && [ ! -f "$D/z98up.state" ]; then
    pass_case "--forget removed client, token, and state"
else
    fail_case "--forget (see $D/forget.out)"
    sed 's/^/       /' "$D/forget.out" | head -20
fi
if ( cd "$D" && "$APP" --set-client 'noseparator' >"$D/bad.out" 2>&1 ); then
    fail_case "bad --set-client expected nonzero exit"
elif grep -Fxq "z98up: bad client" "$D/bad.out"; then
    pass_case "bad --set-client rejected"
else
    fail_case "bad --set-client (see $D/bad.out)"
fi

# --- early eligibility before any transport --------------------------------
echo "== early eligibility =="
D="$OUT/cases/elig"
mkdir -p "$D"
( cd "$D" && "$APP" --set-client 'client-id:client-secret' >/dev/null 2>&1 )
if ( cd "$D" && timeout 15 "$APP" --youtube missing.mp4 >"$D/missing.out" 2>&1 ); then
    fail_case "missing file expected nonzero exit"
elif grep -Fxq "z98up: cannot read file" "$D/missing.out"; then
    pass_case "missing file rejected before auth"
else
    fail_case "missing file message (see $D/missing.out)"
    sed 's/^/       /' "$D/missing.out" | head -20
fi
: > "$D/empty.mp4"
if ( cd "$D" && timeout 15 "$APP" --youtube empty.mp4 >"$D/empty.out" 2>&1 ); then
    fail_case "empty file expected nonzero exit"
elif grep -Fxq "z98up: empty file" "$D/empty.out"; then
    pass_case "empty file rejected before auth"
else
    fail_case "empty file message (see $D/empty.out)"
    sed 's/^/       /' "$D/empty.out" | head -20
fi

# --- Guarded no-CRT Win9x build + import gate ------------------------------
echo "== no-CRT Win9x build =="
if command -v i686-w64-mingw32-gcc >/dev/null 2>&1 \
    && command -v i686-w64-mingw32-objdump >/dev/null 2>&1; then
    if ! ROOT="$ROOT" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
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
