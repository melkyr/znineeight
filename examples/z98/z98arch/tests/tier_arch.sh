#!/bin/sh
# tier_arch.sh -- focused gate for examples/z98/z98arch (P5-M4C Task 10).
#
# Native recorded-transport gate (no live network):
#   - builds the arch_test driver against common/mock_http.zig;
#   - asserts the PUT line, LOW auth shape, IA metadata, exact Content-Length,
#     Expect: 100-continue, streamed body, deterministic identifier, output
#     URLs, QR BMP, 307 redirect/replay, 401/403 rejection, same/different
#     content identifiers, transient retry, non-image reject, and 4 GiB
#     TooLarge before any read/PUT;
#   - builds z98arch and checks --set-key / --forget plus the exact
#     `z98arch: file too large` CLI path on a sparse 4 GiB file (no PUT);
#   - guarded no-CRT Win9x cross-build + closed-world import gate.
#
# Real Win98 and live archive.org acceptance remain operator-only/PENDING.
#
# Env: ZIG  seed-built zig1_5_clean v173 (default /tmp/p5m4c_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4c_arch)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4c_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4c_arch}"
ENTRY="examples/z98/z98arch/main.zig"
TEST="examples/z98/z98arch/tests/arch_test.zig"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98arch.exe"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_arch summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_ARCH FAIL"
        exit 1
    fi
    echo "TIER_ARCH PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v173: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4c_work"
    exit 1
fi
for tool in cmp grep file timeout truncate; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/test" "$OUT/bin" "$OUT/cases"
cd "$ROOT" || exit 1

# --- Build the recorded-transport driver -----------------------------------
echo "== build arch_test =="
if ! "$ZIG" -fsafe -o "$OUT/test" "$TEST" >"$OUT/test.zig.log" 2>&1; then
    fail_case "arch_test zig compile (see $OUT/test.zig.log)"
    tail -40 "$OUT/test.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/test/build_target.sh" linux "$OUT/test/arch_test" >"$OUT/test.link.log" 2>&1; then
    fail_case "arch_test native link (see $OUT/test.link.log)"
    tail -40 "$OUT/test.link.log" | sed 's/^/       /'
    finish
fi
pass_case "arch_test built"

echo "== recorded transport =="
mkdir -p "$OUT/case"
if "$OUT/test/arch_test" "$FIX" "$OUT/case" >"$OUT/arch_test.out" 2>&1 \
    && grep -Fxq "arch_test ok" "$OUT/arch_test.out"; then
    pass_case "arch_test: $(grep -c '^ok - ' "$OUT/arch_test.out") checks"
else
    fail_case "arch_test (see $OUT/arch_test.out)"
    tail -40 "$OUT/arch_test.out" | sed 's/^/       /'
fi

# --- Build the CLI ---------------------------------------------------------
echo "== build z98arch =="
if ! "$ZIG" -fsafe -o "$OUT/bin" "$ENTRY" >"$OUT/app.zig.log" 2>&1; then
    fail_case "z98arch zig compile (see $OUT/app.zig.log)"
    tail -40 "$OUT/app.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98arch" >"$OUT/app.link.log" 2>&1; then
    fail_case "z98arch native link (see $OUT/app.link.log)"
    tail -40 "$OUT/app.link.log" | sed 's/^/       /'
    finish
fi
APP="$OUT/bin/z98arch"
pass_case "z98arch built"

# --- --set-key / --forget --------------------------------------------------
echo "== credentials =="
D="$OUT/cases/cred"
mkdir -p "$D"
if ( cd "$D" && "$APP" --set-key 'ACCESS:SECRET' >"$D/set.out" 2>&1 ) \
    && grep -Fxq "z98arch: key saved" "$D/set.out" \
    && [ -f "$D/z98arch.cred" ]; then
    pass_case "--set-key wrote z98arch.cred"
else
    fail_case "--set-key (see $D/set.out)"
    sed 's/^/       /' "$D/set.out" | head -20
fi
if ( cd "$D" && "$APP" --forget >"$D/forget.out" 2>&1 ) \
    && grep -Fxq "z98arch: credentials forgotten" "$D/forget.out" \
    && [ ! -f "$D/z98arch.cred" ]; then
    pass_case "--forget removed z98arch.cred"
else
    fail_case "--forget (see $D/forget.out)"
    sed 's/^/       /' "$D/forget.out" | head -20
fi
if ( cd "$D" && "$APP" --set-key 'noseparator' >"$D/badkey.out" 2>&1 ); then
    fail_case "bad --set-key expected nonzero exit"
elif grep -Fxq "z98arch: bad key" "$D/badkey.out"; then
    pass_case "bad --set-key rejected"
else
    fail_case "bad --set-key (see $D/badkey.out)"
fi

# --- 4 GiB reject before any PUT ------------------------------------------
echo "== 4 GiB reject =="
D="$OUT/cases/large"
mkdir -p "$D"
( cd "$D" && "$APP" --set-key 'ACCESS:SECRET' >/dev/null 2>&1 )
truncate -s 4294967296 "$D/huge.png"
if ( cd "$D" && timeout 30 "$APP" huge.png >"$D/run.out" 2>&1 ); then
    fail_case "4 GiB expected nonzero exit"
else
    RC=$?
    if grep -Fxq "z98arch: file too large" "$D/run.out" \
        && ! grep -q '^item: ' "$D/run.out"; then
        pass_case "4 GiB -> z98arch: file too large, no upload output (rc=$RC)"
    else
        fail_case "4 GiB message (rc=$RC, see $D/run.out)"
        sed 's/^/       /' "$D/run.out" | head -20
    fi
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
