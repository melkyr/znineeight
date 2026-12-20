#!/usr/bin/env bash
# Run stdlib fixtures in BOTH -ffast and -fsafe modes without changing
# run_fixtures.sh's existing -ffast contract.
#
# usage: run_fixtures_fast_safe.sh [--capture] <zig1> [<dir>...]
#
#   <zig1>    seed-built zig1_5_clean (its sibling lib/ resolves std modules).
#   <dir>...  optional explicit fixture dirs (repo-relative or absolute). With
#             no dirs, both runs discover the full pinned std fixture set.
#
# Implementation: the fast pass invokes scripts/stdlib/run_fixtures.sh directly.
# The safe pass invokes the same harness with `--safe` and a tiny temporary
# compiler shim that strips its `-ffast` argument, so emission uses the compiler
# default (-fsafe); any fixture-provided `expected.safe.txt`/`expected.safe.rc`
# overrides are selected only in that safe pass. Both passes keep the exact
# build/run/3x-determinism/golden/pin checks of run_fixtures.sh. Any trap
# (SIGTRAP), nonzero rc, or stdout mismatch fails loudly. Invocations are
# sequential (zig1 CWD spill collision rule).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT" || exit 2

CAPTURE_ARGS=()
if [ "${1:-}" = "--capture" ]; then
  CAPTURE_ARGS+=("--capture")
  shift
fi

if [ "$#" -lt 1 ]; then
  echo "usage: run_fixtures_fast_safe.sh [--capture] <zig1> [<dir>...]" >&2
  exit 2
fi

ZIG1="$1"; shift
[ -x "$ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable" >&2; exit 2; }

# Resolve to an absolute path because the safe shim execs it after run_fixtures
# changes directory to the repo root.
REAL_ZIG1="$ZIG1"
case "$REAL_ZIG1" in
  /*) ;;
  *) REAL_ZIG1="$ROOT/$REAL_ZIG1" ;;
esac
[ -x "$REAL_ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable (resolved '$REAL_ZIG1')" >&2; exit 2; }

FIXTURE_ARGS=("$@")

echo "== run_fixtures_fast_safe: -ffast pass =="
bash "$SCRIPT_DIR/run_fixtures.sh" "${CAPTURE_ARGS[@]}" "$REAL_ZIG1" "${FIXTURE_ARGS[@]}"
fast_rc=$?

echo "== run_fixtures_fast_safe: -fsafe pass =="
shim_dir="$(mktemp -d /tmp/stdlib_fast_safe_shim.XXXXXX)" || exit 2
cleanup() { rm -rf "$shim_dir"; }
trap cleanup EXIT
shim="$shim_dir/zig1_safe"
cat >"$shim" <<'SHIM'
#!/usr/bin/env bash
real="$REAL_ZIG1"
if [ "${1:-}" = "-ffast" ]; then shift; fi
exec "$real" "$@"
SHIM
chmod +x "$shim"
REAL_ZIG1="$REAL_ZIG1" bash "$SCRIPT_DIR/run_fixtures.sh" "${CAPTURE_ARGS[@]}" --safe "$shim" "${FIXTURE_ARGS[@]}"
safe_rc=$?

echo "----------------------------------------"
if [ "$fast_rc" -eq 0 ] && [ "$safe_rc" -eq 0 ]; then
  echo "run_fixtures_fast_safe: PASS (fast=0 safe=0)"
  exit 0
fi
echo "run_fixtures_fast_safe: FAIL (fast=$fast_rc safe=$safe_rc)" >&2
exit 1
