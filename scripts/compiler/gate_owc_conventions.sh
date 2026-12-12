#!/usr/bin/env bash
set -uo pipefail
# scripts/compiler/gate_owc_conventions.sh <path/to/zig1>
#
# P5-M2 F1 durable generated-C convention gate. Pure text over `-osw` dumps; no
# OWC/Wine/MinGW required. Spec:
# docs/superpowers/specs/2026-12-04-z98-owc-abi-investigation.md §9.
#
# Rules:
#   R1  no prefix-form `Z98_STDCALL <type>` / `Z98_CDECL <type>` token. A
#       convention token must be followed by `name(` (postfix declarator) or by
#       `*` immediately after `(` (function-pointer typedef).
#   R2  every default-cdecl Z98 function definition and typed forward
#       declaration carries `Z98_CDECL`; stdcall carries `Z98_STDCALL`.
#       Anchored exceptions: the compiler `main` shims, header-less old-style
#       foreign/PAL `()` declarations, the generated `static void z98_print*`
#       helpers, and `std_print_len`.
#   R3  every `_FP_` function-pointer typedef carries `Z98_CDECL`, every `_FS_`
#       typedef carries `Z98_STDCALL`, and no bare `typedef <ret> (*...)`
#       remains.
#   R4  the two frozen postfix injections are present and the prefix forms are
#       absent (the exact injection literals are also pinned by
#       scripts/stdlib/check_win32_bindings.sh).
#   R5  the four durable I1 repros keep the frozen F1 shapes.
#
# Support/runtime files are excluded from R1-R3 (they legitimately carry
# `Z98_STDCALL`/`Z98_CDECL` macro and helper template text), matching
# gate_win_compat.sh.

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ZIG1="${1:-}"
[ -n "$ZIG1" ] || { echo "usage: scripts/compiler/gate_owc_conventions.sh <path/to/zig1>" >&2; exit 1; }
[ -x "$ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable" >&2; exit 1; }
ZIG1="$(cd "$(dirname "$ZIG1")" && pwd)/$(basename "$ZIG1")"
LIBDIR="$(cd "$(dirname "$ZIG1")" && pwd)/lib"
[ -d "$LIBDIR" ] || { echo "error: lib dir '$LIBDIR' not found" >&2; exit 1; }

cd "$ROOT"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gate_owc_conventions.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

fail=0
ok()  { echo "[owc] OK   $*"; }
bad() { echo "[owc] FAIL $*" >&2; fail=1; }

dump() {
    local label="$1" entry="$2"
    local out="$WORK/$label"
    mkdir -p "$out"
    ( cd "$ROOT" && timeout 300 "$ZIG1" -osw --lib-dir "$LIBDIR" \
        --dump-c89 --output-dir "$out" "$entry" ) >"$out.dump.log" 2>&1
    local rc=$?
    if [ "$rc" -ne 0 ]; then
        bad "$label: -osw dump rc=$rc ($entry)"
        sed -n '1,20p' "$out.dump.log" >&2
        return 1
    fi
    if grep -q 'error\[' "$out.dump.log"; then
        bad "$label: dump contains error[ ($entry)"
        return 1
    fi
    return 0
}

dump injected  repro/mi_matrix/owc_injected_proto_prefix_xmod/main.zig || true
dump cdecl     repro/mi_matrix/owc_cdecl_def_fnptr_xmod/main.zig     || true
dump selfdecl  repro/mi_matrix/owc_extern_def_selfdecl_xmod/main.zig || true
dump cross     repro/mi_matrix/owc_extern_def_cross_xmod/main.zig    || true
dump self      sf/src/main.zig                                       || true
dump app       examples/z98/z98drop/main.zig                         || true

is_support_file() {
    case "$(basename "$1")" in
        zig_compat.h|zig_runtime.h|zig_runtime.c|zig_pal.c|zig_nocrt.c|c_exit.c|\
        net_prelude.h|std_os_prelude.h|std_time_prelude.h|std_page_prelude.h)
            return 0 ;;
    esac
    return 1
}

