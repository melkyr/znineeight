> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98dav on Windows 98 / Win9x

- Build: frozen seed v183 (P5M5 post-audit stdlib batch) compiler, `-osw` target, no-CRT PE32 console/GUI
  entry via `scripts/win32_cross/cross_nocrt.sh` with
  `EXTRA_LIBS="-lwsock32 -luser32 -lgdi32"`; the Tier A2 gate runs
  `check_win9x_imports.sh 9x` on the production image.
- CLI: `z98dav ls|get|put|rm|mkdir|move ...` unchanged (argv/env/cred file
  beside the executable, plain HTTP or TOFU-pinned TLS, exit codes 0–4).
- Commander: `z98dav ui` opens the 100×40 `std_gfx` window (DirectDraw7/GDI
  path, fixed cell grid), polling WM events through `common/ui_replay` and
  painting semantic `std_ui` cells through `common/ui_gfx` with theme/grid
  settings in `ui_settings.ini`. Passwords from the Connect modal are masked and
  never logged; Remember writes `z98dav.cred` through `common/cred.zig` with
  crash-redaction registration.
- Memory: fixed app state ≈260 KB; remote/local listing storage ≤64 KiB each;
  queue ≤64 KiB; transfer buffers are streamed by `std_dav` (32 KiB HTTP
  buffer), well under the <3 MiB app peak and 64 MB P2/300 ceiling.
- Local files: downloads use `std_path83` 8.3 sanitized names inside the local
  root; traversal display names from remote listings never escape the root.
- Kit / operator gate: the kit generator emits prebuilt and source variants
  `z98dav_{owc,mingw,msvc}_{crt,nocrt}`; real Win98/OWC/MSVC builds, window
  pixels, and live NAS/WebDAV/TLS runs remain operator-only **PENDING**.
- Verification: `tests/tier_dav.sh` builds and runs the recorded native
  fast/safe drivers and token-grid goldens, plus the guarded no-CRT Win9x
  cross-build/import gate. Live NAS/TLS hardware verification remains operator
  evidence; Wine/Xvfb is not a Win98 hardware claim.
