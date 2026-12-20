> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D20 — Sema error cascades only partially suppressed

**Defect:** D20 (CLOSED by D20/F2 iterative initializer mark search; historical
partial-fix provenance retained below). Ledger `examples/compiler_defects.md`
→ `## D20`.
**Fixed compiler (F2):** `/tmp/z98-f-plan/f2/zig1_5_clean` (self-host fixed
point `3b5b0637f362ff3a290fe8c540384a9b`, hop1 == hop2 == hop3).
**Historical baseline compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean`
(md5 `0e78817e97d520355ea13406a38c5637`).
**Corpus pin:** `scripts/stdlib/expected_dirs.txt` remains 478;
this directory is a non-`stdlib_*` `mi_matrix` probe directory, not a pin entry.

## Shape

`helper.zig` declares a genuine `pub fn vf() void {}` and no `nope` member.
Six entry probes, all using a function-local `const` for consistency:

- `main.zig` (deep9): `const p = &(((((((((h.nope))))))))); _ = p;` —
  the historical Task 3b-C depth-8 recursive walk missed this mark and
  cascaded to the dependent void-declaration diagnostic.
- `simple.zig` (control): `const p = &h.nope; _ = p;` — depth-1 mark
  suppressed the dependent `error[3000]`; only `error[3060]` remains.
- `genuine_void.zig` (control): `_ = h.nope; const x = h.vf(); _ = x;` —
  a genuine `void` initializer still reports both `error[3060]` and
  `error[3000]` (suppression does not over-reach).
- `deep8.zig` (F2 boundary, previously cascading): 8 parenthesis pairs around
  `h.nope` in the local `const p = &(...)` form.
- `deep10.zig` (F2 deeper sema coverage): 10 parenthesis pairs around `h.nope`
  in the local `const p = &(...)` form.
- `genuine_deep8.zig` (F2 pure deep genuine-only control): only
  `const x = ((((((((h.vf()))))))));` (8 pairs), no missing-member mark;
  0 `error[3060]` and genuine `error[3000]` remains diagnosed.

This is a diagnostic/cascade probe directory: no runtime `expected.txt` or
`expected.rc` is committed.

## Commands

From the repo root:

```sh
ZIG=/tmp/z98-f-plan/f2/zig1_5_clean
for p in main simple genuine_void deep8 deep10 genuine_deep8; do
  "$ZIG" --check -ffast repro/mi_matrix/d20_void_cascade_xmod/$p.zig
  mkdir -p /tmp/r8_dump/$p
  "$ZIG" -ffast --dump-c89 --output-dir /tmp/r8_dump/$p \
      repro/mi_matrix/d20_void_cascade_xmod/$p.zig
done
bash scripts/compiler/gate_module_member_diag.sh "$ZIG"
```

Both `-ffast` and `-fsafe` were run for `--check` and `--dump-c89`.

## Historical RED behavior (seed v179; provenance preserved)

For every probe, `--check` and `--dump-c89` produced identical diagnostics:
stdout empty, stderr begins with `Z98 Compiler 2026 (map: off)`, rc 2, and
0 `.c` files emitted.

| Probe | `--check` rc | dump rc | `.c` | Historical diagnostics |
|---|---|---|---|---|
| `main.zig` (deep9) | 2 | 2 | 0 | `error[3000] cannot declare variable of type void` + `error[3060] no field or member function named 'nope' in module` |
| `simple.zig` | 2 | 2 | 0 | single `error[3060] no field or member function named 'nope' in module` |
| `genuine_void.zig` | 2 | 2 | 0 | `error[3060] no field or member function named 'nope' in module` + `error[3000] cannot declare variable of type void` |
| `deep8.zig` | 2 | 2 | 0 | `error[3000]` + `error[3060]` (cascade at old fence) |
| `deep10.zig` | 2 | 2 | 0 | `error[3000]` + `error[3060]` (cascade at old fence) |
| `genuine_deep8.zig` | 2 | 2 | 0 | genuine `error[3000]` only (0 `error[3060]`) |

Exact historical `--check` stderr for `main.zig` (`--dump-c89` byte-identical):

```text
Z98 Compiler 2026 (map: off)
repro/mi_matrix/d20_void_cascade_xmod/main.zig:4:4: error[3000]: cannot declare variable of type void
    const p = &(((((((((h.nope)))))))));
    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
repro/mi_matrix/d20_void_cascade_xmod/main.zig:4:26: error[3060]: no field or member function named 'nope' in module
    const p = &(((((((((h.nope)))))))));
                          ^^^^
