> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98epub on Windows 98 / Win9x

- Build: frozen seed v183 (P5M5 post-audit stdlib batch) compiler, `-osw`
  target, no-CRT PE32 console/GUI entry via
  `scripts/win32_cross/cross_nocrt.sh` with
  `EXTRA_LIBS="-luser32 -lgdi32 -lshell32"`; the Tier A6 gate runs
  `check_win9x_imports.sh 9x` on the production image.
- CLI: `z98epub --import <book.epub>` unchanged (argv/exit codes 0–4);
  `z98epub ui` opens the 100x40 interactive library + paginated reader on
  Windows.
- Reader: `z98epub ui` opens the 100x40 `std_gfx` window (DirectDraw7/GDI
  fixed cell grid), maps raw events through `common/ui_replay`, and paints
  semantic `std_ui` cells through `common/ui_gfx` with theme/grid settings in
  `ui_settings.ini`. Library columns/import progress/remove, reader header,
  paginated pager, TOC tree, bookmarks, goto/search, links (including
  `chapters.map` full-spine internal href resolution and entity/duplicate/
  empty-nested fragment targets), canonical measure-76 offset conversion across
  measure changes, and clipboard use the shared app-common conventions. External
  links copy the URL to the clipboard inline; no QR window is used. Import
  progress cancel is honored during archive reading and before extraction; the
  frozen A5 extraction call is synchronous/atomic once started.
- Memory: fixed app state 68,224 bytes + shared 2,944 KiB production work arena
  (split into 192 KiB metadata, 256 KiB record I/O scratch, and one transient
  chapter/layout/search scan) = measured runtime peak 3,082,880 bytes `<3 MiB`;
  UI import with the 2 MiB archive cap = 5,177,880 bytes `<5 MiB`. Page turns
  are O(1) index-only/dirty-diff via cached `page_canonical` per-page anchors
  (measured 2–3 ms `<=5 ms`; near-limit >15,000-line chapter 3 ms); one chapter
  is loaded at a time (`<=1 MiB`).
- Kit / operator gate: the kit generator emits prebuilt and source variants
  `z98epub_{owc,mingw,msvc}_{crt,nocrt}`; real Win98/OWC/MSVC builds and
  interactive library/reader pixels remain operator-only **PENDING**.
- Verification: `tests/tier_epub.sh` builds and runs the recorded native
  fast/safe drivers (`epub_test.zig`, `reader_ui_test.zig`) and semantic
  token-grid goldens, plus the guarded no-CRT Win9x cross-build/import gate.
  Live Windows/Wine interaction remains operator evidence; Wine/Xvfb is not a
  Win98 hardware claim.
