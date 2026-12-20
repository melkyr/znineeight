> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D19 — module/type values in value positions

**Defect:** D19 (open parity gap, deferred).
**Ledger:** `examples/torrent_example_defects.md` → `## D19`.
**Compiler used:** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`helper.zig` contains `pub const sub = @import("sub.zig");`; `sub.zig`
contains `pub const x: i32 = 1;`. Each probe is its own entry file.

## Commands

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D19_module_type_values/<probe>.zig
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D19_module_type_values/<probe> \
    repro/compiler_defects/D19_module_type_values/<probe>.zig
```

## Measured current table

All probes have `--check` rc 0.

| Shape | File | dump rc | `.c` | Diagnostics |
|---|---|---|---|---|
| `const a = h.sub;` | `main.zig` | 2 | 0 | `error[3042] non-value base expression in field access` + `warning[3023] module used as value expression` |
| `_ = h.sub;` | `probe_module_value.zig` | 2 | 0 | same pair |
| `_ = &h.sub;` | `probe_address_of_module.zig` | 3 | 0 | `warning[3023] module used as value expression` + `error[3043] internal: unsupported address-of l-value (node 6)` |
| `_ = i32;` | `probe_type_value.zig` | 0 | 5 | none — silently accepted |
| `const g = h.sub; _ = g.nope;` | `probe_bad_member.zig` | 2 | 0 | two `error[3042]` + `warning[3023]` |

The address-of row is the separate `error[3043]` internal-error surface recorded
under D19 in the ledger; it is not part of the module/type parity gap. The
`probe_type_value.zig` row dumps and produces C even though Zig 0.17.1 rejects a
type value in a value position.

## Expected fix contract

Zig 0.17.1 is the oracle: the legal binding `const a = h.sub;` must be accepted,
while value positions of module/type values must reject with
`expected value, found type`. This task preserves the current false-reject and
silent-accept behavior; no compiler fix is authorized or attempted. The
address-of module shape must also stop exiting through the `error[3043]`
internal error.
