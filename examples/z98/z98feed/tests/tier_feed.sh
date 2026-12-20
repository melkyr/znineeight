#!/bin/sh
# tier_feed.sh -- recorded native/Win9x gate for examples/z98/z98feed (A3+A4).
#
# Builds the production z98feed CLI/service/reader and the recorded drivers
# (tests/feed_test.zig, tests/reader_test.zig) with the frozen seed v183 (P5M5 post-audit stdlib batch)
# compiler. Feeds recorded RSS/Atom/malformed/HTTP/redirect fixtures through
# common/mock_http (no live socket/DNS/TLS), covering store_big frame/CRC/
# rollback, feeds.ini add/remove renumber+rename, cache escaping/id/dedupe/
# read-flags, per-feed 200 cap, per-feed 64KB and global 512KB eviction,
# unread persistence, refresh exit codes/state/auth redaction,
# malformed/network retention, redirect cap 5, service timer/spawn log, the
# built CLI exit/redaction checks, and the A4 100x40 reader UI: tabs/table/
# pager/preview, HTML/XHTML description rendering, unread/search/mark-read,
# add/remove/confirm modals, Ctrl+R refresh progress/cancel, QR window mock,
# clipboard success/failure, F1/Ctrl+T/Esc, empty/error, pager boundaries/
# orphan rule, replay records, fast/safe semantic token-grid goldens, and
# preview/cache/peak metrics. Also runs the guarded no-CRT Win9x cross build +
# closed-world import gate when MinGW is present.
#
# Env: ZIG  seed v183 (P5M5 post-audit stdlib batch)-built zig1_5_clean (default /tmp/a0_seed/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m5_a3_feed)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/a0_seed/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m5_a3_feed}"
ENTRY="examples/z98/z98feed/main.zig"
TEST="examples/z98/z98feed/tests/feed_test.zig"
READER_TEST="examples/z98/z98feed/tests/reader_test.zig"
FIX="$APP_DIR/tests/fixtures"
GOLDEN="$FIX/golden"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98feed.exe"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_feed summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_FEED FAIL"
        exit 1
    fi
    echo "TIER_FEED PASS"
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

echo "== build feed_test =="
if ! "$ZIG" -fsafe -o "$OUT/test" "$TEST" >"$OUT/test.zig.log" 2>&1; then
    fail_case "feed_test zig compile (see $OUT/test.zig.log)"
    tail -40 "$OUT/test.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/test/build_target.sh" linux "$OUT/test/feed_test" >"$OUT/test.link.log" 2>&1; then
    fail_case "feed_test native link (see $OUT/test.link.log)"
    tail -40 "$OUT/test.link.log" | sed 's/^/       /'
    finish
fi
pass_case "feed_test built"

echo "== build z98feed =="
if ! "$ZIG" -fsafe -o "$OUT/bin" "$ENTRY" >"$OUT/app.zig.log" 2>&1; then
    fail_case "z98feed zig compile (see $OUT/app.zig.log)"
    tail -40 "$OUT/app.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98feed" >"$OUT/app.link.log" 2>&1; then
    fail_case "z98feed native link (see $OUT/app.link.log)"
    tail -40 "$OUT/app.link.log" | sed 's/^/       /'
    finish
fi
APP="$OUT/bin/z98feed"
pass_case "z98feed built"

echo "== recorded store/refresh tests =="
if ( cd "$OUT/case" && timeout 120 "$OUT/test/feed_test" "$FIX" ) >"$OUT/feed_test.out" 2>&1 \
    && grep -Fxq "feed_test ok" "$OUT/feed_test.out"; then
    pass_case "feed_test: $(grep -c '^ok   - ' "$OUT/feed_test.out") checks"
else
    fail_case "feed_test (see $OUT/feed_test.out)"
    grep '^FAIL' "$OUT/feed_test.out" | sed 's/^/       /'
    tail -60 "$OUT/feed_test.out" | sed 's/^/       /'
    finish
fi
if grep -Eq '^METRIC z98feed_cache_bytes value=[0-9]+ .* PASS$' "$OUT/feed_test.out"; then
    pass_case "feed_test: cache budget metric PASS"
    grep -E '^METRIC ' "$OUT/feed_test.out" | sed 's/^/       /'
else
    fail_case "feed_test: missing/failed cache metric (see $OUT/feed_test.out)"
    grep -E '^METRIC ' "$OUT/feed_test.out" | sed 's/^/       /'
    finish
fi

