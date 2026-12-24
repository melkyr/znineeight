> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m2_shell_gfx_xmod

Purpose: combined-import regression fixture for the P5-M2 Win32 binding owner
(design §10.1). `std_shell` and `std_gfx` enter one Windows translation unit;
`std_gfx_pal`'s non-lean `<windows.h>` pulls `shellapi.h`, so this guards the
type-compatible `Shell_NotifyIconA` injection from `std_win32_shell` alongside
the real shellapi prototype.

- Seed: v159, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_std/zig1_5_clean`
- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- Expected result after Task 11c: `XRUNRC=0`; the PE32 console image runs and
  prints a non-empty exe dir, a non-empty writable dir, and `gfx wheel lines=3`.
- M6 additive shared-presenter check: asserts memory presenter kind/name and
  `presents=1 cells=3 runs=1`, printed as
  `gfx shared presenter=memory presents=1 cells=3 runs=1`.

Command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m2_std/zig1_5_clean \
  repro/mi_matrix/win_m2_shell_gfx_xmod/main.zig \
  /tmp/p5m2_shell_gfx /tmp/p5m2_shell_gfx/prog.exe
```

Run:

```sh
xvfb-run -a wine /tmp/p5m2_shell_gfx/prog.exe
```
