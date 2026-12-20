> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D18 — indexed write into a nested array field targets a struct temporary

**Defect:** D18 (CLOSED at v156, `9b0f17fb…`; ID preserved).
**Ledger:** `examples/torrent_example_defects.md` → `## D18`.
**Compiler used (historical pre-fix record; superseded by v156 `9b0f17fb…`):** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`main.zig` is the `s.exp.hold[i] = 0` repro. `control_pointer.zig` takes a
`*Exp` to the nested field and prints the expected result today.

## Commands and observed results

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D18_nested_array_field_store/main.zig
# rc=0

/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D18_nested_array_field_store/main \
    repro/compiler_defects/D18_nested_array_field_store/main.zig
# rc=0, 6 .c files

sh /tmp/compiler_defects_out/D18_nested_array_field_store/main/build_target.sh linux \
    /tmp/compiler_defects_out/D18_nested_array_field_store/main/main
# rc=0

/tmp/compiler_defects_out/D18_nested_array_field_store/main/main
# stdout: "1 0" (expected "0 0"), run rc=0
```

Exact emitted C in `reset` (current compiler):

```text
    zT_8 = s->exp;
    zT_9 = (int*)zT_8.hold;
    zT_9[i] = zT_7;
    ...
    zT_15 = &s->exp;
    zT_15->hold_n = ...;
```

`zT_8` is a by-value `Exp` temporary, so the indexed store is lost. The
following scalar `hold_n` write correctly addresses `&s->exp`.

The control:

```sh
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D18_nested_array_field_store/control_pointer \
    repro/compiler_defects/D18_nested_array_field_store/control_pointer.zig
sh /tmp/compiler_defects_out/D18_nested_array_field_store/control_pointer/build_target.sh linux \
    /tmp/compiler_defects_out/D18_nested_array_field_store/control_pointer/control_pointer
/tmp/compiler_defects_out/D18_nested_array_field_store/control_pointer/control_pointer
# stdout: "0 0", rc=0
```

## Expected fix contract

An indexed element store through a nested struct field must address the
original lvalue (`&s->exp` / `s->exp.hold[i]`), not a by-value inner-struct
temporary. The control shows the intended base-lvalue path.
