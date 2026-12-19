#!/bin/sh
# tier_common.sh -- focused native gate for examples/z98/common helpers.
#
# Builds and runs the shared helper tests with a seed-built zig1, using
# -fsafe runtime checks:
#   - tls_http_test.zig: https/ipps transport policy, TOFU empty store, pre-2026
#     clock, missing CA root, recorded MockHttp response, and repeated-open
#     TLS connection-slot lifetime reuse (no live external network);
#   - text_fold_test.zig: ASCII display fold, combining-mark drop, CP1252
#     clipboard fold, and once-per-session unmapped counting;
#   - pixel_source_test.zig: streaming P5/P6 PNM PixelSource rows;
#   - cred_test.zig: CredentialSlot save/load/forget, CRC rollback, redaction,
#     oversized slots, and a full 2 KB token round-trip;
#   - ui_settings_test.zig: theme/grid save/load defaults, exact body format,
#     512-byte cap, CRC rejection, and solarized/white round-trips. It builds
#     against a target-neutral gfx.Theme stub so it stays native.
#   - ui_replay_test.zig: shared 14-field event parser and raw -> UiEvent map,
#     plus ui_settings/ui_geom theme/grid wiring. Same gfx stub as settings.
#   - cli_test.zig: shared eq/argAt/parseU32 primitives (argv alpha/beta);
#   - ini_test.zig: shared nextLine/splitKeyValue/sectionName INI helpers.
#   - app_boot_test.zig: shared copy clamp, platform joinPath, dirOf,
#     moduleBase, and crash-path naming/overflow retention.
#   - image_common_test.zig: shared sniff/decode dispatch, PNG/JPEG dims,
#     ceil scaled dims, FIT/FILL compose scratch, and scaled max-pixel test.
#   - file_read_test.zig: shared fixed-buffer readWhole/readExact truncation,
#     exact/oversized/missing status, and len semantics.
#   - tofu_pins_test.zig: shared TOFU pin store add/find/save/load, shaEquals,
#     host/entry caps, exact banner output, and malformed-line rejection.
#   - tls_conn_test.zig: shared raw TLS connector timeouts and seed derivation.
#
# No live network, no TLS handshake, no host-clock mutation, no Windows/Wine
# requirement. ui_gfx is Windows-only and lives in tier_ui_gfx.sh.
#
# Env: ZIG  v176 seed-built zig1_5_clean (default /tmp/p5m4d_t14b_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4d_t15a_common)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4d_t15a_common}"
TLS_TEST="examples/z98/common/tests/tls_http_test.zig"
TEXT_TEST="examples/z98/common/tests/text_fold_test.zig"
PIXEL_TEST="examples/z98/common/tests/pixel_source_test.zig"
CRED_TEST="examples/z98/common/tests/cred_test.zig"
SETTINGS_TEST="examples/z98/common/tests/ui_settings_test.zig"
REPLAY_TEST="examples/z98/common/tests/ui_replay_test.zig"
CLI_TEST="examples/z98/common/tests/cli_test.zig"
INI_TEST="examples/z98/common/tests/ini_test.zig"
APP_BOOT_TEST="examples/z98/common/tests/app_boot_test.zig"
IMAGE_TEST="examples/z98/common/tests/image_common_test.zig"
FILE_READ_TEST="examples/z98/common/tests/file_read_test.zig"
TOFU_TEST="examples/z98/common/tests/tofu_pins_test.zig"
TLS_CONN_TEST="examples/z98/common/tests/tls_conn_test.zig"
SETTINGS_STUB="examples/z98/common/tests/stubs"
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
    echo "      build it from the seed: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4d_t14b_work"
    exit 1
fi
for tool in sh grep; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/tls" "$OUT/text" "$OUT/pixel" "$OUT/cred" "$OUT/settings" "$OUT/replay" "$OUT/cli" "$OUT/ini" "$OUT/app_boot" "$OUT/image" "$OUT/file_read" "$OUT/tofu" "$OUT/tls_conn" "$OUT/work"
cd "$ROOT" || exit 1

