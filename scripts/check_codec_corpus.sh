#!/usr/bin/env bash
# check_codec_corpus.sh — verify the committed codec fixture manifest and
# deterministic decode paths.
#
# Usage:
#   [ZIG=/path/to/seed/zig1_5_clean] bash scripts/check_codec_corpus.sh
#
# Checks:
#   1. every manifest entry matches its SHA-256 (sha256sum -c);
#   2. the manifest path set is LC_ALL=C sorted and covers exactly all tracked
#      files under the listed codec fixture roots plus the committed reference
#      vectors under scripts/fixtures/codec_corpus/;
#   3. existing fixture/tier commands deterministically decode the corpus:
#      - scripts/stdlib/run_fixtures.sh over the 7 zstd + 2 lz4 + 8 deflate
#        fixture dirs (3x byte-identical stdout vs committed goldens);
#      - scripts/stdlib/run_crosscheck.sh std_zstd std_lz4 (Z98 == C89 ref ==
#        committed vector expected);
#   4. the committed reference vectors decode deterministically:
#      - zstd via the existing examples/z98/z9zstddecomp CLI (2x == expected);
#      - lz4 compressed input matches the crosscheck vector and its decoded
#        bytes are verified via the committed C89 std_lz4 reference;
#      - deflate zlib vector decodes via Python's zlib (2x == expected).
# No network/external fetch is used.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

ZIG="${ZIG:-/tmp/p5post_v179/zig1_5_clean}"
if [ ! -x "$ZIG" ]; then
    echo "FAIL: seed-built compiler not found/executable: $ZIG" >&2
    echo "      set ZIG=/path/to/zig1_5_clean" >&2
    exit 2
fi

MANIFEST="scripts/fixtures/codec_corpus.sha256"
ROOT_LIST="
examples/z98/z9play/testdata
examples/z98/z9torr/testdata
examples/z98/z9zstddecomp
repro/mi_matrix/stdlib_zstd_basic_xmod
repro/mi_matrix/stdlib_zstd_cross_xmod
repro/mi_matrix/stdlib_zstd_dict_basic_xmod
repro/mi_matrix/stdlib_zstd_dict_entropy_xmod
repro/mi_matrix/stdlib_zstd_dict_hist_xmod
repro/mi_matrix/stdlib_zstd_dict_mismatch_xmod
repro/mi_matrix/stdlib_zstd_dict_raw_xmod
repro/mi_matrix/stdlib_lz4_basic_xmod
repro/mi_matrix/stdlib_lz4_cross_xmod
repro/mi_matrix/stdlib_deflate_corrupt_xmod
repro/mi_matrix/stdlib_deflate_dynamic_xmod
repro/mi_matrix/stdlib_deflate_gzip_xmod
repro/mi_matrix/stdlib_deflate_multiblock_xmod
repro/mi_matrix/stdlib_deflate_raw_xmod
repro/mi_matrix/stdlib_deflate_toosmall_xmod
repro/mi_matrix/stdlib_deflate_used_xmod
repro/mi_matrix/stdlib_deflate_zlib_basic_xmod
examples/z98/z98view/tests/fixtures
examples/z98/z98shot/tests/fixtures
"

TMP="$(mktemp -d /tmp/check_codec_corpus.XXXXXX)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

if [ ! -f "$MANIFEST" ]; then
    echo "FAIL: missing $MANIFEST" >&2
    exit 1
fi

pass=0
fail=0
pass_case() { echo "ok   - $1"; pass=$((pass + 1)); }
fail_case() { echo "FAIL - $1"; fail=$((fail + 1)); }

# --- 1. checksums -----------------------------------------------------------
if sha256sum -c "$MANIFEST" >"$TMP/sha.out" 2>"$TMP/sha.err"; then
    pass_case "manifest SHA-256 checksums ($(wc -l < "$MANIFEST" | tr -d ' ') files)"
else
    fail_case "manifest SHA-256 checksums"
    grep -v ': OK$' "$TMP/sha.out" | head -n 20 || true
    cat "$TMP/sha.err" || true
fi

