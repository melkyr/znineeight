> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# mingw_z98drop_crash_provenance_xmod

P5-M2 Investigation Task I2. Evidence-only repro for the reported `z98drop`
MinGW runtime crash (`exception 05H`, `EAX=00000000`, `0xAAAAAAAA` stack
poison). There is no new Z98 source here: the fixture is the real app plus the
kit-v1 artifact. The point is provenance, not a product repro.

- Seed: v160, `/tmp/p5m2_binding_std/zig1_5_clean`
- Kit: `lin_bin/p5_m2_kit/z98drop/` (git-ignored, generated at `bc870b0f`)
- Stale artifact: `lin_bin/p5_m2_kit/z98drop/mingw_out/prog.exe`

## Reported signature (kit-v1 `Mingw_error.txt`)

```text
PROG caused an exception 05H in module PROG.EXE at 0187:00406857.
EAX=00000000 CS=0187 EIP=00406857
Stack dump:
007ff1f4 00000004 00000001 aaaaaaaa aaaaaaaa aaaaaaaa aaaaaaaa ...
```

## Stale-artifact reproduction under Wine

```sh
rm -rf /tmp/z98drop_stale && mkdir -p /tmp/z98drop_stale
cp lin_bin/p5_m2_kit/z98drop/mingw_out/prog.exe /tmp/z98drop_stale/
cd /tmp/z98drop_stale
WINEDEBUG=-all WINEPREFIX=/tmp/wineprefix_z98 timeout 30 wine prog.exe
```

Observed (Wine 32-bit, same registers/backtrace as the Win98 report):

```text
Unhandled exception: page fault on read access to 0xffffffff in 32-bit code (0x00406855).
EIP:00406855 ESP:006cf2d0 EBP:006cf2f8
EAX:00000000 ...
Stack dump:
0x006cf2d0: 006cf2e4 00000004 00000001 aaaaaaaa
0x006cf2e0: aaaaaaaa aaaaaaaa aaaaaaaa aaaaaaaa
Backtrace:
=>0 0x00406855 in prog
  1 0x004068d3 in prog
  2 0x00406b22 in prog
```

`0x00406855` disassembles to `int $0x5` in `_zF_A919DEDF_fillRandom`; it
immediately follows the two `nullCstr()` calls and precedes the place where the
CryptoAPI call belongs. The stale object has **no** undefined
`CryptAcquireContextA`/`CryptGenRandom`/`CryptReleaseContext`, and also no
`GetCurrentProcessId`/`GlobalMemoryStatus`; it contains `int $0x5` traps in
several modules. It was built from a different/inconsistent artifact set (old
MinGW-era objects; it imports USER32 + msvcrt but not ADVAPI32/SHELL32).

## Current kit is not the stale artifact

Re-emitting the current entry with v160 reproduces the kit C byte-for-byte:

```sh
rm -rf /tmp/z98drop_emit && mkdir -p /tmp/z98drop_emit
/tmp/p5m2_binding_std/zig1_5_clean -osw -o /tmp/z98drop_emit \
  examples/z98/z98drop/main.zig
md5sum /tmp/z98drop_emit/drop_679B6EA1.c \
  lin_bin/p5_m2_kit/z98drop/drop_679B6EA1.c
```

Both are `1f74fc0866ffea870a92dd6131898853`.

Compiling that C with current `i686-w64-mingw32-gcc` (GCC 12-win32) produces a
normal `fillRandom`:

```text
call *__imp__CryptAcquireContextA@20
call *__imp__CryptGenRandom@12
call *__imp__CryptReleaseContext@8
```

No `int $0x5` is emitted. Building and running the fresh current kit under Wine
(both CRT and no-CRT with the missing app libs supplied) starts normally,
creates `drop.state`/`drop.log`, logs `listen`, and stays in the resident loop
until the harness timeout. There is no crash.

## Classification

**Stale/mismatched generated-C/stdlib artifact set, not a live app/current
generated-C defect.** It is not app logic, not current generated C, not
startup/no-CRT, not the resident loop, and not missing config (config is
optional; first run creates the token/state). The current kit C builds with
proper CryptoAPI imports and runs under Wine. `0xAAAAAAAA` is the Z98 `-fsafe`
poison value in locals; the

triggering instruction is the deliberate `int $0x5` trap in the stale object,
not a hardware divide/abort fault.

The durable F2 consequence is **artifact provenance**: kit evidence must be
generated and captured in a clean per-toolchain run, never by mixing objects or
logs from different builds. F2's log separation and regenerated kit make the
stale capture impossible to misread as the current result.
