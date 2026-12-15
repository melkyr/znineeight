# D37 — Cross-module function-local name collision in an array index expression

**Defect:** D37 (OPEN; ledger `examples/compiler_defects.md` → `## D37`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `helper.zig`: imported module constant `pub const count: u32 = 61;`.
- `main.zig`: local `var count: usize = 0;` indexes an 8-element array in
  `out[count] = all[i];` (with `out`/`all` 8-element `u32` arrays).

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d37_local_module_const_index_xmod
# FAIL repro/mi_matrix/d37_local_module_const_index_xmod (DUMP-RC2)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d37_local_module_const_index_xmod/main.zig
# stdout: Z98 Compiler 2026 (map: off)
# stderr:
# repro/mi_matrix/d37_local_module_const_index_xmod/main.zig:14:12: error[3062]: index 61 outside array of length 8
#         out[count] = all[i];
#             ^^^^^
# rc=2

"$ZIG" -ffast --dump-c89 --output-dir /tmp/d37_dump repro/mi_matrix/d37_local_module_const_index_xmod/main.zig
# same error[3062] at main.zig:14:12; rc=2; no emitted C
```

Current RED contract: dump/check rc 2 with `error[3062]: index 61 outside array
of length 8`, binding local `count` to imported `helper.count = 61`.

## Byte-exact GREEN contract

With the local `count` bound to the local variable, the fixture prints
`D37=8 36 61\n` (count 8; sum 1+2+...+8 = 36; imported `helper.count` = 61) and
rc 0.

`expected.txt`: `D37=8 36 61\n`
`expected.rc`: `0\n`

## Ladder

Canonical imported-constant/local-index shape fired on v179 (`error[3062]`); no
ladder fallback was required.
