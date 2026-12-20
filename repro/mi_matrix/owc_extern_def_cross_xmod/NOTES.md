> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# owc_extern_def_cross_xmod

P5-M2 Investigation Task I1, review-1 Critical C1 (cross-module variant).
`zz.zig` owns a Z98 `extern "c"` definition; `main.zig` imports and calls it.
Multi-file `-osw` emission adds a bare `int zz();` to `main_*.c` even though
`main_*.h` already includes `zz_*.h` with the typed declaration. After F1 the
owner's declaration/definition are `Z98_CDECL`; the stale bare line must be
removed (C1 invariant) or OWC sees two conventions.

- Seed: v160, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_binding_std/zig1_5_clean`
- Dump-only; not in `scripts/stdlib/expected_dirs.txt`.

## Dump

```sh
rm -rf /tmp/i1_c1_cross && mkdir -p /tmp/i1_c1_cross
/tmp/p5m2_binding_std/zig1_5_clean -osw \
  --lib-dir /tmp/p5m2_binding_std/lib --output-dir /tmp/i1_c1_cross \
  repro/mi_matrix/owc_extern_def_cross_xmod/main.zig
```

## v160 emitted C (pre-fix, verified)

```c
/* main_*.c:2 */
int zz();
/* main_*.h:6 */
#include "zz_*.h"
/* zz_*.h:9 */
int zz(int);
/* zz_*.c:3 */
int zz(int x) { ... }
```

Post-F1 without the C1 fix, `main_*.c` would carry bare `int zz();` while
`zz_*.h`/`zz_*.c` carry `Z98_CDECL`; OWC rejects the convention conflict.

## Frozen F1 fix (skip, not rewrite)

Skip `emitExternDeclFor` for names with a Z98 extern definition in the current
compilation (slot `is_extern & 2`, existing extern-definition set). The owner's
typed header declaration is authoritative.

## Gate assertions (F1)

```text
emit_not_contains  int zz();
emit_contains      int Z98_CDECL zz(int);
emit_contains      int Z98_CDECL zz(int x) {
```

RED on v160, GREEN after F1. OWC acceptance remains hardware-only.
