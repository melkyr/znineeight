#!/bin/sh
# tier_qr.sh -- focused native gate for examples/z98/qrtool (P5-M1 Task 10).
#
# Headless only (no std_gfx): builds qrtool and tests/qr_core_test with a
# seed-built zig1, then checks:
#   - --capacity exact max payload + version table, and bad-arg rc2;
#   - qr_core_test no-arg core: 17/18, 32/33, 53/54, 78/79, 106/107,
#     134/135 version/TooLong boundaries, HELLO against the independent
#     qrencode matrix golden, renderMono(4);
#   - qrtool HELLO -> BMP: exact header/palette, bottom-up row order, 4x4 px
#     module blocks, quiet zone, and the full HELLO matrix parsed from the file;
#   - qrtool 134-byte payload -> version-6 BMP; 135 bytes -> nonzero rc and no
#     output file (TooLong is detected before the file is opened);
#   - a native --show invocation reports Windows-only without opening a window.
#
# No live network, no host-clock mutation, no Windows/Wine requirement. The
# Windows no-CRT cross-build and the Wine --show smoke are recorded separately
# as evidence only (never a pixel/hardware gate).
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m1_std_fix/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m1_qr)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m1_std_fix/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m1_qr}"
ENTRY="examples/z98/qrtool/main.zig"
CORE="examples/z98/qrtool/tests/qr_core_test.zig"

PASSES=0
FAILS=0
PENDINGS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
pending_case() { echo "PENDING - $1"; PENDINGS=$((PENDINGS + 1)); }

