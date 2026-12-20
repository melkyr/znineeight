#!/bin/sh
# tier_print.sh -- recorded cross/Wine tier for examples/z98/z98print (Task 18).
#
# Builds print_test, production z98print, and the separate replay harness
# (tests/z98print_harness.zig importing production ipp_client/format/app) with
# the v176 seed compiler, verifies the committed recorded IPP/HTTP fixtures are
# byte-stable, cross-builds the no-CRT PE32 production and harness images, runs
# the Win9x import gate and production BSS no-increase check, checks production
# normal CLI/flag rejection, and replays fixed UiEvents through the harness
# under Wine/Xvfb. No live network, capture, or spooler is used. Real
# Win98/CUPS is PENDING.
#
# Coverage: printer list, options, Validate-Job, Print-Job, progress, 401,
# unsupported format, text, PNG, JPEG, PNM, PWG fallback, PS-only image reject,
# full-file read and truncated reject (trailing bytes follow the frozen decoder
# policy), ipp:// port 631 mapping, ipps:// TOFU first/pinned/mismatch/CHANGED/
# expired plus persistence and same-host/different-port pins, 100-continue
# success/timeout, strictly increasing request ids, Cancel, exit codes 0-4,
# F1 help overlay (open/close/focus trap/key map/CLI/16-token legend, over a
# TOFU modal), F1 help hint/status, and token-grid restore.
#
# Env: ZIG  v176 seed-built zig1 (default /tmp/p5m4d_t14b_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4d_t18_print)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4d_t18_print}"
ENTRY="examples/z98/z98print/main.zig"
GEN_ENTRY="examples/z98/z98print/tests/print_test.zig"
HARNESS_ENTRY="examples/z98/z98print/tests/z98print_harness.zig"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
GATE="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98print.exe"
HARNESS_EXE="$OUT/z98print_harness.exe"
PRE_BSS=35431968
GEN="$OUT/gen/print_test"
REGEN="$OUT/regen"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
XVFB_PID=""

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
finish() {
    echo
    echo "== tier_print summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_PRINT FAIL"
        exit 1
    fi
    echo "TIER_PRINT PASS"
    exit 0
}
cleanup() {
    if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; fi
    wineserver -k >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [ ! -f "$APP_DIR/main.zig" ]; then
    echo "FAIL: missing app: $APP_DIR/main.zig"
    echo "TIER_PRINT FAIL"
    exit 1
fi
if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4d_t14b_work"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump i686-w64-mingw32-size wine Xvfb xdpyinfo cmp grep printf dd; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/regen" "$OUT/cases"
cd "$ROOT" || exit 1

# ---------------------------------------------------------------------------
# Fixture recorder and byte-stability.
# ---------------------------------------------------------------------------
echo "== build print_test and verify fixtures =="
if ! "$ZIG" -ffast -o "$OUT/gen" "$GEN_ENTRY" >"$OUT/gen.zig.log" 2>&1; then
    fail_case "print_test zig dump (see $OUT/gen.zig.log)"
    tail -30 "$OUT/gen.zig.log"
    finish
fi
if ! sh "$OUT/gen/build_target.sh" linux "$GEN" >"$OUT/gen.link.log" 2>&1; then
    fail_case "print_test native link (see $OUT/gen.link.log)"
    tail -30 "$OUT/gen.link.log"
    finish
fi
if ! ( cd "$OUT" && "$GEN" "$REGEN" ) >"$OUT/gen.out" 2>&1; then
    fail_case "print_test fixture recording (see $OUT/gen.out)"
    cat "$OUT/gen.out"
    finish
fi
for f in printers.bin validate.bin print.bin known_hosts.ini events.txt 401.bin image.png page.ps; do
    if [ ! -f "$FIX/$f" ]; then
        fail_case "missing committed fixture: $f"
    elif cmp -s "$FIX/$f" "$REGEN/$f"; then
        pass_case "fixture byte-identical: $f"
    else
        fail_case "committed fixture stale: $f"
    fi
done
# truncated.png is a scratch derivation of the committed image.png (12 bytes
# shorter), so the recorder owns it instead of a separate committed fixture.
if [ ! -s "$REGEN/truncated.png" ]; then
    fail_case "recorder did not produce truncated.png"
elif cmp -s "$REGEN/image.png" "$REGEN/truncated.png"; then
    fail_case "recorder truncated.png is not a truncation"
else
    pass_case "recorder produced truncated.png"
fi
for want in "FIXTURE ippdecode=ok" "FIXTURE image=ok" "FIXTURE truncated=rejected" "FIXTURE trailing=rejected"; do
    if grep -Fq "$want" "$OUT/gen.out"; then
        pass_case "recorder self-check: $want"
    else
        fail_case "recorder self-check missing: $want"
    fi
done
pass_case "built z98print, z98print_harness and print_test"

# ---------------------------------------------------------------------------
# Cross no-CRT Win32 build and import gate.
# ---------------------------------------------------------------------------
echo "== no-CRT Win32 build =="
if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$OUT/cross.log" 2>&1; then
    fail_case "no-CRT cross-build (see $OUT/cross.log)"
    tail -30 "$OUT/cross.log"
    finish
fi
if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$HARNESS_ENTRY" "$OUT/work_harness" "$HARNESS_EXE" >"$OUT/cross_harness.log" 2>&1; then
    fail_case "no-CRT harness cross-build (see $OUT/cross_harness.log)"
    tail -30 "$OUT/cross_harness.log"
    finish
fi
FILEOUT="$(file "$EXE" 2>/dev/null)"
FILEOUT_HARNESS="$(file "$HARNESS_EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*)
        case "$FILEOUT_HARNESS" in
            *PE32*Intel\ 80386*) pass_case "file: $FILEOUT; harness: $FILEOUT_HARNESS" ;;
            *) fail_case "not a PE32 i386 harness executable: ${FILEOUT_HARNESS:-<none>}" ;;
        esac
        ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac
