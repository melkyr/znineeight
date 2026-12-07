#!/bin/sh
# tier_zip.sh -- focused gate for examples/z98/z98zip (P5-M3 Task 17).
#
# Native headless gate (z98zip is a console CLI, no GUI/network):
#   - builds tests/mkzip.zig and generates five deterministic archives;
#   - builds z98zip and checks `list` output for stored + deflate entries;
#   - `extract` writes STORED.TXT and DEFLATED.TXT with exact bytes and CRC;
#   - path-traversal/absolute/drive entry names are rejected cleanly with no
#     partial extraction;
#   - a wrong CRC-32 fails cleanly and leaves no file behind;
#   - a guarded no-CRT Win9x cross-build smoke (PE32 i386) when the mingw
#     cross toolchain is present (kernel32-only console image).
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m3_std/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m3_zip)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m3_std/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m3_zip}"
ENTRY="examples/z98/z98zip/main.zig"
MKZIP="examples/z98/z98zip/tests/mkzip.zig"
ZIP_EXE="$OUT/bin/z98zip"
MKZIP_EXE="$OUT/bin/mkzip"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
EXE="$OUT/z98zip.exe"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_zip summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_ZIP FAIL"
        exit 1
    fi
    echo "TIER_ZIP PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v166: /tmp/p5m3_std/zig1_5_clean"
    exit 1
fi
for tool in grep cmp printf file; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/cases"
cd "$ROOT" || exit 1

# --- Build mkzip fixture generator (native) --------------------------------
echo "== mkzip fixture generator =="
if ! "$ZIG" -ffast -o "$OUT/bin" "$MKZIP" >"$OUT/mkzip.zig.log" 2>&1; then
    fail_case "mkzip zig compile (see $OUT/mkzip.zig.log)"
    tail -40 "$OUT/mkzip.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$MKZIP_EXE" >"$OUT/mkzip.link.log" 2>&1; then
    fail_case "mkzip native link (see $OUT/mkzip.link.log)"
    tail -40 "$OUT/mkzip.link.log" | sed 's/^/       /'
    finish
fi
if "$MKZIP_EXE" "$OUT/cases" >"$OUT/mkzip.out" 2>&1 \
    && grep -Fxq "mkzip ok" "$OUT/mkzip.out"; then
    pass_case "mkzip: five fixtures generated"
else
    fail_case "mkzip generation (see $OUT/mkzip.out)"
    sed 's/^/       /' "$OUT/mkzip.out" | head -40
    finish
fi

# --- Build z98zip (native) -------------------------------------------------
echo "== native build =="
mkdir -p "$OUT/bin2"
if ! "$ZIG" -ffast -o "$OUT/bin2" "$ENTRY" >"$OUT/zip.zig.log" 2>&1; then
    fail_case "z98zip zig compile (see $OUT/zip.zig.log)"
    tail -40 "$OUT/zip.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin2/build_target.sh" linux "$ZIP_EXE" >"$OUT/zip.link.log" 2>&1; then
    fail_case "z98zip native link (see $OUT/zip.link.log)"
    tail -40 "$OUT/zip.link.log" | sed 's/^/       /'
    finish
fi
pass_case "native z98zip built"

# --- 1. list stored + deflate ---------------------------------------------
echo "== list =="
if "$ZIP_EXE" list "$OUT/cases/good.zip" >"$OUT/list.out" 2>&1 \
    && grep -Fxq "stored.txt stored 15 15" "$OUT/list.out" \
    && grep -Fxq "deflated.txt deflate 36 27" "$OUT/list.out"; then
    pass_case "list: stored.txt + deflated.txt names/method/sizes"
else
    fail_case "list output (see $OUT/list.out)"
    sed 's/^/       /' "$OUT/list.out" | head -20
fi

# --- 2. extract stored + deflate, verify bytes + CRC -----------------------
echo "== extract =="
D="$OUT/cases/out_good"
if "$ZIP_EXE" extract "$OUT/cases/good.zip" "$D" >"$OUT/extract.out" 2>&1 \
    && grep -Fxq "z98zip: extracted 2 entries" "$OUT/extract.out"; then
    printf 'stored payload\n' >"$OUT/exp_stored"
    printf 'deflated payload: hello hello hello\n' >"$OUT/exp_deflated"
    if [ -f "$D/STORED.TXT" ] && cmp -s "$D/STORED.TXT" "$OUT/exp_stored" \
        && [ -f "$D/DEFLATED.TXT" ] && cmp -s "$D/DEFLATED.TXT" "$OUT/exp_deflated"; then
        pass_case "extract: STORED.TXT + DEFLATED.TXT exact bytes (CRC ok)"
    else
        fail_case "extract bytes mismatch (see $D)"
        ls -l "$D" | sed 's/^/       /'
    fi
