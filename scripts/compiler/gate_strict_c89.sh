#!/bin/sh
# scripts/compiler/gate_strict_c89.sh <path/to/zig1> <entry.zig>
# scripts/compiler/gate_strict_c89.sh --cross <path/to/zig1> <entry.zig> [--mode fast|safe]
# scripts/compiler/gate_strict_c89.sh --sweep <path/to/zig1>
#
# Strict-C89 declaration-order gate.
#
# Legacy single-entry path (host gcc, default safe mode, unchanged):
#   gcc -std=c89 -pedantic -Werror=declaration-after-statement -fsyntax-only *.c
#
# Cross-compiler path (Pre0-pinned Win32/no-CRT invocation):
#   i686-w64-mingw32-gcc -std=c89 -m32 -DZIG_NO_CRT -pedantic \
#     -Werror=declaration-after-statement -fsyntax-only -I <dumpdir> <dumpdir>/*.c
#
# `--sweep` strict-checks all 17 P5 apps plus the durable G1 declaration-order,
# F1b aggregate-zero-init, and F1c tagged-union payload-zeroing C89 fixtures in
# both `-osw -ffast` and `-osw -fsafe` modes using the cross invocation.
# Only `-Wdeclaration-after-statement` is promoted to an error; `-pedantic-errors`
# is not used (`long long` in zig_compat.h stays informational).
#
# usage: scripts/compiler/gate_strict_c89.sh /tmp/zigfix/zig1_5_clean \
#          repro/mi_matrix/main_errunion_init_xmod/main.zig

set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CROSS_CC="${CROSS_CC:-i686-w64-mingw32-gcc}"
CROSS_MODE=0
SWEEP=0
MODE="safe"
MODE_SET=0
ZIG1=""
ENTRY=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --cross) CROSS_MODE=1; shift ;;
        --sweep) SWEEP=1; shift ;;
        --mode)
            [ "$#" -ge 2 ] || { echo "error: --mode requires fast or safe" >&2; exit 2; }
            MODE="$2"; MODE_SET=1; shift 2 ;;
        --)
            shift
            while [ "$#" -gt 0 ]; do
                if [ -z "$ZIG1" ]; then ZIG1="$1"
                elif [ -z "$ENTRY" ]; then ENTRY="$1"
                else echo "error: unexpected argument '$1'" >&2; exit 2
                fi
                shift
            done ;;
        -*)
            echo "error: unknown option '$1'" >&2; exit 2 ;;
        *)
            if [ -z "$ZIG1" ]; then ZIG1="$1"
            elif [ -z "$ENTRY" ]; then ENTRY="$1"
            else echo "error: unexpected argument '$1'" >&2; exit 2
            fi
            shift ;;
    esac
done

case "$MODE" in
    fast|safe) ;;
    *) echo "error: --mode must be fast or safe" >&2; exit 2 ;;
esac
[ -n "$ZIG1" ] || { echo "usage: scripts/compiler/gate_strict_c89.sh [--cross] [--mode fast|safe] <zig1> <entry.zig> | --sweep <zig1>" >&2; exit 2; }
[ -x "$ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable" >&2; exit 2; }
ZIG1="$(cd "$(dirname "$ZIG1")" && pwd)/$(basename "$ZIG1")"

if [ "$SWEEP" -eq 1 ] && [ -n "$ENTRY" ]; then
    echo "error: --sweep takes no entry argument" >&2
    exit 2
fi
if [ "$SWEEP" -eq 0 ] && [ -z "$ENTRY" ]; then
    echo "usage: scripts/compiler/gate_strict_c89.sh [--cross] [--mode fast|safe] <zig1> <entry.zig> | --sweep <zig1>" >&2
    exit 2
fi
if [ "$MODE_SET" -eq 1 ] && [ "$CROSS_MODE" -eq 0 ]; then
    echo "error: --mode is only valid with --cross" >&2
    exit 2