echo "== reader fast/safe token-grid/replay =="
for MODE in fast safe; do
    BIN_DIR="$OUT/reader_$MODE"
    CASE_DIR="$OUT/reader_case_$MODE"
    mkdir -p "$BIN_DIR" "$CASE_DIR"
    if ! "$ZIG" "-f$MODE" -I examples/z98/common/tests/stubs -o "$BIN_DIR" "$READER_TEST" >"$OUT/reader_$MODE.zig.log" 2>&1; then
        fail_case "reader_test zig compile $MODE (see $OUT/reader_$MODE.zig.log)"
        tail -40 "$OUT/reader_$MODE.zig.log" | sed 's/^/       /'
        finish
    fi
    if ! sh "$BIN_DIR/build_target.sh" linux "$BIN_DIR/reader_test" >"$OUT/reader_$MODE.link.log" 2>&1; then
        fail_case "reader_test native link $MODE (see $OUT/reader_$MODE.link.log)"
        tail -40 "$OUT/reader_$MODE.link.log" | sed 's/^/       /'
        finish
    fi
    if ( cd "$CASE_DIR" && timeout 120 "$BIN_DIR/reader_test" "$FIX" ) >"$OUT/reader_$MODE.out" 2>&1 \
        && grep -Fxq "reader_test ok" "$OUT/reader_$MODE.out"; then
        pass_case "reader_test [$MODE]: $(grep -c '^ok   - ' "$OUT/reader_$MODE.out") checks"
    else
        fail_case "reader_test [$MODE] (see $OUT/reader_$MODE.out)"
        grep '^FAIL' "$OUT/reader_$MODE.out" | sed 's/^/       /'
        tail -40 "$OUT/reader_$MODE.out" | sed 's/^/       /'
        finish
    fi
    if grep -Eq '^METRIC z98feed_preview_ms value=[0-9]+ .* PASS$' "$OUT/reader_$MODE.out" \
        && grep -Eq '^METRIC z98feed_cache_bytes value=[0-9]+ .* PASS$' "$OUT/reader_$MODE.out" \
        && grep -Eq '^METRIC z98feed_peak value=[0-9]+ .* PASS$' "$OUT/reader_$MODE.out" \
        && grep -Eq '^METRIC z98feed_cache_cap_bytes value=[0-9]+ .* PASS$' "$OUT/reader_$MODE.out"; then
        pass_case "reader [$MODE]: preview/cache/peak metrics PASS"
        grep -E '^METRIC ' "$OUT/reader_$MODE.out" | sed 's/^/       /'
    else
        fail_case "reader [$MODE]: missing/failed metrics (see $OUT/reader_$MODE.out)"
        grep -E '^METRIC ' "$OUT/reader_$MODE.out" | sed 's/^/       /'
        finish
    fi
done
GOLD_OK=1
for GF in main.screen main.tokens help.screen help.tokens add.screen add.tokens confirm.screen confirm.tokens; do
    if ! cmp -s "$OUT/reader_case_safe/$GF" "$OUT/reader_case_fast/$GF"; then
        fail_case "reader token-grid fast/safe mismatch: $GF"
        GOLD_OK=0
    fi
    if [ ! -f "$GOLDEN/$GF" ]; then
        fail_case "missing reader golden: $GF"
        GOLD_OK=0
    elif ! cmp -s "$OUT/reader_case_safe/$GF" "$GOLDEN/$GF"; then
        fail_case "reader golden mismatch: $GF"
        GOLD_OK=0
    fi
done
if [ "$GOLD_OK" -eq 1 ]; then
    pass_case "reader token-grid goldens fast/safe byte-identical (main/help/add/confirm screen+tokens)"
fi

echo "== built CLI args/exit/redaction =="
C="$OUT/case_cli"
rm -rf "$C"
mkdir -p "$C"
PWSECRET='SHELLSECRETPW'
if ( cd "$C" && "$APP" >"$C/noargs.out" 2>"$C/noargs.err" ); then
    fail_case "no args expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ] && [ ! -s "$C/noargs.out" ] && [ -s "$C/noargs.err" ]; then
        pass_case "no args -> exit 2, error on stderr"
    else
        fail_case "no args (rc=$RC)"
    fi
fi
if ( cd "$C" && "$APP" --refresh --feed abc >"$C/badfeed.out" 2>"$C/badfeed.err" ); then
    fail_case "--feed abc expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ]; then
        pass_case "--feed abc -> exit 2"
    else
        fail_case "--feed abc (rc=$RC)"
    fi
fi
if ( cd "$C" && "$APP" --refresh --feed 0 >"$C/noindex.out" 2>"$C/noindex.err" ); then
    fail_case "--feed 0 empty store expected exit 2"