# --- 2. sorted path set + coverage -----------------------------------------
cut -c67- "$MANIFEST" | LC_ALL=C sort -c 2>"$TMP/sort.err" \
    && pass_case "manifest paths are LC_ALL=C sorted" \
    || { fail_case "manifest paths are LC_ALL=C sorted"; cat "$TMP/sort.err" || true; }

cut -c67- "$MANIFEST" >"$TMP/manifest_paths.txt"
{
    # shellcheck disable=SC2086
    git ls-files -- $ROOT_LIST
    find scripts/fixtures/codec_corpus -maxdepth 1 -type f -printf '%p\n'
} | LC_ALL=C sort -u >"$TMP/expected_paths.txt"
if cmp -s "$TMP/manifest_paths.txt" "$TMP/expected_paths.txt"; then
    pass_case "manifest covers exactly the tracked corpus roots + reference vectors"
else
    fail_case "manifest coverage (diff below)"
    diff -u "$TMP/expected_paths.txt" "$TMP/manifest_paths.txt" | head -n 40 || true
fi

# --- 3. existing fixture/crosscheck deterministic decode --------------------
CODEC_FIXTURES="
repro/mi_matrix/stdlib_zstd_basic_xmod
repro/mi_matrix/stdlib_zstd_cross_xmod
repro/mi_matrix/stdlib_zstd_dict_basic_xmod
repro/mi_matrix/stdlib_zstd_dict_entropy_xmod
repro/mi_matrix/stdlib_zstd_dict_hist_xmod
repro/mi_matrix/stdlib_zstd_dict_mismatch_xmod
repro/mi_matrix/stdlib_zstd_dict_raw_xmod
repro/mi_matrix/stdlib_lz4_basic_xmod
repro/mi_matrix/stdlib_lz4_cross_xmod
repro/mi_matrix/stdlib_deflate_corrupt_xmod
repro/mi_matrix/stdlib_deflate_dynamic_xmod
repro/mi_matrix/stdlib_deflate_gzip_xmod
repro/mi_matrix/stdlib_deflate_multiblock_xmod
repro/mi_matrix/stdlib_deflate_raw_xmod
repro/mi_matrix/stdlib_deflate_toosmall_xmod
repro/mi_matrix/stdlib_deflate_used_xmod
repro/mi_matrix/stdlib_deflate_zlib_basic_xmod
"
# shellcheck disable=SC2086
if bash scripts/stdlib/run_fixtures.sh "$ZIG" $CODEC_FIXTURES >"$TMP/fixtures.log" 2>&1; then
    pass_case "stdlib codec fixtures deterministic decode ($(tail -n 1 "$TMP/fixtures.log"))"
else
    fail_case "stdlib codec fixtures deterministic decode"
    tail -n 40 "$TMP/fixtures.log" || true
fi

if bash scripts/stdlib/run_crosscheck.sh "$ZIG" std_zstd std_lz4 >"$TMP/cross.log" 2>&1; then
    pass_case "stdlib zstd/lz4 crosscheck vectors ($(tail -n 1 "$TMP/cross.log"))"
else
    fail_case "stdlib zstd/lz4 crosscheck vectors"
    tail -n 40 "$TMP/cross.log" || true
fi

# --- 4. committed reference vectors ----------------------------------------
if cmp -s scripts/fixtures/codec_corpus/zstd_text1k_w10_l19.in \
          scripts/stdlib/vectors/std_zstd/text1k_w10_l19.in &&
   cmp -s scripts/fixtures/codec_corpus/zstd_text1k_w10_l19.expected \
          scripts/stdlib/vectors/std_zstd/text1k_w10_l19.expected; then
    pass_case "zstd reference vector matches stdlib crosscheck vector pair"
else
    fail_case "zstd reference vector matches stdlib crosscheck vector pair"
fi

if cmp -s scripts/fixtures/codec_corpus/lz4_valid_text.in \
          scripts/stdlib/vectors/std_lz4/valid_text.in; then
    pass_case "lz4 reference compressed input matches stdlib crosscheck vector"
else
    fail_case "lz4 reference compressed input matches stdlib crosscheck vector"
fi

