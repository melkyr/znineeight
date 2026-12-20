> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D16 — Assignment/expression and switch parity probes

**Defect:** D16 (ledger `examples/compiler_defects.md` → `## D16`). D16 Item 2
(mixed statement switches) is fixed by F6; Items 1, 3, 4, and 5 remain retained
explicitly documented Z98 divergences.
**Historical baseline compiler:** seed v179
`/tmp/p5post_v179/zig1_5_clean` (md5
`0e78817e97d520355ea13406a38c5637`).
**F6 fixed compiler:** `/tmp/z98-f-plan/f6/zig1_5_clean` (self-host fixed point
`31b7f92d9b40d0e49d065ccca1a290f7`, hop1 == hop2, explicit hop3 == hop2).

## Shape

Mi_matrix parity-probe copy of
`repro/compiler_defects/D16_assignment_switch_parity/`. `main.zig` is the
canonical assignment-ending block probe; the other shapes are separate entry
files in this directory:

- `main.zig`: `const block: i32 = { g = 2; };` (assignment-ending block takes
  `i32` instead of `void`; retained Item 1 divergence).
- `mixed_stmt_switch.zig`: `switch (v) { 0 => 1, else => true }` as a statement
  (Item 2; rejects after F6).
- `comptime_selector.zig`: `return switch (0) { 0 => 1, else => true };`
  (retained Item 3 divergence).
- `anyerror_type.zig`: `fn pick(v: u32) anyerror!i32` (retained Item 4
  divergence).
- `typed_assign_block.zig`: `const y: ?i32 = { g = 1; };` and
  `const z: E!i32 = { g = 1; };` (retained Item 5 divergence).
- `regress/mixed_assign_value.zig`: statement switch mixing `0 => g = 1` with
  `else => 2` (Item 2 reject).
- `regress/mixed_int_bool.zig`: statement switch mixing `0 => 1` with
  `else => true` (Item 2 reject).
- `regress/typed_value_assign.zig`: `const y: i32 = switch (v) { 0 => { g = 1; },
  else => 2 };` (Item 2 typed value-assign reject after valueless-prong
  normalization).
- `regress/nested_stmt_i32.zig`, `nested_stmt_f32.zig`,
  `nested_stmt_undetermined.zig`: valid all-assignment statement switch nested
  inside typed `i32`, `f32`, and `_` (undetermined expected type) expression
  blocks; accept controls for the retained `sw_is_stmt_expr` expected-type and
  undetermined guards.

This is a parity-probe directory: no runtime `expected.txt`/`expected.rc` is
committed.

## Commands

From the repo root, for each `<probe>` in
`main mixed_stmt_switch comptime_selector anyerror_type typed_assign_block
regress/mixed_assign_value regress/mixed_int_bool regress/typed_value_assign
regress/nested_stmt_i32 regress/nested_stmt_f32 regress/nested_stmt_undetermined`:

```sh
ZIG=/tmp/z98-f-plan/f6/zig1_5_clean
for mode in -ffast -fsafe; do
  "$ZIG" --check "$mode" \
      repro/mi_matrix/d16_assignment_switch_parity_xmod/<probe>.zig
  mkdir -p /tmp/f6_d16/<probe>/<mode>
  "$ZIG" "$mode" --dump-c89 --output-dir /tmp/f6_d16/<probe>/<mode> \
      repro/mi_matrix/d16_assignment_switch_parity_xmod/<probe>.zig
done
```

For probes whose dump rc is 0, build and run from the output dir:

```sh
sh /tmp/f6_d16/<probe>/<mode>/build_target.sh linux /tmp/f6_d16/<probe>/<mode>/prog
/tmp/f6_d16/<probe>/<mode>/prog
```

## Historical Z98 observed behavior (seed v179 RED)

All probes print `Z98 Compiler 2026 (map: off)` on stderr for both modes. No
probe writes stdout.

| Probe | `--check` rc | dump rc | `.c` | Observed | Build/run |
|---|---|---|---|---|---|
| `main.zig` | 0 | 0 | 5 | accepts assignment-ending block as `i32` | build rc 0; run rc 0; stdout 0 bytes |
| `mixed_stmt_switch.zig` | 0 | 0 | 5 | accepts mixed statement-switch prongs | build rc 0; run rc 0; stdout 0 bytes |
| `comptime_selector.zig` | 2 | 2 | 0 | rejects untaken `bool` prong: `error[3000] type mismatch in switch expression -- prong type may not be compatible with the switch expression type` (`source: bool`, `target: i32`) | n/a |
| `anyerror_type.zig` | 2 | 2 | 0 | rejects `anyerror!i32`: `error[20]: identifier 'anyerror' is not declared or imported in this module` | n/a |
| `typed_assign_block.zig` | 0 | 0 | 5 | accepts both typed assignment-ended blocks | build rc 0; run rc 0; stdout 0 bytes |

