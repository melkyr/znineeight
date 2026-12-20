#!/bin/sh
# tier_epub.sh -- recorded native/Win9x gate for examples/z98/z98epub (A5+A6).
#
# Builds the production z98epub CLI/UI and the recorded drivers
# (tests/epub_test.zig, tests/reader_ui_test.zig) with the frozen seed v183
# (P5M5 post-audit stdlib batch) compiler. Drives deterministic locally
# authored EPUB fixtures through the production book/library store and the
# 100x40 library + paginated reader UI: valid import metadata/TOC/spine
# extraction, index-based chapter files, library path/schema, duplicate policy,
# remove record+dir, corrupt/missing container/OPF, traversal rejection, caps,
# valid cap-sized/metadata-heavy/worst-case import peak (<5 MiB), runtime
# one-chapter reads, progress/bookmarks, CRC/rollback, UI library/reader/TOC/
# links/measure/search/import/remove/help/modals, semantic token-grid goldens,
# replay, page-turn/runtime/import peak metrics, built CLI exit checks, source
# assertions, and the guarded no-CRT Win9x cross build + closed-world import
# gate when MinGW is present.
#
# Env: ZIG  seed v183 (P5M5 post-audit stdlib batch)-built zig1_5_clean (default /tmp/a0_seed/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m5_a5_epub)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/a0_seed/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m5_a5_epub}"
ENTRY="examples/z98/z98epub/main.zig"
TEST="examples/z98/z98epub/tests/epub_test.zig"
READER_TEST="examples/z98/z98epub/tests/reader_ui_test.zig"
FIX="$APP_DIR/tests/fixtures"
GOLDEN="$FIX/golden"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98epub.exe"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_epub summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_EPUB FAIL"
        exit 1
    fi
    echo "TIER_EPUB PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v183 (P5M5 post-audit stdlib batch): bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/a0_seed"
    exit 1
fi
for tool in grep file head wc; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/case"
cd "$ROOT" || exit 1


echo "== recorded library/import tests (fast + safe) =="
for MODE in fast safe; do
    BIN_DIR="$OUT/test_$MODE"
    CASE_DIR="$OUT/case_$MODE"
    mkdir -p "$BIN_DIR" "$CASE_DIR"
    if ! "$ZIG" "-f$MODE" -o "$BIN_DIR" "$TEST" >"$OUT/test_$MODE.zig.log" 2>&1; then
        fail_case "epub_test zig compile $MODE (see $OUT/test_$MODE.zig.log)"
        tail -40 "$OUT/test_$MODE.zig.log" | sed 's/^/       /'
        finish
    fi
    if ! sh "$BIN_DIR/build_target.sh" linux "$BIN_DIR/epub_test" >"$OUT/test_$MODE.link.log" 2>&1; then
        fail_case "epub_test native link $MODE (see $OUT/test_$MODE.link.log)"
        tail -40 "$OUT/test_$MODE.link.log" | sed 's/^/       /'
        finish
    fi
    if ( cd "$CASE_DIR" && timeout 120 "$BIN_DIR/epub_test" "$FIX" ) >"$OUT/test_$MODE.out" 2>&1 \
        && grep -Fxq "epub_test ok" "$OUT/test_$MODE.out"; then
        pass_case "epub_test [$MODE]: $(grep -c '^ok   - ' "$OUT/test_$MODE.out") checks"
    else
        fail_case "epub_test [$MODE] (see $OUT/test_$MODE.out)"
        grep '^FAIL' "$OUT/test_$MODE.out" | sed 's/^/       /'
        tail -60 "$OUT/test_$MODE.out" | sed 's/^/       /'
        finish
    fi
    if grep -Eq '^METRIC z98epub_peak value=[0-9]+ unit=bytes threshold=5242880 PASS$' "$OUT/test_$MODE.out" \
        && grep -Eq '^METRIC z98epub_peak_cap_sized value=[0-9]+ unit=bytes threshold=5242880 PASS$' "$OUT/test_$MODE.out" \
        && grep -Eq '^METRIC z98epub_peak_metadata_heavy value=[0-9]+ unit=bytes threshold=5242880 PASS$' "$OUT/test_$MODE.out" \
        && grep -Eq '^METRIC z98epub_peak_worst_case value=[0-9]+ unit=bytes threshold=5242880 PASS$' "$OUT/test_$MODE.out" \
        && grep -Eq '^METRIC z98epub_import_cap_bytes value=2097152 .* PASS$' "$OUT/test_$MODE.out" \
        && grep -Eq '^METRIC z98epub_chapter_cap_bytes value=1048576 .* PASS$' "$OUT/test_$MODE.out"; then
        pass_case "epub_test [$MODE]: per-import peak/import-cap/chapter-cap metrics PASS"
        grep -E '^METRIC ' "$OUT/test_$MODE.out" | sed 's/^/       /'
    else
        fail_case "epub_test [$MODE]: missing/failed metrics (see $OUT/test_$MODE.out)"
        grep -E '^METRIC ' "$OUT/test_$MODE.out" | sed 's/^/       /'
        finish
    fi
