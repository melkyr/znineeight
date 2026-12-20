> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D19 — Module/type values in value positions

**Defect:** D19 (CLOSED 2026-12-16 via F7a–F7e, with accepted deep-parenthesis
residual 2A; historical v179 parity-gap record below; ledger
`examples/compiler_defects.md` → `## D19`).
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

## F7a–F7e fixed closure (2026-12-16)

Compiler: `/tmp/z98-f-plan/f7e/zig1_5_clean`, self-host fixed point
`7165b807fae260ea4d1b6f7e70b4f716` (hop1 == hop2, explicit hop3 == hop2).
Both `-ffast` and `-fsafe` modes agree (subject to the accepted
deep-parenthesis type-value residual below).

| Shape | File | check rc | dump rc | `.c` | Diagnostics / build |
|---|---|---|---|---|---|
| `const a = h.sub; _ = a;` | `main.zig` | 0 | 0 | 5 | 0 warnings; build/run rc 0 |
| `_ = h.sub;` | `probe_module_value.zig` | 0 | 0 | 5 | exactly one `warning[3023]: module used as value expression`, no `error[3042]`; build/run rc 0 |
| `_ = &h.sub;` | `probe_address_of_module.zig` | 2 | 2 | 0 | one `error[3000]: cannot take the address of a module; expected value, found module` |
| `_ = i32;` | `probe_type_value.zig` | 2 | 2 | 0 | one `error[3000]: expected value, found type` |
| `const g = h.sub; _ = g.nope;` | `probe_bad_member.zig` | 2 | 2 | 0 | one `error[3060]: no field or member function named 'nope' in module` |

Implementation summary:

- F7a rejects missing module members on `module_type` aliases with marked
  level-0 `error[3060]` (no lowering `3042`/`3023` cascade).
- F7b rejects `&module` operands in sema with marked level-0 `error[3000]`
  (`cannot take the address of a module; expected value, found module`);
  `error[3043]` is never reached. Sibling `&<type>` behavior was intentionally
  not implemented or authorized and remains unchanged/accepted (`_ = &i32;` is
  rc 0; no address-of-type diagnostic exists).
- F7c rejects shallow type-value discards with level-0 `error[3000]: expected
  value, found type` and extends the type-value predicate to nested module
  bases (iterative `semaResolveModuleBase`); `alias_value_reject_xmod` is
  `3000 10`. The predicate has a fixed 8-parenthesis cap (`guard < 8`), so the
  accepted residual under "Known accepted residual (2A)" below remains.
- F7d accepts unannotated immutable module-scope module aliases with zero C
  storage and zero `__module_init` store, and rejects mutable module-scope
  `var` bindings with level-0 `error[3000]: cannot declare mutable variable of
  module type; use 'const'`. Conditional-`@import` bindings are unchanged.
- F7e (operator Option 5A) accepts direct module-member discards with exactly
  one `warning[3023]: module used as value expression` and returns `TEMP_NONE`
  with no `error[3042]`; acceptance is gated to direct discard RHS contexts
  (`_ = h.sub;`, paren-transparent `_ = (h.sub);`) via
  `lowerNodeIsDirectDiscardRhs`. Both the trampoline field-access step and the
  recursive fallback carry the same helper-gated module-member warning path.
  Non-discard value positions such as `x = h.sub;` retain rejection
  (`rc=2`, 0 `.c`, `error[3042]`). `_ = a;` for a module-scope alias remains
  warning-free. This is an explicitly documented Z98 divergence from Zig
  0.17.1, which rejects `_ = h.sub;`; the frozen
  `repro/mi_matrix/module_as_value` fixture remains `OK` (5 `.c`, 1×
  `warning[3023]`, gcc/run rc 0), giving 0 frozen-1124 class movers.

### Known accepted residual (2A, D19/F7c)

`semanticAnalyzerExprIsTypeValue` (`sf/src/semantic_analyzer.zig:7746-7756`)
has a fixed 8-parenthesis cap (`guard < 8`). Eight or more parenthesis pairs
around named type values (`i32`, an alias, or `module.T`) bypass type-value
detection and can pass check/dump and emit invalid C (`zT_0 = i32;`). Affected
callers include discard, ordinary assignment, return, direct/fn-value call
arguments, and module-scope initializer. The parser allows up to 11 top-level
parenthesis pairs (10 in call arguments), and this is not fixed under the F
plan; it is accepted and tracked as a follow-up. D19 closure provenance above
is preserved.

`regress/` controls cover legal module-scope alias read/call/store/address/type,
chained/parenthesized/re-exported/conditional aliases (all rc 0 build/run, no
alias storage), module-scope `var` rejects, address-of-module rejects, shallow
type-value discard rejects (deep 8+ parenthesis residual accepted above),
`nondiscard_assign_member` (`x = h.sub;`) reject, and deep parenthesized
missing-member suppression. Zig 0.17.1 oracle provenance above is historical
and unchanged.


## Ladder

Every canonical D19 probe shows its documented divergence on v179; no ladder
fallback was required.
