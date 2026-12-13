#!/usr/bin/env bash
# json_parser explicit-arena independence gate.
#
# usage: run_arena_test.sh <zig1>
#
# Emits tests/arena_test.zig with the seed-built zig1, builds the emitted C via
# its build_target.sh, and runs it from examples/z98/json_parser (so the test's
# relative "test.json" read resolves). The test uses two caller arenas and
# fails if either readFile or parseJson allocates from anything other than the
# arena it was handed. Exits nonzero on emit/build/run failure.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
cd "$ROOT" || exit 2

export Z98_SEED=1

if [ "$#" -lt 1 ]; then
  echo "usage: run_arena_test.sh <zig1>" >&2
  exit 2
fi

ZIG1="$1"
[ -x "$ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable" >&2; exit 2; }

ENTRY="examples/z98/json_parser/tests/arena_test.zig"
tmp="$(mktemp -d /tmp/json_arena_test.XXXXXX)" || exit 2
trap 'rm -rf "$tmp"' EXIT

if ! timeout 120 "$ZIG1" -o "$tmp" "$ENTRY" >"$tmp/emit.out" 2>"$tmp/emit.err"; then
  echo "FAIL: emit $ENTRY" >&2
  cat "$tmp/emit.err" >&2
  exit 1
fi

if ! ( cd "$tmp" && timeout 120 sh build_target.sh linux "$tmp/prog" ) \
    >"$tmp/build.out" 2>"$tmp/build.err"; then
  echo "FAIL: build arena_test" >&2
  cat "$tmp/build.err" >&2
  exit 1
fi

if [ ! -x "$tmp/prog" ]; then
  echo "FAIL: build produced no executable" >&2
  exit 1
fi

( cd "$APP_DIR" && timeout 120 "$tmp/prog" ) >"$tmp/run.out" 2>"$tmp/run.err"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "FAIL: arena_test rc=$rc" >&2
  cat "$tmp/run.out" >&2
  cat "$tmp/run.err" >&2
  exit 1
fi

cat "$tmp/run.out"
echo "PASS: json arena independence"
exit 0