mkdir -p "$TMP/lz4dec"
cat >"$TMP/lz4dec/decode.c" <<'C'
#define main ref_unused_main
#include "ref.c"
#undef main
int main(void)
{
    static unsigned char src[1 << 20];
    static unsigned char dst[64 * 1024];
    size_t n = 0;
    int rc;
    int c;
    while (n < sizeof(src) && (c = getchar()) != EOF) src[n++] = (unsigned char)c;
    if (c != EOF) return 1;
    rc = LZ4_decompress_safe((const char *)src, (char *)dst, (int)n, (int)sizeof(dst));
    if (rc < 0) return 2;
    if (rc > 0) fwrite(dst, 1, (size_t)rc, stdout);
    return 0;
}
C
if gcc -m32 -std=c89 -O0 -I "$ROOT/scripts/stdlib/ref/std_lz4" \
       "$TMP/lz4dec/decode.c" -o "$TMP/lz4dec/prog" -lm >"$TMP/lz4dec/build.log" 2>&1 &&
   [ -x "$TMP/lz4dec/prog" ] &&
   "$TMP/lz4dec/prog" < scripts/fixtures/codec_corpus/lz4_valid_text.in >"$TMP/lz41.out" &&
   "$TMP/lz4dec/prog" < scripts/fixtures/codec_corpus/lz4_valid_text.in >"$TMP/lz42.out" &&
   cmp -s "$TMP/lz41.out" "$TMP/lz42.out" &&
   cmp -s "$TMP/lz41.out" scripts/fixtures/codec_corpus/lz4_valid_text.expected; then
    pass_case "lz4 reference vector decodes deterministically (committed C89 ref, 2x == expected)"
else
    fail_case "lz4 reference vector decodes deterministically (committed C89 ref, 2x == expected)"
    tail -n 20 "$TMP/lz4dec/build.log" 2>/dev/null || true
fi

mkdir -p "$TMP/zstddec"
if timeout 120 "$ZIG" -fsafe -o "$TMP/zstddec" examples/z98/z9zstddecomp/main.zig \
       >"$TMP/zstddec_zig.log" 2>&1 &&
   sh "$TMP/zstddec/build_target.sh" linux "$TMP/zstddec/prog" \
       >"$TMP/zstddec_build.log" 2>&1 &&
   [ -x "$TMP/zstddec/prog" ]; then
    if "$TMP/zstddec/prog" scripts/fixtures/codec_corpus/zstd_text1k_w10_l19.in "$TMP/zstd1.out" &&
       "$TMP/zstddec/prog" scripts/fixtures/codec_corpus/zstd_text1k_w10_l19.in "$TMP/zstd2.out" &&
       cmp -s "$TMP/zstd1.out" "$TMP/zstd2.out" &&
       cmp -s "$TMP/zstd1.out" scripts/fixtures/codec_corpus/zstd_text1k_w10_l19.expected; then
        pass_case "zstd reference vector decodes deterministically via z9zstddecomp"
    else
        fail_case "zstd reference vector decodes deterministically via z9zstddecomp"
    fi
else
    fail_case "zstd reference decoder build (see $TMP/zstddec_*.log)"
    tail -n 20 "$TMP/zstddec_zig.log" 2>/dev/null || true
    tail -n 20 "$TMP/zstddec_build.log" 2>/dev/null || true
fi

if python3 - scripts/fixtures/codec_corpus/deflate_zlib.in \
             scripts/fixtures/codec_corpus/deflate_zlib.expected <<'PY'
import sys
import zlib

compressed = open(sys.argv[1], "rb").read()
expected = open(sys.argv[2], "rb").read()
a = zlib.decompress(compressed)
b = zlib.decompress(compressed)
if a != b or a != expected:
    raise SystemExit(1)
PY
then
    pass_case "deflate reference vector decodes deterministically (zlib, 2x == expected)"
else
    fail_case "deflate reference vector decodes deterministically (zlib, 2x == expected)"
fi

echo
echo "== check_codec_corpus summary: $pass passed, $fail failed =="
if [ "$fail" -ne 0 ]; then
    echo "CODEC CORPUS FAIL"
    exit 1
fi
echo "CODEC CORPUS PASS"
exit 0
