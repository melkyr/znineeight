#!/usr/bin/env bash
set -u
ROOT=/workspace/znineeight
Z=/tmp/rel030_build/zig1_5_clean
BASE=/tmp/rel030_measure
LOG=$ROOT/.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements
mkdir -p "$LOG"
cd "$ROOT" || exit 1

stop() {
  echo "STOP: $*" | tee -a "$LOG/STOP.txt"
  exit 1
}

counts() {
  local out="$1"
  local c_total h_total c_mod h_mod
  c_total=$(find "$out" -maxdepth 1 -type f -name '*.c' | wc -l)
  h_total=$(find "$out" -maxdepth 1 -type f -name '*.h' | wc -l)
  c_mod=$(find "$out" -maxdepth 1 -type f -name '*.c' | sed 's|.*/||' | grep -cE '_[0-9A-Fa-f]{8}\.c$')
  h_mod=$(find "$out" -maxdepth 1 -type f -name '*.h' | sed 's|.*/||' | grep -vcE '^(zig_compat|zig_runtime)\.h$')
  echo "$c_total $h_total $c_mod $h_mod"
}

emission_md5() {
  local out="$1"
  ( cd "$out" && find . -maxdepth 1 -type f \( -name '*.c' -o -name '*.h' \) -printf '%f\n' \
      | LC_ALL=C sort | while IFS= read -r f; do md5sum "$f"; done ) \
      | md5sum | cut -d' ' -f1
}

finish_run() {
  local D="$1" rc="$2" out="$3"
  local c_total h_total c_mod h_mod
  read -r c_total h_total c_mod h_mod < <(counts "$out")
  local errs
  errs=$(grep -c 'error\[' "$D/stderr.txt" 2>/dev/null || true)
  local emd5
  emd5=$(emission_md5 "$out")
  {
    echo "rc=$rc"
    echo "c_total=$c_total"
    echo "h_total=$h_total"
    echo "c_module=$c_mod"
    echo "h_module=$h_mod"
    echo "error_lines=$errs"
    echo "emission_md5=$emd5"
  } > "$D/result.txt"
  if [ "$rc" -ne 0 ]; then stop "$D rc=$rc"; fi
  if [ "$errs" -ne 0 ]; then stop "$D has error[ lines"; fi
  if [ "$c_mod" -ne 48 ] || [ "$h_mod" -ne 49 ]; then
    stop "$D canonical counts c_module=$c_mod h_module=$h_mod (want 48/49)"
  fi
}

dump_run() {
  local label="$1" run="$2"; shift 2
  local D="$BASE/${label}_${run}"
  rm -rf "$D"; mkdir -p "$D/out"
  printf '%s\n' "/usr/bin/time -v -o $D/time.txt $Z $* --dump-c89 --output-dir $D/out sf/src/main.zig" > "$D/command.txt"
  /usr/bin/time -v -o "$D/time.txt" "$Z" "$@" --dump-c89 --output-dir "$D/out" sf/src/main.zig \
      > "$D/stdout.txt" 2> "$D/stderr.txt"
  local rc=$?
  finish_run "$D" "$rc" "$D/out"
  # Ladder track-memory fields (empty for non-ladder rows).
  local pool total
  pool=$(grep -oE 'pool=[0-9]+K' "$D/stderr.txt" | tail -1 | sed 's/pool=//; s/K//')
  total=$(grep -oE 'total=[0-9]+K' "$D/stderr.txt" | tail -1 | sed 's/total=//; s/K//')
  [ -n "$pool" ] && { echo "pool_k=$pool" >> "$D/result.txt"; echo "total_k=$total" >> "$D/result.txt"; }
  echo "$label run$run rc=$rc $(grep -E 'Elapsed \(wall|Maximum resident' "$D/time.txt" | tr '\n' ' ') $(cat "$D/result.txt" | tr '\n' ' ')"
}

for r in 1 2 3; do dump_run dsafe "$r" -s0; done
for r in 1 2 3; do dump_run dfast "$r" -s0 -ffast; done

for r in 1 2 3; do
  D="$BASE/e_$r"
  rm -rf "$D"; mkdir -p "$D/out"
  printf '%s\n' "$Z -s0 -ffast --dump-c89 --output-dir $D/out sf/src/main.zig" > "$D/dump_command.txt"
  "$Z" -s0 -ffast --dump-c89 --output-dir "$D/out" sf/src/main.zig \
      > "$D/dump_stdout.txt" 2> "$D/dump_stderr.txt"
  dump_rc=$?
  dump_errs=$(grep -c 'error\[' "$D/dump_stderr.txt" 2>/dev/null || true)
  read -r c_total h_total c_mod h_mod < <(counts "$D/out")
  emd5=$(emission_md5 "$D/out")
  [ "$dump_rc" -eq 0 ] || stop "$D fresh dump rc=$dump_rc"
  [ "$dump_errs" -eq 0 ] || stop "$D fresh dump has error[ lines"
  [ "$c_mod" -eq 48 ] && [ "$h_mod" -eq 49 ] || stop "$D fresh dump canonical counts $c_mod/$h_mod"
  printf '%s\n' "cd $D/out && /usr/bin/time -v -o $D/time.txt sh build_target.sh linux zig1_next" > "$D/command.txt"
  ( cd "$D/out" && /usr/bin/time -v -o "$D/time.txt" sh build_target.sh linux zig1_next ) \
      > "$D/stdout.txt" 2> "$D/stderr.txt"
  rc=$?
  errs=$(grep -c 'error[:[]' "$D/stderr.txt" 2>/dev/null || true)
  md5=$(md5sum "$D/out/zig1_next" 2>/dev/null | cut -d' ' -f1)
  {
    echo "dump_rc=$dump_rc"
    echo "dump_error_lines=$dump_errs"
    echo "c_total=$c_total"
    echo "h_total=$h_total"
    echo "c_module=$c_mod"
    echo "h_module=$h_mod"
    echo "emission_md5=$emd5"
    echo "rc=$rc"
    echo "error_lines=$errs"
    echo "zig1_next_md5=$md5"
  } > "$D/result.txt"
  [ "$rc" -eq 0 ] || stop "$D E build rc=$rc"
  echo "e run$r rc=$rc md5=$md5 $(grep -E 'Elapsed \(wall|Maximum resident' "$D/time.txt" | tr '\n' ' ')"
done

for n in 0 1 2 3 4 5 6; do
  flags=("-s$n")
  [ "$n" -ge 2 ] && flags+=("-mm128")
  for r in 1 2 3; do dump_run "ladder${n}" "$r" "${flags[@]}" -ffast --markers --track-memory; done
done

echo "BATTERY_MAIN_DONE"
