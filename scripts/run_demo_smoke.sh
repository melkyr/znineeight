#!/bin/sh
# run_demo_smoke.sh — shared seed-zig1 deterministic compile/run smoke for the
# current standalone examples/z98 demos.
#
# Usage:
#   ZIG=/path/to/seed-built/zig1_5_clean sh scripts/run_demo_smoke.sh [demo ...]
#
# Contract:
#   - ZIG is required and must name a seed-built zig1_5_clean executable; there
#     is no implicit zig0 or release-compiler fallback.
#   - With no arguments, the demo names are discovered from the "Available
#     Examples" entries (`- `name/`:`) in examples/README.md.
#   - Each demo directory is under examples/z98/<name>/; its entry is resolved
#     to main.zig, then <name>.zig, then the sole top-level .zig file.
#   - Every demo is emitted with `$ZIG -fsafe -o <out> <entry>`, linked through
#     the emitted `build_target.sh linux <prog>`, and run twice under
#     `timeout 60`. Both runs must exit 0 and produce byte-identical stdout.
#     The LZW demo's deterministic smoke stdin is `c\nBANANA`.
#   - No network is used. Pass -h/--help for this help text.
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ZIG="${ZIG:-}"
OUT="${OUT:-}"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    sed -n '2,20p' "$0"
    exit 0
fi

if [ -z "$ZIG" ] || [ ! -x "$ZIG" ]; then
    echo "FAIL: ZIG must name a seed-built zig1_5_clean executable" >&2
    echo "      usage: ZIG=/path/to/zig1_5_clean sh scripts/run_demo_smoke.sh [demo ...]" >&2
    exit 2
fi

if [ ! -f "$ROOT/examples/README.md" ]; then
    echo "FAIL: missing examples/README.md" >&2
    exit 2
fi

discover_demos() {
    awk '
        /^- `[^`]*\/`:/ {
            line = $0
            sub(/^- `/, "", line)
            sub(/\/`.*/, "", line)
            if (line != "") print line
        }
    ' "$ROOT/examples/README.md"
}

normalize_demo() {
    case "$1" in
        examples/z98/*) printf '%s' "${1#examples/z98/}" ;;
        */) printf '%s' "${1%/}" ;;
        *) printf '%s' "$1" ;;
    esac
}

resolve_entry() {
    name="$1"
    dir="$ROOT/examples/z98/$name"
    if [ ! -d "$dir" ]; then
        return 1
    fi
    if [ -f "$dir/main.zig" ]; then
        printf '%s' "examples/z98/$name/main.zig"
        return 0
    fi
    if [ -f "$dir/$name.zig" ]; then
        printf '%s' "examples/z98/$name/$name.zig"
        return 0
    fi
    set -- "$dir"/*.zig
    if [ "$#" -eq 1 ] && [ -f "$1" ]; then
        printf '%s' "examples/z98/$name/${1##*/}"
        return 0
    fi
    return 1
}

if [ "$OUT" = "" ]; then
    OUT="$(mktemp -d /tmp/z98_demo_smoke.XXXXXX)" || exit 2
    CLEAN_OWNED=1
else
    rm -rf "$OUT"
    mkdir -p "$OUT" || exit 2
    CLEAN_OWNED=0
fi

if [ "$#" -gt 0 ]; then
    DEMOS="$*"
else
    DEMOS="$(discover_demos)"
fi

if [ -z "$(printf '%s' "$DEMOS" | tr -d '[:space:]')" ]; then
    echo "FAIL: no demos discovered" >&2
    exit 2
fi

PASSES=0
FAILS=0
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

cd "$ROOT" || exit 2

for demo_raw in $DEMOS; do
    demo="$(normalize_demo "$demo_raw")"
    entry="$(resolve_entry "$demo")"
    if [ -z "$entry" ]; then
        fail_case "$demo: entry discovery"
        continue
    fi
    work="$OUT/$demo"
    rm -rf "$work"
    mkdir -p "$work"

    if ! timeout 120 "$ZIG" -fsafe -o "$work" "$entry" >"$work/zig.log" 2>&1; then
        fail_case "$demo: compile ($entry; see $work/zig.log)"
        continue
    fi
    if ! sh "$work/build_target.sh" linux "$work/prog" >"$work/build.log" 2>&1; then
        fail_case "$demo: target link (see $work/build.log)"
        continue
    fi
    if [ ! -x "$work/prog" ]; then
        fail_case "$demo: binary not built"
        continue
    fi

    if [ "$demo" = "lzw" ]; then
        printf 'c\nBANANA' | timeout 60 "$work/prog" >"$work/run1.out" 2>"$work/run1.err"
        rc1=$?
        printf 'c\nBANANA' | timeout 60 "$work/prog" >"$work/run2.out" 2>"$work/run2.err"
        rc2=$?
    else
        timeout 60 "$work/prog" </dev/null >"$work/run1.out" 2>"$work/run1.err"
        rc1=$?
        timeout 60 "$work/prog" </dev/null >"$work/run2.out" 2>"$work/run2.err"
        rc2=$?
    fi
    if [ "$rc1" -ne 0 ] || [ "$rc2" -ne 0 ]; then
        fail_case "$demo: run exit ($rc1/$rc2)"
        continue
    fi
    if ! cmp -s "$work/run1.out" "$work/run2.out"; then
        fail_case "$demo: deterministic stdout (2 runs differ)"
        continue
    fi
    pass_case "$demo: compile+link+run 2x deterministic ($entry)"
done

echo
echo "== run_demo_smoke summary: $PASSES passed, $FAILS failed =="
if [ "$CLEAN_OWNED" = "1" ]; then
    rm -rf "$OUT"
fi
if [ "$FAILS" -ne 0 ]; then
    exit 1
fi
exit 0