```

The historical Task 3b-C helper
(`semaInitializerReportedError(self, node_idx, depth)`) used recursion with a
depth-8 fence: a marked child at depth 9 or deeper was never reached, so
`main.zig` (deep9), `deep8.zig` (mark at depth 9), and `deep10.zig` cascaded.
F2 replaced that search with the iterative stack-first `[64]u32` worklist in
`semaInitializerReportedError(self, node_idx) bool`, with arena spill only
beyond 64, removing the depth argument and depth-exhausted false arm while
preserving the mark query, kind guards, early true, and `TYPE_VOID` caller
behavior.

## GREEN behavior after D20/F2

For every probe, `--check` and `--dump-c89` produce identical diagnostics in
both modes: stdout empty, stderr begins with `Z98 Compiler 2026 (map: off)`,
rc 2, and 0 `.c` files emitted.

| Probe | `--check` rc | dump rc | `.c` | Diagnostics |
|---|---|---|---|---|
| `main.zig` (deep9) | 2 | 2 | 0 | single `error[3060]`, 0 `error[3000]` |
| `simple.zig` | 2 | 2 | 0 | single `error[3060]`, 0 `error[3000]` |
| `genuine_void.zig` | 2 | 2 | 0 | one `error[3060]` + one genuine `error[3000]` |
| `deep8.zig` | 2 | 2 | 0 | single `error[3060]`, 0 `error[3000]` |
| `deep10.zig` | 2 | 2 | 0 | single `error[3060]`, 0 `error[3000]` |
| `genuine_deep8.zig` | 2 | 2 | 0 | 0 `error[3060]` + one genuine `error[3000]` |

Exact F2 `--check` stderr for `deep8.zig` (`--dump-c89` byte-identical):

```text
Z98 Compiler 2026 (map: off)
repro/mi_matrix/d20_void_cascade_xmod/deep8.zig:4:25: error[3060]: no field or member function named 'nope' in module
    const p = &((((((((h.nope))))))));
                         ^^^^
```

Exact F2 `--check` stderr for `deep10.zig` (`--dump-c89` byte-identical):

```text
Z98 Compiler 2026 (map: off)
repro/mi_matrix/d20_void_cascade_xmod/deep10.zig:4:27: error[3060]: no field or member function named 'nope' in module
    const p = &((((((((((h.nope))))))))));
                           ^^^^
```

Exact F2 `--check` stderr for `genuine_deep8.zig` (`--dump-c89` byte-identical):

```text
Z98 Compiler 2026 (map: off)
repro/mi_matrix/d20_void_cascade_xmod/genuine_deep8.zig:4:4: error[3000]: cannot declare variable of type void
    const x = ((((((((h.vf()))))))));
    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
```

## Verification summary

- `scripts/compiler/gate_module_member_diag.sh "$ZIG"` PASS: reject 5×`3060`
  with no `3000`/`3042`/`3023`; combined genuine `3000`; deep8 single `3060`
  no `3000`; genuine_deep8 0 `3060` + one genuine `3000`; valid module member
  emits 6 `.c`, and its emitted program builds and runs rc 0.
- Adjacent controls `var_declared_void` and `euvoid_val_catch` retain
  `error[3000]` and emit 0 `.c` in both modes.
- Memory: invalid `deep10.zig` run (`--markers --track-memory --check -ffast`)
  produced 141 stderr lines / 2509 B and max RSS 3560 KB (v179 historical:
  145 lines / 2708 B, max RSS 3944 KB); `track-memory:` is only printed on a
  successful emission path. Normal self-compile (`--markers --track-memory
  --dump-c89 sf/src/main.zig`) rc 0, 52 `.c`, 51732 stderr lines / 608161 B,
  max RSS 22004 KB, `track-memory: perm=1023K mod=1023K scr=790K pool=20383K
  type_db=504K total=2836K`.
- Full corpus classify (1461 dirs) had zero class movers among the 1450
  pre-R baseline entries; only the new R fixtures contributed new entries (the
  D20 diagnostic probe now classifies FAIL because its intended cascade
  `error[3000]` is gone, leaving 0 `.c` with no `3000`; frozen-1124 untouched).
- Self-host closure: hop1 == hop2 == hop3 ==
  `3b5b0637f362ff3a290fe8c540384a9b`.

## Ladder

All canonical shapes fired on v179 (deep9/deep8/deep10 cascaded to
`error[3000]` + `error[3060]`, simple control single `error[3060]`,
`genuine_void` retained `3060` + `3000`, and pure `genuine_deep8` retained its
genuine `3000` with 0 `3060`); no ladder fallback was required.
Depth11/12 remain the independent parser expression recursion cap (12), not a
D20 sema contract.
