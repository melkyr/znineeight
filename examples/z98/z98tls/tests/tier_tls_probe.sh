#!/bin/sh
# tier_tls_probe.sh -- focused gate for examples/z98/z98tls (P5-M4B Task 14).
#
# Proves the `z98tls --probe` capability without any live endpoint:
#   - builds z98tls with the seed compiler;
#   - dumps its deterministic ClientHello (--seed/--dump-hello);
#   - rebuilds the two recorded local-server flights (classical fallback and
#     X25519MLKEM768 hybrid) from that ClientHello and verifies the committed
#     tests/fixtures bytes are exactly reproducible;
#   - runs --probe in recorded-transport mode for both flights, in key=value
#     and --json form, and asserts the exact version/group/cert_sig/fallback;
#   - repeats the replay run against a -fsafe build (the shipping mode) and
#     keeps the -ffast build as the supplemental regression;
#   - cross-builds the no-CRT Win9x PE and runs the closed-world import gate.
#
# Live endpoints are operator-only evidence, never a gate. No secrets are
# printed. The fixtures are recorded server flights built by the test-only
# Task 11A pq_fixture (SLH-DSA-SHA2-128f identity); no production signer exists.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m4b_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4b_tlsprobe)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4b_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4b_tlsprobe}"
ENTRY="examples/z98/z98tls/main.zig"
GEN="examples/z98/z98tls/tests/make_fixture.zig"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
GATE="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98tls.exe"
HOST="pq.test"
SEED="305419896"
CLOCK="1800000000"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_tls_probe summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_TLS_PROBE FAIL"
        exit 1
    fi
    echo "TIER_TLS_PROBE PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from the v169 seed (scripts/seed/build_from_seed.sh)"
    exit 1
fi
for tool in cmp gcc timeout diff; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

if [ ! -f "$APP_DIR/main.zig" ]; then
    echo "FAIL: missing app: $APP_DIR/main.zig"
    echo "TIER_TLS_PROBE FAIL"
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/bin_safe" "$OUT/gen" "$OUT/regen" "$OUT/cases"
cd "$ROOT" || exit 1

# --- Build the app and the fixture recorder ---------------------------------
echo "== build z98tls and make_fixture =="
if ! "$ZIG" -ffast -o "$OUT/bin" "$ENTRY" >"$OUT/app.dump.log" 2>&1; then
    fail_case "z98tls zig dump (see $OUT/app.dump.log)"
    tail -30 "$OUT/app.dump.log"
    finish
fi
if ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/z98tls" >"$OUT/app.link.log" 2>&1; then
    fail_case "z98tls native link (see $OUT/app.link.log)"
    tail -30 "$OUT/app.link.log"
    finish
fi
if ! "$ZIG" -ffast -o "$OUT/gen" "$GEN" >"$OUT/gen.dump.log" 2>&1; then
    fail_case "make_fixture zig dump (see $OUT/gen.dump.log)"
    tail -30 "$OUT/gen.dump.log"
    finish
fi
if ! sh "$OUT/gen/build_target.sh" linux "$OUT/gen/make_fixture" >"$OUT/gen.link.log" 2>&1; then
    fail_case "make_fixture native link (see $OUT/gen.link.log)"
    tail -30 "$OUT/gen.link.log"
    finish
fi
pass_case "built z98tls and make_fixture"

# --- Record the fixtures from the app's own ClientHello ---------------------
echo "== record local-server fixtures =="
if ! "$OUT/bin/z98tls" --probe "$HOST" --seed "$SEED" \
    --dump-hello "$OUT/hello.bin" >"$OUT/dump.out" 2>&1; then
    fail_case "ClientHello dump (see $OUT/dump.out)"
    finish
fi
if [ ! -s "$OUT/hello.bin" ]; then
    fail_case "ClientHello dump is empty"
    finish
fi
if ! "$OUT/gen/make_fixture" "$OUT/hello.bin" "$OUT/regen" >"$OUT/gen.out" 2>&1; then
    fail_case "fixture recorder (see $OUT/gen.out)"
    finish
fi
for f in ca_store.bin server_classical.bin server_pq.bin; do
    if [ ! -f "$FIX/$f" ]; then
        fail_case "missing committed fixture: $FIX/$f"
        finish
    fi
    if ! cmp -s "$FIX/$f" "$OUT/regen/$f"; then
        fail_case "committed fixture stale: $f (regenerate with make_fixture)"
    else
        pass_case "fixture byte-identical: $f"
    fi
done

# --- Exact probe output, key=value and --json -------------------------------
echo "== probe outputs =="
PROBE="$OUT/bin/z98tls"

write_kv_expected() {
    cat >"$1" <<EOF
version=TLS1.3
group=$2
cert_sig=slhdsa-sha2-128f
fallback=$3
EOF
}

write_json_expected() {
    cat >"$1" <<EOF
{"version":"TLS1.3","group":"$2","cert_sig":"slhdsa-sha2-128f","fallback":$3}
EOF
}

run_case() {
    name=$1
    expect=$2
    shift 2
    got="$OUT/cases/$name.out"
    if ! "$@" >"$got" 2>"$OUT/cases/$name.err"; then
        fail_case "$name (exit nonzero)"
        return
    fi
    if diff -u "$expect" "$got" >"$OUT/cases/$name.diff" 2>&1; then
        pass_case "$name"
    else
        fail_case "$name (output mismatch)"
        head -20 "$OUT/cases/$name.diff"
    fi
}

COMMON="--probe $HOST --seed $SEED --store $FIX/ca_store.bin --clock $CLOCK"

