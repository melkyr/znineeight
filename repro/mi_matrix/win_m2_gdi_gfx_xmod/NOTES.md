> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m2_gdi_gfx_xmod

Purpose: combined-import regression fixture for the P5-M2 Win32 binding owner
(design §10.1). `std_gdi_capture` and `std_gfx` enter one Windows translation
unit; before Task 11e the seven GDI DC/object/blit declarations were owned
twice (`std_gdi_capture` and `std_gfx_pal`), a §12 ownership-gate failure. After
Task 11e both consume the shared `std_win32_gdi` owner.

- Seed: v159, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_std/zig1_5_clean`
- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- Expected result after Task 11e: `XRUNRC=0`; the PE32 console image runs and
  prints a screen geometry line (or `gdi capture unavailable` without X),
  `gfx wheel lines=3`, and `gdi_gfx ok`.
- M6 additive shared-presenter check: the fixture calls `gfxPresenterInfo`/
  `gfxPresentCells`/`gfxPresenterStats` on a memory surface and asserts
  `presenter=memory presents=1 cells=3 runs=1`, printed as
  `gfx shared presenter=memory presents=1 cells=3 runs=1`.

Command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m2_std/zig1_5_clean \
  repro/mi_matrix/win_m2_gdi_gfx_xmod/main.zig \
  /tmp/p5m2_gdi_gfx /tmp/p5m2_gdi_gfx/prog.exe
```

Run:

```sh
xvfb-run -a wine /tmp/p5m2_gdi_gfx/prog.exe
```