echo "== build tls_http_test =="
if ! "$ZIG" -fsafe -o "$OUT/tls" "$TLS_TEST" >"$OUT/tls.zig.log" 2>&1; then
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
    pass_case "tls_http_test: https/ipps policy, TOFU empty store, clock, root store, MockHttp"
else
    fail_case "tls_http_test assertions (see $OUT/tls.out)"
    sed 's/^/       /' "$OUT/tls.out" | head -60
fi

echo "== build text_fold_test =="
if ! "$ZIG" -fsafe -o "$OUT/text" "$TEXT_TEST" >"$OUT/text.zig.log" 2>&1; then
    fail_case "text_fold_test zig compile (see $OUT/text.zig.log)"
    tail -40 "$OUT/text.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/text/build_target.sh" linux "$OUT/text/text_fold_test" >"$OUT/text.link.log" 2>&1; then
    fail_case "text_fold_test native link (see $OUT/text.link.log)"
    tail -40 "$OUT/text.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/text/text_fold_test" >"$OUT/text.out" 2>&1 \
    && grep -Fxq "text_fold_test ok" "$OUT/text.out"; then
    pass_case "text_fold_test: ASCII/CP1252 fold, combining drop, unmapped once"
else
    fail_case "text_fold_test assertions (see $OUT/text.out)"
    sed 's/^/       /' "$OUT/text.out" | head -60
fi

echo "== build pixel_source_test =="
if ! "$ZIG" -fsafe -o "$OUT/pixel" "$PIXEL_TEST" >"$OUT/pixel.zig.log" 2>&1; then
    fail_case "pixel_source_test zig compile (see $OUT/pixel.zig.log)"
    tail -40 "$OUT/pixel.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/pixel/build_target.sh" linux "$OUT/pixel/pixel_source_test" >"$OUT/pixel.link.log" 2>&1; then
    fail_case "pixel_source_test native link (see $OUT/pixel.link.log)"
    tail -40 "$OUT/pixel.link.log" | sed 's/^/       /'
    finish
fi
if ( cd "$OUT/work" && "$OUT/pixel/pixel_source_test" ) >"$OUT/pixel.out" 2>&1 \
    && grep -Fxq "pixel_source_test ok" "$OUT/pixel.out"; then
    pass_case "pixel_source_test: P5/P6 PNM size/rows/scale/comment/truncation"
else
    fail_case "pixel_source_test assertions (see $OUT/pixel.out)"
    sed 's/^/       /' "$OUT/pixel.out" | head -60
fi

echo "== build cred_test =="
if ! "$ZIG" -fsafe -o "$OUT/cred" "$CRED_TEST" >"$OUT/cred.zig.log" 2>&1; then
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

echo "== build ui_settings_test =="
if ! "$ZIG" -fsafe -I "$SETTINGS_STUB" -o "$OUT/settings" "$SETTINGS_TEST" >"$OUT/settings.zig.log" 2>&1; then
    fail_case "ui_settings_test zig compile (see $OUT/settings.zig.log)"
    tail -40 "$OUT/settings.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/settings/build_target.sh" linux "$OUT/settings/ui_settings_test" >"$OUT/settings.link.log" 2>&1; then
    fail_case "ui_settings_test native link (see $OUT/settings.link.log)"
    tail -40 "$OUT/settings.link.log" | sed 's/^/       /'
    finish
fi
if ( cd "$OUT/work" && "$OUT/settings/ui_settings_test" ) >"$OUT/settings.out" 2>&1 \
    && grep -Fxq "ui_settings_test ok" "$OUT/settings.out"; then
    pass_case "ui_settings_test: theme/grid defaults, body format, cap, CRC, round-trip"
else
    fail_case "ui_settings_test assertions (see $OUT/settings.out)"
    sed 's/^/       /' "$OUT/settings.out" | head -60
fi

