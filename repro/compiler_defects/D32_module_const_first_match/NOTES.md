> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D32 — app-local const shadows imported module const during type resolution

**Defect:** D32 (OPEN; parked 2026-12-04; no fix authorized).
**Ledger:** `examples/compiler_defects.md` → `## D32`.
**Compiler used:** `/tmp/p5m1_std_fix/zig1_5_clean` (v158 seed; md5 `9b0f17fb245692bd4a93bc8008d4ef7c`).

`main.zig` defines a function-local `MAX_CELLS = 1` and imports `lib.zig`, whose
`S.cells` is `[MAX_CELLS]u8` with its own `MAX_CELLS = 4`. The compiler resolves
the bare `MAX_CELLS` in `lib.S` through an all-module first-match lookup, so the
imported array becomes length 1. `@sizeOf(lib.S)` should be 5 (4-byte array +
1-byte `n`) but prints 2 (1-byte array + 1-byte `n`). `control.zig` has no local
`MAX_CELLS` collision and prints 5.

## Commands and observed results

```sh
Z=/tmp/p5m1_std_fix/zig1_5_clean

"$Z" --check -ffast repro/compiler_defects/D32_module_const_first_match/main.zig
# rc=0

"$Z" --check -ffast repro/compiler_defects/D32_module_const_first_match/control.zig
# rc=0

"$Z" -ffast --output-dir /tmp/d32_durable/main \
  repro/compiler_defects/D32_module_const_first_match/main.zig
# rc=0

"$Z" -ffast --output-dir /tmp/d32_durable/control \
  repro/compiler_defects/D32_module_const_first_match/control.zig
# rc=0

(cd /tmp/d32_durable/main && sh build_target.sh linux prog)
(cd /tmp/d32_durable/control && sh build_target.sh linux prog)

/tmp/d32_durable/main/prog     # stdout: "2" (expected "5"), rc=0
/tmp/d32_durable/control/prog  # stdout: "5", rc=0
```

Emitted C for `main` (first wrong state; the imported array length is folded
from the app-local constant):

```c
unsigned int const zG_D37389A3_MAX_CELLS = (unsigned int)(1);

struct zT_D60C1322_S {
    zT_BAAAF94F_Arr_unsigned_char_1 cells;
    unsigned char n;
};

zT_2 = 2;
```

The `control` emits `Arr_unsigned_char_4` for the same `lib.S` and prints `5`.

## First wrong state

`sf/src/type_resolver.zig:1198` in `evalConstIntFull` (the `ident_expr` arm)
falls back to `symbolLookupAllModules`, which scans all module symbol tables and
returns the first matching name. It does not prefer the constant's owning module.
The second all-module first-match helper is `symbolLookupAllModules` at
`sf/src/type_resolver.zig:1428`. This affects compile-time array lengths,
`@sizeOf`, and any type or initializer folded through the same evaluator.

## Workaround

Use unique app-local names (for example `QR_MAX_CELLS` instead of a bare
`MAX_CELLS`), or avoid reusing an imported module's constant spelling in the app
module. `qrtool` uses `QR_MAX_CELLS` for this reason. A proper compiler fix
should resolve bare constants in the owning module first and only then consider
the all-module fallback (or require module qualification when ambiguous).
