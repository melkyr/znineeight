#!/usr/bin/env bash
# check_ws_sha1_scope.sh — S7/R9 SHA-1 scope gate.
#
# Asserts:
#   - std_ws imports SHA-1 only from std_crypto (no std_sha1 module/import and
#     no local Sha1 type, sha1* implementation, or SHA-1 round constants);
#   - no std_tls*.zig imports or calls SHA-1 helpers/types/constants
#     (signature-scheme identifier names such as sig_rsa_pkcs1_sha1 are not
#     SHA-1 implementations/call sites);
#   - no std_sha1.zig module exists in the scanned source dir.
# usage: check_ws_sha1_scope.sh [--self-test] [<src_dir>]
#   default <src_dir> = <repo>/sf/src.
#   --self-test runs the fixture dirs beside this script (good passes, bad fail).
set -uo pipefail
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
FIXTURE_DIR="$SCRIPT_DIR/ws_sha1_scope_fixture"

fail() {
  echo "WS SHA1 SCOPE FAIL: $*" >&2
  return 1
}

scan_dir() {
  local dir="$1"
  local ws="$dir/std_ws.zig"
  local rc=0
  [ -d "$dir" ] || { fail "source dir '$dir' not found"; return 1; }
  [ -f "$ws" ] || { fail "missing $ws"; return 1; }
  if [ -e "$dir/std_sha1.zig" ]; then
    fail "std_sha1.zig exists (withdrawn; SHA-1 lives in std_crypto)"
    rc=1
  fi
  if grep -Eq '@import\("std_sha1(\.zig)?"\)' "$ws"; then
    fail "std_ws imports std_sha1"
    rc=1
  fi
  if ! grep -Eq '@import\("std_crypto(\.zig)?"\)' "$ws"; then
    fail "std_ws does not import SHA-1 from std_crypto"
    rc=1
  fi
  if ! grep -Eq '\.sha1(Init|Update|Final)\b|sha1(Init|Update|Final)\b' "$ws"; then
    fail "std_ws does not call std_crypto SHA-1 helpers"
    rc=1
  fi
  if grep -Eq '(^|[^[:alnum:]_])(pub[[:space:]]+)?const[[:space:]]+Sha1[[:space:]]*=' "$ws"; then
    fail "std_ws defines a local Sha1 type"
    rc=1
  fi
  if grep -Eq '^[[:space:]]*(pub[[:space:]]+)?fn[[:space:]]+sha1(Init|Update|Final)[[:space:]]*\(' "$ws"; then
    fail "std_ws defines a local SHA-1 implementation"
    rc=1
  fi
  if grep -Eq '0x67452301|0xEFCDAB89|0x98BADCFE|0x10325476|0xC3D2E1F0' "$ws"; then
    fail "std_ws embeds SHA-1 round constants (local implementation)"
    rc=1
  fi
  local f
  for f in "$dir"/std_tls*.zig; do
    [ -f "$f" ] || continue
    if grep -Eq 'std_sha1|@import\("std_sha1|\.sha1(Init|Update|Final)|(^|[^[:alnum:]_])sha1(Init|Update|Final)[[:space:]]*\(|const[[:space:]]+Sha1[[:space:]]*=|fn[[:space:]]+sha1Block' "$f"; then
      fail "$(basename "$f") imports/calls SHA-1 (TLS must not use SHA-1)"
      rc=1
    fi
  done
  if [ "$rc" -eq 0 ]; then
    echo "WS SHA1 SCOPE OK: $dir"
  fi
  return "$rc"
}

if [ "${1:-}" = "--self-test" ]; then
  self_rc=0
  if scan_dir "$FIXTURE_DIR/good" >/dev/null; then
    echo "PASS fixture/good"
  else
    echo "FAIL fixture/good (expected pass)" >&2
    self_rc=1
  fi
  for bad in bad_std_sha1 bad_local_sha1 bad_constants bad_tls_sha1; do
    if scan_dir "$FIXTURE_DIR/$bad" >/dev/null 2>&1; then
      echo "FAIL fixture/$bad (expected fail)" >&2
      self_rc=1
    else
      echo "PASS fixture/$bad rejected"
    fi
  done
  if [ "$self_rc" -eq 0 ]; then
    echo "WS SHA1 SCOPE SELF-TEST PASS"
  else
    echo "WS SHA1 SCOPE SELF-TEST FAIL" >&2
  fi
  exit "$self_rc"
fi

if [ "$#" -gt 1 ]; then
  echo "usage: check_ws_sha1_scope.sh [--self-test] [<src_dir>]" >&2
  exit 2
fi

if [ "$#" -eq 1 ]; then
  scan_dir "$1"
  exit $?
fi
scan_dir "$ROOT/sf/src"
exit $?
