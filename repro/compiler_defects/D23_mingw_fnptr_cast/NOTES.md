> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D23 — MinGW GCC 3.4.2 traps incompatible Win32 function-pointer casts

**Defect:** D23 (CLOSED at v156, `9b0f17fb…`; ID preserved).
**Ledger:** `examples/torrent_example_defects.md` → `## D23`.
**Compiler used (historical pre-fix record; superseded by v156 `9b0f17fb…`):** `/tmp/pxfix_close/zig1_5_clean`
(md5 `a2fc81055dc1cb7a67099fe3934d22ee`, v153 fixed point).

`main.zig` declares a minimal std_file-style `extern "stdcall"` Win32 import
(`CreateFileA`) and calls it. The emitter wraps the call in a generic
`FS_...` function-pointer cast with Z98 types, not the real Win32 C types.

No Linux runtime failure is expected; this fixture exists to pin the emitted-C
cast shape and the P4/MinGW manual build.

## Commands and observed results

```sh
/tmp/pxfix_close/zig1_5_clean --check -ffast \
    repro/compiler_defects/D23_mingw_fnptr_cast/main.zig
# rc=0

/tmp/pxfix_close/zig1_5_clean -osw -ffast \
    --output-dir /tmp/compiler_defects_out/D23_mingw_fnptr_cast/main \
    repro/compiler_defects/D23_mingw_fnptr_cast/main.zig
# rc=0, 5 .c files
```

Generated C (current compiler):

```c
void* CreateFileA();

zT_23 = ((zT_04A29DB2_FS_void__unsigned_c)CreateFileA)(
    zT_7, (unsigned int)((unsigned int)zT_15), ... );
```

Generated typedef:

```c
#ifndef ZIG_FNPTR_zT_04A29DB2_FS_void__unsigned_c
#define ZIG_FNPTR_zT_04A29DB2_FS_void__unsigned_c
typedef void* (Z98_STDCALL *zT_04A29DB2_FS_void__unsigned_c)(
    unsigned char*, unsigned int, unsigned int, void*,
    unsigned int, unsigned int, void*);
#endif
```

The cast's Z98 types are not the real Win32 header types (`LPCSTR` is
`const char*`, `LPDWORD` is `unsigned long*`, etc.).

## GCC 3.4.2 symptom and workaround

- GCC warns `function called through a non-compatible type`.
- MinGW GCC 3.4.2 replaces the call with `int $5`; the call disappears
  (modern GCC warns but still emits the call).
- Direct-call shape (bypassing the cast) keeps `CreateFileA`, `ReadFile`,
  `WriteFile`, and `MoveFileA` as direct `call _CreateFileA@28`, etc.
- `CloseHandle` survives because `void*`/`i32` exactly match `HANDLE`/`BOOL`.

P4/MinGW manual build: dump with `-osw`, then use the generated
`build_mingw_crt.bat` / `build_mingw_nocrt.bat` (or the project
`build_mingw_full.bat`) and inspect the object for `int $5` / missing imports.

## Expected fix contract

When the call-site module's C include set provides the platform/Windows header
declaration, emit the direct extern call (`CreateFileA(args)`) so the header's
`WINAPI` stdcall prototype is authoritative. Otherwise keep the `FS_...` cast
only when its Z98 type exactly matches the real prototype; do not cast through
a mismatched generic function-pointer type. This is an emitter fix, not a
control-flow or block-layout change.
