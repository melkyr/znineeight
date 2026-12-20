> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D24 — untyped nested array literal of structs is zero-filled as int

**Defect:** D24 (CLOSED at v156, `9b0f17fb…`; ID preserved).
**Ledger:** `examples/torrent_example_defects.md` → `## D24`.
**Compiler used (historical pre-fix record; superseded by v156 `9b0f17fb…`):** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`main.zig` uses the ledger's `TOOLS` table with
`.cost = .{ slot(...), NONE_SLOT, NONE_SLOT }`. `control_typed.zig` uses the
explicit `[3]CostSlot{...}` element type.

## Commands and observed results

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D24_untyped_nested_array_literal/main.zig
# rc=0

/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D24_untyped_nested_array_literal/main \
    repro/compiler_defects/D24_untyped_nested_array_literal/main.zig
# rc=0, 6 .c files

sh /tmp/compiler_defects_out/D24_untyped_nested_array_literal/main/build_target.sh linux \
    /tmp/compiler_defects_out/D24_untyped_nested_array_literal/main/main
# rc=1
```

The Linux build fails:

```text
main_7C17ADBB.c: In function 'zF_780653D2___module_init':
main_7C17ADBB.c:72:25: error: incompatible types when assigning to type 'zT_5F22A424_CostSlot' from type 'int'
   72 |         zT_1.cost[_j] = 0;
main_7C17ADBB.c:54:25: warning: variable 'zT_4' set but not used [-Wunused-but-set-variable]
   54 |     zT_00790750_Tup_564 zT_4;
```

The emitted module-init region builds a tuple temporary, discards it with
`(void)zT_1.cost;`, then zero-fills the array field.

The explicit-type control:

```sh
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D24_untyped_nested_array_literal/control_typed \
    repro/compiler_defects/D24_untyped_nested_array_literal/control_typed.zig
sh /tmp/compiler_defects_out/D24_untyped_nested_array_literal/control_typed/build_target.sh linux \
    /tmp/compiler_defects_out/D24_untyped_nested_array_literal/control_typed/control_typed
/tmp/compiler_defects_out/D24_untyped_nested_array_literal/control_typed/control_typed
# stdout: "3", rc=0
```

## Expected fix contract

An untyped nested array literal whose elements come from helper calls / named
constants must materialise the array contents (tuple/array temporary plus copy),
matching the explicit-`[N]T` form; or reject the form cleanly. The current
scalar zero-fill is invalid C for struct elements and would silently drop rows
for scalar element types.