echo "== build ui_replay_test =="
if ! "$ZIG" -fsafe -I "$SETTINGS_STUB" -o "$OUT/replay" "$REPLAY_TEST" >"$OUT/replay.zig.log" 2>&1; then
    fail_case "ui_replay_test zig compile (see $OUT/replay.zig.log)"
    tail -40 "$OUT/replay.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/replay/build_target.sh" linux "$OUT/replay/ui_replay_test" >"$OUT/replay.link.log" 2>&1; then
    fail_case "ui_replay_test native link (see $OUT/replay.link.log)"
    tail -40 "$OUT/replay.link.log" | sed 's/^/       /'
    finish
fi
if ( cd "$OUT/work" && "$OUT/replay/ui_replay_test" ) >"$OUT/replay.out" 2>&1 \
    && grep -Fxq "ui_replay_test ok" "$OUT/replay.out"; then
    pass_case "ui_replay_test: 14-field parse, raw map, settings/geometry wiring"
else
    fail_case "ui_replay_test assertions (see $OUT/replay.out)"
    sed 's/^/       /' "$OUT/replay.out" | head -60
fi

echo "== build cli_test =="
if ! "$ZIG" -fsafe -o "$OUT/cli" "$CLI_TEST" >"$OUT/cli.zig.log" 2>&1; then
    fail_case "cli_test zig compile (see $OUT/cli.zig.log)"
    tail -40 "$OUT/cli.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/cli/build_target.sh" linux "$OUT/cli/cli_test" >"$OUT/cli.link.log" 2>&1; then
    fail_case "cli_test native link (see $OUT/cli.link.log)"
    tail -40 "$OUT/cli.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/cli/cli_test" alpha beta >"$OUT/cli.out" 2>&1 \
    && grep -Fxq "cli_test ok" "$OUT/cli.out"; then
    pass_case "cli_test: eq/argAt/parseU32 primitives"
else
    fail_case "cli_test assertions (see $OUT/cli.out)"
    sed 's/^/       /' "$OUT/cli.out" | head -60
fi

echo "== build ini_test =="
if ! "$ZIG" -fsafe -o "$OUT/ini" "$INI_TEST" >"$OUT/ini.zig.log" 2>&1; then
    fail_case "ini_test zig compile (see $OUT/ini.zig.log)"
    tail -40 "$OUT/ini.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/ini/build_target.sh" linux "$OUT/ini/ini_test" >"$OUT/ini.link.log" 2>&1; then
    fail_case "ini_test native link (see $OUT/ini.link.log)"
    tail -40 "$OUT/ini.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/ini/ini_test" >"$OUT/ini.out" 2>&1 \
    && grep -Fxq "ini_test ok" "$OUT/ini.out"; then
    pass_case "ini_test: nextLine/splitKeyValue/sectionName"
else
    fail_case "ini_test assertions (see $OUT/ini.out)"
    sed 's/^/       /' "$OUT/ini.out" | head -60
fi

echo "== build app_boot_test =="
if ! "$ZIG" -fsafe -o "$OUT/app_boot" "$APP_BOOT_TEST" >"$OUT/app_boot.zig.log" 2>&1; then
    fail_case "app_boot_test zig compile (see $OUT/app_boot.zig.log)"
    tail -40 "$OUT/app_boot.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/app_boot/build_target.sh" linux "$OUT/app_boot/app_boot_test" >"$OUT/app_boot.link.log" 2>&1; then
    fail_case "app_boot_test native link (see $OUT/app_boot.link.log)"
    tail -40 "$OUT/app_boot.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/app_boot/app_boot_test" >"$OUT/app_boot.out" 2>&1 \
    && grep -Fxq "app_boot_test ok" "$OUT/app_boot.out"; then
    pass_case "app_boot_test: copy clamp, joinPath, dirOf, moduleBase, crash paths"
else
    fail_case "app_boot_test assertions (see $OUT/app_boot.out)"
    sed 's/^/       /' "$OUT/app_boot.out" | head -60
fi

