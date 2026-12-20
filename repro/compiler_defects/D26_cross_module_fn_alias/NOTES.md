> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D26 — cross-module function alias emits invalid C with an empty function typedef

**Defect:** D26 (CLOSED at v156, `9b0f17fb…`; ID preserved).
**Ledger:** `examples/torrent_example_defects.md` → `## D26`.
**Compiler used (historical pre-fix record; superseded by v156 `9b0f17fb…`):** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`sub/sub.zig` declares `pub fn ping() void {}`. `main.zig` binds
`pub const ping_alias = sub.ping;` and calls it. `control_wrapper.zig` uses the
shipped forwarding-wrapper workaround.

## Commands and observed results

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D26_cross_module_fn_alias/main.zig
# rc=0

/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D26_cross_module_fn_alias/main \
    repro/compiler_defects/D26_cross_module_fn_alias/main.zig
# rc=0, 6 .c files

sh /tmp/compiler_defects_out/D26_cross_module_fn_alias/main/build_target.sh linux \
    /tmp/compiler_defects_out/D26_cross_module_fn_alias/main/main
# rc=1
```

Emitted C has only the guard, no typedef body:

```c
/* zig_special_types.h */
#ifndef ZIG_FNPTR_zT_9EF551F0_FN_void
#define ZIG_FNPTR_zT_9EF551F0_FN_void
#endif

/* main_<hash>.h */
extern zT_9EF551F0_FN_void const zG_D44F5D4E_ping_alias;

/* main_<hash>.c */
zT_9EF551F0_FN_void const zG_D44F5D4E_ping_alias = (zT_9EF551F0_FN_void)zF_165DF089_ping;
```

GCC first errors: `expected ';' before 'const'`, `type defaults to 'int'`,
then `'zT_9EF551F0_FN_void' undeclared here`, then
`expected ',' or ';' before 'zF_165DF089_ping'` at the cast.

The control:

```sh
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D26_cross_module_fn_alias/control_wrapper \
    repro/compiler_defects/D26_cross_module_fn_alias/control_wrapper.zig
sh /tmp/compiler_defects_out/D26_cross_module_fn_alias/control_wrapper/build_target.sh linux \
    /tmp/compiler_defects_out/D26_cross_module_fn_alias/control_wrapper/control_wrapper
/tmp/compiler_defects_out/D26_cross_module_fn_alias/control_wrapper/control_wrapper
# rc=0 (no output)
```

## Expected fix contract

A const-init function value must be typed as a function pointer, the
`ZIG_FNPTR_...` typedef body must be emitted, and the initializer must use a
valid function-pointer cast/declaration instead of the by-value `fn_type`.
