> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m3_px_variable_xmod

Purpose: Windows cross/Wine evidence for the P5-M3 Task 11b variable-size
windowed `std_gfx_px` open and the banded GDI present (design §8.1). The
fixture opens `gfxPxOpen` at 800x600 and 1024x768, locks the surface, fills a
deterministic per-row 565 pattern, unlocks, presents the full frame, exercises
the direct GDI 565 present (32-row bands), reads back rows 0, 31, 32, 63, 64,
and the last row via `GetPixel`, checks that `gfxPxDump` returns an empty slice
for a windowed `Gfx`, and closes.

- Consumes seed v164 (`std_gfx_px`, `std_gfx_px_core`, `std_gfx_pal`).
- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- Memory mode, `gfxPxAttach`, and the 640x480 memory canvas are unchanged.
- The direct `pxGdiPresent565` call is test evidence only: it proves the
  banded ~200 KiB BGRX DIB renders a full 800x600 / 1024x768 window correctly
  even when the Wine primary is not 565 and the px tier binds to GDI.
- The `GetPixel` readback checks the rows around the 32-row band boundaries so
  a band swap or vertical flip cannot pass. `GetPixel` is a fixture-local
  test-only declaration.
- Shared presenter checks (M6): after open the fixture asserts
  `gfxPxPresenterInfo` reports windowed kind/name `gdi`; after
  `gfxPxPresent` it asserts stats `presents=1`, `pixel_rects=1`,
  `forced_presents=0` and damage cleared, printing
  `pxvar presenter gdi WxH` and `pxvar stats presents=1 rects=1 WxH` for each
  size.
- Expected result: `XRUNRC=0`; the PE32 console image runs and prints, for each
  size, `pxvar open`, `pxvar presenter`, `pxvar fill`, `pxvar present`,
  `pxvar stats`, `pxvar gdi`, `pxvar band`, `pxvar dump-memory-only`, and
  `pxvar close`, then `px variable ok`.

Build command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m3_std/zig1_5_clean \
  repro/mi_matrix/win_m3_px_variable_xmod/main.zig \
  /tmp/p5m3_pxvar /tmp/p5m3_pxvar/prog.exe
```

Run command (isolated prefix):

```sh
WINEPREFIX="$HOME/.wine_p5m3_pxvar" WINEARCH=win32 \
  xvfb-run -a wine /tmp/p5m3_pxvar/prog.exe
```