else
    fail_case "extract good (see $OUT/extract.out)"
    sed 's/^/       /' "$OUT/extract.out" | head -20
fi

# --- 3. traversal reject, no partial extraction ----------------------------
echo "== traversal reject =="
D="$OUT/cases/out_traversal"
if "$ZIP_EXE" extract "$OUT/cases/traversal.zip" "$D" >"$OUT/trav.out" 2>&1; then
    fail_case "traversal: expected nonzero exit"
else
    RC=$?
    if grep -Fxq "z98zip: rejecting unsafe path: ../evil.txt" "$OUT/trav.out" \
        && [ ! -f "$D/OK.TXT" ] && [ ! -f "$D/EVIL.TXT" ]; then
        pass_case "traversal: ../evil.txt rejected (rc=$RC), nothing written"
    else
        fail_case "traversal reject (rc=$RC, see $OUT/trav.out)"
        sed 's/^/       /' "$OUT/trav.out" | head -20
    fi
fi

# --- 4. absolute + drive path reject --------------------------------------
echo "== absolute/drive reject =="
if "$ZIP_EXE" extract "$OUT/cases/absolute.zip" "$OUT/cases/out_abs" >"$OUT/abs.out" 2>&1; then
    fail_case "absolute: expected nonzero exit"
else
    RC=$?
    if grep -Fxq "z98zip: rejecting unsafe path: /abs.txt" "$OUT/abs.out"; then
        pass_case "absolute: /abs.txt rejected (rc=$RC)"
    else
        fail_case "absolute reject (rc=$RC, see $OUT/abs.out)"
        sed 's/^/       /' "$OUT/abs.out" | head -20
    fi
fi
if "$ZIP_EXE" extract "$OUT/cases/drive.zip" "$OUT/cases/out_drive" >"$OUT/drive.out" 2>&1; then
    fail_case "drive: expected nonzero exit"
else
    RC=$?
    if grep -Fxq "z98zip: rejecting unsafe path: C:\\evil.txt" "$OUT/drive.out"; then
        pass_case "drive: C:\\evil.txt rejected (rc=$RC)"
    else
        fail_case "drive reject (rc=$RC, see $OUT/drive.out)"
        sed 's/^/       /' "$OUT/drive.out" | head -20
    fi
fi

# --- 5. CRC mismatch -> clean failure, no file ----------------------------
echo "== crc mismatch =="
D="$OUT/cases/out_crc"
if "$ZIP_EXE" extract "$OUT/cases/crcbad.zip" "$D" >"$OUT/crc.out" 2>&1; then
    fail_case "crc: expected nonzero exit"
else
    RC=$?
    if grep -Fxq "z98zip: crc mismatch: bad.txt" "$OUT/crc.out" \
        && [ ! -f "$D/BAD.TXT" ]; then
        pass_case "crc: bad.txt mismatch (rc=$RC), no file written"
    else
        fail_case "crc mismatch (rc=$RC, see $OUT/crc.out)"
        sed 's/^/       /' "$OUT/crc.out" | head -20
    fi
fi

# --- 6. guarded no-CRT Win9x cross-build smoke -----------------------------
echo "== no-CRT cross-build smoke =="
if command -v i686-w64-mingw32-gcc >/dev/null 2>&1; then
    BUILD_LOG="$OUT/build.log"
    ROOT="$ROOT" DUMP_TARGET=-osw \
        bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$BUILD_LOG" 2>&1
    BUILD_RC=$?
    tail -3 "$BUILD_LOG" | sed 's/^/       /'
    if [ "$BUILD_RC" -eq 0 ] && [ -f "$EXE" ]; then
        FILEOUT="$(file "$EXE" 2>/dev/null)"
        case "$FILEOUT" in
            *PE32*Intel\ 80386*) pass_case "cross: $FILEOUT" ;;
            *) fail_case "cross: not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
        esac
    else
        fail_case "no-CRT cross-build failed (rc=$BUILD_RC; see $BUILD_LOG)"
    fi
else
    echo "       (i686-w64-mingw32-gcc not found; skipping cross-build smoke)"
fi

finish
