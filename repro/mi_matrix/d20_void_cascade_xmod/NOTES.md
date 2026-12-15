# D20 — Sema error cascades only partially suppressed

**Defect:** D20 (OPEN; partial fix; residual cascade). Ledger
`examples/compiler_defects.md` → `## D20`.
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5
`0e78817e97d520355ea13406a38c5637`).
**Corpus pin:** `scripts/stdlib/expected_dirs.txt` remains 478;
this directory is a non-`stdlib_*` `mi_matrix` probe directory, not a pin entry.

## Shape

`helper.zig` declares a genuine `pub fn vf() void {}` and no `nope` member.
Three entry probes, all using a function-local `const` for consistency:

- `main.zig` (deep9): `const p = &(((((((((h.nope))))))))); _ = p;` —
  the missing-member mark sits deeper than the 8-node
  `semaInitializerReportedError` walk, so the dependent void-declaration
  diagnostic is not suppressed.
- `simple.zig` (control): `const p = &h.nope; _ = p;` — depth-1 mark
  suppresses the dependent `error[3000]`; only `error[3060]` remains.
- `genuine_void.zig` (control): `_ = h.nope; const x = h.vf(); _ = x;` —
  a genuine `void` initializer still reports both `error[3060]` and
  `error[3000]` (suppression does not over-reach).

This is a diagnostic/cascade probe directory: no runtime `expected.txt` or
`expected.rc` is committed.

## Commands

From the repo root:

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
for p in main simple genuine_void; do
  "$ZIG" --check -ffast repro/mi_matrix/d20_void_cascade_xmod/$p.zig
  mkdir -p /tmp/r8_dump/$p
  "$ZIG" -ffast --dump-c89 --output-dir /tmp/r8_dump/$p \
      repro/mi_matrix/d20_void_cascade_xmod/$p.zig
done
```

## Observed current RED behavior (seed v179)

For every probe, `--check` and `--dump-c89` produce identical diagnostics:
stdout is empty, stderr begins with `Z98 Compiler 2026 (map: off)`, rc is 2,
and 0 `.c` files are emitted.

| Probe | `--check` rc | dump rc | `.c` | Diagnostics |
|---|---|---|---|---|
| `main.zig` (deep9) | 2 | 2 | 0 | `error[3000] cannot declare variable of type void` + `error[3060] no field or member function named 'nope' in module` |
| `simple.zig` | 2 | 2 | 0 | single `error[3060] no field or member function named 'nope' in module` |
| `genuine_void.zig` | 2 | 2 | 0 | `error[3060] no field or member function named 'nope' in module` + `error[3000] cannot declare variable of type void` |

Exact `--check` stderr for `main.zig` (`--dump-c89` is byte-identical):

```text
Z98 Compiler 2026 (map: off)
repro/mi_matrix/d20_void_cascade_xmod/main.zig:4:4: error[3000]: cannot declare variable of type void
    const p = &(((((((((h.nope)))))))));
    ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
repro/mi_matrix/d20_void_cascade_xmod/main.zig:4:26: error[3060]: no field or member function named 'nope' in module
    const p = &(((((((((h.nope)))))))));
                          ^^^^
```

Exact `--check` stderr for `simple.zig` (`--dump-c89` is byte-identical):

```text
Z98 Compiler 2026 (map: off)
repro/mi_matrix/d20_void_cascade_xmod/simple.zig:4:17: error[3060]: no field or member function named 'nope' in module
    const p = &h.nope;
                 ^^^^
```

Exact `--check` stderr for `genuine_void.zig` (`--dump-c89` is byte-identical):

```text
Z98 Compiler 2026 (map: off)
repro/mi_matrix/d20_void_cascade_xmod/genuine_void.zig:4:10: error[3060]: no field or member function named 'nope' in module
    _ = h.nope;
          ^^^^
repro/mi_matrix/d20_void_cascade_xmod/genuine_void.zig:5:4: error[3000]: cannot declare variable of type void
    const x = h.vf();
    ^^^^^^^^^^^^^^^^^
```

Current RED contract: deep9 cascades to `error[3000]` in addition to
`error[3060]`; simple control suppresses the cascade to a single `error[3060]`;
genuine void reports both diagnostics.

## Byte-exact GREEN contract

No runtime golden is committed (diagnostic-only probe; `dump` cannot emit C
until the error is fixed). GREEN contract:

- `main.zig`: `--check`/`--dump-c89` rc 2, empty stdout, stderr contains
  `error[3060] no field or member function named 'nope' in module` and contains
  NO `error[3000]` (single diagnostic).
- `simple.zig`: unchanged single `error[3060]`, no `error[3000]`.
- `genuine_void.zig`: unchanged both `error[3060]` and `error[3000]`
  (non-vacuity preserved).
- No fix is authorized here; this repro records the residual-cascade defect,
  not a claim that the whole family is fixed.

## Ladder

All canonical shapes fired on v179 (deep9 cascades to `error[3000]` +
`error[3060]`, simple control reports single `error[3060]`, genuine void reports
both diagnostics); no ladder fallback (depths 8..12, extra wrappers, or
local/module scope variants) was required.
