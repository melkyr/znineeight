> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D16 — assignment/expression and switch parity probes

**Defect:** D16 (open parity decision).
**Ledger:** `examples/torrent_example_defects.md` → `## D16`.
**Compiler used:** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

This directory pins the five deferred D16 sub-items as small `pub fn main`
probes. It does not fix or reclassify D16.

## Commands

From the worktree root, for each `<probe>.zig`:

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D16_assignment_switch_parity/<probe>.zig
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D16_assignment_switch_parity/<probe> \
    repro/compiler_defects/D16_assignment_switch_parity/<probe>.zig
sh /tmp/compiler_defects_out/D16_assignment_switch_parity/<probe>/build_target.sh linux \
    /tmp/compiler_defects_out/D16_assignment_switch_parity/<probe>/<probe>
/tmp/compiler_defects_out/D16_assignment_switch_parity/<probe>/<probe>
```

The build/run steps apply only where dump rc is 0.

## Observed matrix (current compiler)

| Probe | `--check` rc | dump rc | `.c` files | Observed | Zig 0.17.1 expected |
|---|---|---|---|---|---|
| `assign_block.zig` | 0 | 0 | 5 | accepts `const block: i32 = { g = 2; };`; build/run rc 0 | rejects: assignment-ending block is `void` |
| `mixed_stmt_switch.zig` | 0 | 0 | 5 | accepts `switch (v) { 0 => 1, else => true }` as a statement; build/run rc 0 | rejects mixed prong types |
| `comptime_selector.zig` | 2 | 2 | 0 | rejects the untaken `bool` prong: `error[3000] type mismatch in switch expression` (`source: bool`, `target: i32`) | accepts: only the taken prong is analyzed |
| `anyerror_type.zig` | 2 | 2 | 0 | rejects `anyerror!i32` with `error[20]: identifier 'anyerror' is not declared or imported in this module` | accepts |
| `typed_assign_block.zig` | 0 | 0 | 5 | accepts both `const y: ?i32 = { g = 1; };` and `const z: E!i32 = { g = 1; };`; build/run rc 0 | rejects both typed assignment-ended blocks |

The accepted probes build and run but print nothing. The two rejecting probes
emit no C.

## Existing parity evidence

- `repro/mi_matrix/known_excluded/d15_parity/` (Task 9j: Zig 0.17.1 oracle,
  119 probes, D15 parity matrix).
- `repro/mi_matrix/known_excluded/d15_assignment_void/` (Task 9l: 28
  assignment/void probes, including `z04_assign_block_i32.zig`,
  `z12_switch_stmt_mixed_int_bool.zig`, `z15_optional_block.zig`,
  `z16_errorunion_block.zig`, and `ret_anyerror_i32.zig`).

## Expected fix contract

No fix is authorized here. If assignment/switch parity is later authorized,
the target is Zig 0.17.1: assignment is a statement, an assignment-ending block
is `void`, mixed statement-switch prongs reject, a comptime-known selector
analyzes only the taken arm, `anyerror` is accepted, and the typed
assignment-ended forms reject. Until then these probes pin the current
divergences.
