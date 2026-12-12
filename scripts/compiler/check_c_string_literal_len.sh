#!/usr/bin/env bash
set -uo pipefail
# scripts/compiler/check_c_string_literal_len.sh [--limit N] <path>...
#
# OWC generated-C literal gate: fail if any emitted C string literal exceeds
# LIMIT decoded bytes (default 4096, the emitter's chunk size). OpenWatcom
# silently truncates a single literal longer than 65535 bytes to `len - 65535`
# stored bytes, and other backends count tokens; the emitter must chunk every
# emitted literal into adjacent C89 pieces of at most kCStringChunkBytes
# (sf/src/c89_emit.zig). `--limit N` overrides the token bound.
#
# <path> may be a file or a directory; directories are scanned recursively for
# *.c and *.h. This is a text gate: it needs no compiler and assumes nothing
# about OWC being installed.
#
# usage: scripts/compiler/check_c_string_literal_len.sh [--limit N] <path>...

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

LIMIT=4096
if [ "${1:-}" = "--limit" ]; then
    [ "$#" -ge 2 ] || { echo "error: --limit requires a number" >&2; exit 2; }
    LIMIT="$2"
    shift 2
fi
case "$LIMIT" in
    ''|*[!0-9]*) echo "error: --limit must be a non-negative integer" >&2; exit 2 ;;
esac
if [ "$#" -lt 1 ]; then
    echo "usage: scripts/compiler/check_c_string_literal_len.sh [--limit N] <path>..." >&2
    exit 2
fi

declare -a FILES=()
for p in "$@"; do
    if [ -d "$p" ]; then
        while IFS= read -r f; do
            FILES+=("$f")
        done < <(find "$p" -type f \( -name '*.c' -o -name '*.h' \) | LC_ALL=C sort)
    elif [ -f "$p" ]; then
        FILES+=("$p")
    else
        echo "error: no such file or directory: $p" >&2
        exit 2
    fi
done
if [ "${#FILES[@]}" -eq 0 ]; then
    echo "FAIL c-string-literal-len (no .c/.h files under: $*)" >&2
    exit 1
fi

fail=0
for f in "${FILES[@]}"; do
    hits="$(LC_ALL=C awk -v limit="$LIMIT" '
        function report(n) {
            if (n > limit) {
                printf "%s:%d: string literal %d bytes > %d\n", FILENAME, startln, n, limit
                bad = 1
            }
        }
        BEGIN { in_str = 0; in_chr = 0; in_lc = 0; in_bc = 0; esc = 0; n = 0; startln = 0; bad = 0 }
        {
            line = $0; len = length(line); i = 1
            while (i <= len) {
                c = substr(line, i, 1); d = substr(line, i + 1, 1)
                if (in_bc) {
                    if (c == "*" && d == "/") { in_bc = 0; i += 2 } else { i++ }
                    continue
                }
                if (in_lc) { i = len + 1; continue }
                if (in_str) {
                    if (esc) {
                        esc = 0; n++; i++
                        if (c == "x") {
                            while (i <= len && substr(line, i, 1) ~ /[0-9A-Fa-f]/) { i++ }
                        } else if (c >= "0" && c <= "7") {
                            k = 1
                            while (k < 3 && i <= len && substr(line, i, 1) >= "0" && substr(line, i, 1) <= "7") { i++; k++ }
                        }
                    } else if (c == "\\") {
                        esc = 1; i++
                    } else if (c == "\"") {
                        report(n); in_str = 0; n = 0; i++
                    } else {
                        n++; i++
                    }
                    continue
                }
                if (in_chr) {
                    if (esc) { esc = 0; i++ }
                    else if (c == "\\") { esc = 1; i++ }
                    else if (c == "\047") { in_chr = 0; i++ }
                    else { i++ }
                    continue
                }
                if (c == "/" && d == "*") { in_bc = 1; i += 2; continue }
                if (c == "/" && d == "/") { in_lc = 1; i = len + 1; continue }
                if (c == "\"") { in_str = 1; n = 0; startln = FNR; esc = 0; i++; continue }
                if (c == "\047") { in_chr = 1; esc = 0; i++; continue }
                i++
            }
            if (in_lc) in_lc = 0
        }
        END {
            # A literal cannot legally span a raw newline; close any dangling
            # token defensively so a malformed file still gets measured.
            if (in_str) report(n)
            exit bad ? 1 : 0
        }
    ' "$f")"
    if [ -n "$hits" ]; then
        printf '%s\n' "$hits" >&2
        fail=1
    fi
done

if [ "$fail" -ne 0 ]; then
    echo "C_STRING_LITERAL_LEN GATE FAILED (limit $LIMIT)" >&2
    exit 1
fi
echo "C_STRING_LITERAL_LEN GATE OK (${#FILES[@]} files, limit $LIMIT)"
exit 0
