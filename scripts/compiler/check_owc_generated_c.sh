#!/usr/bin/env bash
set -uo pipefail
# scripts/compiler/check_owc_generated_c.sh [path/to/zig1] [--out DIR] [--limit N]
#
# Post-M4D OWC generated-C aggregate gate (repair plan Task 4; consumes 1F/2F/3).
#
# Emits the 17 P5 app entries below with `-osw -ffast --dump-c89` (kit mode)
# and `-osw -fsafe --dump-c89`, then:
#   1. runs scripts/compiler/check_c_string_literal_len.sh --limit N over every
#      emitted .c/.h (default N=65535, the OpenWatcom single-literal
#      truncation boundary; pass --limit to tighten, e.g. the emitter's 4096);
#   2. asserts that every emitted std_win32_shell_*.h places
#      `#include <shellapi.h>` before any hand Shell_NotifyIconA declaration,
#      and runs scripts/compiler/check_shellapi_order.sh for the Windows-only
#      fixture.
#
# This is pure text over `-osw` dumps: it needs no OpenWatcom, MinGW, or Wine
# and assumes nothing about OWC being installed. Strict C89 compilation of these
# dumps remains solely in scripts/compiler/gate_strict_c89.sh. Actual OWC
# compile/run is operator evidence (see the task report).
#
# `--out DIR` keeps the emitted C under DIR (created fresh); without it a temp
# dir is used and removed. Emitted C is laid out under `DIR/<mode>/<app>`.
# `--lib-dir` is derived from the compiler binary.
#
# usage: scripts/compiler/check_owc_generated_c.sh [zig1] [--out DIR] [--limit N]

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

ZIG1=""
OUT=""
LIMIT=65535
while [ "$#" -gt 0 ]; do
    case "$1" in
        --out)
            [ "$#" -ge 2 ] || { echo "error: --out requires a directory" >&2; exit 2; }
            OUT="$2"; shift 2 ;;
        --limit)
            [ "$#" -ge 2 ] || { echo "error: --limit requires a number" >&2; exit 2; }
            LIMIT="$2"; shift 2 ;;
        -*)
            echo "error: unknown option '$1'" >&2; exit 2 ;;
        *)
            if [ -z "$ZIG1" ]; then ZIG1="$1"; else
                echo "error: unexpected argument '$1'" >&2; exit 2
            fi
            shift ;;
    esac
done
case "$LIMIT" in
    ''|*[!0-9]*) echo "error: --limit must be a non-negative integer" >&2; exit 2 ;;
esac
if [ -z "$ZIG1" ]; then
    if [ -x "$ROOT/zig1" ]; then
        ZIG1="$ROOT/zig1"
    else
        echo "usage: scripts/compiler/check_owc_generated_c.sh [zig1] [--out DIR] [--limit N]" >&2
        exit 2
    fi
fi
[ -x "$ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable" >&2; exit 2; }
ZIG1="$(cd "$(dirname "$ZIG1")" && pwd)/$(basename "$ZIG1")"
LIBDIR="$(cd "$(dirname "$ZIG1")" && pwd)/lib"
[ -d "$LIBDIR" ] || { echo "error: compiler lib dir '$LIBDIR' not found" >&2; exit 2; }

CLEAN=0
if [ -z "$OUT" ]; then
    OUT="$(mktemp -d "${TMPDIR:-/tmp}/check_owc_generated_c.XXXXXX")"
    CLEAN=1
else
    rm -rf "$OUT"
    mkdir -p "$OUT"
fi
cleanup() { [ "$CLEAN" -eq 1 ] && rm -rf "$OUT"; }
trap cleanup EXIT

fail=0
ok()  { echo "[owc-gen] OK   $*"; }
bad() { echo "[owc-gen] FAIL $*" >&2; fail=1; }

