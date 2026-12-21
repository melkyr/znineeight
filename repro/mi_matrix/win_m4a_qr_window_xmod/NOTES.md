> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m4a_qr_window_xmod

Purpose: Windows cross/Wine evidence for the Task 4 resident QR window.

- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows-only fixture.
- `resident.openTest` builds a test resident (no tray/mutex). `showQrWindow`
  opens a non-blocking shared pixel window (`gfxPxOpen`, 565) sized to the
  QR + quiet zone + one 8x16 caption row, draws white/black modules with
  `gfxPxFill` and the caption with the shared `gfxPxGlyphRun`, presents via
  `gfxPxPresent`, and returns without pumping.
- After each open/drain the fixture asserts the QR shared presenter snapshot
  (`std_resident_pal.qrPresenterSnapshot`): kind `gdi`, `presents=1`,
  `pixel_rects=1`, `forced_presents=0`, damage cleared, and prints
  `qr presenter=gdi presents=1 rects=1`.
- The fixture drains the initial resize/focus events with `pollQrWindow`
  (bounded loop), then injects real input through fixture-local `FindWindowA` +
  `PostMessageA` test declarations (not new stdlib binding owners):
  `WM_KEYDOWN`/`VK_ESCAPE` closes, and `WM_LBUTTONDOWN` closes. Between each it
  asserts the next `pollQrWindow` returns false. `closeQrWindow` is exercised
  directly and is idempotent.
- No nested `GetMessage`/`gfxPxWaitEvent` pump: the only drain is
  `pollQrWindow` -> `pal.qrPoll` -> `gfxPxPollEvent`.
- `check_win32_bindings.sh` is unchanged; no new GDI symbol is added. The
  window/GDI resources stay owned by `std_gfx_px`/`std_gfx_pal`.
- The pinned golden is the observed Wine stdout. It includes the existing
  `std_gfx_pal` DirectDraw setup lines and `gfxPx: backend=gdi` (Wine's
  non-565 primary selects the shared pixel GDI fallback), plus the additive QR
  shared presenter stats line after each open/drain.
- `expected.txt`: the recorded stdout below; `expected.rc`: `0`.

## Build

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/win_m4a_qr_window_xmod/main.zig \
  /tmp/p5m4a_qr_win /tmp/p5m4a_qr_win/prog.exe
```

## Run

```sh
WINEPREFIX="$HOME/.wine_p5m4a_qr" WINEARCH=win32 \
  xvfb-run -a wine /tmp/p5m4a_qr_win/prog.exe
```

Expected: stdout byte-identical to `expected.txt`, run exit code `0`
(`qr open`, `esc close`, `click close`, `close ok`, `qr window ok`).

## Import gate

```sh
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4a_qr_win/prog.exe 9x
```

Expected: `IMPORT GATE PASS (9x)`; DLLs are ADVAPI32, GDI32, KERNEL32,
SHELL32, USER32 only.
