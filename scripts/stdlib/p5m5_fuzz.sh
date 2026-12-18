#!/usr/bin/env bash
# p5m5_fuzz.sh — P5M5 malformed/randomized fuzz entry point.
#
# usage: p5m5_fuzz.sh <xml|dav|ws|rss|epub> [zig1]
#
# Runs the module driver under repro/p5m5/fuzz/<module>/ with 10000 seeds,
# emitted under explicit -fsafe (G4/R16). Corpus: repro/p5m5/fuzz/<module>/.
# Pass = no trap/crash, exit 0 (driver also asserts sticky/error contracts).
#
# zig1 resolution: optional arg 2, else Z98_ZIG1, ZIG1, ./zig1, or a cached
# build from the committed seed.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT" || exit 2
# shellcheck source=p5m5_common.sh
source "$SCRIPT_DIR/p5m5_common.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: p5m5_fuzz.sh <xml|dav|ws|rss|epub> [zig1]" >&2
  exit 2
fi
MODULE="$1"
case "$MODULE" in
  std_xml) MODULE=xml ;;
  std_dav) MODULE=dav ;;
  std_ws) MODULE=ws ;;
  std_rss) MODULE=rss ;;
  std_epub) MODULE=epub ;;
esac
case "$MODULE" in
  xml|dav|ws|rss|epub) ;;
  *) echo "error: unknown fuzz module '$1' (want xml|dav|ws|rss|epub)" >&2; exit 2 ;;
esac

CORPUS="repro/p5m5/fuzz/$MODULE"
[ -d "$CORPUS" ] || { echo "error: missing fuzz corpus dir $CORPUS" >&2; exit 2; }
[ -f "$CORPUS/main.zig" ] || { echo "error: missing fuzz driver $CORPUS/main.zig" >&2; exit 2; }
[ -f "$CORPUS/README.md" ] || { echo "error: missing fuzz corpus provenance $CORPUS/README.md" >&2; exit 2; }

ZIG1="$(resolve_zig1 "${2:-}")" || exit 2
tmp="$(mktemp -d "${TMPDIR:-/tmp}/p5m5_fuzz.XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT

if ! compile_and_build_safe "$ZIG1" "$CORPUS/main.zig" "$tmp"; then
  echo "p5m5_fuzz: FAIL ($MODULE build failed)" >&2
  exit 1
fi

out="$(timeout 300 "$tmp/prog" 2>"$tmp/run.err")"
rc=$?
printf '%s\n' "$out"
[ -s "$tmp/run.err" ] && cat "$tmp/run.err" >&2
if [ "$rc" -ge 128 ]; then
  echo "p5m5_fuzz: FAIL ($MODULE trap/signal rc=$rc)" >&2
  exit 1
fi
if [ "$rc" -ne 0 ]; then
  echo "p5m5_fuzz: FAIL ($MODULE rc=$rc)" >&2
  exit 1
fi
want="FUZZ $MODULE seeds=10000 ok"
if ! printf '%s\n' "$out" | grep -qxF "$want"; then
  echo "p5m5_fuzz: FAIL ($MODULE missing '$want')" >&2
  exit 1
fi
echo "p5m5_fuzz: PASS ($MODULE seeds=10000 -fsafe corpus=$CORPUS)"
exit 0
