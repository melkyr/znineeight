> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# owc_cdecl_def_fnptr_xmod

P5-M2 Investigation Task I1. Focused `-osw` repro for the OWC **cdecl function
definition / forward declaration versus `Z98_CDECL` function-pointer consumer**
failure. The callback is defined in `callbacks.zig` and its address is taken in
`main.zig`, so the emitted forward declaration and definition live in the
`callbacks_*.h/.c` pair while the consumer typedef lives in
`zig_special_types.h`.

- Seed: v160, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_binding_std/zig1_5_clean` (v160 gate compiler)
- Not in `scripts/stdlib/expected_dirs.txt`; runs cleanly on Linux (no output).

## Dump

```sh
rm -rf /tmp/i1_cdecl && mkdir -p /tmp/i1_cdecl
/tmp/p5m2_binding_std/zig1_5_clean -osw \
  --lib-dir /tmp/p5m2_binding_std/lib --output-dir /tmp/i1_cdecl \
  repro/mi_matrix/owc_cdecl_def_fnptr_xmod/main.zig
```

## Pre-fix emitted shape (the defect)

```c
/* zig_special_types.h:21 */
typedef void (Z98_CDECL *zT_430A6DAC_FP_void_int)(int);
/* callbacks_*.h:9 — forward declaration, bare */
void zF_D42D8E73_handler(int);
/* callbacks_*.c:3 — definition, bare */
void zF_D42D8E73_handler(int x) { ... }
/* main_*.c:7 — assignment to the Z98_CDECL qualified type */
zT_1 = zF_D42D8E73_handler;
```

OWC 1.9 applies `__watcall` to the bare definition/declaration (its default is
not cdecl), so the assignment is a hard error:

```text
E1010 Type mismatch
source conversion type is 'void (*)(int)'
target conversion type is 'void (__cdecl *)(int)'
```

This reproduces kit v1 `z98drop/main_E62FAFF1.c:184,186,188,190,192`,
`z98shot/main_B3A3431A.c:1954`, `z98time/main_011CAC85.c:2720`, and
`z98res/main_CF2E8C5C.c:5845`.

## Why host/MinGW gates cannot catch it

`gcc`/MinGW default to cdecl, so a bare definition and a
`__attribute__((cdecl))` pointer are the same type; the kit's MinGW compile
passed. Only OWC (or a textual gate) sees the mismatch.

## Post-fix frozen shape (F1)

```c
typedef void (Z98_CDECL *zT_430A6DAC_FP_void_int)(int);
void Z98_CDECL zF_D42D8E73_handler(int);
void Z98_CDECL zF_D42D8E73_handler(int x) { ... }
zT_1 = zF_D42D8E73_handler;
```

Both the forward declaration and the definition must carry `Z98_CDECL`; adding
it to only one is an OWC redeclaration/ABI hazard.

## F1 gate assertions (to add; not active in I1)

```text
emit_contains      (Z98_CDECL *zT_
emit_line_all      void Z98_CDECL ;; _handler(int);
emit_contains      void Z98_CDECL ;; _handler(int x) {
```

The postfix `void Z98_CDECL <name>` form is the OWC-valid declaration spelling.
Actual OWC compile and callback calling-convention behavior remain
operator-hardware checks.
