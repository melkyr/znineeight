#!/usr/bin/env bash
set -u
ROOT=/workspace/znineeight
Z=/tmp/rel030_build/zig1_5_clean
BASE=/tmp/rel030_measure
FIX=$BASE/deep/fixtures
LOG=$ROOT/.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements
mkdir -p "$FIX" "$LOG"
cd "$ROOT" || exit 1

stop() {
  echo "STOP: $*" | tee -a "$LOG/STOP.txt"
  exit 1
}

C6_TERMS="a0"
_c6=1
while [ "$_c6" -lt 120 ]; do C6_TERMS="$C6_TERMS + a$_c6"; _c6=$((_c6 + 1)); done
{
    printf '%s\n' 'const std = @import("std");'
    printf '%s\n' 'fn getv(x: u32) u32 { return x; }'
    printf '%s\n' 'pub fn main() void {'
    printf '%s\n' '    var argvc: u32 = getv(7);'
    _c6=0
    while [ "$_c6" -lt 120 ]; do
        printf '    var a%s: u32 = @intCast(u32, argvc);\n' "$_c6"
        _c6=$((_c6 + 1))
    done
    printf '    var r: u32 = %s;\n' "$C6_TERMS"
    printf '%s\n' '    std.io.printInt(@intCast(i32, r));'
    printf '%s\n' '}'
} > "$FIX/chain120.zig"

B300="{ }"
_b3=0
while [ "$_b3" -lt 299 ]; do B300="{ $B300 }"; _b3=$((_b3 + 1)); done
cat > "$FIX/block300.zig" <<EOF
pub fn main() void {
    $B300
}
EOF

for f in chain120 block300; do
  for r in 1 2 3; do
    D=$BASE/deep_${f}_${r}
    rm -rf "$D"; mkdir -p "$D/out"
    printf '%s\n' "( ulimit -s 1024 && /usr/bin/time -v -o $D/time.txt $Z -ffast -o $D/out $FIX/$f.zig )" > "$D/command.txt"
    ( ulimit -s 1024 && exec /usr/bin/time -v -o "$D/time.txt" "$Z" -ffast -o "$D/out" "$FIX/$f.zig" ) \
        > "$D/stdout.txt" 2> "$D/stderr.txt"
    rc=$?
    errs=$(grep -c 'error\[' "$D/stderr.txt" 2>/dev/null || true)
    binmd5=$(find "$D/out" -maxdepth 1 -type f ! -name ".*" -exec md5sum {} + 2>/dev/null | sort | md5sum | cut -d' ' -f1)
    modc=$(find "$D/out" -maxdepth 1 -type f -name 'main_*.c' | head -1)
    modmd5=""
    [ -n "$modc" ] && modmd5=$(md5sum "$modc" | cut -d' ' -f1)
    {
      echo "rc=$rc"
      echo "error_lines=$errs"
      echo "bin_md5=$binmd5"
      echo "module_c_md5=$modmd5"
    } > "$D/result.txt"
    if [ "$rc" -ne 0 ] || [ "$errs" -ne 0 ]; then stop "$D rc=$rc errs=$errs"; fi
    echo "$f run$r rc=$rc errs=$errs mod_md5=$modmd5 $(grep -E 'Elapsed \(wall|Maximum resident' "$D/time.txt" | tr '\n' ' ')"
  done
done
echo "DEEP_DONE"
