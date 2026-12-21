> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m4d_gfx_scroll_xmod

Purpose: Windows cross/Wine evidence for the P5-M4D Task 5 `std_gfx` cell
scroll and windowed sizing (design §6.2).

- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows-only cross
  fixture, like the other `win_*` repros.
- Memory mode: a 4x4 grid is shifted by `+1` and by `-1`; `gfxDumpGrid` must
  match the shifted cells after each successful `gfxScroll`.
- GDI windowed mode: a `100x40` open sizes the client/back buffer to `800x640`;
  `gfxTestResize` through `80x25` and back to `100x40` keeps the client, back
  buffer, and grid coherent (no `pollEvent` clipping). A separate `8x4` GDI
  window proves `gfxScroll` succeeds and the post-scroll `gfxDumpGrid` matches
  the shifted cells.
- Forced DirectDraw: the fixture sets the test-only `Z98_GFX_FORCE_DDRAW=1`
  switch and asserts the selected backend is DirectDraw, `gfxScroll` returns
  `false`, and the cell grid is unchanged.
- Shared cell presenter: asserts memory presenter kind/name and
  `presents=1 cells=3 runs=1`, printed as
  `gfx presenter=memory presents=1 cells=3 runs=1` (additive golden line).
- Existing `Z98_GFX_SOFTWARE=1` selects the GDI path. Both switches are read
  once at open; the fixture sets them through a fixture-local
  `SetEnvironmentVariableA` declaration (not a new stdlib binding owner).
- `ScrollDC` is USER32, declared by `std_win32_gdi.zig` (the shared DC/blit
  owner), whitelisted in `check_win9x_imports.sh`, and pinned in
  `check_win32_bindings.sh`.

## Build

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m4d_work/zig1_5_clean \
  repro/mi_matrix/win_m4d_gfx_scroll_xmod/main.zig \
  /tmp/p5m4d_gfx_scroll /tmp/p5m4d_gfx_scroll/prog.exe
```

## Run

```sh
WINEPREFIX="$HOME/.wine_p5m4d_gfx_scroll" WINEARCH=win32 \
  xvfb-run -a wine /tmp/p5m4d_gfx_scroll/prog.exe
```

Expected: stdout byte-identical to `expected.txt`, run exit code `0`
(`mem scroll ok`, `gdi size ok`, `gdi scroll ok`,
`ddraw scroll false ok`, shared presenter line, `gfx scroll ok`).

## Import gate

```sh
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4d_gfx_scroll/prog.exe 9x
```

Expected: `IMPORT GATE PASS (9x)`; DLLs are GDI32, KERNEL32, USER32 only.
