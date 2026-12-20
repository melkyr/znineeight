#!/usr/bin/env bash
# verify_stdlib.sh — closeout entry for the std-lib runtime gate
# (Plan A hardening Task 2).
#
# Spec: docs/superpowers/specs/2026-09-18-std-lib-test-hardening-design.md §2.
#
# usage: verify_stdlib.sh <zig1> [<dir>...]
#
#   <zig1>    required seed-built `zig1_5_clean` (NEVER a zig0-built
#             compiler); no default path is assumed.
#   <dir>...  optional explicit fixture dirs, forwarded verbatim to the
#             harness. With no dirs, the harness discovers every
#             `repro/mi_matrix/stdlib_*/` and every `stdlib_test/*/`.
#
# This is a thin closeout wrapper over scripts/stdlib/run_fixtures.sh: it runs
# the harness over the full discovered std fixture set (each fixture's stdout
# is diffed byte-for-byte to its committed `expected.txt`, and its exit code to
# its committed `expected.rc`, across 3 runs) and turns any harness failure
# into a nonzero closeout exit with a `STDLIB GATE FAILED` line.
#
# In discovery mode (no <dir> args) the harness additionally pins the discovered
# dir set to scripts/stdlib/expected_dirs.txt, so a dropped/renamed fixture
# FAILS the gate instead of silently shrinking coverage. Explicit <dir> runs
# skip only the discovery set-equality check; the unpinned-stdlib-dir guard
# (a std-looking dir on disk that is absent from the pin) ALWAYS runs.
#
# After the fixtures pass, this wrapper runs scripts/stdlib/run_crosscheck.sh
# over every scripts/stdlib/ref/<module>/ module (Z98 == C89 ref == .out); any
# crosscheck failure fails the gate. Finally it runs the P5-M2 Win32 binding
# ownership gate (scripts/stdlib/check_win32_bindings.sh).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

if [ "$#" -lt 1 ] || [ -z "${1:-}" ]; then
  echo "usage: verify_stdlib.sh <zig1> [<dir>...]" >&2
  echo "STDLIB GATE FAILED: missing compiler argument (no default compiler path)" >&2
  exit 1
fi
ZIG1="$1"
shift

if [ ! -x "$ZIG1" ]; then
  echo "STDLIB GATE FAILED: zig1 '$ZIG1' is not executable"
  exit 1
fi

echo "== std-lib runtime gate =="
echo "   zig1: $ZIG1"

bash "$ROOT/scripts/stdlib/run_fixtures.sh" "$ZIG1" "$@"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "STDLIB GATE FAILED (run_fixtures rc=$rc)"
  exit 1
fi

echo "== std-lib crosscheck gate =="
bash "$ROOT/scripts/stdlib/run_crosscheck.sh" "$ZIG1"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "STDLIB GATE FAILED (run_crosscheck rc=$rc)"
  exit 1
fi

echo "== Win32 binding ownership gate =="
bash "$ROOT/scripts/stdlib/check_win32_bindings.sh"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "STDLIB GATE FAILED (check_win32_bindings rc=$rc)"
  exit 1
fi
echo "STDLIB GATE OK"
exit 0
