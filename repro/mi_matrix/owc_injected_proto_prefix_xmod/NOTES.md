> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# owc_injected_proto_prefix_xmod

P5-M2 Investigation Task I1. Focused `-osw` repro for the OWC **injected
prototype prefix-form** failure. It imports the real owners, so the dump carries
the actual stdlib injections — no copy of the literal is embedded here.

- Seed: v160, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_binding_std/zig1_5_clean` (v160 gate compiler)
- Not in `scripts/stdlib/expected_dirs.txt`; dump-only Windows cross fixture.

## Dump

```sh
rm -rf /tmp/i1_inj && mkdir -p /tmp/i1_inj
/tmp/p5m2_binding_std/zig1_5_clean -osw \
  --lib-dir /tmp/p5m2_binding_std/lib --output-dir /tmp/i1_inj \
  repro/mi_matrix/owc_injected_proto_prefix_xmod/main.zig
```

`main` calls `shell32`/`wsock32` surfaces only so the owning modules survive
DCE. This is not a host runtime fixture.

## Pre-fix emitted shape (the defect)

```c
/* std_win32_shell_547433DF.h:8 */
Z98_STDCALL int Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);
/* std_net_A8A17192.h:10 (inside #ifdef _WIN32) */
Z98_STDCALL int gethostname(char*, int);
```

OWC 1.9 rejects both:

```text
std_win32_shell_547433DF.h(8): Error! E1026: Invalid declarator
std_win32_shell_547433DF.h(8): Error! E1009: Expecting ';' but found 'int'
std_net_A8A17192.h(10): Error! E1026: Invalid declarator
std_net_A8A17192.h(10): Error! E1009: Expecting ';' but found 'int'
```

Observed in kit v1 `qrtool`, `z98drop`, `z98res`, `z98shot`, `z98time` logs.

## Post-fix frozen shape (F1)

```c
/* std_win32_shell_547433DF.h */
int Z98_STDCALL Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);
/* std_net_A8A17192.h (inside #ifdef _WIN32) */
int Z98_STDCALL gethostname(char*, int);
```

This matches the OWC-valid postfix form already used by the resident WndProc
(`int Z98_STDCALL residentWndProc(...)`, kit `std_resident_pal_CFD1E20D.c:1129`).

## F1 gate assertions (to add; not active in I1)

```text
emit_contains      int Z98_STDCALL Shell_NotifyIconA(unsigned long,
emit_contains      int Z98_STDCALL gethostname(char*, int);
emit_not_contains  Z98_STDCALL int Shell_NotifyIconA
emit_not_contains  Z98_STDCALL int gethostname
```

OWC 1.9 acceptance of the postfix form remains an operator-hardware check;
MinGW gcc accepts both forms, so it cannot authorize the fix.
