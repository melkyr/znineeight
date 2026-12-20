#!/usr/bin/env bash
# scripts/compiler/check_shellapi_order.sh [path/to/zig1]
#
# Post-M4D OWC shell binding order check (repair plan Task 1F; verdict Task 1I).
#
# Emits the Windows-only fixture
# repro/mi_matrix/win_postm4d_shell_binding_xmod, then asserts the generated
# std_win32_shell header places `#include <shellapi.h>` before any hand
# `Shell_NotifyIconA` declaration. On `_WIN32` the shared owner must include the
# authoritative header and keep the hand prototype only in the non-Windows
# `#else` branch, so no consumer can reach the prototype before shellapi.h
# (the OWC E1057 "modifiers disagree" failure).
#
# This is pure text over a `-osw --dump-c89` dump; no OWC/MinGW is required.
# `-I sf/src` makes the check run against the current sources rather than the
# compiler's bundled lib copy, which is a build artifact and may lag.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ZIG1="${1:-}"
if [ -z "$ZIG1" ]; then
    if [ -x "$ROOT/zig1" ]; then
        ZIG1="$ROOT/zig1"
    else
        echo "usage: scripts/compiler/check_shellapi_order.sh [path/to/zig1]" >&2
        exit 2
    fi
fi
[ -x "$ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable" >&2; exit 2; }
ZIG1="$(cd "$(dirname "$ZIG1")" && pwd)/$(basename "$ZIG1")"

ENTRY_REL="repro/mi_matrix/win_postm4d_shell_binding_xmod/main.zig"
ENTRY="$ROOT/$ENTRY_REL"
[ -f "$ENTRY" ] || { echo "error: fixture '$ENTRY_REL' not found" >&2; exit 2; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/check_shellapi_order.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "SHELLAPI ORDER CHECK FAILED: $*" >&2; exit 1; }

EMIT="$WORK/emit"
mkdir -p "$EMIT"
( cd "$ROOT" && timeout 600 "$ZIG1" -I "$ROOT/sf/src" -osw --dump-c89 \
    --output-dir "$EMIT" "$ENTRY_REL" ) >"$WORK/emit.log" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
    sed -n '1,30p' "$WORK/emit.log" >&2
    fail "fixture emission rc=$rc ($ENTRY_REL)"
fi
if grep -q 'error\[' "$WORK/emit.log"; then
    sed -n '1,30p' "$WORK/emit.log" >&2
    fail "fixture emission reported error[ ($ENTRY_REL)"
fi

HDR="$(ls "$EMIT"/std_win32_shell_*.h 2>/dev/null | head -n1 || true)"
[ -n "$HDR" ] || fail "no emitted std_win32_shell_*.h header"
HDR_NAME="$(basename "$HDR")"

# Authoritative include and the first hand prototype line in the shared header.
shellapi_line="$(grep -n '^[[:space:]]*#include[[:space:]]*<shellapi\.h>' "$HDR" \
    | head -n1 | cut -d: -f1)"
proto_line="$(grep -n 'Shell_NotifyIconA' "$HDR" \
    | grep -E 'Z98_STDCALL[[:space:]]+Shell_NotifyIconA|Shell_NotifyIconA[[:space:]]*\(' \
    | head -n1 | cut -d: -f1)"

if [ -z "$shellapi_line" ]; then
    fail "$HDR_NAME has no '#include <shellapi.h>'; a hand Shell_NotifyIconA prototype cannot be ordered after it"
fi
if [ -n "$proto_line" ] && [ "$proto_line" -lt "$shellapi_line" ]; then
    fail "$HDR_NAME:$proto_line hand Shell_NotifyIconA prototype precedes <shellapi.h> at line $shellapi_line"
fi

echo "SHELLAPI ORDER CHECK OK ($HDR_NAME: <shellapi.h> line $shellapi_line${proto_line:+, first Shell_NotifyIconA line $proto_line})"
exit 0
