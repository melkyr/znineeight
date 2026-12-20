> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D25 — returning a fixed-size array emits a C function returning an array

**Defect:** D25 (CLOSED at v156, `9b0f17fb…`; ID preserved).
**Ledger:** `examples/torrent_example_defects.md` → `## D25`.
**Compiler used (historical pre-fix record; superseded by v156 `9b0f17fb…`):** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`main.zig` is the ledger's `costRow() [3]MaterialAmt` shape.
`control_out_param.zig` uses the shipped `upgradeCost(..., out: *[3]...)`
out-param form.

## Commands and observed results

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D25_fixed_array_return/main.zig
# rc=0

/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D25_fixed_array_return/main \
    repro/compiler_defects/D25_fixed_array_return/main.zig
# rc=0, 6 .c files

sh /tmp/compiler_defects_out/D25_fixed_array_return/main/build_target.sh linux \
    /tmp/compiler_defects_out/D25_fixed_array_return/main/main
# rc=1
```

The Linux build fails:

```text
main_D7A1C880.h:10:33: error: 'zF_EAC2F6BC_costRow' declared as function returning an array
main_D7A1C880.c:3:33: error: 'zF_EAC2F6BC_costRow' declared as function returning an array
main_D7A1C880.c:55:12: warning: returning 'zT_7974CA2A_MaterialAmt *' from a function with return type 'int' makes integer from pointer without a cast
main_D7A1C880.c:76:10: error: assignment to expression with array type
   76 |     zT_1 = zF_EAC2F6BC_costRow();
```

The control:

```sh
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D25_fixed_array_return/control_out_param \
    repro/compiler_defects/D25_fixed_array_return/control_out_param.zig
sh /tmp/compiler_defects_out/D25_fixed_array_return/control_out_param/build_target.sh linux \
    /tmp/compiler_defects_out/D25_fixed_array_return/control_out_param/control_out_param
/tmp/compiler_defects_out/D25_fixed_array_return/control_out_param/control_out_param
# stdout: "2 6", rc=0
```

## Expected fix contract

A fixed-size array return must be lowered structurally (out-param, hidden result
pointer, or copy into a caller slot). C cannot declare a function returning an
array or assign arrays at the call site. A D17 fix should cover both surfaces.
