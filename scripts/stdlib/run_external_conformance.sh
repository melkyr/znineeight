#!/usr/bin/env bash
# run_external_conformance.sh — P5M5 external conformance operator hook (G3/R14).
#
# usage: scripts/stdlib/run_external_conformance.sh <xmltest|autobahn|litmus>
#
# Env:
#   Z98_XMLTEST_DIR   xmltest/W3C XML conformance corpus directory
#   Z98_AUTOBAHN_DIR  recorded Autobahn frame-stream corpus directory
#   Z98_LITMUS_DIR    litmus corpus/runner directory (wins over URL)
#   Z98_LITMUS_URL    optional litmus corpus URL (fetch fallback when DIR absent)
#
# Contract:
#   - prints `CASE <id> PASS|FAIL` per case and `SUITE <name> cases=<n> fail=<n>`
#   - missing corpus prints `SKIP <suite>: corpus not present` and exits 0
#   - present-but-failing exits 1
#   CI treats SKIP as report-only; the operator gate requires all three suites
#   present and passing. No unlicensed suite is vendored in this repo.
#
# Corpus layouts:
#   xmltest : optional manifest.tsv lines `id<TAB>accept|reject|any<TAB>file`
#             else xmlconf.xml catalog (TEST URI/TYPE) else *.xml discovery.
#   autobahn: optional manifest.tsv lines `id<TAB>expect<TAB>file[<TAB>mode]`
#             where mode is `server` (default, client_side parser) or `client`;
#             expect = ok|protocol|utf8|too_large|malformed|any|...;
#             else *.wsbin/*.bin/*.dat discovery (default expect ok).
#   litmus  : optional manifest.tsv lines `id<TAB>pass|fail<TAB>command`;
#             else runs an operator-provided executable (`run.sh` or `litmus`)
#             and parses its output if it emits CASE lines, otherwise treats
#             its exit status as the single suite CASE result.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT" || exit 2
# shellcheck source=p5m5_common.sh
source "$SCRIPT_DIR/p5m5_common.sh"

if [ "$#" -ne 1 ]; then
  echo "usage: run_external_conformance.sh <xmltest|autobahn|litmus>" >&2
  exit 2
fi
SUITE="$1"
case "$SUITE" in
  xmltest|autobahn|litmus) ;;
  *) echo "error: unknown suite '$SUITE' (want xmltest|autobahn|litmus)" >&2; exit 2 ;;
esac

SKIP_MSG="SKIP $SUITE: corpus not present"
EMPTY_MSG=""
WORK="$(mktemp -d "${TMPDIR:-/tmp}/z98_extconf.XXXXXX")" || exit 2
trap 'rm -rf "$WORK"' EXIT

fail_layout() {
  echo "CASE ${SUITE}-layout FAIL"
  echo "SUITE $SUITE cases=1 fail=1"
  exit 1
}