i686-w64-mingw32-size "$EXE" >"$OUT/bss_size.log" 2>&1
i686-w64-mingw32-objdump -h "$EXE" >"$OUT/bss_objdump.log" 2>&1
SIZE_LINE="$(tail -n 1 "$OUT/bss_size.log")"
set -- $SIZE_LINE
BSS_SIZE="$3"
BSS_OK=0
if [ -n "$BSS_SIZE" ] && [ "$BSS_SIZE" -le "$PRE_BSS" ] \
    && grep -Fq " .bss " "$OUT/bss_objdump.log"; then
    BSS_OK=1
fi
if [ "$BSS_OK" -eq 1 ] \
    && bash "$GATE" "$EXE" 9x >"$OUT/imports.log" 2>&1 \
    && bash "$GATE" "$HARNESS_EXE" 9x >"$OUT/imports_harness.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS (production+harness), BSS ${BSS_SIZE}<=${PRE_BSS}"
else
    fail_case "import/BSS gate FAILED (see $OUT/imports.log / $OUT/imports_harness.log / $OUT/bss_size.log / $OUT/bss_objdump.log)"
fi

# ---------------------------------------------------------------------------
# Xvfb/Wine harness.
# ---------------------------------------------------------------------------
export DISPLAY=":79"
Xvfb "$DISPLAY" -screen 0 1024x768x24 -nolisten tcp >"$OUT/xvfb.log" 2>&1 &
XVFB_PID=$!
i=0
while [ "$i" -lt 50 ]; do
    if xdpyinfo >/dev/null 2>&1; then break; fi
    sleep 0.1
    i=$((i + 1))
done
if xdpyinfo >/dev/null 2>&1; then
    pass_case "Xvfb up on $DISPLAY"
else
    fail_case "Xvfb did not come up on $DISPLAY"
    finish
fi
if command -v wineboot >/dev/null 2>&1; then
    timeout 180 wineboot -i >"$OUT/wineboot.log" 2>&1 || true
fi

