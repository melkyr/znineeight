> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D22 — OpenWatcom bare/cdecl function-pointer types are not cdecl

**Defect:** D22 (CLOSED at v156, `9b0f17fb…`; ID preserved).
**Ledger:** `examples/torrent_example_defects.md` → `## D22`.
**Compiler used (historical pre-fix record; superseded by v156 `9b0f17fb…`):** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`main.zig` makes an indirect call through a bare function-pointer type. It is
correct on Linux; the same emitted type uses the wrong convention on
OpenWatcom 1.9 because the pointer typedef has no explicit cdecl qualifier.

## Linux baseline

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D22_owc_bare_fnptr/main.zig
# rc=0
/tmp/pxfix_close/zig1_5_clean -ffast \
    --output-dir /tmp/compiler_defects_out/D22_owc_bare_fnptr/main \
    repro/compiler_defects/D22_owc_bare_fnptr/main.zig
# rc=0
sh /tmp/compiler_defects_out/D22_owc_bare_fnptr/main/build_target.sh linux \
    /tmp/compiler_defects_out/D22_owc_bare_fnptr/main/main
# rc=0
/tmp/compiler_defects_out/D22_owc_bare_fnptr/main/main
# stdout: "5", rc=0
```

Emitted function-pointer typedef and indirect call:

```c
#ifndef ZIG_FNPTR_zT_DDF5E411_FP_int_int_int
#define ZIG_FNPTR_zT_DDF5E411_FP_int_int_int
typedef int (*zT_DDF5E411_FP_int_int_int)(int, int);
#endif

zT_DDF5E411_FP_int_int_int f;
...
zT_9 = f((int)((int)zT_5), (int)((int)zT_7));
```

There is no `Z98_CDECL` / `__cdecl` on the typedef, so OWC treats the bare
function-pointer convention as its default, not cdecl.

## OWC 1.9 (Win32) build/run steps

On the Windows 9x/P4 machine, from a command window:

```bat
C:\WATCOM\OWSETENV.BAT
```

Then dump the windows target into an output directory and run the generated
OpenWatcom build:

```sh
/tmp/pxfix_close/zig1_5_clean -osw -ffast \
    --output-dir <out> repro/compiler_defects/D22_owc_bare_fnptr/main.zig
```

```bat
cd <out>
build_owc_nocrt.bat
prog.exe
```

`build_owc_nocrt.bat` is the generated OWC 1.9 script (`wcc386 @z98_cc.rsp ...`
then `wlink @z98_link.lnk`). No host/Linux failure is expected; the OWC leg is
where the convention mismatch is observable.

## Expected fix contract

Emit an explicit cdecl calling convention on bare/cdecl function-pointer
typedefs used for indirect calls, so OWC 1.9 calls them with the same ABI as
the target function.