dir_nonempty() {
  [ -d "$1" ] && [ -n "$(find "$1" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]
}

ZIG1=""
RUNNER=""
ensure_runner() {
  local entry="$1" tag="$2"
  if [ -z "$ZIG1" ]; then
    ZIG1="$(resolve_zig1)" || fail_layout
  fi
  if [ -z "$RUNNER" ]; then
    if ! compile_and_build_safe "$ZIG1" "$entry" "$WORK/runner_$tag" >/dev/null 2>&1; then
      fail_layout
    fi
    RUNNER="$WORK/runner_$tag/prog"
  fi
}

# --- suite dirs -------------------------------------------------------------
if [ "$SUITE" = litmus ]; then
  DIR=""
  if [ -n "${Z98_LITMUS_DIR:-}" ] && [ -d "${Z98_LITMUS_DIR}" ]; then
    DIR="${Z98_LITMUS_DIR}"
  elif [ -n "${Z98_LITMUS_DIR:-}" ]; then
    : # DIR was supplied but does not exist; DIR wins -> corpus not present
  elif [ -n "${Z98_LITMUS_URL:-}" ]; then
    URL="${Z98_LITMUS_URL}"
    got="$WORK/litmus_corpus"
    if [ -d "$URL" ]; then
      DIR="$URL"
    else
      fetch_ok=0
      if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$URL" -o "$got" 2>/dev/null && fetch_ok=1
      elif command -v wget >/dev/null 2>&1; then
        wget -qO "$got" "$URL" 2>/dev/null && fetch_ok=1
      fi
      if [ "$fetch_ok" -ne 1 ] || [ ! -s "$got" ]; then
        echo "CASE litmus-corpus FAIL"
        echo "SUITE litmus cases=1 fail=1"
        exit 1
      fi
      mkdir -p "$WORK/litmus_dir"
      if tar -tf "$got" >/dev/null 2>&1; then
        tar -xf "$got" -C "$WORK/litmus_dir" || { echo "CASE litmus-corpus FAIL"; echo "SUITE litmus cases=1 fail=1"; exit 1; }
      elif command -v unzip >/dev/null 2>&1 && unzip -t "$got" >/dev/null 2>&1; then
        unzip -q "$got" -d "$WORK/litmus_dir" || { echo "CASE litmus-corpus FAIL"; echo "SUITE litmus cases=1 fail=1"; exit 1; }
      else
        cp "$got" "$WORK/litmus_dir/corpus.bin"
      fi
      DIR="$WORK/litmus_dir"
    fi
  fi
  if [ -z "$DIR" ] || ! dir_nonempty "$DIR"; then
    echo "$SKIP_MSG"
    exit 0
  fi
else
  case "$SUITE" in
    xmltest) DIR="${Z98_XMLTEST_DIR:-}" ;;
    autobahn) DIR="${Z98_AUTOBAHN_DIR:-}" ;;
  esac
  if [ -z "$DIR" ] || [ ! -d "$DIR" ]; then
    echo "$SKIP_MSG"
    exit 0
  fi
  if ! dir_nonempty "$DIR"; then
    echo "$SKIP_MSG"
    exit 0
  fi
fi

