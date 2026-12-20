#!/usr/bin/env bash
# measure_compile_rss.sh - measure zig1 compiler peak RSS for every example entry.
#
# Usage:
#   ZIG=/path/to/seed-zig1_5_clean bash scripts/examples/measure_compile_rss.sh [name ...]
#   OUT=/tmp/z98_compile_rss (optional)
#
# For each examples/z98 entry, emits C89 with the seed-built compiler using
# -fsafe --dump-c89 --output-dir (no gcc/link/runtime), three times, and records
# the median peak RSS of the zig1 process. Targets are -osl for Linux-capable
# entries and -osw for Windows-only entries.
set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ZIG="${ZIG:-}"
OUT="${OUT:-/tmp/z98_compile_rss}"
FILTER=("$@")

if [ -z "$ZIG" ] || [ ! -x "$ZIG" ]; then
    echo "usage: ZIG=/path/to/seed-zig1_5_clean bash scripts/examples/measure_compile_rss.sh [name ...]" >&2
    exit 2
fi

mkdir -p "$OUT"
: > "$OUT/results.tsv"

want() {
    local name="$1"
    [ "${#FILTER[@]}" -eq 0 ] && return 0
    local x
    for x in "${FILTER[@]}"; do
        [ "$x" = "$name" ] && return 0
    done
    return 1
}

clean_name() {
    printf '%s' "$1" | tr '/' '_'
}

measure_one() {
    local name="$1" entry="$2" target="$3"
    want "$name" || return 0
    local safe
    safe="$(clean_name "$name")"
    local d="$OUT/$safe"
    rm -rf "$d"
    mkdir -p "$d"
    printf '%s\n' "entry=$entry target=$target" > "$d/cmd.txt"
    local rss_list=()
    local rc_final=0
    local r
    for r in 1 2 3; do
        local rd="$d/run$r"
        mkdir -p "$rd/out"
        (
            cd "$ROOT" && /usr/bin/time -v -o "$rd/time.log" \
                "$ZIG" -fsafe $target --dump-c89 --output-dir "$rd/out" "$entry" \
                >"$rd/stdout.log" 2>"$rd/stderr.log"
        )
        local rc=$?
        local rss
        rss="$(awk -F': ' '/Maximum resident set size/{print $2}' "$rd/time.log" 2>/dev/null | tr -d ' ')"
        if [ "$rc" -ne 0 ] || [ -z "$rss" ]; then
            rc_final=$rc
            if [ "$rc" -eq 0 ]; then rc_final=STAT_FAIL; fi
            break
        fi
        rss_list+=("$rss")
        rc_final=0
    done
    local med="NA"
    if [ "${#rss_list[@]}" -eq 3 ]; then
        med="$(printf '%s\n' "${rss_list[@]}" | sort -n | sed -n '2p')"
    elif [ "${#rss_list[@]}" -gt 0 ]; then
        med="$(printf '%s\n' "${rss_list[@]}" | sort -n | tail -1)"
    fi
    local line
    line="$(printf '%s\t%s\t%s\t%s\t%s' "$name" "$med" "$rc_final" "$entry" "$target")"
    printf '%s\n' "$line" > "$OUT/$safe.result"
    printf '%s\n' "$line" >> "$OUT/results.tsv"
}

# name | entry (repo-relative) | target
measure_one days_in_month examples/z98/days_in_month/main.zig -osl
measure_one tls_demo examples/z98/demo/tls_demo/main.zig -osl
measure_one wireguard_demo examples/z98/demo/wireguard_demo/main.zig -osl
measure_one fibonacci examples/z98/fibonacci/main.zig -osl
measure_one func_ptr_return examples/z98/func_ptr_return/func_ptr_return.zig -osl
measure_one game_of_life examples/z98/game_of_life/main_lin.zig -osl
measure_one gfx_demo examples/z98/gfx_demo/main.zig -osw
measure_one heapsort examples/z98/heapsort/main.zig -osl
measure_one hello examples/z98/hello/main.zig -osl
measure_one json_parser examples/z98/json_parser/main.zig -osl
measure_one json_parser_upgraded examples/z98/json_parser_upgraded/main.zig -osl
measure_one json_parser_workaround examples/z98/json_parser_workaround/main.zig -osl
measure_one lisp_interpreter examples/z98/lisp_interpreter/main.zig -osl
measure_one lisp_interpreter_adv examples/z98/lisp_interpreter_adv/main.zig -osl
measure_one lisp_interpreter_curr examples/z98/lisp_interpreter_curr/main.zig -osl
measure_one lisp_interpreter_upgraded examples/z98/lisp_interpreter_upgraded/main.zig -osl
measure_one lzw examples/z98/lzw/main.zig -osl
measure_one mandelbrot examples/z98/mandelbrot/mandelbrot.zig -osl
measure_one mud_server examples/z98/mud_server/main.zig -osl
measure_one prime examples/z98/prime/main.zig -osl
measure_one qrtool examples/z98/qrtool/main.zig -osl
measure_one quicksort examples/z98/quicksort/quicksort.zig -osl
measure_one rogue_mud examples/z98/rogue_mud/main.zig -osl
measure_one rogue_mud_upgraded examples/z98/rogue_mud_upgraded/main.zig -osl
measure_one sort_strings examples/z98/sort_strings/sort_strings.zig -osl
measure_one tco_defer examples/z98/tco_defer/main.zig -osl
measure_one tco_factorial examples/z98/tco_factorial/main.zig -osl
measure_one tco_return_try examples/z98/tco_return_try/main.zig -osl
measure_one undersanded examples/z98/undersanded/main.zig -osw
measure_one z98arch examples/z98/z98arch/main.zig -osl
measure_one z98clip examples/z98/z98clip/main.zig -osw
measure_one z98dav examples/z98/z98dav/main.zig -osl
measure_one z98drop examples/z98/z98drop/main.zig -osw
measure_one z98epub examples/z98/z98epub/main.zig -osl
measure_one z98feed examples/z98/z98feed/main.zig -osl
measure_one z98gem examples/z98/z98gem/main.zig -osw
measure_one z98irc examples/z98/z98irc/main.zig -osw
measure_one z98print examples/z98/z98print/main.zig -osw
measure_one z98res examples/z98/z98res/main.zig -osw
measure_one z98shot examples/z98/z98shot/main.zig -osw
measure_one z98sky examples/z98/z98sky/main.zig -osl
measure_one z98time examples/z98/z98time/main.zig -osl
measure_one z98tls examples/z98/z98tls/main.zig -osl
measure_one z98up examples/z98/z98up/main.zig -osl
measure_one z98view examples/z98/z98view/main.zig -osw
measure_one z98wall examples/z98/z98wall/main.zig -osw
measure_one z98zip examples/z98/z98zip/main.zig -osl
measure_one z9dbg examples/z98/z9dbg/main.zig -osl
measure_one z9edit examples/z98/z9edit/main.zig -osw
measure_one z9gb examples/z98/z9gb/main.zig -osl
measure_one z9git examples/z98/z9git/main.zig -osl
measure_one z9play examples/z98/z9play/main.zig -osl
measure_one z9torr examples/z98/z9torr/main.zig -osl
measure_one z9zstddecomp examples/z98/z9zstddecomp/main.zig -osl

echo "RESULT_COUNT=$(wc -l < "$OUT/results.tsv")"
echo "RESULTS=$OUT/results.tsv"