else
    RC=$?
    if [ "$RC" -eq 2 ]; then
        pass_case "--feed 0 empty store -> exit 2"
    else
        fail_case "--feed 0 empty store (rc=$RC)"
    fi
fi
if ( cd "$C" && "$APP" --refresh --quiet >"$C/empty.out" 2>"$C/empty.err" ); then
    RC=$?
    if [ "$RC" -eq 0 ] && [ ! -s "$C/empty.out" ] && [ ! -s "$C/empty.err" ]; then
        pass_case "empty store --refresh --quiet -> exit 0 no output"
    else
        fail_case "empty store quiet refresh (rc=$RC out=$(wc -c <"$C/empty.out") err=$(wc -c <"$C/empty.err"))"
    fi
else
    fail_case "empty store quiet refresh failed"
fi
printf 'bad feeds' >"$C/feeds.ini"
if ( cd "$C" && "$APP" --refresh >"$C/corrupt.out" 2>"$C/corrupt.err" ); then
    fail_case "corrupt feeds.ini expected exit 1"
else
    RC=$?
    if [ "$RC" -eq 1 ] && [ ! -s "$C/corrupt.out" ] && [ -s "$C/corrupt.err" ]; then
        pass_case "corrupt feeds.ini -> exit 1 local error"
    else
        fail_case "corrupt feeds.ini (rc=$RC)"
    fi
fi
printf '[feed]\nuser=alice\npass=%s\n' "$PWSECRET" >"$C/z98feed.cred"
if ( cd "$C" && "$APP" --refresh >"$C/redact.out" 2>"$C/redact.err" ); then
    RC=0
else
    RC=$?
fi
if [ "$RC" -eq 1 ] \
    && ! grep -Fq "$PWSECRET" "$C/redact.out" \
    && ! grep -Fq "$PWSECRET" "$C/redact.err"; then
    pass_case "credential redaction: password absent stdout+stderr (rc=$RC)"
else
    fail_case "credential redaction (rc=$RC; see $C/redact.out/$C/redact.err)"
fi

echo "== source assertions (service/timer/spawn/no UI parsing) =="
SRC="$OUT/feed_src.txt"
cat "$APP_DIR/main.zig" "$APP_DIR/store.zig" "$APP_DIR/refresh.zig" >"$SRC"
if grep -Fq 'RESIDENT_TIMER_MS: u32 = 3600000' "$SRC" \
    && grep -Fq 'residentLaunch' "$SRC" \
    && grep -Fq 'LaunchMode.spawn_detached' "$SRC" \
    && grep -Fq '"--refresh"' "$SRC" \
    && grep -Fq 'resident.Task' "$SRC" \
    && grep -Fq 'defer wipeBytes(auth_buf' "$SRC" \
    && grep -Fq 'resetWiped' "$SRC" \
    && grep -Fq 'removeFeedWithIo' "$SRC"; then
    pass_case "resident timer 3600s + std_resident spawn --refresh + auth wipe/transaction seams present"
else
    fail_case "resident timer/spawn source assertions missing"
fi
if grep -Fq -- '--refresh' "$APP_DIR/main.zig" && grep -Fq -- '--resident' "$APP_DIR/main.zig" && grep -Fq '"ui"' "$APP_DIR/main.zig"; then
    pass_case "CLI --refresh/--resident/ui present"
else
    fail_case "CLI flags missing"
fi
UI_SRC="$OUT/feed_ui_src.txt"
cat "$APP_DIR/main.zig" "$APP_DIR/app.zig" "$APP_DIR/ui.zig" >"$UI_SRC"
if grep -Fq 'showQrWindow' "$UI_SRC" \
    && grep -Fq 'pollQrWindow' "$UI_SRC" \
    && grep -Fq 'writeQrOrUrl' "$UI_SRC" \
    && grep -Fq 'clip_set' "$UI_SRC" \
    && grep -Fq 'std_html.parse' "$UI_SRC" \
    && grep -Fq 'std_flow.layout' "$UI_SRC" \
    && grep -Fq 'PagerModel' "$UI_SRC" \
    && grep -Fq 'ProgressModel' "$UI_SRC" \
    && ! grep -Fq 'gfxDumpGrid(' "$UI_SRC"; then
    pass_case "reader source: QR resident/qr_bmp, clipboard, html/flow, std_ui models, no gfxDumpGrid"
else
    fail_case "reader source assertions missing"
fi

echo "== no-CRT Win9x build =="
if command -v i686-w64-mingw32-gcc >/dev/null 2>&1 \
    && command -v i686-w64-mingw32-objdump >/dev/null 2>&1; then
    if ! ROOT="$ROOT" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32 -luser32 -lgdi32 -lshell32 -ladvapi32" \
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