# ===========================================================================
# xmltest
# ===========================================================================
if [ "$SUITE" = xmltest ]; then
  cases=0; fail=0
  check_xml_file() {
    local id="$1" expect="$2" f="$3"
    local out="" pass=0
    if [ -f "$f" ]; then
      out="$("$RUNNER" "$f" 2>/dev/null)"
    else
      out="READ_ERROR"
    fi
    case "$expect" in
      any) pass=1 ;;
      accept|valid|invalid|ok|pass)
        [ "$out" = "OK" ] && pass=1 || pass=0 ;;
      reject|malformed|not-wf|notwf|error|fail)
        [ "$out" != "OK" ] && [ "$out" != "READ_ERROR" ] && [ -n "$out" ] && pass=1 || pass=0 ;;
      *) [ "$out" = "OK" ] && pass=1 || pass=0 ;;
    esac
    cases=$((cases + 1))
    if [ "$pass" -eq 1 ]; then
      echo "CASE $id PASS"
    else
      fail=$((fail + 1))
      echo "CASE $id FAIL"
    fi
  }

  if [ -f "$DIR/manifest.tsv" ]; then
    ensure_runner repro/p5m5/xml/conformance_runner.zig xml
    while IFS=$'\t' read -r id expect rel || [ -n "${id:-}" ]; do
      id="${id%$'\r'}"; expect="${expect%$'\r'}"; rel="${rel%$'\r'}"
      case "$id" in ''|'#'*) continue ;; esac
      [ -n "$rel" ] || rel="$expect"
      case "$rel" in /*) f="$rel" ;; *) f="$DIR/$rel" ;; esac
      check_xml_file "$id" "$expect" "$f"
    done < "$DIR/manifest.tsv"
  else
    catalog=""
    for c in "$DIR/xmlconf.xml" "$DIR/xmltest.xml" "$DIR/testcases.xml"; do
      if [ -f "$c" ]; then catalog="$c"; break; fi
    done
    if [ -n "$catalog" ] && command -v python3 >/dev/null 2>&1; then
      ensure_runner repro/p5m5/xml/conformance_runner.zig xml
      catdir="$(dirname "$catalog")"
      while IFS=$'\t' read -r uri typ; do
        [ -n "$uri" ] || continue
        f="$DIR/$uri"
        if [ ! -f "$f" ] && [ -f "$catdir/$uri" ]; then f="$catdir/$uri"; fi
        case "$typ" in
          not-wf|notwf) expect=reject ;;
          valid|invalid) expect=accept ;;
          error) expect=any ;;
          *) expect=accept ;;
        esac
        check_xml_file "$uri" "$expect" "$f"
      done < <(python3 - "$catalog" <<'PY'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    sys.exit(0)
for el in root.iter():
    tag = el.tag.split('}')[-1]
    if tag == 'TEST':
        uri = el.attrib.get('URI', '')
        typ = el.attrib.get('TYPE', '')
        if uri:
            print(f"{uri}\t{typ}")
PY
)
    else
      ensure_runner repro/p5m5/xml/conformance_runner.zig xml
      while IFS= read -r f; do
        rel="${f#$DIR/}"
        case "$rel" in
          *not-wf*|*notwf*|*bad*|*malformed*|*negative*) expect=reject ;;
          *) expect=accept ;;
        esac
        check_xml_file "$rel" "$expect" "$f"
      done < <(find "$DIR" -type f -name '*.xml' ! -name 'xmlconf.xml' ! -name 'xmltest.xml' ! -name 'testcases.xml' | LC_ALL=C sort)
    fi
  fi
  if [ "$cases" -eq 0 ]; then
    echo "CASE xmltest-layout FAIL"
    echo "SUITE xmltest cases=1 fail=1"
    exit 1
  fi
  echo "SUITE xmltest cases=$cases fail=$fail"
  [ "$fail" -eq 0 ] && exit 0 || exit 1
fi

# ===========================================================================
# autobahn (recorded frame-stream replay; no live network in CI)
# ===========================================================================
if [ "$SUITE" = autobahn ]; then
  cases=0; fail=0
  check_ws_file() {
    local id="$1" expect="$2" f="$3" mode="${4:-server}"
    local cs="1" out="" want="OK" pass=0
    case "$mode" in
      client|0) cs="0" ;;
      *) cs="1" ;;
    esac
    case "$expect" in
      any) want="ANY" ;;
      accept|ok|pass|valid) want="OK" ;;
      protocol|protocolerror|protocol_error) want="ProtocolError" ;;
      utf8|utf8error|utf8_error) want="Utf8Error" ;;
      too_large|toolarge|too-large) want="TooLarge" ;;
      malformed) want="Malformed" ;;
      badaccept|bad_accept) want="BadAccept" ;;
      closed) want="Closed" ;;
      ok_client) cs="0"; want="OK" ;;
      protocol_client) cs="0"; want="ProtocolError" ;;
      *) want="$expect" ;;
    esac
    if [ -f "$f" ]; then
      out="$("$RUNNER" "$f" "$cs" 2>/dev/null)"
    else
      out="READ_ERROR"
    fi
    if [ "$want" = "ANY" ]; then
      [ "$out" != "READ_ERROR" ] && [ -n "$out" ] && pass=1 || pass=0
    else
      [ "$out" = "$want" ] && pass=1 || pass=0
    fi
    cases=$((cases + 1))
    if [ "$pass" -eq 1 ]; then
      echo "CASE $id PASS"
    else
      fail=$((fail + 1))
      echo "CASE $id FAIL"
    fi
  }

  ensure_runner repro/p5m5/ws/conformance_runner.zig ws
  if [ -f "$DIR/manifest.tsv" ]; then
    while IFS=$'\t' read -r id expect rel mode || [ -n "${id:-}" ]; do
      id="${id%$'\r'}"; expect="${expect%$'\r'}"; rel="${rel%$'\r'}"; mode="${mode%$'\r'}"
      case "$id" in ''|'#'*) continue ;; esac
      [ -n "$rel" ] || rel="$expect"
      case "$rel" in /*) f="$rel" ;; *) f="$DIR/$rel" ;; esac
      check_ws_file "$id" "$expect" "$f" "${mode:-server}"
    done < "$DIR/manifest.tsv"
  else
    while IFS= read -r f; do
      rel="${f#$DIR/}"
      case "$rel" in
        *protocol*fail*|*bad*|*negative*) expect=protocol ;;
        *utf8*fail*) expect=utf8 ;;
        *too_large*|*toolarge*) expect=too_large ;;
        *) expect=accept ;;
      esac
      check_ws_file "$rel" "$expect" "$f" server
    done < <(find "$DIR" -type f \( -name '*.wsbin' -o -name '*.bin' -o -name '*.dat' -o -name '*.ws' \) | LC_ALL=C sort)
  fi
  if [ "$cases" -eq 0 ]; then
    echo "CASE autobahn-layout FAIL"
    echo "SUITE autobahn cases=1 fail=1"
    exit 1
  fi
  echo "SUITE autobahn cases=$cases fail=$fail"
  [ "$fail" -eq 0 ] && exit 0 || exit 1
fi

# ===========================================================================
# litmus (operator-provided runner/command hook)
# ===========================================================================
cases=0; fail=0
if [ -f "$DIR/manifest.tsv" ]; then
  while IFS=$'\t' read -r id expect cmd || [ -n "${id:-}" ]; do
    id="${id%$'\r'}"; expect="${expect%$'\r'}"; cmd="${cmd%$'\r'}"
    case "$id" in ''|'#'*) continue ;; esac
    case "$cmd" in /*) exe="$cmd" ;; *) exe="$DIR/$cmd" ;; esac
    pass=0
    if [ -x "$exe" ]; then
      if [ -n "${Z98_LITMUS_URL:-}" ]; then
        ( cd "$DIR" && "$exe" "$Z98_LITMUS_URL" ) >/dev/null 2>&1
      else
        ( cd "$DIR" && "$exe" ) >/dev/null 2>&1
      fi
      rc=$?
      case "$expect" in
        fail|reject) [ "$rc" -ne 0 ] && pass=1 || pass=0 ;;
        *) [ "$rc" -eq 0 ] && pass=1 || pass=0 ;;
      esac
    fi
    cases=$((cases + 1))
    if [ "$pass" -eq 1 ]; then echo "CASE $id PASS"; else fail=$((fail + 1)); echo "CASE $id FAIL"; fi
  done < "$DIR/manifest.tsv"
else
  RUNCMD=""
  if [ -x "$DIR/run.sh" ]; then
    RUNCMD="$DIR/run.sh"
  elif [ -x "$DIR/litmus" ]; then
    RUNCMD="$DIR/litmus"
  else
    cand="$(find "$DIR" -maxdepth 3 -type f -name litmus -perm -u+x 2>/dev/null | LC_ALL=C sort | head -n 1)"
    [ -n "$cand" ] && RUNCMD="$cand"
  fi
  if [ -z "$RUNCMD" ]; then
    echo "CASE litmus-layout FAIL"
    echo "SUITE litmus cases=1 fail=1"
    exit 1
  fi
  out="$WORK/litmus.out"
  if [ -n "${Z98_LITMUS_URL:-}" ]; then
    ( cd "$DIR" && "$RUNCMD" "$Z98_LITMUS_URL" ) >"$out" 2>"$WORK/litmus.err"
  else
    ( cd "$DIR" && "$RUNCMD" ) >"$out" 2>"$WORK/litmus.err"
  fi
  rc=$?
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in
      "CASE "*" PASS"|"CASE "*" FAIL")
        id="${line#CASE }"
        status="${id##* }"
        id="${id% *}"
        cases=$((cases + 1))
        if [ "$status" = "PASS" ]; then
          echo "CASE $id PASS"
        else
          fail=$((fail + 1))
          echo "CASE $id FAIL"
        fi
        ;;
    esac
  done < "$out"
  if [ "$cases" -eq 0 ]; then
    cases=1
    if [ "$rc" -eq 0 ]; then
      echo "CASE litmus PASS"
    else
      fail=1
      echo "CASE litmus FAIL"
    fi
  elif [ "$rc" -ne 0 ] && [ "$fail" -eq 0 ]; then
    cases=$((cases + 1)); fail=1
    echo "CASE litmus-runner FAIL"
  fi
fi
if [ "$cases" -eq 0 ]; then
  echo "CASE litmus-layout FAIL"
  echo "SUITE litmus cases=1 fail=1"
  exit 1
fi
echo "SUITE litmus cases=$cases fail=$fail"
[ "$fail" -eq 0 ] && exit 0 || exit 1