The three new reject probes and three nested accept controls likewise accepted
on seed v179 (check/dump rc 0, 5 `.c`, build/run rc 0, empty stdout; both
modes).

## F6 behavior (2026-12-16, both `-ffast` and `-fsafe`)

`semaOrelseFallbackIsValueless` is an iterative `while` preserving the exact
shape predicate; switch prongs with `bt != TYPE_NORETURN` and that predicate are
normalized to `TYPE_VOID`; only the `sw_is_stmt_expr` MIX bypass was removed
(`sw_is_stmt_expr` still guards the expected-type and undetermined paths for
nested statement switches). `stdlib_tls_alpn_xmod` `.closed`/`else` prongs were
migrated to `{ _ = failTls(mode); }`.

| Probe | `--check` rc | dump rc | `.c` | Result |
|---|---|---|---|---|
| `main.zig` | 0 | 0 | 5 | accept retained; root C/runtime unchanged; empty stdout |
| `typed_assign_block.zig` | 0 | 0 | 5 | accept retained; root C/runtime unchanged; empty stdout |
| `mixed_stmt_switch.zig` | 2 | 2 | 0 | one level-0 `error[3000]` |
| `regress/mixed_assign_value.zig` | 2 | 2 | 0 | one level-0 `error[3000]` |
| `regress/mixed_int_bool.zig` | 2 | 2 | 0 | one level-0 `error[3000]` |
| `regress/typed_value_assign.zig` | 2 | 2 | 0 | one level-0 `error[3000]` |
| `regress/nested_stmt_i32.zig` | 0 | 0 | 5 | accept; root C/runtime unchanged; empty stdout |
| `regress/nested_stmt_f32.zig` | 0 | 0 | 5 | accept; root C/runtime unchanged; empty stdout |
| `regress/nested_stmt_undetermined.zig` | 0 | 0 | 5 | accept; root C/runtime unchanged; empty stdout |
| `comptime_selector.zig` | 2 | 2 | 0 | retained reject: one `error[3000]` (`source: bool`, `target: i32`) |
| `anyerror_type.zig` | 2 | 2 | 0 | retained reject: one `error[20]` |

Reject message: `error[3000]: type mismatch in switch expression -- prong type
may not be compatible with the switch expression type`. `voiddecl_switchexpr_xmod`
remains accept (both modes, root C unchanged, run stdout `0`). Also verified
both modes: `z10_switch_stmt_assign`, `z26_switch_stmt_block_assign`,
`stmt_void`, and the 12 `d15_parity/corpus_adapted` switches accept; `z11`, `z12`,
`z27`, `stmt_mixed_int_bool`, `stmt_mixed_int_void` reject with one `error[3000]`.
Corpus check/dump sweep: F5->F6 zero changes over 1461 dirs, 0 frozen-1124
movers, 0 8-pin movers; `stdlib_tls_alpn_xmod` argless golden, safe, and live
openSSL ALPN gates pass (7/7).

## Zig 0.17 oracle expectations

Recorded parity oracle is Zig 0.17.1 (Task 9j; archive `sha256 3581863e…`,
binary `sha256 58959f01…`; binary not re-run in this R task). The Zig 0.17
expectations are:

- Assignment is a statement, so assignment-ending blocks are `void`: `main.zig`
  rejects (Z98 retains accept; Item 1).
- Mixed prong types in a statement switch reject: `mixed_stmt_switch.zig`
  rejects (Z98 now rejects after F6 Item 2).
- A comptime-known selector analyzes only the taken prong: `comptime_selector`
  accepts (Z98 retains reject `error[3000]`; Item 3).
- `anyerror` is accepted: `anyerror_type.zig` accepts (Z98 retains reject
  `error[20]`; Item 4).
- Typed assignment-ended optional/error-union blocks reject:
  `typed_assign_block.zig` rejects both (Z98 retains accept; Item 5).

No byte-exact runtime GREEN stdout exists for this parity-only set; the GREEN
contract is the accept/reject split above.

## Ladder

Every canonical D16 probe showed its documented divergence on v179; the Item 2
mixed switches flip to the documented F6 reject, while Items 1, 3, 4, and 5
remain retained divergences; no ladder fallback was required.
