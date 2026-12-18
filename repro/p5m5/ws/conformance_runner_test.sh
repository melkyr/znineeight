#!/usr/bin/env bash
# Covering test for the S10 WS conformance runner trailing-frame handling
# (review fix round 1, Important #2).
#
# Verifies:
#   - complete frame stream -> OK
#   - truncated header / payload / unterminated fragment -> Malformed (not OK)
#   - autobahn hook passes when manifest expects malformed for the truncated case
#   - autobahn hook exits 1 (present-but-failing) when a truncated case is
#     expected to be accepted
#
# usage: conformance_runner_test.sh [zig1]
# zig1 falls back to Z98_ZIG1/ZIG1/./zig1 or a cached build from the committed
# seed via scripts/stdlib/p5m5_common.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
cd "$ROOT" || exit 2
# shellcheck source=../../../scripts/stdlib/p5m5_common.sh
source "$ROOT/scripts/stdlib/p5m5_common.sh"

ZIG1="$(resolve_zig1 "${1:-}")" || exit 2
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ws_conf_runner_test.XXXXXX")" || exit 2
trap 'rm -rf "$WORK"' EXIT

if ! compile_and_build_safe "$ZIG1" "repro/p5m5/ws/conformance_runner.zig" "$WORK/runner"; then
  echo "FAIL runner build" >&2
  exit 1
fi
PROG="$WORK/runner/prog"

printf '\x81\x00' > "$WORK/complete.wsbin"
printf '\x81' > "$WORK/trunc_hdr.wsbin"
printf '\x81\x05He' > "$WORK/trunc_payload.wsbin"
printf '\x01\x02\xC3\xA9' > "$WORK/trunc_frag.wsbin"

fail=0
check_out() {
  local file="$1" want="$2" got
  got="$("$PROG" "$file" 2>/dev/null)"
  if [ "$got" != "$want" ]; then
    echo "FAIL $(basename "$file"): got '$got' want '$want'" >&2
    fail=1
  else
    echo "PASS $(basename "$file"): $got"
  fi
}

check_out "$WORK/complete.wsbin" OK
check_out "$WORK/trunc_hdr.wsbin" Malformed
check_out "$WORK/trunc_payload.wsbin" Malformed
check_out "$WORK/trunc_frag.wsbin" Malformed

# Integration: present corpus expecting malformed for the truncated vector passes.
D="$WORK/corpus"
mkdir -p "$D"
cp "$WORK/complete.wsbin" "$WORK/trunc_payload.wsbin" "$D/"
printf 'complete\taccept\tcomplete.wsbin\ntruncated\tmalformed\ttrunc_payload.wsbin\n' > "$D/manifest.tsv"
out="$(Z98_ZIG1="$ZIG1" Z98_AUTOBAHN_DIR="$D" bash scripts/stdlib/run_external_conformance.sh autobahn 2>/dev/null)"
rc=$?
if [ "$rc" -ne 0 ] || ! printf '%s\n' "$out" | grep -qx 'SUITE autobahn cases=2 fail=0'; then
  echo "FAIL autobahn pass-corpus rc=$rc out=$out" >&2
  fail=1
else
  echo "PASS autobahn pass-corpus: $(printf '%s\n' "$out" | tail -1)"
fi

# Integration: present-but-failing corpus (truncated expected accept) exits 1.
printf 'complete\taccept\tcomplete.wsbin\ntruncated\taccept\ttrunc_payload.wsbin\n' > "$D/manifest.tsv"
out="$(Z98_ZIG1="$ZIG1" Z98_AUTOBAHN_DIR="$D" bash scripts/stdlib/run_external_conformance.sh autobahn 2>/dev/null)"
rc=$?
if [ "$rc" -ne 1 ] || ! printf '%s\n' "$out" | grep -qx 'SUITE autobahn cases=2 fail=1'; then
  echo "FAIL autobahn fail-corpus rc=$rc out=$out" >&2
  fail=1
else
  echo "PASS autobahn fail-corpus: rc=1 $(printf '%s\n' "$out" | tail -1)"
fi

if [ "$fail" -ne 0 ]; then
  echo "WS CONFORMANCE RUNNER TEST FAIL" >&2
  exit 1
fi
echo "WS CONFORMANCE RUNNER TEST PASS"
