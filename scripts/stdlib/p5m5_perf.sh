#!/usr/bin/env bash
# p5m5_perf.sh — P5M5 stdlib/app performance + memory budget entry point.
#
# usage: p5m5_perf.sh <xml|flow|dav|ws|rss|apps> [zig1]
#
# Prints `METRIC <name> value=<n> unit=<u> threshold=<t> PASS|FAIL` per metric.
# Timing uses std.time.highRes()/highResFreq(); memory is arena+GPA high-water
# (never RSS). Thresholds (G4/R16): XML >=3 MB/s; flow 50 KB <=60 ms and
# <=200 KB; DAV 1000-entry PROPFIND <=300 ms and <=64 KB; WS mask >=30 MB/s;
# RSS 100 items <=60 ms; apps peak <3 MB. Hosts report numbers; target gates.
#
# zig1 resolution: optional arg 2, else Z98_ZIG1, ZIG1, ./zig1, or a cached
# build from the committed seed. Drivers live under repro/p5m5/perf/<mode>/.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT" || exit 2
# shellcheck source=p5m5_common.sh
source "$SCRIPT_DIR/p5m5_common.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: p5m5_perf.sh <xml|flow|dav|ws|rss|apps> [zig1]" >&2
  exit 2
fi
MODE="$1"
case "$MODE" in
  xml|flow|dav|ws|rss|apps) ;;
  *) echo "error: unknown perf mode '$MODE' (want xml|flow|dav|ws|rss|apps)" >&2; exit 2 ;;
esac

ZIG1="$(resolve_zig1 "${2:-}")" || exit 2
ENTRY="repro/p5m5/perf/$MODE/main.zig"
[ -f "$ENTRY" ] || { echo "error: missing perf driver $ENTRY" >&2; exit 2; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/p5m5_perf.XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT

if ! compile_and_build_safe "$ZIG1" "$ENTRY" "$tmp"; then
  echo "METRIC perf_${MODE} value=0 unit=none threshold=0 FAIL"
  exit 1
fi

out="$(timeout 180 "$tmp/prog" 2>"$tmp/run.err")"
rc=$?
printf '%s\n' "$out"
if [ -s "$tmp/run.err" ]; then
  cat "$tmp/run.err" >&2
fi
if [ "$rc" -ne 0 ]; then
  echo "p5m5_perf: FAIL ($MODE rc=$rc)" >&2
  exit 1
fi
if ! printf '%s\n' "$out" | grep -qE '^METRIC [^ ]+ value=[0-9]+ unit=[^ ]+ threshold=[0-9]+ (PASS|FAIL)$'; then
  echo "p5m5_perf: FAIL ($MODE produced no valid METRIC line)" >&2
  exit 1
fi
if printf '%s\n' "$out" | grep -q ' FAIL$'; then
  echo "p5m5_perf: FAIL ($MODE threshold miss)" >&2
  exit 1
fi
echo "p5m5_perf: PASS ($MODE)"
exit 0