done

echo "== reader UI fast/safe token-grid/replay =="
for MODE in fast safe; do
    R_BIN_DIR="$OUT/reader_$MODE"
    R_CASE_DIR="$OUT/reader_case_$MODE"
    mkdir -p "$R_BIN_DIR" "$R_CASE_DIR"
    if ! "$ZIG" "-f$MODE" -I examples/z98/common/tests/stubs -o "$R_BIN_DIR" "$READER_TEST" >"$OUT/reader_$MODE.zig.log" 2>&1; then
        fail_case "reader_ui_test zig compile $MODE (see $OUT/reader_$MODE.zig.log)"
        tail -40 "$OUT/reader_$MODE.zig.log" | sed 's/^/       /'
        finish
    fi
    if ! sh "$R_BIN_DIR/build_target.sh" linux "$R_BIN_DIR/reader_ui_test" >"$OUT/reader_$MODE.link.log" 2>&1; then
        fail_case "reader_ui_test native link $MODE (see $OUT/reader_$MODE.link.log)"
        tail -40 "$OUT/reader_$MODE.link.log" | sed 's/^/       /'
        finish
    fi
    if ( cd "$R_CASE_DIR" && timeout 120 "$R_BIN_DIR/reader_ui_test" "$FIX" ) >"$OUT/reader_$MODE.out" 2>&1 \
        && grep -Fxq "reader_ui_test ok" "$OUT/reader_$MODE.out"; then
        pass_case "reader_ui_test [$MODE]: $(grep -c '^ok   - ' "$OUT/reader_$MODE.out") checks"
    else
        fail_case "reader_ui_test [$MODE] (see $OUT/reader_$MODE.out)"
        grep '^FAIL' "$OUT/reader_$MODE.out" | sed 's/^/       /'
        tail -50 "$OUT/reader_$MODE.out" | sed 's/^/       /'
        finish
    fi
    if grep -Eq '^METRIC z98epub_page_turn_ms value=[0-9]+ unit=ms threshold=5 PASS$' "$OUT/reader_$MODE.out" \
        && grep -Eq '^METRIC z98epub_page_turn_large_ms value=[0-9]+ unit=ms threshold=5 PASS$' "$OUT/reader_$MODE.out" \
        && grep -Eq '^METRIC z98epub_runtime_peak value=[0-9]+ unit=bytes threshold=3145728 PASS$' "$OUT/reader_$MODE.out" \
        && grep -Eq '^METRIC z98epub_import_peak value=[0-9]+ unit=bytes threshold=5242880 PASS$' "$OUT/reader_$MODE.out"; then
        pass_case "reader_ui_test [$MODE]: page-turn/runtime/import metrics PASS"
        grep -E '^METRIC ' "$OUT/reader_$MODE.out" | sed 's/^/       /'
    else
        fail_case "reader_ui_test [$MODE]: missing/failed metrics (see $OUT/reader_$MODE.out)"
        grep -E '^METRIC ' "$OUT/reader_$MODE.out" | sed 's/^/       /'
        finish
    fi
done
GOLD_OK=1
for GF in library.screen library.tokens reader.screen reader.tokens help.screen help.tokens toc.screen toc.tokens; do
    if ! cmp -s "$OUT/reader_case_safe/$GF" "$OUT/reader_case_fast/$GF"; then
        fail_case "reader UI token-grid fast/safe mismatch: $GF"
        GOLD_OK=0
    fi
    if [ ! -f "$GOLDEN/$GF" ]; then
        fail_case "missing reader UI golden: $GF"
        GOLD_OK=0
    elif ! cmp -s "$OUT/reader_case_safe/$GF" "$GOLDEN/$GF"; then
        fail_case "reader UI golden mismatch: $GF"
        GOLD_OK=0
    fi
done
if [ "$GOLD_OK" -eq 1 ]; then
    pass_case "reader UI token-grid goldens fast/safe byte-identical (library/reader/help/toc)"
