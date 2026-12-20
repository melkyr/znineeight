> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m3_wallpaper_xmod

Purpose: Windows cross/Wine evidence for `std_shell.setWallpaper`
(P5-M3 spec §7.11). Writes a tiny 2x2 24-bit BMP, calls `setWallpaper` with its
absolute path, then reopens `HKCU\Control Panel\Desktop` and asserts
`TileWallpaper` and `WallpaperStyle` are the `REG_SZ` string `"0"`.

- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- The registry reads use fixture-local `RegOpenKeyExA`/`RegQueryValueExA`
  declarations. They are test-only, not a shared Win32 binding owner and not a
  Task 19 import-whitelist addition.
- Production `setWallpaper` uses a local `SystemParametersInfoA` declaration in
  `std_shell_pal.zig` plus `TileWallpaper=0`/`WallpaperStyle=0` writes; no new
  shared Win32 binding owner and no `GetDeviceCaps`.
- Expected result after Task 10a: `XRUNRC=0`; the PE32 console image runs,
  sets the wallpaper under Wine, and prints `wallpaper ok`.

Command (RED before Task 10a: expect `XRUNRC=DUMPFAIL`):

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m3_work/zig1_5_clean \
  repro/mi_matrix/win_m3_wallpaper_xmod/main.zig \
  /tmp/p5m3_wallpaper /tmp/p5m3_wallpaper/prog.exe
```

Run:

```sh
WINEPREFIX=/tmp/p5m3_wine WINEARCH=win32 xvfb-run -a wine /tmp/p5m3_wallpaper/prog.exe
```
