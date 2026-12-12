#!/bin/sh
# tier_sky.sh -- focused gate for examples/z98/z98sky (P5-M4C Task 11).
#
# Native recorded-transport gate (no live network):
#   - builds the sky_test driver against common/mock_http.zig;
#   - asserts createSession success/auth failure, refreshSession, uploadBlob
#     shape and the 1 MB boundary, createRecord JSON with exact .000Z
#     createdAt and blob embed, output post URL, 401 -> refresh -> retry,
#     text-only fallback, 4-attempt downscale termination, 300/301 text cap,
#     and the >134 URL text-BMP fallback;
#   - builds z98sky and checks --set-app-password / --forget plus a bad value;
#   - guarded no-CRT Win9x cross-build + closed-world import gate.
#
# Real Win98 and live bsky.social acceptance remain operator-only/PENDING.
#
# Env: ZIG  seed-built zig1_5_clean v173 (default /tmp/p5m4c_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4c_sky)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4c_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4c_sky}"
ENTRY="examples/z98/z98sky/main.zig"
TEST="examples/z98/z98sky/tests/sky_test.zig"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98sky.exe"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_sky summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_SKY FAIL"
        exit 1
    fi
    echo "TIER_SKY PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v173: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4c_work"
    exit 1
fi
for tool in cmp grep file timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/test" "$OUT/bin" "$OUT/cases"
cd "$ROOT" || exit 1

# --- Build the recorded-transport driver -----------------------------------
echo "== build sky_test =="
if ! "$ZIG" -fsafe -o "$OUT/test" "$TEST" >"$OUT/test.zig.log" 2>&1; then
    fail_case "sky_test zig compile (see $OUT/test.zig.log)"
    tail -40 "$OUT/test.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/test/build_target.sh" linux "$OUT/test/sky_test" >"$OUT/test.link.log" 2>&1; then
    fail_case "sky_test native link (see $OUT/test.link.log)"
    tail -40 "$OUT/test.link.log" | sed 's/^/       /'
    finish
fi
pass_case "sky_test built"

echo "== recorded transport =="
mkdir -p "$OUT/case"
if "$OUT/test/sky_test" "$FIX" "$OUT/case" >"$OUT/sky_test.out" 2>&1 \
    && grep -Fxq "sky_test ok" "$OUT/sky_test.out"; then
    pass_case "sky_test: $(grep -c '^ok - ' "$OUT/sky_test.out") checks"
else
    fail_case "sky_test (see $OUT/sky_test.out)"
    tail -60 "$OUT/sky_test.out" | sed 's/^/       /'
    finish
fi

# --- Build the CLI ---------------------------------------------------------
echo "== build z98sky =="
if ! "$ZIG" -fsafe -o "$OUT/bin" "$ENTRY" >"$OUT/app.zig.log" 2>&1; then
    fail_case "z98sky zig compile (see $OUT/app.zig.log)"
    tail -40 "$OUT/app.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98sky" >"$OUT/app.link.log" 2>&1; then
    fail_case "z98sky native link (see $OUT/app.link.log)"
    tail -40 "$OUT/app.link.log" | sed 's/^/       /'
    finish
fi
APP="$OUT/bin/z98sky"
pass_case "z98sky built"

# --- --set-app-password / --forget ----------------------------------------
echo "== credentials =="
D="$OUT/cases/cred"
mkdir -p "$D"
if ( cd "$D" && "$APP" --set-app-password 'user.bsky.social:app-pass' >"$D/set.out" 2>&1 ) \
    && grep -Fxq "z98sky: app password saved" "$D/set.out" \
    && [ -f "$D/z98sky.cred" ]; then
    pass_case "--set-app-password wrote z98sky.cred"
else
    fail_case "--set-app-password (see $D/set.out)"
    sed 's/^/       /' "$D/set.out" | head -20
fi
if ( cd "$D" && "$APP" --forget >"$D/forget.out" 2>&1 ) \
    && grep -Fxq "z98sky: credentials forgotten" "$D/forget.out" \
    && [ ! -f "$D/z98sky.cred" ]; then
    pass_case "--forget removed z98sky.cred"
else
    fail_case "--forget (see $D/forget.out)"
    sed 's/^/       /' "$D/forget.out" | head -20
fi
if ( cd "$D" && "$APP" --set-app-password 'noseparator' >"$D/bad.out" 2>&1 ); then
    fail_case "bad --set-app-password expected nonzero exit"
elif grep -Fxq "z98sky: bad app password" "$D/bad.out"; then
    pass_case "bad --set-app-password rejected"
else
    fail_case "bad --set-app-password (see $D/bad.out)"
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
