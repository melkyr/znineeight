> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D20 — sema error cascades only partially suppressed

**Defect:** D20 (open; residual cascades).
**Ledger:** `examples/torrent_example_defects.md` → `## D20`.
**Compiler used:** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`helper.zig` has a genuine `pub fn vf() void {}` and no `nope` member.
`main.zig` is the deep (>8 node) missing-member case; `simple.zig` is the
depth-1 case with no cascade; `genuine_void.zig` verifies the suppression does
not over-reach.

## Commands

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D20_void_cascade/<probe>.zig
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D20_void_cascade/<probe> \
    repro/compiler_defects/D20_void_cascade/<probe>.zig
```

## Observed current results

| Probe | `--check` rc | dump rc | `.c` | Diagnostics |
|---|---|---|---|---|
| `main.zig` (`const p = &(((((((((h.nope)))))))));` inside `main`) | 2 | 2 | 0 | `error[3000] cannot declare variable of type void` + `error[3060] no field or member function named 'nope' in module` |
| `simple.zig` (`const p = &h.nope;` inside `main`) | 2 | 2 | 0 | single `error[3060]` — no `error[3000]` |
| `genuine_void.zig` (`_ = h.nope; const x = h.vf();`) | 2 | 2 | 0 | `error[3060]` + `error[3000]` (non-vacuity preserved) |

The deep case reproduces the residual cascade: the mark is deeper than the
8-node `semaInitializerReportedError` walk, so the dependent void-declaration
diagnostic is not suppressed. The simple case still suppresses it. A genuine
void initializer still reports both diagnostics, so the walk has not been
over-broadened.

**Boundary note.** The ledger's `/tmp/t3bD/d20/deep9.zig` probe was also
re-tried at module scope. On this compiler the cascade appears only for a
function-local `const`; at module scope the paren form reports the single
`error[3060]`. The fixture therefore places the deep probe inside `main`, which
reproduces the ledger's two-diagnostic result exactly. The `simple.zig` and
`genuine_void.zig` shapes also use a local `const` for consistency.

## Expected fix contract

The residual-cascade fix must extend/remove the depth limit so the deep
missing-member case reports only `error[3060]`, while `genuine_void.zig`
continues to report both `error[3060]` and `error[3000]`. No fix is authorized
here; this is the residual-cascade repro, not a claim that the whole family is
fixed.
