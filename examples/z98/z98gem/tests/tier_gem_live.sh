#!/bin/sh
# tier_gem_live.sh -- real live Gemini navigation verification for z98gem (Task A0b).
#
# Builds tests/gem_live.zig (imports production transport.zig/render.zig/ui.zig
# with the default live network/TLS/TOFU/request/response hooks) as a no-CRT
# Win9x PE32 image with the seed v183 (P5M5 post-audit stdlib batch) compiler, gates its imports, then runs
# real live fetches under Wine against mandatory targets:
#   gemini://geminiprotocol.net/
#   gemini://sdf.org/
# Each target runs in a fresh temp dir with no known_hosts.ini, drives the real
# TOFU new-cert Accept path through the production modal Enter handler, asserts
# real request send / response read / render, persists the pin, and follows one
# real discovered gemini:// link through production openLink/navigation.
#
# No replay or synthetic response substitution. Logs are preserved under OUT.
# If the live network/DNS/TLS/site is unavailable, the script fails with exact
# live evidence (BLOCKED/NEEDS_CONTEXT) rather than substituting fixtures.
#
# Env: ZIG  seed v183 (P5M5 post-audit stdlib batch)-built zig1 (default /tmp/a0_seed/zig1_5_clean)
#      OUT  scratch/output dir (default /tmp/p5m5_a0b_gem_live)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/a0_seed/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m5_a0b_gem_live}"
ENTRY="examples/z98/z98gem/tests/gem_live.zig"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
GATE="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/gem_live.exe"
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
    echo "== tier_gem_live summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_GEM_LIVE FAIL (logs preserved in $OUT)"
        exit 1
    fi
    echo "TIER_GEM_LIVE PASS"
    exit 0
}
cleanup() {
    if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; fi
    wineserver -k >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [ ! -f "$APP_DIR/tests/gem_live.zig" ]; then
    echo "FAIL: missing live harness: $APP_DIR/tests/gem_live.zig"
    echo "TIER_GEM_LIVE FAIL"
    exit 1
fi
if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/a0_seed"
    echo "TIER_GEM_LIVE FAIL"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump wine Xvfb xdpyinfo file grep timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        echo "TIER_GEM_LIVE FAIL"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/work" "$OUT/live"
cd "$ROOT" || exit 1

echo "== cross-build no-CRT PE32 live harness =="
if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$OUT/cross.log" 2>&1; then
    fail_case "no-CRT cross-build (see $OUT/cross.log)"
    tail -30 "$OUT/cross.log"
    finish
fi
FILEOUT="$(file "$EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*) pass_case "file: $FILEOUT" ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac
if bash "$GATE" "$EXE" 9x >"$OUT/imports.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS (live harness)"
else
    fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/imports.log)"
fi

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

run_live_target() {
    name="$1"
    url="$2"
    host="$3"
    d="$OUT/live/$name"
    rm -rf "$d"
    mkdir -p "$d"
    [ ! -e "$d/known_hosts.ini" ] || rm -f "$d/known_hosts.ini"
    ( cd "$d" && timeout 180 wine "$EXE" "$url" ) >"$d/live.log" 2>&1
    rc=$?
    ok=1
    if [ "$rc" -ne 0 ]; then ok=0; echo "  rc=$rc"; fi
    if grep -Fq "LIVE_FAIL" "$d/live.log"; then ok=0; fi
    if ! grep -Fq "LIVE_START url=$url" "$d/live.log"; then ok=0; fi
    if ! grep -Fq "LIVE_TOFU stage=target modal=new pin=new host=$host port=1965 sha256=" "$d/live.log"; then ok=0; fi
    if ! grep -Eq '^LIVE_REQ len=[0-9]+ url=' "$d/live.log"; then ok=0; fi
    if ! grep -Fq " url=$url crlf=1" "$d/live.log"; then ok=0; fi
    if ! grep -Eq '^LIVE_TARGET url=[^ ]+ code=2[0-9] meta=[^ ]+ bytes=[1-9][0-9]* lines=[1-9][0-9]* links=[1-9][0-9]* error=none pin=pinned truncated=0$' "$d/live.log"; then ok=0; fi
    if grep -Fq "header-truncated" "$d/live.log"; then ok=0; fi
    if ! grep -Fq "LIVE_DISCOVERED index=" "$d/live.log"; then ok=0; fi
    if ! grep -Eq '^LIVE_LINK url=[^ ]+ code=2[0-9] meta=[^ ]+ bytes=[1-9][0-9]* lines=[1-9][0-9]* links=[0-9][0-9]* error=none pin=pinned truncated=0$' "$d/live.log"; then ok=0; fi
    if [ "$(grep -c '^LIVE_REQ ' "$d/live.log")" -lt 2 ]; then ok=0; fi
    if ! grep -Fq "LIVE_PASS url=$url" "$d/live.log"; then ok=0; fi
    if [ ! -s "$d/known_hosts.ini" ]; then ok=0; fi
    if ! grep -Fq "host=$host port=1965 sha256=" "$d/known_hosts.ini" 2>/dev/null; then ok=0; fi
    if [ "$ok" -eq 1 ]; then
        pass_case "live $name real TOFU/request/read/render/pin/link ($host)"
        grep '^LIVE_TOFU \|^LIVE_REQ \|^LIVE_TARGET \|^LIVE_DISCOVERED \|^LIVE_LINK \|^LIVE_PASS ' "$d/live.log" | sed 's/^/  /'
    else
        fail_case "live $name ($url) real navigation"
        echo "  --- $d/live.log ---"
        sed 's/^/  /' "$d/live.log" 2>/dev/null
        echo "  --- $d/known_hosts.ini ---"
        sed 's/^/  /' "$d/known_hosts.ini" 2>/dev/null
    fi
}

echo "== real live Gemini navigation =="
run_live_target gemini "gemini://geminiprotocol.net/" "geminiprotocol.net"
run_live_target sdf "gemini://sdf.org/" "sdf.org"

finish
