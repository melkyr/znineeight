> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m5_px_shared_xmod

Purpose: Windows cross/Wine evidence for Task C5 shared pixel presenter,
additive RGB32 surface, HWND accessor and pre-D3D7 CPU/GDI/DD7-software nearest
scaling (scale 1..4).

- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture
  driven by `scripts/stdlib/run_present_backend_fixtures.sh`.
- Memory path: `gfxPxOpenRgb32Memory` 8x4, presenter info is `memory` with all
  caps false, `gfxPxWindowHandle` is null, `gfxPxRgb32Lock` returns a 32-word
  `0x00RRGGBB` slice, damage coalesces touching rects, `gfxPxPresentScaled`
  accepts scale 1..4 with filter 0, rejects scale 0/5 and reserved filter 1,
  and stats report 4 presents/4 pixel rects.
- Windowed path: `gfxPxOpenRgb32` 160x120, `gfxPxWindowHandle` is the native
  HWND (`g.opaque.win`), presenter info is `d3d7` with `hardware_scale=true`
  (other caps false) when the D3D7 device is available, else `gdi` with all
  caps false on host Wine/forced fallback; RGB32 lock/unlock fills a
  deterministic lane pattern, and `gfxPxPresentScaled` succeeds for scale 1..4
  (invalid args rejected).
- GDI/Wine readback: the fixture calls the GDI nearest-scaled present directly
  with scale 2 (same evidence pattern as `win_m3_px_variable_xmod`) and reads
  back pixels through a fixture-local `GetPixel` declaration to prove the
  nearest sample mapping (`dest (2x,2y) <- src (x,y)`). No new stdlib binding
  owner is added.
- Retains existing 565 expectations: `win_m3_px_variable_xmod`,
  `win_m4a_qr_window_xmod`, and `win_m4d_gfx_scroll_xmod` remain in the same
  runner with unchanged behavior/goldens.
- Expected output tags: `pxshared memory ok`, `pxshared windowed ok`,
  `pxshared scaled ok`, `pxshared gdi readback ok`, `pxshared ok`; exit code 0.

Build/run is wrapped by `scripts/stdlib/run_present_backend_fixtures.sh`
(`ZIG=<zig1_5_clean> OUT=<scratch> sh scripts/stdlib/run_present_backend_fixtures.sh`).
