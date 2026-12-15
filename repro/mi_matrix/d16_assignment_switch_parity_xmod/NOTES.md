# D16 — Assignment/expression and switch parity probes

**Defect:** D16 (OPEN parity decision; ledger `examples/compiler_defects.md` →
`## D16`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5
`0e78817e97d520355ea13406a38c5637`).

## Shape

Mi_matrix parity-probe copy of
`repro/compiler_defects/D16_assignment_switch_parity/`. `main.zig` is the
canonical assignment-ending block probe; the other four shapes are separate
entry files in this directory:

- `main.zig`: `const block: i32 = { g = 2; };` (assignment-ending block takes
  `i32` instead of `void`).
- `mixed_stmt_switch.zig`: `switch (v) { 0 => 1, else => true }` as a statement.
- `comptime_selector.zig`: `return switch (0) { 0 => 1, else => true };`.
- `anyerror_type.zig`: `fn pick(v: u32) anyerror!i32`.
- `typed_assign_block.zig`: `const y: ?i32 = { g = 1; };` and
  `const z: E!i32 = { g = 1; };`.

This is a parity-probe directory: no runtime `expected.txt`/`expected.rc` is
committed; G1 decides whether a parity fix contract becomes a runtime fixture.

## Commands

From the repo root, for each `<probe>` in
`main mixed_stmt_switch comptime_selector anyerror_type typed_assign_block`:

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
"$ZIG" --check -ffast \
    repro/mi_matrix/d16_assignment_switch_parity_xmod/<probe>.zig
mkdir -p /tmp/r7_d16/<probe>
"$ZIG" -ffast --dump-c89 --output-dir /tmp/r7_d16/<probe> \
    repro/mi_matrix/d16_assignment_switch_parity_xmod/<probe>.zig
```

For probes whose dump rc is 0, build and run from the output dir:

```sh
sh /tmp/r7_d16/<probe>/build_target.sh linux /tmp/r7_d16/<probe>/prog
/tmp/r7_d16/<probe>/prog
```

## Current Z98 observed behavior (seed v179)

All probes print `Z98 Compiler 2026 (map: off)` on stderr for both modes. No
probe writes stdout.

| Probe | `--check` rc | dump rc | `.c` | Observed | Build/run |
|---|---|---|---|---|---|
| `main.zig` | 0 | 0 | 5 | accepts assignment-ending block as `i32` | build rc 0; run rc 0; stdout 0 bytes |
| `mixed_stmt_switch.zig` | 0 | 0 | 5 | accepts mixed statement-switch prongs | build rc 0; run rc 0; stdout 0 bytes |
| `comptime_selector.zig` | 2 | 2 | 0 | rejects untaken `bool` prong: `error[3000] type mismatch in switch expression -- prong type may not be compatible with the switch expression type` (`source: bool`, `target: i32`) | n/a |
| `anyerror_type.zig` | 2 | 2 | 0 | rejects `anyerror!i32`: `error[20]: identifier 'anyerror' is not declared or imported in this module` | n/a |
| `typed_assign_block.zig` | 0 | 0 | 5 | accepts both typed assignment-ended blocks | build rc 0; run rc 0; stdout 0 bytes |

## Zig 0.17 oracle expectations

Recorded parity oracle is Zig 0.17.1 (Task 9j; archive `sha256 3581863e…`,
binary `sha256 58959f01…`; binary not re-run in this R task). The Zig 0.17
expectations are:

- Assignment is a statement, so assignment-ending blocks are `void`: `main.zig`
  rejects (Z98 accepts).
- Mixed prong types in a statement switch reject: `mixed_stmt_switch.zig`
  rejects (Z98 accepts).
- A comptime-known selector analyzes only the taken prong: `comptime_selector`
  accepts (Z98 rejects `error[3000]`).
- `anyerror` is accepted: `anyerror_type.zig` accepts (Z98 rejects `error[20]`).
- Typed assignment-ended optional/error-union blocks reject:
  `typed_assign_block.zig` rejects both (Z98 accepts).

No byte-exact runtime GREEN stdout exists for this parity-only set; the GREEN
contract is Zig 0.17's accept/reject split above. A runtime `expected.txt` is
deliberately deferred until G1 decides the parity/fix contract.

## Ladder

Every canonical D16 probe shows its documented divergence on v179; no ladder
fallback was required.
