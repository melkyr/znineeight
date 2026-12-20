> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m3_screen_metrics_xmod

Purpose: Windows cross/Wine evidence for `std_gdi_capture.screenMetrics`
(P5-M3 spec §7.10). Asserts only that the primary screen width and height are
non-zero; no specific resolution is required, because Xvfb/Wine owns the
display size.

- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- Uses only the existing local `GetSystemMetrics` in `std_gdi_capture.zig`;
  no `GetDeviceCaps`, no `GetDC`/`ReleaseDC`.
- Expected result after Task 10a: `XRUNRC=0`; the PE32 console image runs and
  prints `screenMetrics <w>x<h>` and `screen metrics ok`.

Command (RED before Task 10a: expect `XRUNRC=DUMPFAIL`):

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m3_work/zig1_5_clean \
  repro/mi_matrix/win_m3_screen_metrics_xmod/main.zig \
  /tmp/p5m3_screen /tmp/p5m3_screen/prog.exe
```

Run:

```sh
WINEPREFIX=/tmp/p5m3_wine WINEARCH=win32 xvfb-run -a wine /tmp/p5m3_screen/prog.exe
```
