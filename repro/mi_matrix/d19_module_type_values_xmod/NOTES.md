# D19 — Module/type values in value positions

**Defect:** D19 (OPEN parity gap, deferred; ledger `examples/compiler_defects.md`
→ `## D19`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5
`0e78817e97d520355ea13406a38c5637`).

## Shape

Mi_matrix parity-probe copy of
`repro/compiler_defects/D19_module_type_values/`. `helper.zig` declares
`pub const sub = @import("sub.zig");` and `sub.zig` declares
`pub const x: i32 = 1;`. Each probe is its own entry file:

- `main.zig`: legal module binding `const a = h.sub;` then `_ = a;`.
- `probe_module_value.zig`: `_ = h.sub;`.
- `probe_address_of_module.zig`: `_ = &h.sub;` (separate `error[3043]`
  internal-error surface recorded under D19).
- `probe_type_value.zig`: `_ = i32;`.
- `probe_bad_member.zig`: `const g = h.sub; _ = g.nope;`.

This is a parity-probe directory: no runtime `expected.txt`/`expected.rc` is
committed; G1 decides whether a parity fix contract becomes a runtime fixture.

## Commands

From the repo root, for each `<probe>` in
`main probe_module_value probe_address_of_module probe_type_value probe_bad_member`:

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
"$ZIG" --check -ffast \
    repro/mi_matrix/d19_module_type_values_xmod/<probe>.zig
mkdir -p /tmp/r7_d19/<probe>
"$ZIG" -ffast --dump-c89 --output-dir /tmp/r7_d19/<probe> \
    repro/mi_matrix/d19_module_type_values_xmod/<probe>.zig
```

For the one probe whose dump rc is 0:

```sh
sh /tmp/r7_d19/probe_type_value/build_target.sh linux \
    /tmp/r7_d19/probe_type_value/prog
```

## Current Z98 observed behavior (seed v179)

All probes have `--check` rc 0 and print `Z98 Compiler 2026 (map: off)` on
stderr; stdout is empty. Dump diagnostics below are also stderr text.

| Shape | File | check rc | dump rc | `.c` | Diagnostics / build |
|---|---|---|---|---|---|
| `const a = h.sub;` | `main.zig` | 0 | 2 | 0 | `error[3042]: non-value base expression in field access` + `warning[3023]: module used as value expression` |
| `_ = h.sub;` | `probe_module_value.zig` | 0 | 2 | 0 | same pair |
| `_ = &h.sub;` | `probe_address_of_module.zig` | 0 | 3 | 0 | `warning[3023]: module used as value expression` + `error[3043]: internal: unsupported address-of l-value (node 6)` |
| `_ = i32;` | `probe_type_value.zig` | 0 | 0 | 5 | silent accept; build rc 1 with gcc `error: expected expression before 'i32'` for emitted `zT_0 = i32;` |
| `const g = h.sub; _ = g.nope;` | `probe_bad_member.zig` | 0 | 2 | 0 | two `error[3042]: non-value base expression in field access` + `warning[3023]: module used as value expression` |

## Zig 0.17 oracle expectations

Recorded parity oracle is Zig 0.17.1 (Task 9j / ledger D16-D19; archive
`sha256 3581863e…`, binary `sha256 58959f01…`; binary not re-run in this R
task). Zig 0.17 expects:

- The legal module binding `const a = h.sub;` is accepted (Z98 false-rejects it
  with `error[3042]` + `warning[3023]`).
- Module and type values in value positions (`_ = h.sub;`, `_ = i32;`, and the
  bad-member use) reject with `expected value, found type` (Z98 false-accepts
  `_ = i32;`/emits invalid C, and emits the wrong diagnostic pair for module
  positions).
- The address-of-module shape must reject as a value/type position, not exit
  through the internal `error[3043]` error.

No byte-exact runtime GREEN stdout exists for this parity-only set; the GREEN
contract is the Zig 0.17 accept/reject split above. A runtime `expected.txt` is
deliberately deferred until G1 decides the parity/fix contract.

## Ladder

Every canonical D19 probe shows its documented divergence on v179; no ladder
fallback was required.