finish() {
    echo
    echo "== tier_qr summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_QR FAIL"
        exit 1
    fi
    echo "TIER_QR PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m1_std_fix"
    exit 1
fi
for tool in sh grep diff od wc tr; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/corebin" "$OUT/cases"

expect_qr_msg() {
    LOG=$1
    NAME=$2
    FILE=$3
    if [ ! -f "$FILE" ]; then
        echo "       missing BMP: $FILE"
        return 1
    fi
    N=$(wc -c <"$FILE" | tr -d ' ')
    if grep -Fxq "qrtool: wrote $NAME ($N bytes)" "$LOG"; then
        return 0
    fi
    echo "       missing success line for $NAME ($N bytes)"
    return 1
}


cd "$ROOT" || exit 1

# --- Build native qrtool and the headless core test -------------------------
echo "== build qrtool (native, headless) =="
if ! "$ZIG" -ffast -o "$OUT/bin" "$ENTRY" >"$OUT/qrtool.zig.log" 2>&1; then
    echo "FAIL: qrtool zig compile (see $OUT/qrtool.zig.log)"
    tail -40 "$OUT/qrtool.zig.log" | sed 's/^/       /'
    FAILS=$((FAILS + 1))
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/qrtool" >"$OUT/qrtool.link.log" 2>&1; then
    echo "FAIL: qrtool native link (see $OUT/qrtool.link.log)"
    tail -40 "$OUT/qrtool.link.log" | sed 's/^/       /'
    FAILS=$((FAILS + 1))
    finish
fi
PROG="$OUT/bin/qrtool"
if [ -x "$PROG" ]; then
    pass_case "native build produced $PROG"
else
    fail_case "native build did not produce $PROG"
    finish
fi

echo "== build qr_core_test (native, no std_gfx) =="
if ! "$ZIG" -ffast -o "$OUT/corebin" "$CORE" >"$OUT/core.zig.log" 2>&1; then
    echo "FAIL: qr_core_test zig compile (see $OUT/core.zig.log)"
    tail -40 "$OUT/core.zig.log" | sed 's/^/       /'
    FAILS=$((FAILS + 1))
    finish
fi
if ! sh "$OUT/corebin/build_target.sh" linux "$OUT/corebin/qr_core_test" >"$OUT/core.link.log" 2>&1; then
    echo "FAIL: qr_core_test native link (see $OUT/core.link.log)"
    tail -40 "$OUT/core.link.log" | sed 's/^/       /'
    FAILS=$((FAILS + 1))
    finish
fi
TEST="$OUT/corebin/qr_core_test"
if [ -x "$TEST" ]; then
    pass_case "native build produced $TEST (std_gfx not imported)"
else
    fail_case "native build did not produce $TEST"
    finish
fi

# --- 1. --capacity exact table ---------------------------------------------
echo "== capacity table =="
cat > "$OUT/cases/capacity.want" <<'EOF'
max_payload=134
mode=byte ecc=L
version=1 size=21 data_codewords=19 ecc_codewords=7 capacity=17
version=2 size=25 data_codewords=34 ecc_codewords=10 capacity=32
version=3 size=29 data_codewords=55 ecc_codewords=15 capacity=53
version=4 size=33 data_codewords=80 ecc_codewords=20 capacity=78
version=5 size=37 data_codewords=108 ecc_codewords=26 capacity=106
version=6 size=41 data_codewords=136 ecc_codewords=36 capacity=134
EOF
( cd "$OUT/cases" && "$PROG" --capacity ) >"$OUT/cases/capacity.out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && cmp -s "$OUT/cases/capacity.out" "$OUT/cases/capacity.want"; then
    pass_case "--capacity printed max payload and version table"
else
    fail_case "--capacity table (rc=$RC)"
    diff -u "$OUT/cases/capacity.want" "$OUT/cases/capacity.out" | sed 's/^/       /'
fi
( cd "$OUT/cases" && "$PROG" --capacity extra ) >"$OUT/cases/capacity_arg.out" 2>&1
RC=$?
if [ "$RC" -eq 2 ]; then
    pass_case "--capacity with extra args -> rc2"
else
    fail_case "--capacity with extra args (rc=$RC, want 2)"
fi

# --- 2. Core: version boundaries, golden matrix, TooLong -------------------
echo "== core boundaries + golden matrix =="
"$TEST" >"$OUT/cases/core.out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && \
   grep -q '^qr core ok versions 1/2/3/4/5/6 boundaries 17/18 32/33 53/54 78/79 106/107 134/135$' "$OUT/cases/core.out" && \
   grep -q '^hello matrix 21x21 mask 0 ok cells 29 mono 116$' "$OUT/cases/core.out" && \
   grep -q '^show surface 80x40 hello preview ok$' "$OUT/cases/core.out"; then
    pass_case "qr_core_test: version boundaries, HELLO golden, renderMono(4), shared show surface"
else
    fail_case "qr_core_test core checks (rc=$RC)"
    sed 's/^/       /' "$OUT/cases/core.out" | head -20
fi

# --- 3. HELLO -> BMP: parse header and matrix ------------------------------
echo "== HELLO BMP golden/parse =="
D="$OUT/cases/hello"
mkdir -p "$D"
( cd "$D" && "$PROG" HELLO hello.bmp ) >"$D/run.out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && [ -s "$D/hello.bmp" ] \
    && expect_qr_msg "$D/run.out" hello.bmp "$D/hello.bmp"; then
    pass_case "qrtool HELLO hello.bmp -> rc0, file written"
else
    fail_case "qrtool HELLO hello.bmp (rc=$RC)"
    sed 's/^/       /' "$D/run.out" | head -20
fi
"$TEST" "$D/hello.bmp" >"$D/parse.out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && \
   grep -q '^bmp ok width=116 height=116 bpp=1 stride=16 matrix hello ok$' "$D/parse.out"; then
    pass_case "BMP header/palette/bottom-up/quiet-zone/HELLO matrix parsed"
else
    fail_case "BMP parse (rc=$RC)"
    sed 's/^/       /' "$D/parse.out" | head -20
fi

# --- 4. 134-byte accept / 135-byte reject with no file --------------------
echo "== 134/135 boundary =="
LEN134=$(printf '%134s' '' | tr ' ' 'X')
LEN135=$(printf '%135s' '' | tr ' ' 'X')
D="$OUT/cases/len134"
mkdir -p "$D"
( cd "$D" && "$PROG" "$LEN134" out134.bmp ) >"$D/run.out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && [ -s "$D/out134.bmp" ] \
    && expect_qr_msg "$D/run.out" out134.bmp "$D/out134.bmp"; then
    pass_case "134-byte payload encodes and writes a BMP"
else
    fail_case "134-byte payload (rc=$RC)"
    sed 's/^/       /' "$D/run.out" | head -20
fi
"$TEST" "$D/out134.bmp" >"$D/parse.out" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && \
   grep -q '^bmp ok width=196 height=196 bpp=1 stride=28 matrix generic ok$' "$D/parse.out"; then
    pass_case "134-byte BMP is version 6: 196x196, 4 px/module, quiet zone"
else
    fail_case "134-byte BMP parse (rc=$RC)"
    sed 's/^/       /' "$D/parse.out" | head -20
fi

D="$OUT/cases/len135"
mkdir -p "$D"
( cd "$D" && "$PROG" "$LEN135" out135.bmp ) >"$D/run.out" 2>&1
RC=$?
if [ "$RC" -ne 0 ] && grep -q 'payload too long' "$D/run.out" && [ ! -e "$D/out135.bmp" ]; then
    pass_case "135-byte payload -> nonzero rc, TooLong message, no output file"
else
    fail_case "135-byte payload (rc=$RC, file=$([ -e "$D/out135.bmp" ] && echo present || echo absent))"
    sed 's/^/       /' "$D/run.out" | head -20
fi

# --- 5. Native --show is Windows-only (no std_gfx in native core) ----------
D="$OUT/cases/show_native"
mkdir -p "$D"
( cd "$D" && "$PROG" HELLO --show ) >"$D/run.out" 2>&1
RC=$?
if [ "$RC" -ne 0 ] && grep -q 'Windows-only' "$D/run.out" && [ ! -e "$D/hello.bmp" ]; then
    pass_case "native --show reports Windows-only and writes no file"
else
    fail_case "native --show (rc=$RC)"
    sed 's/^/       /' "$D/run.out" | head -20
fi

# --- 6. Recorded Windows-only evidence -------------------------------------
pending_case "Windows cross no-CRT build + 9x import gate (recorded separately)"
pending_case "Wine/Xvfb qrtool <payload> --show window smoke (evidence only)"
pending_case "Win98 operator QR scan from the exported BMP (hardware)"

finish
