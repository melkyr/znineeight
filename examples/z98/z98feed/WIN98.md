> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98feed on Windows 98 / Win9x

- Build: frozen seed v183 (P5M5 post-audit stdlib batch) compiler, `-osw` target, no-CRT PE32 console/GUI
  entry via `scripts/win32_cross/cross_nocrt.sh` with
  `EXTRA_LIBS="-lwsock32 -luser32 -lgdi32 -lshell32 -ladvapi32"`; the
  `tier_feed.sh` gate runs `check_win9x_imports.sh 9x` on the production image.
- CLI/service: `z98feed --refresh [--feed N] [--quiet]` and
  `z98feed --resident` unchanged (argv/env/cred file beside the executable,
  plain HTTP or TOFU-pinned TLS, exit codes 0–4, hourly resident spawn).
- Reader: `z98feed ui` opens the 100×40 `std_gfx` window (DirectDraw7/GDI
  fixed cell grid), maps raw events through `common/ui_replay`, and paints
  semantic `std_ui` cells through `common/ui_gfx` with theme/grid settings in
  `ui_settings.ini`. The same reader module also runs under a lightweight
  `std_resident` instance so `o` can show the article URL QR window through
  `std_resident.showQrWindow`/`pollQrWindow` (with a `common/qr_bmp` fallback
  file beside the executable). `Ctrl+C` uses the shared `common/ui_gfx`
  clipboard adapter and reports failures in the inline attention row.
- Store/preview: reader opens `feeds.ini`/`feedNNN.dat`/`refresh.state`
  instantly without network, keeps the compact item cache ≤512 KiB, and lays
  out HTML/XHTML descriptions with `std_html`/`std_flow` into the `std_ui`
  pager (measured preview ≤20 ms on the recorded fixture; fixed app peak
  <3 MiB, well under the 64 MB P2/300 ceiling).
- Pager/keys: Space/PgDn/PgUp/Home/End scroll the article pager (scroll mode
  default); Enter marks read and focuses the pager; Esc walks the hierarchy
  (modal → search → refresh cancel → inline error → pager→list). Tabs 1..9
  select the first nine feeds, 0 selects All; feeds beyond nine are reached
  through the All tab and Feed column only (Ctrl+F picker is rejected).
- Kit / operator gate: the kit generator emits prebuilt and source variants
  `z98feed_{owc,mingw,msvc}_{crt,nocrt}`; real Win98/OWC/MSVC builds,
  window/QR/clipboard behavior, and live feed/TLS runs remain operator-only
  **PENDING**.
- Verification: `tests/tier_feed.sh` builds and runs the recorded native
  fast/safe drivers and semantic token-grid goldens, plus the guarded no-CRT
  Win9x cross-build/import gate. Live feed/TLS hardware verification remains
  operator evidence; Wine/Xvfb is not a Win98 hardware claim.
