#!/bin/sh
# tier_common.sh -- focused native gate for examples/z98/common helpers.
#
# Builds and runs the shared helper tests with a seed-built zig1:
#   - tls_http_test.zig: https-only transport policy, pre-2026 clock, missing
#     root store, and a recorded MockHttp response (no live network);
#   - cred_test.zig: CredentialSlot save/load/forget, CRC rollback, redaction,
#     oversized slots, and a full 2 KB token round-trip.
#
# No live network, no TLS handshake, no host-clock mutation, no Windows/Wine
# requirement.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m4c_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4c_common)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4c_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4c_common}"
TLS_TEST="examples/z98/common/tests/tls_http_test.zig"
CRED_TEST="examples/z98/common/tests/cred_test.zig"
TLS_FIXTURE="examples/z98/common/tests/fixtures/mock_get.http"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_common summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_COMMON FAIL"
        exit 1
    fi
    echo "TIER_COMMON PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from the seed: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4c_work"
    exit 1
fi
for tool in sh grep; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/tls" "$OUT/cred" "$OUT/work"
cd "$ROOT" || exit 1

echo "== build tls_http_test =="
if ! "$ZIG" -ffast -o "$OUT/tls" "$TLS_TEST" >"$OUT/tls.zig.log" 2>&1; then
    fail_case "tls_http_test zig compile (see $OUT/tls.zig.log)"
    tail -40 "$OUT/tls.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/tls/build_target.sh" linux "$OUT/tls/tls_http_test" >"$OUT/tls.link.log" 2>&1; then
    fail_case "tls_http_test native link (see $OUT/tls.link.log)"
    tail -40 "$OUT/tls.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/tls/tls_http_test" "$TLS_FIXTURE" >"$OUT/tls.out" 2>&1 \
    && grep -Fxq "tls_http_test ok" "$OUT/tls.out"; then
    pass_case "tls_http_test: https policy, clock, root store, MockHttp"
else
    fail_case "tls_http_test assertions (see $OUT/tls.out)"
    sed 's/^/       /' "$OUT/tls.out" | head -60
fi

echo "== build cred_test =="
if ! "$ZIG" -ffast -o "$OUT/cred" "$CRED_TEST" >"$OUT/cred.zig.log" 2>&1; then
    fail_case "cred_test zig compile (see $OUT/cred.zig.log)"
    tail -40 "$OUT/cred.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/cred/build_target.sh" linux "$OUT/cred/cred_test" >"$OUT/cred.link.log" 2>&1; then
    fail_case "cred_test native link (see $OUT/cred.link.log)"
    tail -40 "$OUT/cred.link.log" | sed 's/^/       /'
    finish
fi
if ( cd "$OUT/work" && "$OUT/cred/cred_test" ) >"$OUT/cred.out" 2>&1; then
    pass_case "cred_test: save/load/forget, CRC, redaction, 2 KB"
else
    fail_case "cred_test assertions (see $OUT/cred.out)"
    sed 's/^/       /' "$OUT/cred.out" | head -60
fi

finish
