#!/usr/bin/env bash
set -u
# Usage: run_matrix.sh <z98-zig1> <official-zig-0.17.1> <scratch-output-dir>
# Final F9 acceptance for the 21 durable fixtures: 19 build/run rc 0 with empty
# output; the mutable-parameter case is a compile error on both compilers; the
# D29 hidden-name collision keeps its independent failure. The durable async
# nested case is Z98-only because official Zig 0.17.1 rejects these async
# builtins, so it is checked after the official/Z98 table.
Z98=${1:-}
ZIG=${2:-}
OUT=${3:-}
if [ -z "$Z98" ] || [ -z "$ZIG" ] || [ -z "$OUT" ]; then
    echo "usage: $0 <z98-zig1> <official-zig-0.17.1> <scratch-output-dir>" >&2
    exit 2
fi
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
cd "$ROOT" || exit 2
R=repro/compiler_defects/I9_array_sources
ulimit -c 0
fails=0

# name|oracle expectation|current Z98 expectation
TABLE=$(cat <<'TABLE_EOF'
aggregate_variants|run_ok|run_ok
d18_lvalue_return|run_ok|run_ok
d29_hidden_name_field|run_ok|run_fail
deref_return|run_ok|run_ok
field_call_argument|run_ok|run_ok
field_local|run_ok|run_ok
field_return|run_ok|run_ok
indirect_field_return|run_ok|run_ok
mutable_array_parameter|compile_fail|dump_fail
mutable_array_parameter_copy|run_ok|run_ok
nested_parameter_return|run_ok|run_ok
optional_field_deref_return|run_ok|run_ok
parameter_return|run_ok|run_ok
tail_field_parameter|run_ok|run_ok
zero_length|run_ok|run_ok
nested_field_local|run_ok|run_ok
nested_parameter_local|run_ok|run_ok
optional_nested_parameter_return|run_ok|run_ok
nested_tail_parameter|run_ok|run_ok
nested_field_call_argument|run_ok|run_ok
zero_length_parameter|run_ok|run_ok
TABLE_EOF
)

check() {
    if [ "$1" -eq 0 ]; then
        printf 'OK   %s\n' "$2"
    else
        printf 'FAIL %s\n' "$2" >&2
        fails=$((fails + 1))
    fi
}

while IFS='|' read -r name oracle_want z98_want; do
    [ -n "$name" ] || continue
    src=$R/$name.zig
    oracle_src=$src
    if [ "$name" = indirect_field_return ]; then
        oracle_src=$R/oracle/indirect_field_return.zig
    fi
    od=$OUT/oracle/$name
    zd=$OUT/z98/$name
    mkdir -p "$od" "$zd/out"

    "$ZIG" build-exe "$oracle_src" -O Debug -femit-bin="$od/$name" \
        --cache-dir "$OUT/zig-cache" --global-cache-dir "$OUT/zig-global-cache" \
        >"$od/build.log" 2>&1
    brc=$?
    rrc=NA
    if [ "$brc" -eq 0 ]; then
        (cd "$od" && timeout 5 "./$name" >run.log 2>&1)
        rrc=$?
    fi
    case $oracle_want in
        run_ok)
            if [ "$brc" -eq 0 ] && [ "$rrc" -eq 0 ] && [ ! -s "$od/run.log" ]; then rc=0; else rc=1; fi
            ;;
        compile_fail)
            if [ "$brc" -ne 0 ] && grep -F -q 'cannot assign to constant' "$od/build.log"; then rc=0; else rc=1; fi
            ;;
    esac
    check "$rc" "$name official-$oracle_want build=$brc run=$rrc"

    "$Z98" -I sf/src -ffast --output-dir "$zd/out" "$src" >"$zd/dump.log" 2>&1
    drc=$?
    brc=NA
    rrc=NA
    if [ "$drc" -eq 0 ]; then
        (cd "$zd/out" && sh build_target.sh linux "$zd/main") >"$zd/build.log" 2>&1
        brc=$?
        if [ "$brc" -eq 0 ]; then
            (cd "$zd" && timeout 5 ./main >run.log 2>&1)
            rrc=$?
        fi
    fi
    case $z98_want in
        run_ok)
            if [ "$drc" -eq 0 ] && [ "$brc" -eq 0 ] && [ "$rrc" -eq 0 ] && [ ! -s "$zd/run.log" ]; then rc=0; else rc=1; fi
            ;;
        warn_run_ok)
            if [ "$drc" -eq 0 ] && [ "$brc" -eq 0 ] && [ "$rrc" -eq 0 ] && [ ! -s "$zd/run.log" ] && grep -F -q 'source: pointer' "$zd/dump.log"; then rc=0; else rc=1; fi
            ;;
        run_fail)
            if [ "$drc" -eq 0 ] && [ "$brc" -eq 0 ] && [ "$rrc" != NA ] && [ "$rrc" -ne 0 ]; then rc=0; else rc=1; fi
            ;;
        build_fail)
            if [ "$drc" -eq 0 ] && [ "$brc" != NA ] && [ "$brc" -ne 0 ]; then rc=0; else rc=1; fi
            ;;
        dump_fail)
            if [ "$drc" -ne 0 ]; then rc=0; else rc=1; fi
            ;;
    esac
    check "$rc" "$name z98-$z98_want dump=$drc build=$brc run=$rrc"
done <<EOF
$TABLE
EOF


# Durable async nested array transport. Official Zig 0.17.1 does not accept the
# Z98 async builtins, so this case has no oracle arm and only exercises Z98.
name=async_nested_parameter
src=$R/$name.zig
zd=$OUT/z98/$name
mkdir -p "$zd/out"
"$Z98" -I sf/src -ffast --output-dir "$zd/out" "$src" >"$zd/dump.log" 2>&1
drc=$?
brc=NA
rrc=NA
if [ "$drc" -eq 0 ]; then
    (cd "$zd/out" && sh build_target.sh linux "$zd/main") >"$zd/build.log" 2>&1
    brc=$?
    if [ "$brc" -eq 0 ]; then
        (cd "$zd" && timeout 5 ./main >run.log 2>&1)
        rrc=$?
    fi
fi
if [ "$drc" -eq 0 ] && [ "$brc" -eq 0 ] && [ "$rrc" -eq 0 ] && [ ! -s "$zd/run.log" ]; then rc=0; else rc=1; fi
check "$rc" "$name z98-async-run_ok dump=$drc build=$brc run=$rrc"

if [ "$fails" -ne 0 ]; then
    printf 'I9 MATRIX FAILED (%s mismatches)\n' "$fails" >&2
    exit 1
fi
printf 'I9 MATRIX OK (21 fixtures, 42 checks; async nested run_ok)\n'