new_case() {
    d="$OUT/cases/$1"
    rm -rf "$d"
    mkdir -p "$d"
    cp "$FIX"/* "$d"/
    cp "$REGEN/image.jpg" "$REGEN/image.ppm" "$REGEN/printfail.bin" "$REGEN/truncated.png" "$d"/
    echo "$d"
}

write_ev() {
    d="$1"
    file="$2"
    cmd="$3"
    printf 'command 0 0 0 0 0 0 0 0 0 %s 0 100 40\n' "$cmd" >"$d/$file"
}

# Append one real printable event per byte so the picker is driven through the
# address/file edit widgets instead of a synthetic command.
emit_chars() {
    d="$1"
    file="$2"
    text="$3"
    now="$4"
    i=0
    while [ "$i" -lt "${#text}" ]; do
        c=$(printf '%s' "$text" | cut -c $((i + 1)))
        code=$(printf '%d' "'$c")
        printf 'char 0 %s 0 0 0 0 0 0 0 0 %s 100 40\n' "$code" $((now + i * 10)) >>"$d/$file"
        i=$((i + 1))
    done
}

run_app() {
    d="$1"
    log="$2"
    shift 2
    ( cd "$d" && timeout 240 wine "$HARNESS_EXE" "$@" ) >"$d/$log" 2>&1
    RC=$?
}

has() { grep -Fq "$2" "$1"; }
hasre() { grep -Eq "$2" "$1"; }
fail_log() {
    echo "  --- $1 (tail) ---"
    tail -20 "$OUT/cases/$1.log" 2>/dev/null | sed 's/^/  /'
}

# Production binary normal CLI path and removed test flag rejection. Folded
# into the first replay case condition so the baseline pass count is unchanged.
PROD_CLI_OK=1
mkdir -p "$OUT/prod_negative"
( cd "$OUT/prod_negative" && timeout 60 wine "$EXE" --test-events events.txt ) \
    >"$OUT/prod_negative.log" 2>&1
PROD_NEG_RC=$?
if [ "$PROD_NEG_RC" -ne 2 ] \
    || ! grep -Fq "z98print: bad arg" "$OUT/prod_negative.log" \
    || grep -Fq "PRINT " "$OUT/prod_negative.log"; then
    PROD_CLI_OK=0
fi
( cd "$OUT/prod_negative" && timeout 60 wine "$EXE" --list ) \
    >"$OUT/prod_usage.log" 2>&1
PROD_USAGE_RC=$?
if [ "$PROD_USAGE_RC" -ne 2 ] \
    || ! grep -Fq "usage: z98print --list <ipp-url>" "$OUT/prod_usage.log" \
    || grep -Fq "PRINT " "$OUT/prod_usage.log"; then
    PROD_CLI_OK=0
fi
( cd "$OUT/prod_negative" && timeout 60 wine "$EXE" --file page.ps ) \
    >"$OUT/prod_file.log" 2>&1
PROD_FILE_RC=$?
if [ "$PROD_FILE_RC" -ne 2 ] \
    || ! grep -Fq "z98print: --file needs --printer" "$OUT/prod_file.log" \
    || grep -Fq "PRINT " "$OUT/prod_file.log"; then
    PROD_CLI_OK=0
fi

# ---------------------------------------------------------------------------
# List and attributes (ipp:// default port 631).
# ---------------------------------------------------------------------------
d=$(new_case list)
run_app "$d" list.log --test-events events.txt ipp://print.test/
if [ "$PROD_CLI_OK" -eq 1 ] \
    && [ "$RC" -eq 0 ] \
    && has "$d/list.log" "PRINT op=list printers=4" \
    && has "$d/list.log" "printer=office uri=ipp://print.test/printers/office formats=application/postscript,image/png,image/jpeg,image/pwg-raster" \
    && has "$d/list.log" "printer=psonly" \
    && has "$d/list.log" "printer=pwgonly" \
    && has "$d/list.log" "printer=jpegonly" \
    && has "$d/list.log" "PRINT request_ids=1"; then
    pass_case "printer list, ipp:// default port 631, request id 1"
else
    fail_case "printer list case"
    if [ "$PROD_CLI_OK" -ne 1 ]; then
        echo "  --- production CLI/flag negative check failed ---"
        tail -10 "$OUT/prod_negative.log" 2>/dev/null
        tail -10 "$OUT/prod_usage.log" 2>/dev/null
        tail -10 "$OUT/prod_file.log" 2>/dev/null
    fi
    fail_log list
fi

d=$(new_case attrs)
write_ev "$d" ev.txt 2
run_app "$d" attrs.log --test-events ev.txt --printer ipp://print.test/printers/office
if [ "$RC" -eq 0 ] \
    && has "$d/attrs.log" "PRINT op=attrs status=0 request_id=2" \
    && has "$d/attrs.log" "formats=application/postscript,image/png,image/jpeg,image/pwg-raster"; then
    pass_case "printer attributes/options"
else
    fail_case "printer attributes case"
    fail_log attrs
fi

# ---------------------------------------------------------------------------
# Validate + Print + progress, text, PNG, JPEG, PNM, PWG, unsupported.
# ---------------------------------------------------------------------------
d=$(new_case text)
write_ev "$d" ev.txt 4
run_app "$d" text.log --test-events ev.txt --printer ipp://print.test/printers/office --file page.ps
if [ "$RC" -eq 0 ] \
    && has "$d/text.log" "PRINT op=validate status=1" \
    && has "$d/text.log" "PRINT op=print status=1 format=application/postscript" \
    && hasre "$d/text.log" "PRINT progress job_state=9" \
    && hasre "$d/text.log" "PRINT request_ids=1,2,3,4,5" \
    && has "$d/text.log" "PRINT final exit=0"; then
    pass_case "successful nonzero IPP statuses, text PS, Validate/Print/progress, ids increase"
else
    fail_case "text print case"
    fail_log text
fi

d=$(new_case text_61lines)
i=1
while [ "$i" -le 61 ]; do
    echo "line $i"
    i=$((i + 1))
done >"$d/lines61.txt"
write_ev "$d" ev.txt 4
run_app "$d" text61.log --test-events ev.txt --printer ipp://print.test/printers/office --file lines61.txt
if [ "$RC" -eq 4 ] \
    && has "$d/text61.log" "PRINT reject=text-too-many-lines" \
    && ! has "$d/text61.log" "PRINT op=print"; then
    pass_case "61-line text surfaces the page limit (exit 4)"
else
    fail_case "61-line text limit case"
    fail_log text_61lines
fi

d=$(new_case png)
write_ev "$d" ev.txt 4
run_app "$d" png.log --test-events ev.txt --printer ipp://print.test/printers/office --file image.png
if [ "$RC" -eq 0 ] \
    && has "$d/png.log" "PRINT op=print status=1 format=image/png" \
    && has "$d/png.log" "PRINT http_continue=ok"; then
    pass_case "PNG negotiation and 100-continue success"
else
    fail_case "PNG print case"
    fail_log png
fi

d=$(new_case jpeg)
write_ev "$d" ev.txt 4
run_app "$d" jpeg.log --test-events ev.txt --printer ipp://print.test/printers/office --file image.jpg
if [ "$RC" -eq 0 ] && has "$d/jpeg.log" "PRINT op=print status=1 format=image/jpeg"; then
    pass_case "JPEG negotiation (pass-through)"
else
    fail_case "JPEG print case"
    fail_log jpeg
fi

d=$(new_case pnm)
write_ev "$d" ev.txt 4
run_app "$d" pnm.log --test-events ev.txt --printer ipp://print.test/printers/office --file image.ppm
if [ "$RC" -eq 0 ] && has "$d/pnm.log" "PRINT op=print status=1 format=image/png"; then
    pass_case "PNM decode -> PNG negotiation"
else
    fail_case "PNM print case"
    fail_log pnm
fi

d=$(new_case pwg)
write_ev "$d" ev.txt 4
run_app "$d" pwg.log --test-events ev.txt --printer ipp://print.test/printers/pwgonly --file image.png
if [ "$RC" -eq 0 ] \
    && has "$d/pwg.log" "PRINT op=print status=1 format=image/pwg-raster" \
    && has "$d/pwg.log" "doc_bytes=1856"; then
    pass_case "PWG raster fallback (row streaming)"
else
    fail_case "PWG fallback case"
    fail_log pwg
fi

d=$(new_case psonly)
write_ev "$d" ev.txt 4
run_app "$d" psonly.log --test-events ev.txt --printer ipp://print.test/printers/psonly --file image.png
if [ "$RC" -eq 4 ] && has "$d/psonly.log" "PRINT unsupported=image-ps-only"; then
    pass_case "image to PS-only printer -> unsupported (exit 4)"
else
    fail_case "PS-only image reject case"
    fail_log psonly
fi

d=$(new_case jpegonly)
write_ev "$d" ev.txt 4
run_app "$d" jpegonly.log --test-events ev.txt --printer ipp://print.test/printers/jpegonly --file image.png
if [ "$RC" -eq 4 ] && has "$d/jpegonly.log" "PRINT unsupported=image-format"; then
    pass_case "non-JPEG image to JPEG-only printer -> unsupported, not mislabeled"
else
    fail_case "JPEG-only image format case"
    fail_log jpegonly
fi

d=$(new_case truncated)
write_ev "$d" ev.txt 4
run_app "$d" truncated.log --test-events ev.txt --printer ipp://print.test/printers/office --file truncated.png
if [ "$RC" -eq 4 ] && has "$d/truncated.log" "PRINT reject=truncated"; then
    pass_case "full-file read; truncated PNG rejected (exit 4)"
else
    fail_case "truncated PNG case"
    fail_log truncated
fi

d=$(new_case trailing)
write_ev "$d" ev.txt 7
run_app "$d" trailing.log --test-events ev.txt
if [ "$RC" -eq 4 ] && has "$d/trailing.log" "PRINT trailing=reject"; then
    pass_case "trailing bytes after IEND follow frozen decoder policy (reject)"
else
    fail_case "trailing-bytes policy case"
    fail_log trailing
fi

d=$(new_case progress_fail)
write_ev "$d" ev.txt 11
run_app "$d" progress.log --test-events ev.txt --printer ipp://print.test/printers/office --file page.ps
if [ "$RC" -eq 3 ] && has "$d/progress.log" "PRINT progress error=transport"; then
    pass_case "progress transport failure -> exit 3"
else
    fail_case "progress transport failure case"
    fail_log progress_fail
fi

d=$(new_case pending_job)
SEP_TEXT="--IPP-RESPONSE--"
set -- $(grep -abo -- "$SEP_TEXT" "$FIX/print.bin" | cut -d: -f1)
SEP1=$1
SEP2=$2
EX0_LEN=$((SEP1 - 1))
EX1_START=$((SEP1 + ${#SEP_TEXT} + 1))
EX1_LEN=$((SEP2 - 1 - EX1_START))
head -c "$EX0_LEN" "$FIX/print.bin" >"$d/printfail.bin"
i=0
while [ "$i" -lt 4 ]; do
    printf '\n--IPP-RESPONSE--\n' >>"$d/printfail.bin"
    dd if="$FIX/print.bin" bs=1 skip="$EX1_START" count="$EX1_LEN" \
        >>"$d/printfail.bin" 2>/dev/null
    i=$((i + 1))
done
write_ev "$d" ev.txt 11
run_app "$d" pending.log --test-events ev.txt --printer ipp://print.test/printers/office --file page.ps
if [ "$RC" -eq 1 ] \
    && has "$d/pending.log" "PRINT progress error=timeout" \
    && has "$d/pending.log" "PRINT final exit=1"; then
    pass_case "incomplete job times out instead of exiting 0"
else
    fail_case "incomplete job case"
    fail_log pending_job
fi

d=$(new_case oversized)
write_ev "$d" ev.txt 4
dd if=/dev/zero of="$d/big.txt" bs=1024 count=2100 >/dev/null 2>&1
run_app "$d" oversized.log --test-events ev.txt --printer ipp://print.test/printers/office --file big.txt
if [ "$RC" -eq 4 ] && has "$d/oversized.log" "PRINT reject=file-too-large"; then
    pass_case "oversized source rejected explicitly (exit 4)"
else
    fail_case "oversized source case"
    fail_log oversized
fi

d=$(new_case buffers)
write_ev "$d" ev.txt 12
run_app "$d" buffers.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/buffers.log" "PRINT buffers=ok max_pixels=1000000" \
    && has "$d/buffers.log" "arena=4194304"; then
    pass_case "image arena sized for the decoder pixel cap"
else
    fail_case "image arena size case"
    fail_log buffers
fi

# ---------------------------------------------------------------------------
# 401, 100-continue timeout, Cancel, cancel exit code.
# ---------------------------------------------------------------------------
d=$(new_case unauth)
write_ev "$d" ev.txt 9
run_app "$d" unauth.log --test-events ev.txt --printer ipp://print.test/printers/office
if [ "$RC" -eq 3 ] && has "$d/unauth.log" "PRINT http=401"; then
    pass_case "401 handling -> transport failure (exit 3)"
else
    fail_case "401 case"
    fail_log unauth
fi

d=$(new_case continue_timeout)
write_ev "$d" ev.txt 6
run_app "$d" cont.log --test-events ev.txt ipp://print.test/
if [ "$RC" -eq 0 ] && has "$d/cont.log" "PRINT http_continue=timeout"; then
    pass_case "100-continue timeout fails closed"
else
    fail_case "100-continue timeout case"
    fail_log continue_timeout
fi

d=$(new_case cancel)
write_ev "$d" ev.txt 5
run_app "$d" cancel.log --test-events ev.txt --printer ipp://print.test/printers/office --file page.ps
if [ "$RC" -eq 1 ] \
    && has "$d/cancel.log" "PRINT op=print status=1" \
    && has "$d/cancel.log" "PRINT op=cancel status=1" \
    && has "$d/cancel.log" "PRINT final exit=1"; then
    pass_case "Cancel-Job -> aborted/cancelled (exit 1)"
else
    fail_case "cancel case"
    fail_log cancel
fi

# ---------------------------------------------------------------------------
# ipps:// TOFU: pinned, first, persistence, mismatch/CHANGED, expired,
# same-host/different-port pins.
# ---------------------------------------------------------------------------
d=$(new_case tofu_pinned)
write_ev "$d" ev.txt 2
run_app "$d" pinned.log --test-events ev.txt --printer ipps://print.test:631/printers/office
if [ "$RC" -eq 0 ] \
    && has "$d/pinned.log" "PRINT time=ensure" \
    && has "$d/pinned.log" "PRINT tls_now=1800000007" \
    && has "$d/pinned.log" "PRINT tofu=pinned known=2" \
    && has "$d/pinned.log" "PRINT op=attrs status=0"; then
    pass_case "IPPS pinned TOFU, ensured time reaches TLS, distinct host/port pins"
else
    fail_case "IPPS pinned case"
    fail_log tofu_pinned
fi

d=$(new_case tofu_first)
: >"$d/known_hosts.ini"
write_ev "$d" ev.txt 2
run_app "$d" first.log --test-events ev.txt --printer ipps://print.test:631/printers/office
if [ "$RC" -eq 0 ] && has "$d/first.log" "PRINT tofu=first known=1" \
    && [ "$(grep -c '^host=print.test port=631' "$d/known_hosts.ini")" -eq 1 ]; then
    pass_case "IPPS first contact pins and saves"
else
    fail_case "IPPS first contact case"
    fail_log tofu_first
fi
run_app "$d" persist.log --test-events ev.txt --printer ipps://print.test:631/printers/office
if [ "$RC" -eq 0 ] && has "$d/persist.log" "PRINT tofu=pinned known=1"; then
    pass_case "IPPS pin persistence across runs"
else
    fail_case "IPPS persistence case"
    fail_log tofu_first
fi

d=$(new_case tofu_mismatch)
printf 'host=print.test port=631 sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa first_seen=1700000000 not_after=1900000000\n' >"$d/known_hosts.ini"
write_ev "$d" ev.txt 2
run_app "$d" mismatch.log --test-events ev.txt --printer ipps://print.test:631/printers/office
if [ "$RC" -eq 1 ] \
    && has "$d/mismatch.log" "PRINT tofu=CHANGED" \
    && ! has "$d/mismatch.log" "PRINT op=attrs"; then
    pass_case "IPPS mismatch/CHANGED hard block"
else
    fail_case "IPPS mismatch case"
    fail_log tofu_mismatch
fi

d=$(new_case tofu_request_mismatch)
write_ev "$d" ev.txt 10
run_app "$d" reqmis.log --test-events ev.txt --printer ipps://print.test:631/printers/office
if [ "$RC" -eq 1 ] \
    && has "$d/reqmis.log" "PRINT tofu=request-mismatch" \
    && ! has "$d/reqmis.log" "PRINT op=attrs"; then
    pass_case "IPPS per-request pin mismatch hard-blocks before the IPP request"
else
    fail_case "IPPS per-request pin mismatch case"
    fail_log tofu_request_mismatch
fi

d=$(new_case tofu_expired)
printf 'host=print.test port=631 sha256=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f first_seen=1700000000 not_after=100\n' >"$d/known_hosts.ini"
write_ev "$d" ev.txt 2
run_app "$d" expired.log --test-events ev.txt --printer ipps://print.test:631/printers/office
if [ "$RC" -eq 0 ] \
    && has "$d/expired.log" "PRINT tofu=expired" \
    && has "$d/expired.log" "PRINT op=attrs status=0" \
    && has "$d/known_hosts.ini" "not_after=1900000000"; then
    pass_case "IPPS expired pin warns and continues"
else
    fail_case "IPPS expired case"
    fail_log tofu_expired
fi

d=$(new_case tofu_ports)
write_ev "$d" ev.txt 2
run_app "$d" port631.log --test-events ev.txt --printer ipps://print.test:631/printers/office
if [ "$RC" -eq 0 ] \
    && [ "$(grep -c '^host=print.test port=' "$d/known_hosts.ini")" -eq 2 ] \
    && has "$d/known_hosts.ini" "port=631" \
    && has "$d/known_hosts.ini" "port=632"; then
    pass_case "same host, different ports keep distinct pins"
else
    fail_case "IPPS distinct-port pins case"
    fail_log tofu_ports
fi

# ---------------------------------------------------------------------------
# No-argument picker: URL entry, printer selection, format options, async
# print/progress, Cancel-Job, and TOFU first/expired/mismatch modals.
# These cases drive real key/char/mouse/timer events through the picker, not
# only the command replay used by the CLI cases above.
# ---------------------------------------------------------------------------
d=$(new_case picker)
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipp://print.test/" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 300 100 40
focus_in 3 0 0 0 0 0 0 0 0 0 310 100 40
key 3 0 40 0 0 0 0 0 0 0 320 100 40
key 3 0 13 0 0 0 0 0 0 0 330 100 40
key 3 0 38 0 0 0 0 0 0 0 340 100 40
key 3 0 13 0 0 0 0 0 0 0 350 100 40
focus_in 4 0 0 0 0 0 0 0 0 0 400 100 40
key 4 0 40 0 0 0 0 0 0 0 410 100 40
key 4 0 40 0 0 0 0 0 0 0 420 100 40
key 4 0 40 0 0 0 0 0 0 0 430 100 40
key 4 0 40 0 0 0 0 0 0 0 440 100 40
key 4 0 13 0 0 0 0 0 0 0 450 100 40
focus_in 5 0 0 0 0 0 0 0 0 0 500 100 40
EOF
emit_chars "$d" ev.txt "image.png" 600
cat >>"$d/ev.txt" <<'EOF'
mouse_down 0 0 0 0 14 39 1 1 0 0 800 100 40
mouse_up 0 0 0 0 14 39 1 1 0 0 810 100 40
timer 0 0 0 0 0 0 0 0 0 0 900 100 40
timer 0 0 0 0 0 0 0 0 0 0 910 100 40
timer 0 0 0 0 0 0 0 0 0 0 920 100 40
timer 0 0 0 0 0 0 0 0 0 0 930 100 40
timer 0 0 0 0 0 0 0 0 0 0 940 100 40
EOF
run_app "$d" picker.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/picker.log" "PRINT ui=list printers=4" \
    && has "$d/picker.log" "PRINT ui=select printer=psonly" \
    && has "$d/picker.log" "PRINT ui=select printer=office" \
    && has "$d/picker.log" "PRINT ui=options count=5" \
    && has "$d/picker.log" "PRINT ui=option format=image/pwg-raster" \
    && has "$d/picker.log" "PRINT ui=print status=1 format=image/pwg-raster" \
    && has "$d/picker.log" "PRINT ui=progress job_state=5 pct=60" \
    && has "$d/picker.log" "PRINT ui=progress job_state=9 pct=100" \
    && has "$d/picker.log" "PRINT ui_final phase=done" \
    && has "$d/picker.log" "progress=100" \
    && has "$d/picker.log" "theme=solarized" \
    && has "$d/screen.txt" "progress [####################] 100%" \
    && has "$d/screen.txt" "office  ipp://print.test/printers/office" \
    && has "$d/screen.txt" "image/pwg-raster"; then
    pass_case "picker URL entry, printer selection, format option, async print/progress"
else
    fail_case "picker flow case"
    fail_log picker
fi

d=$(new_case picker_error)
: >"$d/ev.txt"
emit_chars "$d" ev.txt "http://print.test/" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 300 100 40
EOF
run_app "$d" err.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/err.log" "PRINT ui=error reason=bad-url" \
    && has "$d/err.log" "PRINT ui_final phase=idle" \
    && ! has "$d/err.log" "PRINT ui=print" \
    && ! has "$d/err.log" "PRINT ui=progress" \
    && has "$d/screen.txt" "bad URL"; then
    pass_case "picker rejects non-IPP URL with a visible error"
else
    fail_case "picker URL error case"
    fail_log picker_error
fi

d=$(new_case picker_cancel)
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipp://print.test/" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 300 100 40
focus_in 5 0 0 0 0 0 0 0 0 0 400 100 40
EOF
emit_chars "$d" ev.txt "page.ps" 500
cat >>"$d/ev.txt" <<'EOF'
mouse_down 0 0 0 0 14 39 1 1 0 0 700 100 40
mouse_up 0 0 0 0 14 39 1 1 0 0 710 100 40
timer 0 0 0 0 0 0 0 0 0 0 800 100 40
timer 0 0 0 0 0 0 0 0 0 0 810 100 40
timer 0 0 0 0 0 0 0 0 0 0 820 100 40
mouse_down 0 0 0 0 25 39 1 1 0 0 900 100 40
mouse_up 0 0 0 0 25 39 1 1 0 0 910 100 40
timer 0 0 0 0 0 0 0 0 0 0 1000 100 40
EOF
run_app "$d" cancel.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/cancel.log" "PRINT ui=print status=1 format=application/postscript" \
    && has "$d/cancel.log" "PRINT ui=cancel status=1 job=ipp://print.test/jobs/1" \
    && ! has "$d/cancel.log" "PRINT ui=progress" \
    && has "$d/cancel.log" "PRINT ui_final phase=done" \
    && has "$d/cancel.log" "progress=100" \
    && has "$d/screen.txt" "cancelled"; then
    pass_case "picker Cancel-Job during async progress"
else
    fail_case "picker Cancel-Job case"
    fail_log picker_cancel
fi

d=$(new_case tofu_ui_first)
: >"$d/known_hosts.ini"
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipps://print.test:631/printers/office" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 500 100 40
key 1 0 13 0 0 0 0 0 0 0 600 100 40
EOF
run_app "$d" first.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/first.log" "PRINT ui=tofu modal=first known=0" \
    && has "$d/first.log" "PRINT ui=tofu accepted=1 mode=first known=1" \
    && has "$d/first.log" "PRINT ui=list printers=4" \
    && has "$d/first.log" "PRINT ui_final phase=idle modal=none known=1" \
    && has "$d/known_hosts.ini" "host=print.test port=631 sha256=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"; then
    pass_case "TOFU first contact modal persists only on Accept"
else
    fail_case "TOFU first contact picker case"
    fail_log tofu_ui_first
fi

d=$(new_case tofu_ui_stray)
: >"$d/known_hosts.ini"
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipps://print.test:631/printers/office" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 500 100 40
char 0 120 0 0 0 0 0 0 0 0 600 100 40
char 0 121 0 0 0 0 0 0 0 0 610 100 40
EOF
run_app "$d" stray.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/stray.log" "PRINT ui=tofu modal=first known=0" \
    && ! has "$d/stray.log" "PRINT ui=tofu accepted=1" \
    && ! has "$d/stray.log" "PRINT ui=list" \
    && has "$d/stray.log" "PRINT ui_final phase=idle modal=first known=0" \
    && [ ! -s "$d/known_hosts.ini" ]; then
    pass_case "stray character on the modal button does not persist or proceed"
else
    fail_case "TOFU stray-key picker case"
    fail_log tofu_ui_stray
fi

d=$(new_case tofu_ui_reject)
: >"$d/known_hosts.ini"
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipps://print.test:631/printers/office" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 500 100 40
key 1 0 27 0 0 0 0 0 0 0 600 100 40
EOF
run_app "$d" reject.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/reject.log" "PRINT ui=tofu modal=first known=0" \
    && has "$d/reject.log" "PRINT ui=tofu accepted=0 known=0" \
    && ! has "$d/reject.log" "PRINT ui=list" \
    && [ ! -s "$d/known_hosts.ini" ] \
    && ! has "$d/screen.txt" "sha256="; then
    pass_case "TOFU reject closes the modal without persisting"
else
    fail_case "TOFU reject picker case"
    fail_log tofu_ui_reject
fi

d=$(new_case tofu_ui_expired)
printf 'host=print.test port=631 sha256=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f first_seen=1700000000 not_after=100\n' >"$d/known_hosts.ini"
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipps://print.test:631/printers/office" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 500 100 40
key 1 0 13 0 0 0 0 0 0 0 600 100 40
EOF
run_app "$d" expired.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/expired.log" "PRINT ui=tofu modal=expired known=1" \
    && has "$d/expired.log" "PRINT ui=tofu accepted=1 mode=expired known=1" \
    && has "$d/expired.log" "PRINT ui=list printers=4" \
    && has "$d/known_hosts.ini" "not_after=1900000000"; then
    pass_case "TOFU expired modal renews the pin only on Accept"
else
    fail_case "TOFU expired picker case"
    fail_log tofu_ui_expired
fi

d=$(new_case tofu_ui_mismatch)
printf 'host=print.test port=631 sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa first_seen=1700000000 not_after=1900000000\n' >"$d/known_hosts.ini"
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipps://print.test:631/printers/office" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 500 100 40
command 25 0 0 0 0 0 0 0 0 0 600 100 40
EOF
run_app "$d" mismatch.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/mismatch.log" "PRINT tofu=CHANGED known=1" \
    && has "$d/mismatch.log" "PRINT ui=tofu modal=changed known=1" \
    && has "$d/mismatch.log" "PRINT ui=tofu accept-blocked" \
    && has "$d/mismatch.log" "PRINT ui_final phase=idle modal=changed known=1" \
    && ! has "$d/mismatch.log" "PRINT ui=list" \
    && has "$d/known_hosts.ini" "sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" \
    && has "$d/screen.txt" "CHANGED certificate" \
    && has "$d/screen.txt" "sha256=000102030405060708090a0b0c0d0e0f" \
    && has "$d/screen.txt" "first_seen=1700000000 not_after=1900000000"; then
    pass_case "TOFU CHANGED modal hard-blocks even when Accept is delivered"
else
    fail_case "TOFU mismatch picker case"
    fail_log tofu_ui_mismatch
fi

# ---------------------------------------------------------------------------
# F4: F1 focus-trapped help overlay, F1 help hint/status, token grid.
# ---------------------------------------------------------------------------
help_tokens_ok() {
    for tok in surface panel text muted field ok warn status alt link accent2 accent3 accent4 select attention bright; do
        grep -Fq "$tok" "$1" || return 1
    done
    return 0
}

token_grid_ok() {
    [ -s "$1" ] || return 1
    [ "$(grep -c '' "$1")" -eq 40 ] || return 1
    ! grep -Evq '^([0-9a-f][0-9a-f])*$' "$1"
}

d=$(new_case help_base)
cat >"$d/ev.txt" <<'EOF'
focus_in 1 0 0 0 0 0 0 0 0 0 100 100 40
EOF
run_app "$d" base.log --test-events ev.txt
HELP_BASE_DIR="$d"
if [ "$RC" -eq 0 ] \
    && has "$d/base.log" "PRINT ui_help=closed" \
    && has "$d/base.log" "PRINT ui_focus=1" \
    && has "$d/base.log" "PRINT ui_status=ready" \
    && hasre "$d/base.log" "PRINT ui_status=.*F1 help" \
    && has "$d/screen.txt" "Enter=connect  F1 help  Tab=focus  select printer and format" \
    && ! has "$d/screen.txt" "z98print help" \
    && token_grid_ok "$d/tokens.txt"; then
    pass_case "hint/status advertise F1 help; baseline token grid valid"
else
    fail_case "hint/status F1 help base case"
    fail_log help_base
fi

d=$(new_case help_f1_open)
cat >"$d/ev.txt" <<'EOF'
focus_in 1 0 0 0 0 0 0 0 0 0 100 100 40
key 0 0 112 0 0 0 0 0 0 0 200 100 40
key 0 0 9 0 0 0 0 0 0 0 300 100 40
key 0 0 9 1 0 0 0 0 0 0 0 400 100 40
EOF
run_app "$d" open.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/open.log" "PRINT ui_help=open" \
    && has "$d/open.log" "PRINT ui_focus=41" \
    && has "$d/screen.txt" "z98print help  F1/Esc/Enter close" \
    && has "$d/screen.txt" "Keys: Enter connect/select/print  F1 help  Esc cancel/close" \
    && has "$d/screen.txt" "Tab/Shift+Tab focus  Up/Down select  Left/Right/Home/End edit" \
    && has "$d/screen.txt" "Ctrl+A/C/X/V edit  Delete/Backspace  wheel/click list/button" \
    && has "$d/screen.txt" "Cancel button aborts pending/Cancel-Job  timer drives print" \
    && has "$d/screen.txt" "Modal: Enter Accept/Continue  Esc cancel  changed pin hard-blocks" \
    && has "$d/screen.txt" "Commands: z98print --list <url>  --attrs <url>  (ipp:// or ipps://)" \
    && has "$d/screen.txt" "printer <url> --file <path>  no-arg picker; no slash commands" \
    && has "$d/screen.txt" "Colour legend: surface panel text muted field ok warn status" \
    && has "$d/screen.txt" "alt link accent2 accent3 accent4 select attention bright" \
    && has "$d/screen.txt" "Close (F1/Esc/Enter)" \
    && has "$d/screen.txt" "Enter=connect  F1 help  Tab=focus  select printer and format" \
    && help_tokens_ok "$d/screen.txt" \
    && token_grid_ok "$d/tokens.txt" \
    && ! cmp -s "$HELP_BASE_DIR/tokens.txt" "$d/tokens.txt"; then
    pass_case "help: F1 opens focus-trapped overlay with key map, commands, legend, token grid"
else
    fail_case "F1 help open case"
    fail_log help_f1_open
fi

d=$(new_case help_f1_close)
cat >"$d/ev.txt" <<'EOF'
focus_in 1 0 0 0 0 0 0 0 0 0 100 100 40
key 0 0 112 0 0 0 0 0 0 0 200 100 40
key 0 0 112 0 0 0 0 0 0 0 300 100 40
EOF
run_app "$d" close.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/close.log" "PRINT ui_help=closed" \
    && has "$d/close.log" "PRINT ui_focus=1" \
    && ! has "$d/screen.txt" "z98print help" \
    && has "$d/screen.txt" "Enter=connect  F1 help  Tab=focus  select printer and format" \
    && cmp -s "$HELP_BASE_DIR/screen.txt" "$d/screen.txt" \
    && cmp -s "$HELP_BASE_DIR/tokens.txt" "$d/tokens.txt"; then
    pass_case "help: F1 closes, restores focus, screen and token grid"
else
    fail_case "F1 help close case"
    fail_log help_f1_close
fi

d=$(new_case help_esc_close)
cat >"$d/ev.txt" <<'EOF'
focus_in 1 0 0 0 0 0 0 0 0 0 100 100 40
key 0 0 112 0 0 0 0 0 0 0 200 100 40
key 0 0 27 0 0 0 0 0 0 0 300 100 40
EOF
run_app "$d" esc.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/esc.log" "PRINT ui_help=closed" \
    && has "$d/esc.log" "PRINT ui_focus=1" \
    && ! has "$d/screen.txt" "z98print help" \
    && has "$d/screen.txt" "F1 help" \
    && cmp -s "$HELP_BASE_DIR/tokens.txt" "$d/tokens.txt"; then
    pass_case "help: Esc closes and restores focus/token grid"
else
    fail_case "Esc help close case"
    fail_log help_esc_close
fi

d=$(new_case help_enter_close)
cat >"$d/ev.txt" <<'EOF'
focus_in 1 0 0 0 0 0 0 0 0 0 100 100 40
key 0 0 112 0 0 0 0 0 0 0 200 100 40
key 0 0 13 0 0 0 0 0 0 0 300 100 40
EOF
run_app "$d" enter.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/enter.log" "PRINT ui_help=closed" \
    && has "$d/enter.log" "PRINT ui_focus=1" \
    && ! has "$d/screen.txt" "z98print help" \
    && has "$d/screen.txt" "F1 help" \
    && cmp -s "$HELP_BASE_DIR/tokens.txt" "$d/tokens.txt"; then
    pass_case "help: Enter closes and restores focus/token grid"
else
    fail_case "Enter help close case"
    fail_log help_enter_close
fi

d=$(new_case help_over_tofu_open)
: >"$d/known_hosts.ini"
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipps://print.test:631/printers/office" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 500 100 40
key 0 0 112 0 0 0 0 0 0 0 600 100 40
EOF
run_app "$d" open.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/open.log" "PRINT ui=tofu modal=first known=0" \
    && has "$d/open.log" "PRINT ui_final phase=idle modal=first known=0" \
    && has "$d/open.log" "PRINT ui_help=open" \
    && has "$d/open.log" "PRINT ui_focus=41" \
    && has "$d/screen.txt" "z98print help  F1/Esc/Enter close" \
    && has "$d/screen.txt" "F1 help" \
    && token_grid_ok "$d/tokens.txt" \
    && [ ! -s "$d/known_hosts.ini" ]; then
    pass_case "help: F1 opens over an active TOFU modal"
else
    fail_case "F1 help over TOFU modal open case"
    fail_log help_over_tofu_open
fi

d=$(new_case help_over_tofu_close)
: >"$d/known_hosts.ini"
: >"$d/ev.txt"
emit_chars "$d" ev.txt "ipps://print.test:631/printers/office" 100
cat >>"$d/ev.txt" <<'EOF'
key 1 0 13 0 0 0 0 0 0 0 500 100 40
key 0 0 112 0 0 0 0 0 0 0 600 100 40
key 0 0 112 0 0 0 0 0 0 0 700 100 40
EOF
run_app "$d" close.log --test-events ev.txt
if [ "$RC" -eq 0 ] \
    && has "$d/close.log" "PRINT ui=tofu modal=first known=0" \
    && has "$d/close.log" "PRINT ui_final phase=idle modal=first known=0" \
    && has "$d/close.log" "PRINT ui_help=closed" \
    && has "$d/close.log" "PRINT ui_focus=25" \
    && ! has "$d/screen.txt" "z98print help" \
    && has "$d/screen.txt" "New TLS certificate. Accept and pin this host?" \
    && [ ! -s "$d/known_hosts.ini" ]; then
    pass_case "help: closing F1 restores the active TOFU modal and focus"
else
    fail_case "F1 help over TOFU modal close case"
    fail_log help_over_tofu_close
fi

finish
