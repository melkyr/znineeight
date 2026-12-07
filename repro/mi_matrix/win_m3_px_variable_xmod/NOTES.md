# win_m3_px_variable_xmod

Purpose: Windows cross/Wine evidence for the P5-M3 Task 11b variable-size
windowed `std_gfx_px` open (design §8.1). The fixture opens `gfxPxOpen` at
800x600 and 1024x768, locks the surface, fills two corner pixels, unlocks,
presents the full frame, exercises the full-frame GDI 565 present, checks that
`gfxPxDump` now returns an empty slice for a windowed `Gfx`, and closes.

- Consumes seed v163 (`std_gfx_px`, `std_gfx_px_core`, `std_gfx_pal`).
- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- Memory mode, `gfxPxAttach`, and the 640x480 memory canvas are unchanged.
- The direct `pxGdiPresent565` call is test evidence only: it proves the static
  BGRX DIB covers a full 800x600 / 1024x768 window even when the Wine primary
  is not 565 and the px tier binds to the GDI fallback.
- Expected result: `XRUNRC=0`; the PE32 console image runs and prints, for each
  size, `pxvar open`, `pxvar fill`, `pxvar present`, `pxvar gdi`,
  `pxvar dump-memory-only`, and `pxvar close`, then `px variable ok`.

Build command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m3_std/zig1_5_clean \
  repro/mi_matrix/win_m3_px_variable_xmod/main.zig \
  /tmp/p5m3_pxvar /tmp/p5m3_pxvar/prog.exe
```

Run command (isolated prefix):

```sh
WINEPREFIX=/tmp/p5m3_pxvar_wine WINEARCH=win32 xvfb-run -a wine /tmp/p5m3_pxvar/prog.exe
```