fi
if [ "$CROSS_MODE" -eq 1 ] || [ "$SWEEP" -eq 1 ]; then
    command -v "$CROSS_CC" >/dev/null 2>&1 || {
        echo "error: cross compiler '$CROSS_CC' not found" >&2
        exit 2
    }
fi

run_cross_one() {
    entry_rel="$1"
    mode="$2"
    case "$entry_rel" in
        /*) entry_abs="$entry_rel" ;;
        *) entry_abs="$ROOT/$entry_rel" ;;
    esac
    if [ ! -f "$entry_abs" ]; then
        echo "[strict-c89] FAIL: entry '$entry_rel' not found" >&2
        return 1
    fi
    d="$(mktemp -d "${TMPDIR:-/tmp}/gate_strict_c89_cross.XXXXXX")"
    ( cd "$ROOT" && timeout 600 "$ZIG1" -I "$ROOT/sf/src" -osw "-f$mode" \
        --dump-c89 --output-dir "$d" "$entry_rel" ) >"$d/emit.log" 2>&1
    rc=$?
    rm -f "$d"/.zig1_*.tmp
    if [ "$rc" -ne 0 ]; then
        echo "[strict-c89] FAIL: emission rc=$rc for $entry_rel [$mode]" >&2
        sed -n '1,40p' "$d/emit.log" >&2
        rm -rf "$d"
        return 1
    fi
    if grep -q 'error\[' "$d/emit.log"; then
        echo "[strict-c89] FAIL: emission error[ for $entry_rel [$mode]" >&2
        sed -n '1,40p' "$d/emit.log" >&2
        rm -rf "$d"
        return 1
    fi
    n=0
    for f in "$d"/*.c; do
        [ -e "$f" ] || continue
        n=$((n + 1))
    done
    if [ "$n" -eq 0 ]; then
        echo "[strict-c89] FAIL: no .c emitted for $entry_rel [$mode]" >&2
        rm -rf "$d"
        return 1
    fi
    "$CROSS_CC" -std=c89 -m32 -DZIG_NO_CRT -pedantic \
        -Werror=declaration-after-statement -fsyntax-only \
        -I "$d" "$d"/*.c >"$d/strict.log" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ]; then
        if grep -q 'declaration-after-statement' "$d/strict.log"; then
            echo "[strict-c89] FAIL: mixed declaration(s) in $entry_rel [$mode]" >&2
        else
            echo "[strict-c89] FAIL: $CROSS_CC rc=$rc for $entry_rel [$mode]" >&2
        fi
        sed -n '1,80p' "$d/strict.log" >&2
        rm -rf "$d"
        return 1
    fi
    echo "[strict-c89] OK: $entry_rel [$mode] ($n TUs)"
    rm -rf "$d"
    return 0
}

if [ "$SWEEP" -eq 1 ]; then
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
    FIXTURES="
repro/mi_matrix/c89_decl_order_sntp_querybest_xmod/main.zig
repro/mi_matrix/c89_decl_order_slice_before_array_xmod/main.zig
repro/mi_matrix/c89_decl_order_optional_before_array_xmod/main.zig
repro/mi_matrix/c89_decl_order_two_array_fields_xmod/main.zig
repro/mi_matrix/c89_decl_order_zero_len_array_xmod/main.zig
repro/mi_matrix/c89_decl_order_return_array_xmod/main.zig
repro/mi_matrix/c89_zeroinit_array_elem_union_xmod/main.zig
repro/mi_matrix/c89_zeroinit_array_elem_packed_union_xmod/main.zig
repro/mi_matrix/c89_zeroinit_array_elem_tuple_xmod/main.zig
repro/mi_matrix/c89_zeroinit_array_elem_error_union_xmod/main.zig
repro/mi_matrix/c89_zeroinit_nested_struct_field_xmod/main.zig
repro/mi_matrix/c89_zeroinit_nested_struct_with_array_field_xmod/main.zig
repro/mi_matrix/c89_zeroinit_return_undefined_nested_struct_xmod/main.zig
repro/mi_matrix/c89_zeroinit_struct_field_union_xmod/main.zig
repro/mi_matrix/c89_zeroinit_struct_field_packed_union_xmod/main.zig
repro/mi_matrix/c89_zeroinit_struct_field_tuple_xmod/main.zig
repro/mi_matrix/c89_zeroinit_struct_field_error_union_xmod/main.zig
repro/mi_matrix/c89_zeroinit_struct_field_tagged_union_xmod/main.zig
repro/mi_matrix/c89_zeroinit_struct_field_packed_struct_xmod/main.zig
repro/mi_matrix/c89_zeroinit_nested_array_field_first_xmod/main.zig
repro/mi_matrix/c89_zeroinit_array_slice_field_xmod/main.zig
repro/mi_matrix/c89_zeroinit_array_optional_field_xmod/main.zig
repro/mi_matrix/c89_zeroinit_array_struct_field_xmod/main.zig
repro/mi_matrix/c89_zeroinit_zero_length_array_field_agg_xmod/main.zig
repro/mi_matrix/c89_zeroinit_zero_length_array_field_slice_xmod/main.zig
repro/mi_matrix/c89_zeroinit_nested_array_field_after_scalar_xmod/main.zig
repro/mi_matrix/c89_zeroinit_semantic_tagged_union_elem_payload_xmod/main.zig
"
    fail=0
    count=0
    for mode in fast safe; do
        for pair in $APPS; do
            entry="${pair#*=}"
            count=$((count + 1))
            run_cross_one "$entry" "$mode" || fail=1
        done
        for entry in $FIXTURES; do
            count=$((count + 1))
            run_cross_one "$entry" "$mode" || fail=1
        done
    done
    if [ "$fail" -ne 0 ]; then
        echo "[strict-c89] FAIL: sweep had failures ($count entries checked)" >&2
        exit 1
    fi
    echo "[strict-c89] OK: sweep ($count entries: 17 apps + 27 fixtures (6 G1 + 20 F1b + 1 F1c), fast+safe)"
    exit 0
fi

if [ "$CROSS_MODE" -eq 1 ]; then
    run_cross_one "$ENTRY" "$MODE"
    exit $?
fi

case "$ENTRY" in
    /*) ;;
    *) ENTRY="$ROOT/$ENTRY" ;;
esac
[ -f "$ENTRY" ] || { echo "error: entry '$ENTRY' not found" >&2; exit 2; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/gate_strict_c89.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

( cd "$ROOT" && timeout 600 "$ZIG1" -I "$ROOT/sf/src" -osw -o "$WORK" "$ENTRY" ) \
    >"$WORK/emit.log" 2>&1
rc=$?
rm -f "$WORK"/.zig1_*.tmp
if [ "$rc" -ne 0 ]; then
    echo "[strict-c89] FAIL: emission rc=$rc for $ENTRY" >&2
    sed -n '1,40p' "$WORK/emit.log" >&2
    exit 1
fi

n=0
for f in "$WORK"/*.c; do
    [ -e "$f" ] || continue
    n=$((n + 1))
done
if [ "$n" -eq 0 ]; then
    echo "[strict-c89] FAIL: no .c emitted for $ENTRY" >&2
    exit 1
fi

# POSIX sh has no arrays: pass the glob straight through.
gcc -std=c89 -pedantic -Werror=declaration-after-statement -fsyntax-only "$WORK"/*.c \
    >"$WORK/gcc.log" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    if grep -q 'declaration-after-statement' "$WORK/gcc.log"; then
        echo "[strict-c89] FAIL: mixed declaration(s) in $ENTRY" >&2
    else
        echo "[strict-c89] FAIL: gcc rc=$rc for $ENTRY" >&2
    fi
    sed -n '1,80p' "$WORK/gcc.log" >&2
    exit 1
fi

echo "[strict-c89] OK: $ENTRY ($n TUs)"
exit 0