module_files() {
    local d="$1" f
    for f in "$d"/*.c "$d"/*.h; do
        [ -f "$f" ] || continue
        is_support_file "$f" && continue
        printf '%s\n' "$f"
    done | LC_ALL=C sort
}

# ---- R1: convention token placement ---------------------------------------
r1_file() {
    local f="$1"
    awk -v file="$f" '
    {
        s = $0
        gsub(/"[^"]*"/, "", s)
        off = 0
        while ((pos = match(substr(s, off + 1), /Z98_(STDCALL|CDECL)/)) > 0) {
            start = off + pos
            tok = substr(s, start, RLENGTH)
            before = substr(s, 1, start - 1)
            after = substr(s, start + RLENGTH)
            rest = after
            sub(/^[ \t]+/, "", rest)
            pre = before
            sub(/[ \t]+$/, "", pre)
            last = substr(pre, length(pre), 1)
            legal = 0
            if (substr(rest, 1, 1) == "*") {
                if (last == "(") legal = 1
            } else if (rest ~ /^[A-Za-z_][A-Za-z0-9_]*[ \t]*\(/) {
                legal = 1
            }
            if (!legal) {
                printf "%s:%d: illegal %s placement: %s\n", file, NR, tok, substr(s, start, 80)
            }
            off = start + RLENGTH - 1
        }
    }' "$f"
}

# ---- R2: definitions and typed forward declarations -----------------------
r2_file() {
    local f="$1"
    awk -v file="$f" '
    {
        line = $0
        sub(/\r$/, "", line)
        if (line ~ /^[ \t]*$/) next
        if (line ~ /^[ \t]*\/\*/) next
        if (line ~ /^[ \t]*#/) next
        if (line ~ /^[ \t]*(typedef|struct|union|enum)[ \t]/) next
        if (line !~ /^[^ \t]/) next
        if (line ~ /^(switch|if|while|for|do|else|return|case|goto|break|continue|default)[ \t(]/) next
        if (line ~ /\)[ \t]*\{[ \t]*$/) {
            if (line ~ /^int main\(void\)[ \t]*\{/) next
            if (line ~ /^int main\(int argc, char\*\* argv\)[ \t]*\{/) next
            if (line ~ /^static void z98_print(Struct|Tuple|TaggedUnion|Union|PackedUnion|Enum|ErrorSet|FloatHex32|FloatHex64)_?/) next
            if (line ~ /Z98_(CDECL|STDCALL)[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*\(/) next
            printf "%s:%d: definition missing convention: %s\n", file, NR, line
            next
        }
        if (line ~ /\)[ \t]*;[ \t]*$/) {
            if (line ~ /=/) next
            if (line ~ /\(\);[ \t]*$/) next
            if (line == "int gethostname(char*, int);") next
            if (line ~ /std_print_len[ \t]*\(/) next
            if (line ~ /Z98_(CDECL|STDCALL)[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*\(/) next
            printf "%s:%d: forward declaration missing convention: %s\n", file, NR, line
        }
    }' "$f"
}

# ---- R3: function-pointer typedef completeness ----------------------------
r3_file() {
    local f="$1"
    awk -v file="$f" '
    /^typedef[ \t]/ {
        if ($0 ~ /_FP_/ && $0 ~ /\(\*/ && $0 !~ /Z98_CDECL/) {
            printf "%s:%d: _FP_ typedef missing Z98_CDECL: %s\n", file, NR, $0
        }
        if ($0 ~ /_FS_/ && $0 ~ /\(\*/ && $0 !~ /Z98_STDCALL/) {
            printf "%s:%d: _FS_ typedef missing Z98_STDCALL: %s\n", file, NR, $0
        }
        if ($0 ~ /\(\*/ && $0 !~ /Z98_(CDECL|STDCALL)/) {
            printf "%s:%d: bare function-pointer typedef: %s\n", file, NR, $0
        }
    }' "$f"
}

r1_bad=0
r2_bad=0
r3_bad=0
for label in injected cdecl selfdecl cross self app; do
    d="$WORK/$label"
    [ -d "$d" ] || continue
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        out="$(r1_file "$f")"
        if [ -n "$out" ]; then r1_bad=1; printf '%s\n' "$out" >&2; fi
    done < <(module_files "$d")
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        out="$(r2_file "$f")"
        if [ -n "$out" ]; then r2_bad=1; printf '%s\n' "$out" >&2; fi
    done < <(module_files "$d")
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        out="$(r3_file "$f")"
        if [ -n "$out" ]; then r3_bad=1; printf '%s\n' "$out" >&2; fi
    done < <(module_files "$d")
done
[ "$r1_bad" -eq 0 ] && ok "R1 convention token placement"
[ "$r1_bad" -ne 0 ] && bad "R1 illegal convention token placement"
[ "$r2_bad" -eq 0 ] && ok "R2 cdecl definitions/forward declarations"
[ "$r2_bad" -ne 0 ] && bad "R2 cdecl definitions/forward declarations"
[ "$r3_bad" -eq 0 ] && ok "R3 FP/FS typedef completeness"
[ "$r3_bad" -ne 0 ] && bad "R3 FP/FS typedef completeness"

any_contains() {
    grep -R -F -q --include='*.c' --include='*.h' -- "$2" "$1" 2>/dev/null
}
any_not_contains() {
    ! grep -R -F -q --include='*.c' --include='*.h' -- "$2" "$1" 2>/dev/null
}
line_all() {
    grep -R -F -h --include='*.c' --include='*.h' -- "$2" "$1" 2>/dev/null \
        | grep -F -q -- "$3"
}

r5=0
check() {
    local label="$1" dir="$2" mode="$3" arg="$4"
    local d="$WORK/$dir"
    [ -d "$d" ] || { bad "$label: missing dump '$dir'"; r5=1; return; }
    case "$mode" in
        contains) any_contains "$d" "$arg" || { bad "$label: missing '$arg'"; r5=1; return; } ;;
        not_contains) any_not_contains "$d" "$arg" || { bad "$label: found '$arg'"; r5=1; return; } ;;
        line_all) line_all "$d" "${arg%%;;*}" "${arg##*;;}" || { bad "$label: missing '${arg%%;;*}' + '${arg##*;;}' on one line"; r5=1; return; } ;;
    esac
    ok "$label"
}

# R5: frozen F1 shapes for the four I1 repros.
check owc_injected_shell_postfix   injected contains  'int Z98_STDCALL Shell_NotifyIconA(unsigned long,'
check owc_injected_gethost_postfix injected contains  'int Z98_STDCALL gethostname(char*, int);'
check owc_injected_shell_prefix_absent   injected not_contains 'Z98_STDCALL int Shell_NotifyIconA'
check owc_injected_gethost_prefix_absent injected not_contains 'Z98_STDCALL int gethostname'
check owc_cdecl_fwd_token cdecl line_all 'void Z98_CDECL;;_handler(int);'
check owc_cdecl_def_token cdecl line_all 'void Z98_CDECL;;_handler(int x)'
check owc_cdecl_fp_typedef cdecl contains '(Z98_CDECL *zT_'
# C1: a Z98-owned extern definition is not shadowed by a bare old-style line.
check owc_extern_self_no_oldschool selfdecl not_contains 'int zz();'
check owc_extern_self_fwd_token selfdecl contains 'int Z98_CDECL zz(int);'
check owc_extern_self_def_token selfdecl contains 'int Z98_CDECL zz(int x)'
check owc_extern_cross_no_oldschool cross not_contains 'int zz();'
check owc_extern_cross_fwd_token cross contains 'int Z98_CDECL zz(int);'
check owc_extern_cross_def_token cross contains 'int Z98_CDECL zz(int x)'

if [ "$fail" -ne 0 ]; then
    echo "OWC CONVENTION GATE FAILED" >&2
    exit 1
fi
echo "OWC CONVENTION GATE OK"
