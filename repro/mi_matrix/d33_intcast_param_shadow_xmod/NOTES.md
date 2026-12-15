# D33 — `@intCast` binds same-named parameter to imported module const

**Defect:** D33 (OPEN; ledger `examples/compiler_defects.md` → `## D33`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `scope_other.zig`: `pub const max_pixels: i32 = 4000000;` and `Image = struct { w: i32 }`.
- `scope_mid.zig`: imports `scope_other.zig`, defines
  `pub fn f(src: []const u8, max_pixels: i32) i32` with
  `if (npix > @intCast(i64, max_pixels)) return 1;` where `npix: i64 = 7`.
- `main.zig`: prints `D33=` + `scope_mid.f("x", 5)` + `\n`.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d33_intcast_param_shadow_xmod
# FAIL repro/mi_matrix/d33_intcast_param_shadow_xmod (STDOUT-MISMATCH)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d33_intcast_param_shadow_xmod/main.zig
# rc=0

"$ZIG" -ffast --output-dir /tmp/d33_main repro/mi_matrix/d33_intcast_param_shadow_xmod/main.zig
# dump rc=0; emitted scope_mid C contains `(void)max_pixels;` and compares
# `npix > (zT_C69B2266_i64)(4000000)` instead of the parameter
# (cd /tmp/d33_main && sh build_target.sh linux prog && ./prog)
# stdout bytes: `D33=0\n`, run rc=0
```

Current RED contract: prints `D33=0\n`, rc 0 (parameter cap 5 discarded, imported
`max_pixels=4000000` used; expected `7 > 5` returns 1).

## Byte-exact GREEN contract

`expected.txt`: `D33=1\n`
`expected.rc`: `0\n`

## Ladder

Canonical two-module parameter/imported-`max_pixels` shape fired on v179
(`D33=0` vs expected `1`); no ladder fallback was required.