fi


echo "== build z98epub =="
if ! "$ZIG" -fsafe -o "$OUT/bin" "$ENTRY" >"$OUT/app.zig.log" 2>&1; then
    fail_case "z98epub zig compile (see $OUT/app.zig.log)"
    tail -40 "$OUT/app.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98epub" >"$OUT/app.link.log" 2>&1; then
    fail_case "z98epub native link (see $OUT/app.link.log)"
    tail -40 "$OUT/app.link.log" | sed 's/^/       /'
    finish
fi
APP="$OUT/bin/z98epub"
pass_case "z98epub built"

echo "== built CLI import/exit checks =="
C="$OUT/case"
if ( cd "$C" && "$APP" >"$C/noargs.out" 2>"$C/noargs.err" ); then
    fail_case "no args expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ] && [ -s "$C/noargs.err" ]; then
        pass_case "no args -> exit 2, usage on stderr"
    else
        fail_case "no args (rc=$RC)"
    fi
fi
if ( cd "$C" && "$APP" --import >"$C/noarg2.out" 2>"$C/noarg2.err" ); then
    fail_case "--import without file expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ]; then
        pass_case "--import without file -> exit 2"
    else
        fail_case "--import without file (rc=$RC)"
    fi
fi
if ( cd "$C" && "$APP" --import missing.epub >"$C/missing.out" 2>"$C/missing.err" ); then
    fail_case "missing import file expected exit 1"
else
    RC=$?
    if [ "$RC" -eq 1 ] && [ -s "$C/missing.err" ]; then
        pass_case "missing import file -> exit 1 local error"
    else
        fail_case "missing import file (rc=$RC)"
    fi
fi
for BAD in missing_container.epub corrupt_container.epub missing_opf.epub corrupt_opf.epub traversal_entry.epub traversal_href.epub chapter_too_big.epub; do
    if ( cd "$C" && "$APP" --import "$FIX/$BAD" >"$C/bad.out" 2>"$C/bad.err" ); then
        fail_case "$BAD expected exit 4"
    else
        RC=$?
        if [ "$RC" -eq 4 ] && [ -s "$C/bad.err" ] && [ ! -e "$C/LIBRARY/book000.ini" ]; then
            pass_case "$BAD -> exit 4 rejected, no record"
        else
            fail_case "$BAD (rc=$RC; record=$( [ -e "$C/LIBRARY/book000.ini" ] && echo yes || echo no ))"
        fi
    fi
done
head -c 2097153 /dev/zero >"$C/big.epub"
if ( cd "$C" && "$APP" --import big.epub >"$C/big.out" 2>"$C/big.err" ); then
    fail_case "oversize archive expected exit 4"
else
    RC=$?
    if [ "$RC" -eq 4 ] && [ ! -e "$C/LIBRARY/book000.ini" ]; then
        pass_case "archive over 2 MiB -> exit 4 rejected, no record"
    else
        fail_case "oversize archive (rc=$RC)"
    fi
fi
if command -v truncate >/dev/null 2>&1; then
    truncate -s 4294967296 "$C/sparse.epub"
    if ( cd "$C" && "$APP" --import sparse.epub >"$C/sparse.out" 2>"$C/sparse.err" ); then
        fail_case "4 GiB sparse archive expected exit 4"
    else
        RC=$?
        if [ "$RC" -eq 4 ] && [ ! -e "$C/LIBRARY/book000.ini" ] && grep -q 'archive too large' "$C/sparse.err"; then
            pass_case "archive >4 GiB i64 cap cast -> exit 4 no trap"
        else
            fail_case "4 GiB sparse archive (rc=$RC)"
        fi
    fi
    rm -f "$C/sparse.epub" "$C/sparse.out" "$C/sparse.err"
fi
if ( cd "$C" && "$APP" --import "$FIX/valid.epub" >"$C/valid.out" 2>"$C/valid.err" ); then
    RC=0
else
    RC=$?