# The 17 P5 apps; `tls_demo` lives under examples/z98/demo, the rest are direct.
APPS="
z98time=examples/z98/z98time/main.zig
qrtool=examples/z98/qrtool/main.zig
z98res=examples/z98/z98res/main.zig
z98drop=examples/z98/z98drop/main.zig
z98shot=examples/z98/z98shot/main.zig
z98view=examples/z98/z98view/main.zig
z98wall=examples/z98/z98wall/main.zig
z98zip=examples/z98/z98zip/main.zig
z98tls=examples/z98/z98tls/main.zig
tls_demo=examples/z98/demo/tls_demo/main.zig
z98arch=examples/z98/z98arch/main.zig
z98sky=examples/z98/z98sky/main.zig
z98up=examples/z98/z98up/main.zig
z98clip=examples/z98/z98clip/main.zig
z98gem=examples/z98/z98gem/main.zig
z98irc=examples/z98/z98irc/main.zig
z98print=examples/z98/z98print/main.zig
"

# ---- 1. emit all 17 apps in both modes -------------------------------------
count=0
for mode in fast safe; do
    for pair in $APPS; do
        name="${pair%%=*}"
        entry="${pair#*=}"
        dir="$OUT/$mode/$name"
        mkdir -p "$dir"
        ( cd "$ROOT" && timeout 600 "$ZIG1" -osw "-f$mode" --lib-dir "$LIBDIR" --dump-c89 \
            --output-dir "$dir" "$entry" ) >"$dir/dump.log" 2>&1
        rc=$?
        errs="$(grep -c 'error\[' "$dir/dump.log" 2>/dev/null || true)"
        nc="$(find "$dir" -maxdepth 1 -name '*.c' | wc -l)"
        count=$((count + 1))
        if [ "$rc" -ne 0 ] || [ "${errs:-0}" -ne 0 ] || [ "$nc" -eq 0 ]; then
            bad "$name [$mode]: dump rc=$rc error_brk=${errs:-0} c=$nc ($entry)"
            sed -n '1,20p' "$dir/dump.log" >&2
        else
            ok "$name [$mode]: dump ($nc .c)"
        fi
    done
done

# ---- 2. literal-length gate over every emitted C/H -------------------------
if bash "$ROOT/scripts/compiler/check_c_string_literal_len.sh" --limit "$LIMIT" "$OUT"; then
    ok "literal lengths (limit $LIMIT)"
else
    bad "literal lengths (limit $LIMIT)"
fi

# ---- 3. shell header order over the app consumers --------------------------
shell_headers=0
for hdr in "$OUT"/*/*/std_win32_shell_*.h; do
    [ -f "$hdr" ] || continue
    shell_headers=$((shell_headers + 1))
    hbase="$(basename "$hdr")"
    shellapi_line="$(grep -n '^[[:space:]]*#include[[:space:]]*<shellapi\.h>' "$hdr" \
        | head -n1 | cut -d: -f1)"
    proto_line="$(grep -n 'Shell_NotifyIconA' "$hdr" \
        | grep -E 'Z98_STDCALL[[:space:]]+Shell_NotifyIconA|Shell_NotifyIconA[[:space:]]*\(' \
        | head -n1 | cut -d: -f1)"
    if [ -z "$shellapi_line" ]; then
        bad "$hbase has no '#include <shellapi.h>'"
    elif [ -n "$proto_line" ] && [ "$proto_line" -lt "$shellapi_line" ]; then
        bad "$hbase:$proto_line hand Shell_NotifyIconA precedes <shellapi.h> at line $shellapi_line"
    else
        ok "$hbase: <shellapi.h> line $shellapi_line${proto_line:+, prototype line $proto_line}"
    fi
done
if [ "$shell_headers" -eq 0 ]; then
    bad "no emitted std_win32_shell_*.h among the app dumps"
fi

# ---- 4. dedicated Windows shell fixture (order gate) -----------------------
if bash "$ROOT/scripts/compiler/check_shellapi_order.sh" "$ZIG1"; then
    ok "shellapi order fixture"
else
    bad "shellapi order fixture"
fi

if [ "$fail" -ne 0 ]; then
    echo "OWC GENERATED-C GATE FAILED" >&2
    exit 1
fi
echo "OWC GENERATED-C GATE OK ($count app-mode dumps, $shell_headers shell headers, literal limit $LIMIT)"
if [ "$CLEAN" -eq 0 ]; then
    echo "[owc-gen] emitted C retained under $OUT"
fi
exit 0
