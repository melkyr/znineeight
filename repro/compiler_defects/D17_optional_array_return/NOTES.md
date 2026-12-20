> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D17 — optional array return emits a non-assignable C array assignment

**Defect:** D17 (CLOSED at v156, `9b0f17fb…`; ID preserved).
**Ledger:** `examples/torrent_example_defects.md` → `## D17`.
**Compiler used (historical pre-fix record; superseded by v156 `9b0f17fb…`):** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`main.zig` is the `?[2][]const u8` `splitOnce` return-shape repro.
`control_out_param.zig` uses the shipped two-field out struct and is the
working control.

## Commands and observed results

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D17_optional_array_return/main.zig
# rc=0

/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D17_optional_array_return/main \
    repro/compiler_defects/D17_optional_array_return/main.zig
# rc=0, 6 .c files

sh /tmp/compiler_defects_out/D17_optional_array_return/main/build_target.sh linux \
    /tmp/compiler_defects_out/D17_optional_array_return/main/main
# rc=1
```

The Linux build fails with two array-assignment errors:

```text
main_9868F95F.c:83:17: error: assignment to expression with array type
   83 |     zT_30.value = parts;
main_9868F95F.c:123:11: error: assignment to expression with array type
  123 |     parts = result.value;
```

The control:

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D17_optional_array_return/control_out_param.zig
# rc=0
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D17_optional_array_return/control_out_param \
    repro/compiler_defects/D17_optional_array_return/control_out_param.zig
# rc=0
sh /tmp/compiler_defects_out/D17_optional_array_return/control_out_param/build_target.sh linux \
    /tmp/compiler_defects_out/D17_optional_array_return/control_out_param/control_out_param
# rc=0
/tmp/compiler_defects_out/D17_optional_array_return/control_out_param/control_out_param
# stdout: "left right", rc=0
```

## Expected fix contract

The optional array payload must be returned/unwrapped structurally (field copy,
hidden result pointer, or `memcpy`), never as `lhs = rhs` in C. Until then the
documented out-param control is the workaround.