echo "== build image_common_test =="
if ! "$ZIG" -fsafe -o "$OUT/image" "$IMAGE_TEST" >"$OUT/image.zig.log" 2>&1; then
    fail_case "image_common_test zig compile (see $OUT/image.zig.log)"
    tail -40 "$OUT/image.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/image/build_target.sh" linux "$OUT/image/image_common_test" >"$OUT/image.link.log" 2>&1; then
    fail_case "image_common_test native link (see $OUT/image.link.log)"
    tail -40 "$OUT/image.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/image/image_common_test" >"$OUT/image.out" 2>&1 \
    && grep -Fxq "image_common_test ok" "$OUT/image.out"; then
    pass_case "image_common_test: decode dispatch, dims, scale, compose, max-px"
else
    fail_case "image_common_test assertions (see $OUT/image.out)"
    sed 's/^/       /' "$OUT/image.out" | head -60
fi

echo "== build file_read_test =="
if ! "$ZIG" -fsafe -o "$OUT/file_read" "$FILE_READ_TEST" >"$OUT/file_read.zig.log" 2>&1; then
    fail_case "file_read_test zig compile (see $OUT/file_read.zig.log)"
    tail -40 "$OUT/file_read.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/file_read/build_target.sh" linux "$OUT/file_read/file_read_test" >"$OUT/file_read.link.log" 2>&1; then
    fail_case "file_read_test native link (see $OUT/file_read.link.log)"
    tail -40 "$OUT/file_read.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/file_read/file_read_test" >"$OUT/file_read.out" 2>&1 \
    && grep -Fxq "file_read_test ok" "$OUT/file_read.out"; then
    pass_case "file_read_test: readWhole truncation, exact/oversized/missing"
else
    fail_case "file_read_test assertions (see $OUT/file_read.out)"
    sed 's/^/       /' "$OUT/file_read.out" | head -60
fi

echo "== build tofu_pins_test =="
if ! "$ZIG" -fsafe -o "$OUT/tofu" "$TOFU_TEST" >"$OUT/tofu.zig.log" 2>&1; then
    fail_case "tofu_pins_test zig compile (see $OUT/tofu.zig.log)"
    tail -40 "$OUT/tofu.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/tofu/build_target.sh" linux "$OUT/tofu/tofu_pins_test" >"$OUT/tofu.link.log" 2>&1; then
    fail_case "tofu_pins_test native link (see $OUT/tofu.link.log)"
    tail -40 "$OUT/tofu.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/tofu/tofu_pins_test" >"$OUT/tofu.out" 2>&1 \
    && grep -Fxq "tofu_pins_test ok" "$OUT/tofu.out"; then
    pass_case "tofu_pins_test: pin store add/find/save/load, shaEquals, caps"
else
    fail_case "tofu_pins_test assertions (see $OUT/tofu.out)"
    sed 's/^/       /' "$OUT/tofu.out" | head -60
fi

echo "== build tls_conn_test =="
if ! "$ZIG" -fsafe -o "$OUT/tls_conn" "$TLS_CONN_TEST" >"$OUT/tls_conn.zig.log" 2>&1; then
    fail_case "tls_conn_test zig compile (see $OUT/tls_conn.zig.log)"
    tail -40 "$OUT/tls_conn.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/tls_conn/build_target.sh" linux "$OUT/tls_conn/tls_conn_test" >"$OUT/tls_conn.link.log" 2>&1; then
    fail_case "tls_conn_test native link (see $OUT/tls_conn.link.log)"
    tail -40 "$OUT/tls_conn.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/tls_conn/tls_conn_test" >"$OUT/tls_conn.out" 2>&1 \
    && grep -Fxq "tls_conn_test ok" "$OUT/tls_conn.out"; then
    pass_case "tls_conn_test: shared TLS connector timeouts and seed derivation"
else
    fail_case "tls_conn_test assertions (see $OUT/tls_conn.out)"
    sed 's/^/       /' "$OUT/tls_conn.out" | head -60
fi

finish