fi
if [ "$RC" -eq 0 ] \
    && [ -f "$C/LIBRARY/book000.ini" ] \
    && [ -f "$C/LIBRARY/book000/ch000.xhtml" ] \
    && [ -f "$C/LIBRARY/book000/ch001.xhtml" ] \
    && [ ! -e "$C/LIBRARY/book000/ch002.xhtml" ] \
    && grep -q '^id=56deecef$' "$C/LIBRARY/book000.ini" \
    && grep -q '^hash=56deecefe6fb257b2143043081b261c4d99d4b3cf73388ae61d8d3c095fa43c8$' "$C/LIBRARY/book000.ini" \
    && grep -q '^title=Test Book$' "$C/LIBRARY/book000.ini" \
    && grep -q '^author=Alice Author, Bob Writer$' "$C/LIBRARY/book000.ini" \
    && grep -q '\[crc32\]' "$C/LIBRARY/book000.ini" \
    && grep -q 'Alpha chapter one' "$C/LIBRARY/book000/ch000.xhtml" \
    && grep -q 'Beta chapter two' "$C/LIBRARY/book000/ch001.xhtml"; then
    pass_case "valid CLI import extracts record/chapters/schema/CRC"
else
    fail_case "valid CLI import (rc=$RC; see $C/valid.out $C/valid.err)"
fi
if ( cd "$C" && "$APP" --import "$FIX/valid.epub" >"$C/dup.out" 2>"$C/dup.err" ); then
    RC=0
else
    RC=$?
fi
if [ "$RC" -eq 0 ] && [ ! -e "$C/LIBRARY/book001.ini" ] \
    && [ "$(ls "$C/LIBRARY"/book*.ini 2>/dev/null | wc -l | tr -d ' ')" = "1" ] \
    && grep -q '^id=56deecef$' "$C/LIBRARY/book000.ini"; then
    pass_case "same-hash CLI reimport updates without duplicate record"
else
    fail_case "same-hash CLI reimport (rc=$RC)"
fi
if ( cd "$C" && "$APP" --import "$FIX/same_title_diff.epub" >"$C/diff.out" 2>"$C/diff.err" ); then
    RC=0
else
    RC=$?
fi
if [ "$RC" -eq 0 ] \
    && [ -f "$C/LIBRARY/book001.ini" ] \
    && grep -q '^id=cc163e9b~1$' "$C/LIBRARY/book001.ini" \
    && grep -q '^title=Test Book$' "$C/LIBRARY/book001.ini"; then
    pass_case "different-content same-title CLI import gets id suffix ~1"
else
    fail_case "same-title diff CLI import (rc=$RC)"
fi
if ( cd "$C" && "$APP" --import "$FIX/cap_sized.epub" >"$C/cap.out" 2>"$C/cap.err" ); then
    RC=0
else
    RC=$?
fi
if [ "$RC" -eq 0 ] \
    && [ -f "$C/LIBRARY/book002.ini" ] \
    && [ -f "$C/LIBRARY/book002/ch000.xhtml" ] \
    && [ "$(wc -c <"$C/LIBRARY/book002/ch000.xhtml" | tr -d ' ')" = "1000000" ] \
    && grep -q '^title=Cap Sized Book$' "$C/LIBRARY/book002.ini"; then
    pass_case "cap-sized valid CLI import succeeds (1 MB chapter)"
else
    fail_case "cap-sized CLI import (rc=$RC)"
fi
if ( cd "$C" && "$APP" --import "$FIX/metadata_heavy.epub" >"$C/heavy.out" 2>"$C/heavy.err" ); then
    RC=0
else
    RC=$?
fi
if [ "$RC" -eq 0 ] \
    && [ -f "$C/LIBRARY/book003.ini" ] \
    && [ -f "$C/LIBRARY/book003/ch003.xhtml" ] \
    && grep -q '^title=Metadata Heavy Book$' "$C/LIBRARY/book003.ini" \
    && grep -q '^toc_count=64$' "$C/LIBRARY/book003.ini"; then
    pass_case "metadata-heavy valid CLI import succeeds (no OOM)"
else
    fail_case "metadata-heavy CLI import (rc=$RC)"
fi
if ( cd "$C" && "$APP" --import "$FIX/worst_case.epub" >"$C/worst.out" 2>"$C/worst.err" ); then
    RC=0
else
    RC=$?
fi
if [ "$RC" -eq 0 ] \
    && [ -f "$C/LIBRARY/book004.ini" ] \
    && [ -f "$C/LIBRARY/book004/ch000.xhtml" ] \
    && grep -q '^id=5d650652$' "$C/LIBRARY/book004.ini" \
    && grep -q '^title=Worst Case$' "$C/LIBRARY/book004.ini" \
    && grep -q '^author=Cap Author$' "$C/LIBRARY/book004.ini" \
    && grep -q '^chapter_count=1$' "$C/LIBRARY/book004.ini" \
    && grep -q '^toc_count=1$' "$C/LIBRARY/book004.ini" \
    && grep -q 'Worst chapter' "$C/LIBRARY/book004/ch000.xhtml"; then
    pass_case "worst-case 2MiB-resource valid CLI import succeeds"
