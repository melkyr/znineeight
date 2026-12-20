#!/usr/bin/env bash
# Shared helpers for P5M5 perf/fuzz/conformance entry points (S10).

# resolve_zig1 [explicit] — resolve a seed-built zig1_5_clean.
# Priority: explicit arg > Z98_ZIG1 > ZIG1 > repo ./zig1 > cached seed build.
resolve_zig1() {
  local explicit="${1:-}" cand=""
  if [ -n "$explicit" ]; then
    if [ -x "$explicit" ]; then printf '%s\n' "$explicit"; return 0; fi
    echo "error: zig1 '$explicit' is not executable" >&2
    return 2
  fi
  for cand in "${Z98_ZIG1:-}" "${ZIG1:-}" "$ROOT/zig1"; do
    if [ -n "$cand" ] && [ -x "$cand" ]; then printf '%s\n' "$cand"; return 0; fi
  done
  local cache="${TMPDIR:-/tmp}/z98_p5m5_zig1_build"
  if [ -x "$cache/zig1_5_clean" ]; then printf '%s\n' "$cache/zig1_5_clean"; return 0; fi
  if [ ! -f "$ROOT/release/seed/zig1-seed.tgz" ]; then
    echo "error: no zig1 available and release/seed/zig1-seed.tgz missing" >&2
    return 2
  fi
  echo "== building zig1 from committed seed ($cache) ==" >&2
  if ! bash "$ROOT/scripts/seed/build_from_seed.sh" "$ROOT/release/seed/zig1-seed.tgz" "$cache" >&2; then
    echo "error: seed build failed" >&2
    return 2
  fi
  [ -x "$cache/zig1_5_clean" ] || { echo "error: seed build produced no zig1_5_clean" >&2; return 2; }
  printf '%s\n' "$cache/zig1_5_clean"
}

# compile_and_build_safe <zig1> <entry> <workdir> [extra zig1 args...]
# Emits with explicit -fsafe and builds with the emitted build_target.sh linux.
compile_and_build_safe() {
  local zig1="$1" entry="$2" work="$3"; shift 3
  mkdir -p "$work" || return 2
  if ! timeout 120 "$zig1" -fsafe "$@" -o "$work" "$entry" >"$work/.emit.out" 2>"$work/.emit.err"; then
    echo "EMIT_FAILED $entry" >&2
    [ -s "$work/.emit.err" ] && tail -n 5 "$work/.emit.err" >&2
    return 1
  fi
  if ! ls "$work"/*.c >/dev/null 2>&1; then
    echo "EMIT_NO_C $entry" >&2
    return 1
  fi
  if ! ( cd "$work" && timeout 120 sh "$work/build_target.sh" linux "$work/prog" ) >"$work/.build.out" 2>"$work/.build.err"; then
    echo "BUILD_FAILED $entry" >&2
    [ -s "$work/.build.err" ] && tail -n 5 "$work/.build.err" >&2
    return 1
  fi
  [ -x "$work/prog" ] || { echo "BUILD_NO_PROG $entry" >&2; return 1; }
  return 0
}