write_kv_expected "$OUT/cases/classical.kv.exp" "classical" "true"
run_case "classical key=value" "$OUT/cases/classical.kv.exp" \
    "$PROBE" $COMMON --replay "$FIX/server_classical.bin"

write_kv_expected "$OUT/cases/pq.kv.exp" "x25519mlkem768" "false"
run_case "pq hybrid key=value" "$OUT/cases/pq.kv.exp" \
    "$PROBE" $COMMON --replay "$FIX/server_pq.bin"

write_json_expected "$OUT/cases/classical.json.exp" "classical" "true"
run_case "classical --json" "$OUT/cases/classical.json.exp" \
    "$PROBE" $COMMON --replay "$FIX/server_classical.bin" --json

write_json_expected "$OUT/cases/pq.json.exp" "x25519mlkem768" "false"
run_case "pq hybrid --json" "$OUT/cases/pq.json.exp" \
    "$PROBE" $COMMON --replay "$FIX/server_pq.bin" --json

# --- trust mode and failure diagnostics -------------------------------------
echo "== trust mode and alert diagnostics =="
run_case "explicit --trust=ca" "$OUT/cases/classical.kv.exp" \
    "$PROBE" $COMMON --trust=ca --replay "$FIX/server_classical.bin"
run_case "--trust=tofu skips chain trust" "$OUT/cases/classical.kv.exp" \
    "$PROBE" --probe "$HOST" --seed "$SEED" --clock "$CLOCK" --trust=tofu \
    --replay "$FIX/server_classical.bin"
run_case "flag-order --probe --trust=tofu" "$OUT/cases/pq.kv.exp" \
    "$PROBE" --probe --trust=tofu "$HOST" --seed "$SEED" --clock "$CLOCK" \
    --replay "$FIX/server_pq.bin"

run_fail_case() {
    name=$1
    expect=$2
    shift 2
    got="$OUT/cases/$name.out"
    "$@" >"$got" 2>"$OUT/cases/$name.err"
    rc=$?
    if [ "$rc" -eq 0 ]; then
        fail_case "$name (unexpected success)"
        return
    fi
    got_text="$(cat "$got" "$OUT/cases/$name.err" 2>/dev/null)"
    if [ "$rc" -eq 1 ] && [ "$got_text" = "$expect" ]; then
        pass_case "$name"
    else
        fail_case "$name (rc=$rc got '$got_text' want '$expect')"
    fi
}

run_fail_case "default ca rejects unknown issuer" "cert: UnknownIssuer" \
    "$PROBE" --probe "$HOST" --seed "$SEED" --clock "$CLOCK" \
    --replay "$FIX/server_classical.bin"
run_fail_case "invalid --trust is BadArgs" "tls: BadArgs" \
    "$PROBE" $COMMON --trust=bogus --replay "$FIX/server_classical.bin"
printf '\025\003\003\000\002\002\164' >"$OUT/cases/alert116.bin"
run_fail_case "alert diagnostics name certificate_required" \
    "tls: HandshakeFailed alert=certificate_required level=2 code=116 flight=1" \
    "$PROBE" $COMMON --replay "$OUT/cases/alert116.bin"

# --- -fsafe build + replay (shipping safe mode) ----------------------------
echo "== -fsafe build and replay =="
if ! "$ZIG" -fsafe -o "$OUT/bin_safe" "$ENTRY" >"$OUT/app.safe.dump.log" 2>&1; then
    fail_case "z98tls zig dump -fsafe (see $OUT/app.safe.dump.log)"
    tail -30 "$OUT/app.safe.dump.log"
    finish
fi
if ! sh "$OUT/bin_safe/build_target.sh" linux "$OUT/bin_safe/z98tls" >"$OUT/app.safe.link.log" 2>&1; then
    fail_case "z98tls native link -fsafe (see $OUT/app.safe.link.log)"
    tail -30 "$OUT/app.safe.link.log"
    finish
fi
pass_case "built z98tls -fsafe"

PROBE_SAFE="$OUT/bin_safe/z98tls"
run_case "safe classical key=value" "$OUT/cases/classical.kv.exp" \
    "$PROBE_SAFE" $COMMON --replay "$FIX/server_classical.bin"
run_case "safe pq hybrid key=value" "$OUT/cases/pq.kv.exp" \
    "$PROBE_SAFE" $COMMON --replay "$FIX/server_pq.bin"
run_case "safe classical --json" "$OUT/cases/classical.json.exp" \
    "$PROBE_SAFE" $COMMON --replay "$FIX/server_classical.bin" --json
run_case "safe pq hybrid --json" "$OUT/cases/pq.json.exp" \
    "$PROBE_SAFE" $COMMON --replay "$FIX/server_pq.bin" --json

# --- No-CRT Win9x build + import gate ---------------------------------------
echo "== no-CRT Win9x build =="
if ! command -v i686-w64-mingw32-gcc >/dev/null 2>&1 || \
    ! command -v i686-w64-mingw32-objdump >/dev/null 2>&1; then
    fail_case "mingw cross toolchain missing"
    finish
fi
if ! ROOT="$ROOT" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$OUT/cross.log" 2>&1; then
    fail_case "no-CRT cross-build (see $OUT/cross.log)"
    tail -30 "$OUT/cross.log"
    finish
fi
if bash "$GATE" "$EXE" 9x >"$OUT/gate.log" 2>&1; then
    pass_case "Win9x import gate: $(grep -c '^DLL' "$OUT/gate.log") DLLs"
else
    fail_case "Win9x import gate (see $OUT/gate.log)"
    tail -30 "$OUT/gate.log"
fi

finish