else
    fail_case "worst-case CLI import (rc=$RC)"
fi
if [ ! -e "$C/evil.xhtml" ] && [ ! -e "$OUT/evil.xhtml" ]; then
    pass_case "traversal fixtures wrote no external file"
else
    fail_case "traversal fixture left external file"
fi

echo "== source assertions (std_epub reuse, caps, library API) =="
SRC="$OUT/epub_src.txt"
cat "$APP_DIR/main.zig" "$APP_DIR/library.zig" "$APP_DIR/book.zig" >"$SRC"
if grep -Fq 'std_epub.zig' "$SRC" \
    && grep -Fq 'std_crypto.zig' "$SRC" \
    && grep -Fq 'store_big.zig' "$SRC" \
    && grep -Fq 'app_boot.zig' "$SRC" \
    && grep -Fq 'cli.zig' "$SRC" \
    && grep -Fq -- '--import' "$SRC" \
    && grep -Fq 'sha256Init' "$SRC" \
    && grep -Fq 'EPUB_ARCHIVE_MAX' "$SRC" \
    && grep -Fq 'EPUB_CHAPTER_MAX' "$SRC" \
    && grep -Fq 'openIndexed' "$SRC" \
    && grep -Fq 'extractChapterRawIndexed' "$SRC" \
    && ! grep -Fq 'extractChapterRaw(' "$SRC" \
    && grep -Fq 'boundedOpenCap' "$SRC" \
    && grep -Fq 'SUMMARY_FIELD_MAX' "$SRC" \
    && grep -Fq 'removeWithIo' "$SRC" \
    && ! grep -Fq '@import("std_zip.zig")' "$SRC" \
    && ! grep -Fq '@import("std_xml.zig")' "$SRC"; then
    pass_case "production consumes std_epub/std_crypto/store_big/app_boot/cli and does not import zip/xml parsers"
else
    fail_case "source assertions (parser reuse/caps)"
fi
API_OK=1
for FN in importBytes list open remove updateProgress addBookmark listBookmarks search readChapter; do
    if ! grep -Fq "pub fn $FN(" "$APP_DIR/library.zig"; then
        fail_case "library API missing: $FN"
        API_OK=0
    fi
done

if [ "$API_OK" -eq 1 ] \
    && grep -Fq 'pub fn encodeRecord(' "$APP_DIR/book.zig" \
    && grep -Fq 'pub fn decodeRecord(' "$APP_DIR/book.zig"; then
    pass_case "library API list/open/remove/updateProgress/addBookmark/listBookmarks/search present"
else
    fail_case "library API assertions"
fi
UI_SRC="$OUT/epub_ui_src.txt"
cat "$APP_DIR/main.zig" "$APP_DIR/app.zig" "$APP_DIR/ui.zig" >"$UI_SRC"
if grep -Fq 'std_flow.layout' "$UI_SRC" \
    && grep -Fq 'std_flow.paginate' "$UI_SRC" \
    && grep -Fq 'parseChapterDoc' "$UI_SRC" \
    && grep -Fq 'PagerModel' "$UI_SRC" \
    && grep -Fq 'TreeModel' "$UI_SRC" \
    && grep -Fq 'ProgressModel' "$UI_SRC" \
    && grep -Fq 'TableModel' "$UI_SRC" \
    && grep -Fq 'clip_set' "$UI_SRC" \
    && grep -Fq 'ui_app' "$UI_SRC" \
    && grep -Fq 'pagerRestore' "$UI_SRC" \
    && ! grep -Fq 'gfxDumpGrid(' "$UI_SRC" \
    && ! grep -Fq 'std_qr' "$UI_SRC" \
    && ! grep -Fq 'qr_bmp' "$UI_SRC" \
    && ! grep -Fq '@import("std_zip.zig")' "$UI_SRC" \
    && ! grep -Fq '@import("std_xml.zig")' "$UI_SRC"; then
    pass_case "reader UI source: std_flow layout/paginate/offset, parseChapterDoc, std_ui models, clipboard, no QR/gfxDumpGrid"
else
    fail_case "reader UI source assertions missing"
fi

echo "== no-CRT Win9x build =="
if command -v i686-w64-mingw32-gcc >/dev/null 2>&1 \
    && command -v i686-w64-mingw32-objdump >/dev/null 2>&1; then
    if ! ROOT="$ROOT" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32 -lshell32" \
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
