> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# conditional_import_if_xmod — §4 conditional `@import`, if/else form (T0, RED before any fix)

## What it tests
Spec §4: `const impl = if (@isWindows()) @import("a.zig") else @import("b.zig");`
must resolve to the LIVE module (the Zig idiom z9play M6 wants for per-platform
backends). `import_expr` in expression position (`semantic_analyzer.zig` /
`type_resolver.zig` / `lower.zig` handle it only at decl/member positions
today), plus the §3 sema fold so the untaken arm's `@import` is never resolved.

## Measured pre-fix (2026-10-16, seed-built `/tmp/d1d2_build/zig1_5_clean`, md5 `f18b69ece1917bf970a036b276e5e403`, `-ffast --dump-c89`)
- dump rc=0, 6 `.c` — NEITHER `a_zig`/`a_*.c` NOR `b_zig`/`b_*.c` module
  emitted (the `import_expr`s in the if arms are dropped).
- gcc `-c` of `main_D1CCDD00.c` FAILS:
  `main_D1CCDD00.c:29:24: error: 'zT_4294967295' undeclared (first use in this function)`
  (`impl.ping()` calls through a garbage/unresolved module value — the
  documented "currently yields void"/unresolved behavior).

## Expected classification
- RED pre-fix: **FAIL** (emitted `.c` present but gcc-invalid). Recorded before
  any fix.
- After T4 (conditional `@import` resolution): `impl` = live module
  (`b` on linux, `a` on `-osw`); only the live module is resolved/emitted;
  stdout `b ping\ncond import if ok\n` (linux) / `a ping\ncond import if ok\n`
  (`-osw`), rc 0 → class **OK** (this NEW fixture's designed FAIL→OK flip).
  Goldens captured by T4 at fix time (GREEN contract in main.zig header).

## Why no expected.txt/expected.rc
No runtime golden is measurable pre-fix (the frontend accepts but emits
gcc-invalid C; the build dies before run). zT_missing_fwd_xmod defect-repro
shape (NOTES + sources). T4 captures goldens at fix time.

## T4 flip (2026-10-17) — designed FAIL→OK
Measured on the T4 fixed point `e7099859f44e8050e7738be8545e8a58`
(seed-built `/tmp/d1d2_t4/zig1_5_clean`, `-ffast`):
- linux: dump rc 0 — `b_958020B9.c` PRESENT, `a_*` ABSENT; `build_target.sh
  linux` clean; run `b ping\ncond import if ok\n` rc 0 (3x byte-identical).
- `-osw`: dump rc 0 — `a_67A30D4C.c` PRESENT, `b_*` ABSENT; `build_target.sh
  mingw` (i686-w64-mingw32-gcc) clean; wine run `a ping\ncond import if ok\n`
  rc 0 (the WIN arm executed — `@isWindows()` polarity follows the CLI target).
- Goldens captured at the flip (`scripts/stdlib/run_fixtures.sh --capture`):
  `expected.txt` = `b ping\ncond import if ok\n` (25 B), `expected.rc` = 0
  (linux contract; the `-osw` contract is the `a ping` twin above). Class file
  line: **FAIL → OK** (designed new-fixture mover; frozen-corpus untouched).
