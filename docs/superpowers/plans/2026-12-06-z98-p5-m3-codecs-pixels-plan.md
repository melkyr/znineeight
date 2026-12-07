# Z98 P5-M3 — Codecs and Pixels Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the M3 image pipeline: decode PNG/JPEG/GIF/BMP/TGA/PNM, resize/fit/compose, write BMP, set a Win98 wallpaper, and provide a minimal viewer and collection/fetch app.

**Architecture:** Reuse-first stdlib: extend `std_deflate`, `std_bmp`, `std_gdi_capture`, `std_shell`; add only `std_json`, `std_image`, `std_zip`, `std_png`, `std_pngenc`, `std_jpeg`, `std_gif`, `std_tga`, `std_pnm`. Stdlib owns codec/math; apps own source policy, collection, manifest adapters, watermark layout, and wallpaper/setting policy. Freeze stdlib once, rotate seed at authorized reopen points (current v166), then build apps against it.

**Tech Stack:** Z98 -> C89, existing seed/archive/test scripts, MinGW/OWC/MSVC compatibility wrappers, Win9x PE32 no-CRT, Wine/Xvfb evidence only.

**Spec:** `docs/superpowers/specs/2026-12-06-z98-p5-m3-codecs-pixels-design.md`

> **2026-12-07 operator amendment:** M3 app budget is 24,000,000 B live
> image-pipeline bytes (source + decoded + one fit intermediate; excludes the
> 565 surface, stack, and code). Codec scratch arenas are approved:
> `std_jpeg.decode(..., scratch, ...)` and `std_image.fitCrop(..., scratch, ...)`.
> Task 11c reopens the freeze for bounded JPEG/fit lifetimes and rotates seed
> v165. Task 11d applies the D33 parameter-shadowing workaround and rotates
> seed v166. Encoded app source is capped at 10,000,000 B.
>
> **2026-12-07 post-M3 amendment:** Tasks 21-23 add the top-right z98wall
> calendar with local PC date and optional `credit=`, clear z98view
> opening/unsupported messages, document the interlaced-PNG limit without
> converting the user's file, and investigate `-fsafe`/`-ffast` startup. These
> are app/docs changes; no stdlib or seed change.

## Global Constraints

- Start from seed v161: fixed point `1a42993a219f5f402bd906503ba814d5`, 88 std files / 87 `std_*.zig` / by-path 70.
- No new compiler feature. If Z98 cannot express a required codec/image/JSON construct, STOP and reopen a compiler plan.
- No stdlib change after the Task 11 freeze. If an app finds a stdlib defect, reopen Task 11, rerun focused + full gate, and rotate a new seed.
- Focused stdlib fixtures during stdlib tasks; one full stdlib gate at Task 11; no full gate per module.
- Standard stdlib focused command: `ZIG=/tmp/p5m3_work/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m3_work/lib/; bash scripts/stdlib/run_fixtures.sh "$ZIG" <task fixture dirs>`. Use the exact dirs listed in each task.
- All image codecs output canonical RGBA8 image data; 4,000,000-pixel library cap and 2,000,000-pixel app cap; caller-owned arena allocation; apps may back stage arenas with `std_gpa`; 24,000,000 B live image-pipeline working set; encoded app source <=10,000,000 B; no hidden heap.
- BMP input profile: uncompressed `BI_RGB`, 1/4/8/24/32 bpp, bottom-up and top-down; 32-bit BGRX; reject RLE4/RLE8, BI_BITFIELDS, compressed.
- No `std_inflate`; extend `std_deflate`. No public `std_font8x16`; embed the verified public-domain 8x16 table privately in `std_image`. No app imports assets from another example.
- Reuse `std_http`/`std_tls_io`/`std_rootca`/`std_time_sync` for HTTPS; adapters stay app-side. No new TLS/HTTP module.
- Win9x wallpaper is BMP output only; screen-sized; `TileWallpaper=0`, `WallpaperStyle=0`; primary monitor only.
- Windows wrappers must be Win9x-safe: no `cd /d "%~dp0"`; do not use `%~dp0`; require running from the app directory. Compiler-generated scripts remain the compile step.
- Real Win98/Win9x hardware and OWC/MSVC on target are operator gates. Wine/Xvfb are evidence only.
- No app-to-app asset copy (the z9git `ca_store.bin` case is not a precedent). Use stdlib root CA `std_rootca`; document any external asset download separately.
- Use `fastedit`/`edit`; no Python/sed/awk source rewrites.
- No destructive git, no push, no merge before operator hardware signoff.
- Update `STD_README.MD` and current seed records after the Task 11 freeze, before apps.

## Review Focus

- **Resolution:** every wallpaper/composition gate uses 640x480, 800x600, 1024x768, 1280x1024, 1600x1200; 1024x768 is the P4 acceptance case.
- **Memory:** 4M pixel library cap, 2M app cap, 24,000,000 B live app image-pipeline budget, row streaming, stage-arena reset/release, encoded source <=10,000,000 B, no hidden heap; image metadata must not force align-8 across the codec stack.
- **C89/toolchain:** codec kernels compile under C89/OWC/MSVC; no unsupported C99 beyond the permitted 64-bit spelling; no `u8` overflow traps.
- **Win9x:** wallpaper BMP only; no stretch dependency; exact import gate; DDraw dynamic; wrapper entry points safe on `COMMAND.COM`.
- **Offline/corruption:** bad/empty cache, truncated manifest/codec, CRC mismatch must fail cleanly and keep the last wallpaper.
- **Kit usability:** one directory per app, clear app-toolchain wrapper names, no ambiguous generated scripts as the advertised entry point, logs retained.

---

### Task 0: M3 preflight and assumption gate

**Files:**
- Create: `docs/superpowers/specs/2026-12-06-z98-p5-m3-preflight.md`
- Create: `/tmp/p5m3_preflight/` probes (not committed)

**Interfaces:**
- Consumes: seed v161, current stdlib, M1/M2 modules, current Win9x/OWC tooling.
- Produces: GO/NO-GO, a recorded assumption ledger, and the shared work compiler at `/tmp/p5m3_work`.

- [ ] **Step 1: Build the work compiler.** Run `rm -rf /tmp/p5m3_work && bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m3_work`; expect hop1 == hop2 == `1a42993a...`, 88 lib files, 87 `std_*.zig`, by-path 70. Record archive/zip/manifest md5s.
- [ ] **Step 2: Verify reusable surfaces.** Use read-only probes to confirm `std_deflate.inflateRaw/inflateZlib`, `std_bmp` writer symbols, `std_gfx_px` lock/present symbols, `std_gdi_capture.screen`, `std_http.HttpTransport`, `std_tls_io`, `std_rootca`, `std_time_sync`, `std_shell`, `std_state`, `std_path83`, `std_file`, and `std_resident.Task/Ctx`.
- [ ] **Step 3: Verify names are free.** Confirm no `std_json`, `std_image`, `std_zip`, `std_png`, `std_pngenc`, `std_jpeg`, `std_gif`, `std_tga`, `std_pnm` files exist.
- [ ] **Step 4: Verify font/asset rule.** Confirm the existing 8x16 font is public-domain and can be copied into `std_image` with provenance; no app will import `examples/z98/undersanded`.
- [ ] **Step 5: Verify Z98 expressiveness.** Compile `/tmp` probes for a tagged-union JSON event, an RGBA8 struct, fixed codec tables, `std_gfx_px` calls, and `std_bmp` calls with `/tmp/p5m3_work/zig1_5_clean`.
- [ ] **Step 6: Verify toolchain.** Run `-osw` no-CRT probe compile, `scripts/compiler/gate_owc_conventions.sh`, and a MinGW `-std=c89 -pedantic` probe; record OWC/MSVC as target-only checks. Confirm `Z98_CDECL`/`Z98_STDCALL` spelling from F1.
- [ ] **Step 7: Verify Win9x imports.** List the exact required symbols (`GetSystemMetrics`, `SystemParametersInfoA`, `Reg*`, `CreateDIBSection`, `GetDC`, `ReleaseDC`, `StretchDIBits`, etc.); record additions needed in Task 19. Do not add `GetDeviceCaps`.
- [ ] **Step 8: Verify GDI/screen/wallpaper paths.** Confirm `GetSystemMetrics` returns screen size, `SystemParametersInfoA`/desktop registry style are testable under Wine, DDraw7 is dynamic, GDI DIB fallback exists, and DX7 headers are only required for GUI viewers. Hardware remains operator-only.
- [ ] **Step 9: Verify memory.** Record 4M pixel cap, 16MB RGBA image, 24bpp screen DIB sizes, row buffers, and peak budget.
- [ ] **Step 10: Write GO/NO-GO.** If any assumption is false, STOP and amend the plan; do not implement a workaround.
- [ ] **Step 11: Commit docs only.** `git add docs/superpowers/specs/2026-12-06-z98-p5-m3-preflight.md`; `git commit -m "docs(p5m3): preflight codec assumptions"`.

---

### Task 1: z98drop average transfer speed

**Files:**
- Modify: `examples/z98/z98drop/drop.zig`
- Modify: `examples/z98/z98drop/tests/tier_drop.sh`
- Modify: `examples/z98/z98drop/README.md`
- Modify: `lin_bin/cookbook.md`

**Interfaces:**
- Consumes: M2 `z98drop`, its `statusLine` console/log path, and `/tmp/p5m3_work`.
- Produces: receive average transfer-speed line used by the M3 cookbook and kit. (Operator ruling 2026-12-06: z98drop is an HTTP file receiver; there is no download/sent line. Measure achieved receive throughput only.)

- [ ] **Step 1: Add a failing tier assertion.** Extend `tier_drop.sh` to require the server's upload-receive completion `saved` line (console `run.log` and `drop.log`) to include `, [0-9]+ KB/s`. There is no download/sent line; none is asserted.
- [ ] **Step 2: Run the focused tier.** Run `ZIG=/tmp/p5m3_work/zig1_5_clean OUT=/tmp/p5m3_drop sh examples/z98/z98drop/tests/tier_drop.sh`; expect `TIER_DROP FAIL` on missing speed.
- [ ] **Step 3: Add timing fields and computation.** In `drop.zig`, add `transfer_start_ms` and `transfer_total_bytes` to `Conn`; start on the first received file-body byte (`onPartData`); compute `elapsed = max(1, now - start)`, `bps = bytes * 1000 / elapsed`, `KBps = (bps + 512) / 1024`; append `, N KB/s` to the existing `saved` line (e.g. `z98drop: saved "HELLO.TXT" (11 bytes), 1 KB/s`); `statusLine` already mirrors to `drop.log`.
- [ ] **Step 4: Run the focused tier.** Same command; expect `TIER_DROP PASS`.
- [ ] **Step 5: Update docs.** Add the new receive-speed line to `README.md` and `lin_bin/cookbook.md`.
- [ ] **Step 6: Commit.** `git add examples/z98/z98drop lin_bin/cookbook.md`; `git commit -m "example(p5m2): report transfer speed"`.

---

### Task 2: `std_json`

**Files:**
- Create: `sf/src/std_json.zig`
- Create: `repro/mi_matrix/stdlib_json_events_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create: `repro/mi_matrix/stdlib_json_limits_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std.arena`, `std_utf8` if needed.
- Produces: iterative `JsonEvent` stream for manifest and config parsing.

- [ ] **Step 1: Add both fixture dirs to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write fixtures.** Cover object/array/key/string/number/bool/null/done; escaped string; truncated input; depth cap; node cap; malformed syntax. Assert exact event text.
- [ ] **Step 3: Run RED.** `ZIG=/tmp/p5m3_work/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m3_work/lib/; bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_json_events_xmod`; expect missing module.
- [ ] **Step 4: Implement `std_json.zig`.** Use the exact spec §7.12 API; iterative state machine; no global buffer; no recursion; UTF-8 smoke; arena only for escapes.
- [ ] **Step 5: Run GREEN.** Run both fixtures and expect PASS.
- [ ] **Step 6: Commit.** `git add sf/src/std_json.zig repro/mi_matrix/stdlib_json_* scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add iterative JSON parser"`.

---

### Task 3: `std_image` and private 8x16 font

**Files:**
- Create: `sf/src/std_image.zig`
- Create: `repro/mi_matrix/stdlib_image_resize_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create: `repro/mi_matrix/stdlib_image_font_blend_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std.arena`, `std.math` only.
- Produces: canonical `Image` RGBA8; resize/fit/flip/rotate/blend; private font table; `drawText8x16`; `sniff`.

- [ ] **Step 1: Add fixtures before RED.**
- [ ] **Step 2: Write resize fixture.** 4x4 -> 2x2 box exact; 2x2 -> 4x4 bilinear exact; fit letterbox, fill crop, and stretch dimensions/corner pixels; rotate90 both directions plus flipH/flipV goldens; 4,000,000 accept and 4,000,001 `TooLarge`; `sniff` hits PNG/JPEG/GIF/BMP/TGA/PNM, WebP/AVIF/HEIC/JXL -> `unsupported`, truncated/unknown -> `unknown`.
- [ ] **Step 3: Write font/blend fixture.** Exact Porter-Duff /255 case; 8x16 glyph pixels at scale 1/2; fractional anchor not in this test; RGBA/alpha.
- [ ] **Step 4: Run RED.** `ZIG=/tmp/p5m3_work/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m3_work/lib/; bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_image_resize_xmod repro/mi_matrix/stdlib_image_font_blend_xmod`; expect missing module.
- [ ] **Step 5: Implement.** Copy the verified public-domain VGA8.F16 table into `std_image.zig` with provenance header; implement spec §7.8 APIs; no imports from examples.
- [ ] **Step 6: Run GREEN.** Same command; expect both PASS.
- [ ] **Step 7: Commit.** `git commit -m "feat(std): add RGBA8 image operations and font"`.

---

### Task 4: `std_deflate` gzip + `std_zip`

**Files:**
- Modify: `sf/src/std_deflate.zig`
- Create: `sf/src/std_zip.zig`
- Create: `repro/mi_matrix/stdlib_deflate_gzip_xmod/main.zig` + expected files
- Create: `repro/mi_matrix/stdlib_zip_extract_xmod/main.zig` + expected files
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_deflate.inflateRaw`, `std_crypto.crc32`, `std.arena`.
- Produces: gzip wrapper, public `adler32`, ZIP list/extract.

- [ ] **Step 1: Add fixtures before RED.**
- [ ] **Step 2: Write gzip fixture.** Valid gzip (FNAME and no FNAME), FEXTRA/FCOMMENT/FHCRC, CRC/ISIZE mismatch, truncated header, 4M boundary.
- [ ] **Step 3: Write ZIP fixture.** Stored and deflate entries, data descriptor, CRC mismatch, ZIP64 reject.
- [ ] **Step 4: Run RED.**
- [ ] **Step 5: Implement gzip and `adler32`; implement `std_zip` per spec §7.2.**
- [ ] **Step 6: Run GREEN.**
- [ ] **Step 7: Commit.** `git commit -m "feat(std): add gzip and ZIP extraction"`.

---

### Task 5: `std_bmp` read

**Files:**
- Modify: `sf/src/std_bmp.zig`
- Create: `repro/mi_matrix/stdlib_bmp_read_xmod/main.zig` + expected files
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_image.Image`.
- Produces: BMP input decode for 1/4/8/24/32 uncompressed BI_RGB.

- [ ] **Step 1: Add fixture before RED.**
- [ ] **Step 2: Write fixture.** 1/4/8/24/32 images; top-down and bottom-up; odd row padding; palette validation; 32-bit BGRX alpha; RLE/BI_BITFIELDS reject; 4,000,000 accept and 4,000,001 `TooLarge`.
- [ ] **Step 3: Run RED.**
- [ ] **Step 4: Implement `read(src, arena, max_pixels)` per spec §7.9; keep writer unchanged.**
- [ ] **Step 5: Run GREEN.**
- [ ] **Step 6: Commit.** `git commit -m "feat(std): add BMP reader"`.

---

### Task 6: `std_png`

**Files:**
- Create: `sf/src/std_png.zig`
- Modify: `sf/src/std_deflate.zig` (add `InflateSource`/`InflateSink`/`inflateZlibStream`)
- Create: `repro/mi_matrix/stdlib_png_decode_xmod/main.zig` + expected files
- Create: `repro/mi_matrix/stdlib_png_reject_xmod/main.zig` + expected files
- Modify: `scripts/stdlib/expected_dirs.txt`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md` (host baseline record)

**Interfaces:**
- Consumes: `std_deflate.inflateZlibStream`, `std_crypto.crc32`, `std_image.Image`.
- Produces: PNG decoder to RGBA8 using row streaming (peak ~16.3 MB at the 4M cap).

- [ ] **Step 1: Add fixtures before RED.**
- [ ] **Step 2: Write decode fixture.** Embedded small PNGs for 1/2/4/8-bit gray and 1/2/4/8-bit palette (each palette depth exercised), RGB, gray+alpha, RGBA; all five filters; 16-bit high-byte; tRNS color-key and alpha; concatenated IDATs; chunk-boundary splits; 4,000,000 accept / 4,000,001 `TooLarge`; `rowbytes > 16384` -> `TooLarge`.
- [ ] **Step 3: Write reject fixture.** Bad signature/CRC, palette OOB, Adam7, truncated.
- [ ] **Step 4: Host-only PngSuite baseline.** Run the PngSuite corpus outside the repo; record tool/version/commands in `sf/docs/tech_docs/14_p5_tool_suite.md`; never commit the corpus.
- [ ] **Step 5: Run RED.**
- [ ] **Step 6: Implement spec §7.3 with row streaming.** Add `std_deflate.inflateZlibStream` (`InflateSource`/`InflateSink`, 32 KiB window) and decode PNG rows through it; enforce `rowbytes <= 16384` (wider -> `TooLarge`).
- [ ] **Step 7: Run GREEN.**
- [ ] **Step 8: Commit.** Include `sf/src/std_deflate.zig` and `sf/docs/tech_docs/14_p5_tool_suite.md`; `git commit -m "feat(std): add PNG decoder"` (follow-up fixes use `fix(std): ...`).

---

### Task 7: `std_pngenc`

**Files:**
- Create: `sf/src/std_pngenc.zig`
- Create: `repro/mi_matrix/stdlib_png_encode_xmod/main.zig` + expected files
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_image.Image`, `std_deflate.adler32`, `std_crypto.crc32`.
- Produces: deterministic RGBA8 PNG with stored DEFLATE blocks.

- [ ] **Step 1: Add fixture before RED.**
- [ ] **Step 2: Write fixture.** Encode 1x1 and 4x4 RGBA; decode with `std_png` and compare bytes; output-size boundary.
- [ ] **Step 3: Run RED.**
- [ ] **Step 4: Implement spec §7.4; no compressor.**
- [ ] **Step 5: Run GREEN.**
- [ ] **Step 6: Commit.** `git commit -m "feat(std): add PNG encoder"`.

---

### Task 8: `std_gif`

**Files:**
- Create: `sf/src/std_gif.zig`
- Create: `repro/mi_matrix/stdlib_gif_decode_xmod/main.zig` + expected files
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_image.Image`.
- Produces: first-frame GIF87a/89a decode to RGBA8.

- [ ] **Step 1: Add fixture before RED.**
- [ ] **Step 2: Write fixture.** LZW KwKwK, clear/no-clear at 4096, code-width boundary, sub-block spanning, interlace, GCT/LCT, transparency, 4M boundary.
- [ ] **Step 3: Run RED.**
- [ ] **Step 4: Implement spec §7.6.**
- [ ] **Step 5: Run GREEN.**
- [ ] **Step 6: Commit.** `git commit -m "feat(std): add GIF decoder"`.

---

### Task 9: `std_tga` and `std_pnm`

**Files:**
- Create: `sf/src/std_tga.zig`
- Create: `sf/src/std_pnm.zig`
- Create: `repro/mi_matrix/stdlib_tga_decode_xmod/main.zig` + expected files
- Create: `repro/mi_matrix/stdlib_pnm_decode_xmod/main.zig` + expected files
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_image.Image`.
- Produces: TGA and P5/P6 decoders to RGBA8.

- [ ] **Step 1: Add fixtures before RED.**
- [ ] **Step 2: Write TGA fixture.** 8-bit color-mapped, type-3 grayscale, 16-bit 5551 alpha, 24/32-bit, TGA 2.0 footer, RLE 9/10/11 packets crossing scanlines, both origin bits, 4M boundary.
- [ ] **Step 3: Write PNM fixture.** P5/P6, comments, maxval 255, 4M boundary; ASCII forms reject.
- [ ] **Step 4: Run RED.**
- [ ] **Step 5: Implement spec §7.7.**
- [ ] **Step 6: Run GREEN.**
- [ ] **Step 7: Commit.** `git commit -m "feat(std): add TGA and PNM decoders"`.

---

### Task 10: `std_jpeg`

**Files:**
- Create: `sf/src/std_jpeg.zig`
- Create: `repro/mi_matrix/stdlib_jpeg_decode_xmod/main.zig` + expected files
- Create: `repro/mi_matrix/stdlib_jpeg_reject_xmod/main.zig` + expected files
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_image.Image`, `std_image.rotate90`, `std_image.flipH`, `std_image.flipV`.
- Produces: baseline JPEG decode to RGBA8.

- [ ] **Step 1: Add fixtures before RED.**
- [ ] **Step 2: Write decode fixture.** Grayscale, 4:4:4, 4:2:2, 4:2:0, restarts, Adobe APP14, EXIF orientation 1-8, 4M boundary.
- [ ] **Step 3: Write reject fixture.** Progressive SOF2, arithmetic, unsupported precision, truncated.
- [ ] **Step 4: Host-only IJG/ITU baseline.** Run the IJG/ITU JPEG corpus outside the repo; record tool/version/commands in `sf/docs/tech_docs/14_p5_tool_suite.md`; never commit the corpus.
- [ ] **Step 5: Run RED.**
- [ ] **Step 6: Implement spec §7.5: Huffman lookahead, AAN IDCT with folded dequant, merged upsample/color, range clamp.**
- [ ] **Step 7: Run GREEN.**
- [ ] **Step 8: Commit.** `git commit -m "feat(std): add baseline JPEG decoder"`.

---

### Task 10a: `std_gdi_capture.screenMetrics` and `std_shell.setWallpaper`

**Files:**
- Modify: `sf/src/std_gdi_capture.zig`
- Modify: `sf/src/std_shell.zig`, `sf/src/std_shell_pal.zig`
- Create: `repro/mi_matrix/win_m3_screen_metrics_xmod/main.zig`, `NOTES.md`
- Create: `repro/mi_matrix/win_m3_wallpaper_xmod/main.zig`, `NOTES.md`

**Interfaces:**
- Consumes: existing local `GetSystemMetrics` in `std_gdi_capture.zig`; existing `std_shell_pal` registry/GDI patterns.
- Produces: `std_gdi_capture.ScreenMetrics { width, height }` and `std_shell.setWallpaper(path)` before the Task 11 freeze. No new shared Win32 binding owner; no `GetDeviceCaps`.

- [ ] **Step 1: Write the two Windows cross fixtures first.** `win_m3_screen_metrics_xmod` asserts non-zero width/height. `win_m3_wallpaper_xmod` writes a tiny BMP, calls `setWallpaper`, then reads `HKCU\Control Panel\Desktop` with `RegOpenKeyExA`/`RegQueryValueExA` and asserts `TileWallpaper=0` and `WallpaperStyle=0`. The fixture declares `RegQueryValueExA` locally; it is test-only, not a shared owner or a Task 19 import-whitelist addition.
- [ ] **Step 2: Run RED.** `cp sf/src/std*.zig /tmp/p5m3_work/lib/`; cross-build both with `/tmp/p5m3_work/zig1_5_clean`; expect missing-symbol failure.
- [ ] **Step 3: Implement `screenMetrics` with `GetSystemMetrics(SM_CXSCREEN/SM_CYSCREEN)` only and `setWallpaper` with a local `SystemParametersInfoA` plus `TileWallpaper=0`/`WallpaperStyle=0` registry writes in `std_shell_pal.zig`.
- [ ] **Step 4: Run GREEN.** `cp sf/src/std*.zig /tmp/p5m3_work/lib/`; cross-build:
  `ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m3_work/zig1_5_clean repro/mi_matrix/win_m3_screen_metrics_xmod/main.zig /tmp/p5m3_screen /tmp/p5m3_screen/prog.exe`
  `ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32" bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m3_work/zig1_5_clean repro/mi_matrix/win_m3_wallpaper_xmod/main.zig /tmp/p5m3_wallpaper /tmp/p5m3_wallpaper/prog.exe`
  Then run both with an isolated prefix: `WINEPREFIX=/tmp/p5m3_wine WINEARCH=win32 xvfb-run -a wine /tmp/p5m3_screen/prog.exe` and `WINEPREFIX=/tmp/p5m3_wine WINEARCH=win32 xvfb-run -a wine /tmp/p5m3_wallpaper/prog.exe`.
  Expect `XRUNRC=0` and Wine rc 0. These are Windows cross fixtures, not `expected_dirs.txt` entries.
- [ ] **Step 5: Commit.** `git commit -m "feat(std): add screen metrics and wallpaper setter"`.

---

### Task 11: Stdlib freeze, seed v162, and STD_README update

**Files:**
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `STD_README.MD`, `release/seed/CHANGELOG.md`, seed archives
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh` current-count comments
- Modify: `scripts/stdlib/check_win32_bindings.sh` count contract

**Interfaces:**
- Consumes: all M3 stdlib modules and focused fixtures.
- Produces: frozen stdlib, seed v162, updated public inventory.

- [ ] **Step 1: Build the freeze compiler.** `rm -rf /tmp/p5m3_std; bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m3_std; ZIG=/tmp/p5m3_std/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m3_std/lib/`.
- [ ] **Step 2: Update the binding-gate count contract.** In `scripts/stdlib/check_win32_bindings.sh`, change the hard-coded v161 counts to v162: 97 std files, 96 `std_*.zig`, 17 re-exports, by-path 79, public/core 67, 11 PAL, 1 data. Do this before running the full gate.
- [ ] **Step 3: Run the full stdlib gate once.** `bash scripts/stdlib/verify_stdlib.sh "$ZIG"`; expect `STDLIB GATE OK` with the new fixture count (expected 404 = 389 + 15) and crosscheck 10/10.
- [ ] **Step 4: Run the binding gate and emit support.** `bash scripts/stdlib/check_win32_bindings.sh`; `bash scripts/check_emit_support.sh "$ZIG"`; both PASS.
- [ ] **Step 5: Rotate seed v162.** `bash scripts/seed/archive_seed.sh "$ZIG" /tmp/p5m3_std/gen release/seed/zig1-seed.tgz --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip`.
- [ ] **Step 6: Verify seed.** `ls sf/src/std*.zig | wc -l` = 97; `ls sf/src/std_*.zig | wc -l` = 96; by-path 79 = 67 public/core + 11 PAL + 1 data; binding gate prints `BINDING GATE OK (... 79 by-path = 67 public/core + 11 PAL + 1 data)`. Fixed point remains `1a42993a...`; archive/zip/manifest byte-identical to `sf/src`.
- [ ] **Step 7: Update `STD_README.MD` after freeze.** Set Shipped seed v162 and md5s; update 97/96/79; add all 9 new modules; list internal `std_win32_shell/base/gdi` owners from M2; revise the "Win32 declarations out of scope" line to say DDraw/audio/input remain out of scope while internal declaration owners exist.
- [ ] **Step 8: Update README/QUICK_REF/CHANGELOG and current-count comments.** Historical counts stay historical.
- [ ] **Step 9: Commit.** `git add` docs, seed, comments; `git commit -m "chore(p5m3): freeze stdlib and rotate seed v162"`.

---

### Task 11b: Reopen freeze — variable-size `std_gfx_px` window + banded GDI + seed v164

**Files:**
- Modify: `sf/src/std_gfx_px.zig`
- Modify: `sf/src/std_gfx_px_core.zig`
- Modify: `sf/src/std_gfx_pal.zig`
- Create: `repro/mi_matrix/win_m3_px_variable_xmod/main.zig`, `NOTES.md`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `STD_README.MD`, `release/seed/CHANGELOG.md`, `scripts/seed/build_from_seed.sh`, `scripts/seed/archive_seed.sh`
- Rotate: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`

**Interfaces:**
- Consumes: frozen v162, `std_gfx_px`.
- Produces: windowed `gfxPxOpen(title,w,h)` for `1..1600x1200`; banded GDI present (32-row, ~200 KiB static); memory mode and attach remain 640x480; seed v164.

- [ ] **Step 1: Add view limits + band size.** Add `MAX_VIEW_W = 1600`, `MAX_VIEW_H = 1200` in `std_gfx_px_core.zig`; raise `std_gfx_pal.zig` `PX_MAX_W/H` to the same. Set `PX_BAND_ROWS = 32` and `PX_DIB_BYTES_MAX = PX_DIB_STRIDE_MAX * PX_BAND_ROWS` (204,800 B). Keep `MAX_PX_W/H` (memory mode) at 640x480.
- [ ] **Step 2: Variable windowed open + banded GDI.** In `gfxPxOpen`, replace the equality check with `w==0 or h==0 or w>MAX_VIEW_W or h>MAX_VIEW_H -> OpenFailed`; update the comment. Do not change `gfxPxOpenMemory` (640x480) or `gfxPxAttach` (640x480). Document/guard `gfxPxDump` as memory-mode-only. Rewrite `pxGdiPresent565` to present the clipped rect in 32-row bands through `g_px_dib` (bottom-up per band, one lock, `SetDIBitsToDevice`/`StretchDIBits` per band); no heap/CreateDIBSection.
- [ ] **Step 3: Windows cross fixture + band test.** `win_m3_px_variable_xmod` opens 800x600 and 1024x768, fills a row/band pattern/locks/presents/closes, rc0; run under isolated Wine prefix + Xvfb; include a deterministic band-boundary check (rows 31/32, 63/64) via a pure native-testable helper or `GetPixel` readback. Not an `expected_dirs` entry.
- [ ] **Step 4: Focused regression.** Run the existing undersanded px tests/probe (memory mode/attach unchanged) if feasible; record evidence.
- [ ] **Step 5: Full gate once.** `verify_stdlib` -> `STDLIB GATE OK` 404/0 + crosscheck 10/10; binding gate (counts unchanged 97/96/17/79/67/11/1); `check_emit_support` 9/9.
- [ ] **Step 6: Rotate seed v164.** `archive_seed.sh ... --update-changelog --win9x-zip`; verify fixed point `1a42993a...` unchanged, 97 std files, archive/zip/manifest byte-identical to `sf/src`, record md5s; rebuild `/tmp/p5m3_std` from the v164 seed.
- [ ] **Step 7: Update records.** `STD_README`/README/QUICK_REF/CHANGELOG + build/archive current-count comments to v164 (counts remain 97/96/79).
- [ ] **Step 8: Commit.** `git commit -m "fix(std): band the GDI px present"` then `git commit -m "chore(p5m3): rotate seed v164"`.

---

### Task 11c: Reopen freeze — bounded JPEG/fit lifetimes + seed v165

**Files:**
- Modify: `sf/src/std_jpeg.zig`
- Modify: `sf/src/std_image.zig`
- Modify: `repro/mi_matrix/stdlib_jpeg_decode_xmod/main.zig`
- Modify: `repro/mi_matrix/stdlib_jpeg_reject_xmod/main.zig`
- Modify: `repro/mi_matrix/stdlib_image_resize_xmod/main.zig`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `STD_README.MD`, `release/seed/CHANGELOG.md`, `scripts/seed/build_from_seed.sh`, `scripts/seed/archive_seed.sh`
- Rotate: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`

**Interfaces:**
- Consumes: frozen v164; `std_jpeg`, `std_image`.
- Produces: `std_jpeg.decode(src, arena, scratch, max_pixels)` with the final RGBA8 in `arena` and component planes/MCU buffers in `scratch`; EXIF orientation applied while writing the final image (no extra full RGBA copy); `std_image.fitCrop(src, dw, dh, mode, arena, scratch)` with the final image in `arena` and at most one full-size intermediate in `scratch`; public `boxDownscale`/`bilinearUpscale` signatures unchanged; all other codecs unchanged; seed v165.

- [ ] **Step 1: Write the RED fixtures first.** Update the JPEG decode/reject fixtures and the image resize fixture for the new scratch argument. Extend `stdlib_image_resize_xmod` with a 1600x1200 fit-budget case: call `fitCrop` with a separate scratch arena, assert the output golden, `scratch.used <= 8_000_000`, and the final image is in the output arena. Add JPEG scratch assertions to the 4:4:4/4:2:0 decode fixture: after decode the output is in `arena`, plane/MCU data is in `scratch`, and `scratch.reset()` yields `used == 0`; for EXIF 3/5/7 assert the pixels and that no second full-size RGBA image was allocated. Do not add a new `expected_dirs.txt` entry.
- [ ] **Step 2: Run RED.** `ZIG=/tmp/p5m3_std/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m3_std/lib/; bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_jpeg_decode_xmod repro/mi_matrix/stdlib_jpeg_reject_xmod repro/mi_matrix/stdlib_image_resize_xmod`; expect compile/signature failure.
- [ ] **Step 3: Implement the scratch APIs.** In `std_jpeg.zig`, allocate all component planes and MCU/row buffers from `scratch`, write the final RGBA8 to `arena`, and apply EXIF 1-8 orientation during the final write, preserving the existing dihedral map and pixel values; do not call `std_image.rotate90`/`flipH`/`flipV` for EXIF. In `std_image.zig`, change `fitCrop` to take `scratch` and use at most one full-size horizontal intermediate from `scratch`; the vertical pass writes the final image in `arena`. Do not allocate boxH + boxV + output. Keep FIT/FILL/STRETCH and box/bilinear arithmetic byte-identical to the current fixtures.
- [ ] **Step 4: Run GREEN.** Same focused command; JPEG decode/reject and image resize (including the 1600x1200 budget case) PASS. Re-run the host IJG JPEG baseline if available; record max diff/mean.
- [ ] **Step 5: Full gate once.** `bash scripts/stdlib/verify_stdlib.sh "$ZIG"` -> `STDLIB GATE OK` 404/0 + crosscheck 10/10; `check_win32_bindings.sh` 97/96/17/79/67/11/1; `check_emit_support.sh` 9/9.
- [ ] **Step 6: Rotate seed v165.** `archive_seed.sh ... --update-changelog --win9x-zip`; verify fixed point `1a42993a...` unchanged, 97 std files, archive/zip/manifest byte-identical to `sf/src`, record md5s; rebuild `/tmp/p5m3_std` from v165.
- [ ] **Step 7: Update records.** `STD_README`/README/QUICK_REF/CHANGELOG + build/archive current-count comments to v165 (counts remain 97/96/79).
- [ ] **Step 8: Commit.** `git commit -m "fix(std): bound JPEG and fit lifetimes"` then `git commit -m "chore(p5m3): rotate seed v165"`.

---

### Task 11d: Reopen freeze — D33 decoder cap workaround + seed v166

**Files:**
- Modify: `sf/src/std_bmp.zig`, `sf/src/std_png.zig`, `sf/src/std_gif.zig`, `sf/src/std_tga.zig`, `sf/src/std_pnm.zig`
- Modify: `examples/compiler_defects.md`
- Modify: `repro/mi_matrix/stdlib_bmp_read_xmod/main.zig`, `stdlib_png_decode_xmod/main.zig`, `stdlib_gif_decode_xmod/main.zig`, `stdlib_tga_decode_xmod/main.zig`, `stdlib_pnm_decode_xmod/main.zig` and their `expected.txt`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `STD_README.MD`, `release/seed/CHANGELOG.md`, `scripts/seed/build_from_seed.sh`, `scripts/seed/archive_seed.sh`
- Rotate: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`

**Interfaces:**
- Consumes: frozen v165; the five decoders; the D33 evidence in the Task 12 report.
- Produces: parameter rename only (`max_pixels` -> `max_px`) in `std_bmp.read`, `std_png.decode`, `std_gif.decode`, `std_tga.decode`, `std_pnm.decode`; caller signatures/types unchanged; low-cap fixture cases; D33 documented in `examples/compiler_defects.md`; seed v166. No compiler source change; do not modify or commit the uncommitted z98view Task 12 work.

- [ ] **Step 1: Write the RED low-cap cases first.** Add a low-cap case to each affected existing fixture (`stdlib_bmp_read_xmod`, `stdlib_png_decode_xmod`, `stdlib_gif_decode_xmod`, `stdlib_tga_decode_xmod`, `stdlib_pnm_decode_xmod`): a tiny image whose pixel count is below the 4,000,000 library cap but above a small passed cap (e.g. 3 pixels) must return `TooLarge`. Do not add a new `expected_dirs.txt` entry. Run the focused fixtures and confirm they fail on v165 because the decoders use the 4M module const.
- [ ] **Step 2: Apply the D33 workaround.** In the five decoders, rename the `max_pixels` parameter to `max_px` and use `@intCast(i64, max_px)`. Update the contract comments to match. Do not change the 4,000,000 library constant or any other logic. Do not change `std_jpeg` (it uses `d.max_pixels`).
- [ ] **Step 3: Document D33.** In `examples/compiler_defects.md`, update the open-ID list and add the next free slot **D33**: status OPEN, 2026-12-07, seed v165; affected files/lines; symptom; the minimal two-module repro and emitted C from the Task 12 report; expected result 1 vs actual 0; root cause (`@intCast` shadows a same-named local parameter with an imported public const); impact (2M app cap ignored by five decoders); workaround (parameter rename); future compiler-fix notes; references. Doc-only for the compiler; no compiler source edits.
- [ ] **Step 4: Run the focused GREEN.** Re-run the five fixtures; all PASS. Full gate once: `STDLIB GATE OK` 404/0 + crosscheck 10/10; binding 97/96/17/79/67/11/1; emit 9/9.
- [ ] **Step 5: Rotate seed v166.** `archive_seed.sh ... --update-changelog --win9x-zip`; verify fixed point `1a42993a...` unchanged, 97 std files, archive/zip/manifest byte-identical to `sf/src`, record md5s; rebuild `/tmp/p5m3_std` from v166.
- [ ] **Step 6: Update records.** `STD_README`/README/QUICK_REF/CHANGELOG + build/archive current-count comments to v166 (counts remain 97/96/79).
- [ ] **Step 7: Commit.** Stage only Task 11d files; do not stage the dirty `examples/z98/z98view/` work. `git commit -m "fix(std): avoid D33 decoder cap shadowing"` then `git commit -m "chore(p5m3): rotate seed v166"`.

---

### Task 12: `z98view`

**Files:**
- Create: `examples/z98/z98view/main.zig`
- Create: `examples/z98/z98view/README.md`
- Create: `examples/z98/z98view/WIN98.md`
- Create: `examples/z98/z98view/tests/tier_view.sh`
- Create: `examples/z98/z98view/tests/budget_test.zig`

**Interfaces:**
- Consumes: seed v166; `std_image.sniff`; `std_jpeg.decode(src, arena, scratch, max_pixels)`; `std_image.fitCrop(src, dw, dh, mode, arena, scratch)`; `std_bmp`; `std_gfx_px`; `std_gpa`.
- Produces: minimal open/fit/save/Esc viewer; no zoom; three GPA-backed stage arenas (`source` <=10,000,000 B, `image` 8,000,000 B, `scratch` <=8,000,000 B) with reset/release at stage boundaries; no 40 MiB static BSS.
- App decode cap: `max_pixels = 2_000_000`; encoded source cap 10,000,000 B; `TooLarge`/source cap -> `image too large`; allocator failure -> `out of memory`.
- Live image-pipeline budget: 24,000,000 B (excludes the 565 surface, stack, code).

- [ ] **Step 1: Write the tier first.** `tier_view.sh` builds `$OUT/z98view.exe` with `DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32"`; copies six tiny deterministic per-format fixtures committed under `examples/z98/z98view/tests/fixtures/`; asserts BMP dimensions/header and Esc behavior via a documented `z98view --esc-test` hook. Codec fixtures own pixel identity; Wine pixels are evidence only. Add WebP/AVIF/HEIC/JXL magic inputs expecting `unsupported format; convert...`, and truncated/unknown magic expecting `unreadable image`. Add a 2,000,001-pixel BMP expecting `image too large` and a >10,000,000 B source expecting `image too large`. Add `budget_test.zig`: build a 1600x1200 RGBA image, run `fitCrop` into a separate output arena with an 8,000,000 B scratch arena, and assert output, `scratch.used <= 8_000_000`, and total live <=24,000,000 B.
- [ ] **Step 2: Run RED.** `ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_view sh examples/z98/z98view/tests/tier_view.sh`; expect failure.
- [ ] **Step 3: Implement decode dispatch, fit, save, present, Esc.** Pass `max_pixels = 2_000_000` to decoders (`TooLarge`/source cap -> `image too large`; OOM -> `out of memory`); size the window to `min(image, work area)` up to 1600x1200 via the v164 variable-size `std_gfx_px` open; if `SPI_GETWORKAREA` fails, fall back to `screenMetrics` and document it; implement `--esc-test` as a documented self-test hook.
- [ ] **Step 4: Implement the three stage arenas.** `gpaInit(std.gpa.gpaConfigTarget64())`; open/stat the source with `std_file.size` and reject >10,000,000 B before allocating; `gpaAlloc` a `source` arena, read the file, decode into an 8,000,000 B `image` arena (JPEG uses a `scratch` arena <=6,000,000 B), then `gpaFree` source and reset/free scratch. For `--fit`, `gpaAlloc` an 8,000,000 B compose arena and an 8,000,000 B fit scratch, call `fitCrop(image, ..., compose_arena, scratch)`, then reset/free scratch; present/save the compose image and free the stage blocks. Non-fit presents/saves the image arena directly. Never hold source + decoded + compose + scratch outside the stated live budget.
- [ ] **Step 5: Run GREEN.** Same command; expect `TIER_VIEW PASS`, including the TooLarge/source-cap and budget cases.
- [ ] **Step 6: Document the memory budget.** In `README.md`/`WIN98.md`, state the 2,000,000-pixel cap, 10,000,000 B source cap, 24,000,000 B live image-pipeline budget, and that the 565 surface/stack/code are excluded; list which formats/options fit (see plan amendment).
- [ ] **Step 7: Commit.** `git commit -m "example(p5m3): add z98view image viewer"`.

---

### Task 13: `z98wall` composition and wallpaper setter

**Files:**
- Create: `examples/z98/z98wall/main.zig`
- Create: `examples/z98/z98wall/wall.zig`
- Create: `examples/z98/z98wall/README.md`
- Create: `examples/z98/z98wall/WIN98.md`
- Create: `examples/z98/z98wall/tests/compose_test.zig`
- Create: `examples/z98/z98wall/tests/tier_wall.sh`
- Create: `examples/z98/z98wall/tests/fixtures/wall.png` (tiny 8x8 deterministic input)

**Interfaces:**
- Consumes: seed v166; `std_image` (`fitCrop(..., arena, scratch)`), `std_bmp`, `std_gdi_capture.screenMetrics`, `std_shell.setWallpaper`, `std_pngenc` for tests, `std_gpa`.
- Produces: `z98wall --once <image>` local-image compose/set; screen-sized BMP; watermark; five-resolution native composition gate. Task 13 uses deterministic compile-time date/credit strings; Task 14 keeps the explicit `--once <image>` override and adds `--folder`/config.
- App decode cap: `max_pixels = 2_000_000`; encoded source cap 10,000,000 B; `TooLarge`/source cap -> skip source, keep last wallpaper. Use the same three GPA-backed stage arenas and 24,000,000 B live budget; stage source/decode, compose, and BMP with reset/release so source + screen + BMP do not coexist.

- [ ] **Step 1: Write `compose_test.zig` first.** For 640x480, 800x600, 1024x768, 1280x1024, and 1600x1200, assert exact output BMP width/height, watermark anchor positions, and watermark scale (1x at 640/800; 2x at 1024/1280/1600); no Wine pixels are a byte gate. Add a 1600x1200 stage-budget assertion: decoded + screen + one fit intermediate <=24,000,000 B live. Use in-memory images and the deterministic compile-time date/credit strings.
- [ ] **Step 2: Write `tier_wall.sh`.** Native compose test PASS; `--once tests/fixtures/wall.png` under Wine writes a screen-sized BMP and calls the SPI/registry path; Wine pixels are evidence only. The tiny 8x8 fixture is committed under the app's own tests; no app-to-app asset copy.
- [ ] **Step 3: Run RED.** `ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_wall sh examples/z98/z98wall/tests/tier_wall.sh`; expect failure.
- [ ] **Step 4: Implement composition and wallpaper setting.** Implement `--once <image>` as the Task 13 local override; release the source arena after decode; allocate/reset the compose and fit-scratch arenas per image; stream the BMP row buffer; never hold source + screen + BMP simultaneously. Use compile-time `DATE`/`CREDIT` strings in `wall.zig`.
- [ ] **Step 5: Run GREEN.** Same command; expect `TIER_WALL PASS`.
- [ ] **Step 6: Commit.** `git commit -m "example(p5m3): add z98wall composition"`.


---

### Task 13a: Document D34/D35 and 24MB fit limits (docs-only)

**Files:**
- Modify: `examples/compiler_defects.md`
- Modify: `examples/z98/z98wall/README.md`, `examples/z98/z98wall/WIN98.md`

**Interfaces:**
- Consumes: seed v166; the Task 13 review follow-up repro artifact `.superpowers/sdd/2026-12-06-z98-p5-m3-codecs-pixels-plan/task-13a-repros.md`.
- Produces: D34/D35 entries with exact minimal repros; documented 24MB fit/JPEG limits in the app docs. No code, no seed rotation.

- [ ] **Step 1: Add D34/D35.** In `examples/compiler_defects.md`, change "Next free slot" to D36, add D34/D35 to the open-ID list, and add sections using the exact source, commands, expected/actual, and emitted C in `task-13a-repros.md`. D34 = indirect destination `out.* = fallible() catch { noreturn(); }` emits aggregate = pointer; D35 = `undefined` non-int struct-literal field emits `field = int_temp`. Status OPEN, 2026-12-07, seed v166; workarounds are app-local; no compiler fix.
- [ ] **Step 2: Document the limits.** In `examples/z98/z98wall/README.md` and `WIN98.md`, state: 8,000,000 B fit scratch covers 1600x1200 and common 2M fits; 2000x1000 -> 1600x1200 needs a ~9.6 MB horizontal intermediate and returns `out of memory`; near-cap 4:4:4 JPEG can exceed the 6 MB decode scratch; these are documented limits, not crashes, and `setWallpaper` is not called on failure so the previous wallpaper remains.
- [ ] **Step 3: Commit.** `git commit -m "docs(p5m3): track D34/D35 and 24MB limits"`. Do not rotate the seed; do not touch code.

---

### Task 14: `z98wall` collection, cache, and manifest

**Files:**
- Create: `examples/z98/z98wall/cache.zig`
- Create: `examples/z98/z98wall/tests/cache_test.zig`
- Create: `examples/z98/z98wall/tests/tier_wall_collection.sh`
- Create: `examples/z98/z98wall/wall.ini.sample`
- Modify: `examples/z98/z98wall/main.zig`

**Interfaces:**
- Consumes: seed v166; `std_state`, `std_path83`, `std_file`. `std_json` is deferred to Task 15 (INI only here).
- Produces: `wall.ini` INI, `COLLECT\MANIFEST.INI` INI, five-slot encoded cache, offline rotation, eviction, `--folder` scan, and mode dispatch. `--once <image>` remains the local override. Task 14 parses `mode=fetch` but logs unsupported and keeps the last wallpaper until Task 15.

`wall.ini` keys:

```ini
mode=folder
folder=C:\PICS
collection=COLLECT
keep=5
manifest_url=
```

- `mode=folder|collection|fetch` (default folder)
- `keep` default 5, clamp 1..50
- unknown keys ignored; missing file -> defaults

`COLLECT\MANIFEST.INI`:

```ini
version=1
next=0
keep=5
[0]
id=2026-12-07-apod
file=IMG000.JPG
crc=DEADBEEF
fetched=1
title=...
credit=...
```

- slots `0..keep-1`; `next` is the rotation cursor; `file` is the encoded original `IMG000.*`
- `fetched` is an opaque monotonic integer (Task 14 counter; Task 15 may use `YYYYMMDDHHMMSS`)
- eviction: smallest `fetched`, tie -> lowest slot
- duplicate `id` rejected; CRC mismatch/truncated slot skipped; corrupt/truncated manifest keeps the last wallpaper
- encoded originals only; `std_state` CRC/rollback where practical

- [ ] **Step 1: Write cache/config tests first.** New slot, duplicate id, CRC mismatch, corrupt/truncated manifest, empty collection, offline rotate, keep=5/max=50; `--folder C:\PICS` scans only supported image files; `wall.ini` selects folder/collection/fetch (fetch logs unsupported here); an unsupported WebP source is skipped, the last wallpaper is kept, and the generic reason is logged. Cover the exact `wall.ini`/`MANIFEST.INI` schema above, including `next` rotation and eviction ties.
- [ ] **Step 2: Run RED.** `ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_wall sh examples/z98/z98wall/tests/tier_wall_collection.sh`; expect the cache/config assertions to fail.
- [ ] **Step 3: Implement `cache.zig`, `wall.ini` parsing, `--folder`, and mode dispatch.** Use INI only; do not add JSON parsing in Task 14.
- [ ] **Step 4: Run GREEN.** Same command; expect `TIER_WALL_COLLECTION PASS`.
- [ ] **Step 5: Commit.** `git commit -m "example(p5m3): add z98wall collection cache"`.


---

### Task 15: `z98wall` HTTPS fetch adapters

**Files:**
- Create: `examples/z98/z98wall/fetch.zig`
- Create: `examples/z98/z98wall/tests/fetch_test.zig`
- Create: `examples/z98/z98wall/tests/tier_wall_fetch.sh`
- Modify: `examples/z98/z98wall/main.zig`
- Modify: `examples/z98/z98wall/cache.zig` (parse `source`/`api_key`)
- Modify: `examples/z98/z98wall/wall.ini.sample`
- Modify: `examples/z98/z98wall/tests/tier_wall.sh` (add `-lwsock32` to `EXTRA_LIBS`)
- Modify: `examples/z98/z98wall/tests/tier_wall_collection.sh` (add `-lwsock32` to `EXTRA_LIBS`)

**Interfaces:**
- Consumes: seed v166; `std_http.HttpTransport`, `std_tls_io`, `std_rootca`, `std_time_sync`, `std_json`.
- Produces: static/custom, NASA, Wikimedia adapters; a common fetched-item schema; 304/backoff; CRC verify; no live network tests.
- `wall.ini`: add `source=static|custom|nasa|wikimedia` (default static) and `api_key=` (default `DEMO_KEY`).
- Static/custom JSON: `{"images":[{"id":"...","url":"https://...","title":"...","credit":"..."}]}`; id/url required; title/credit optional; unknown fields ignored; invalid/truncated -> keep last wallpaper.
- NASA: `https://api.nasa.gov/planetary/apod?api_key=<api_key>` or `manifest_url` override; `date` -> id, `url`/`hdurl` -> url, `title` -> title, `copyright` -> credit; skip `media_type != image`.
- Wikimedia: `https://api.wikimedia.org/feed/v1/wikipedia/en/featured/YYYY/MM/DD` or `manifest_url` override; image object -> url/title/credit.
- `If-Modified-Since`/304; backoff 1h -> 3h -> 6h -> 12h in memory for Task 16; no new persistent schema. User-Agent `Z98Wall/1.0`; download cap 10,000,000 B; CRC via cache; over-cap/invalid -> keep last wallpaper.

- [ ] **Step 1: Write mock-transport tests.** Static/custom manifest parse, NASA mapping, Wikimedia mapping, new/duplicate id, 304, bad CRC, missing field, truncated JSON; no live network. Cover source/api_key config parsing and the in-memory backoff transitions.
- [ ] **Step 2: Run RED.** `ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_wall sh examples/z98/z98wall/tests/tier_wall_fetch.sh`; expect the mock-transport assertions to fail.
- [ ] **Step 3: Implement adapters and HTTPS transport adapter.** Parse `source`/`api_key`; use the common fetched-item schema; download through the mock/real `std_http.HttpTransport`; enforce 10MB and CRC; keep last wallpaper on any failure.
- [ ] **Step 4: Run GREEN.** Same command; expect `TIER_WALL_FETCH PASS`. Add `-lwsock32` to the `EXTRA_LIBS` of `tier_wall.sh` and `tier_wall_collection.sh` (HTTPS pulls `std_net`/Winsock into `z98wall.exe`), then re-run `tier_wall_collection.sh` and `tier_wall.sh`.
- [ ] **Step 5: Commit.** `git commit -m "example(p5m3): add z98wall fetch adapters"`.


---

### Task 16: `z98wall` resident integration

**Files:**
- Modify: `examples/z98/z98wall/main.zig`
- Create: `examples/z98/z98wall/tests/tier_wall_resident.sh`
- Modify: `examples/z98/z98res/main.zig` only if a frozen shared task contract requires it

**Interfaces:**
- Consumes: `std_resident`, `z98res` M2 resident; seed v166.
- Produces: `--resident` hourly task; Wine/self-test evidence only.
- The resident tier cross-build must link `-lwsock32` (HTTPS fetch pulls `std_net`).

- [ ] **Step 1: Write resident tier.** `--resident` under Wine with a self-test/once tick; no tray claim.
- [ ] **Step 2: Run RED.** `ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_wall sh examples/z98/z98wall/tests/tier_wall_resident.sh`; expect the resident assertions to fail.
- [ ] **Step 3: Implement resident task registration and timer.**
- [ ] **Step 4: Run GREEN.** Same command; expect `TIER_WALL_RESIDENT PASS`.

- [ ] **Step 5: Commit.** `git commit -m "example(p5m3): add z98wall resident task"`.

---

### Task 17: Optional `z98zip`

**Files:**
- Create: `examples/z98/z98zip/main.zig`
- Create: `examples/z98/z98zip/README.md`
- Create: `examples/z98/z98zip/tests/tier_zip.sh`
- Create: `examples/z98/z98zip/tests/mkzip.zig` (test-only deterministic zip fixture builder; operator-approved)

**Interfaces:**
- Consumes: `std_zip`, `std_path83`, `std_file`.
- Produces: optional list/extract CLI; no stdlib change.

- [ ] **Step 1: Write tier first.** Stored/deflate archive, traversal/reject cases, CRC mismatch.
- [ ] **Step 2: Run RED.** `ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_zip sh examples/z98/z98zip/tests/tier_zip.sh`; expect failure.
- [ ] **Step 3: Implement list/extract.**
- [ ] **Step 4: Run GREEN.** Same command; expect `TIER_ZIP PASS`.
- [ ] **Step 5: Commit.** `git commit -m "example(p5m3): add optional z98zip"`. If not built, record `z98zip skipped` in Task 19/20.

---

### Task 18: M3 kit and Win9x-safe wrappers

**Files:**
- Create/Modify: `scripts/win32_cross/prepare_p5_m3_kit.sh`
- Create: `lin_bin/p5_m3_kit/` (ignored)
- Modify: `lin_bin/README.md`, `lin_bin/cookbook.md`

**Interfaces:**
- Consumes: seed v166; z98view/z98wall/z98zip sources.
- Produces: one source-only M3 kit; app-toolchain wrappers; no zip.
- z98wall wrappers must link `-lwsock32` (HTTPS fetch pulls `std_net`); z98view/z98zip do not.

- [ ] **Step 1: Implement generator from the M2 manifest pattern.**
- [ ] **Step 2: Fix wrapper entry policy.** No `cd /d`, no `%~dp0`; require the app directory; add `if not exist c_exit.c` guard with a clear message; keep logs in `logs/`; use compiler-generated scripts as compile step.
- [ ] **Step 3: Generate kit.** Run `bash scripts/win32_cross/prepare_p5_m3_kit.sh`; include z98view and z98wall; include z98zip only if Task 17 was built. Emit OWC/MinGW/MSVC variants; no prebuilt EXEs, no `.obj/.log/.err/.lnk/.rsp`.
- [ ] **Step 4: Verify.** `sh -n`/`bash -n`; all MinGW wrappers build; `LOG CHECK OK`; no cross signatures; zip absent; do not recreate `lin_bin/undersanded_m16_kit`.
- [ ] **Step 5: Commit.** `git commit -m "chore(p5m3): add Win9x M3 kit"`.

---

### Task 19: Win9x integration, docs, imports, matrix, corpus

**Files:**
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `sf/docs/tech_docs/14_p5_tool_suite.md`, `STD_README.MD` only if freeze records need correction
- Modify: `lin_bin/README.md`, `lin_bin/cookbook.md`

**Interfaces:**
- Consumes: Tasks 0-18.
- Produces: exact import table, matrix/corpus evidence, operator checklist.

- [ ] **Step 1: Add exact M3 import symbols.** Include `SystemParametersInfoA`, `GetSystemMetrics`, `CreateDIBSection`, `GetDC`, `ReleaseDC`, `StretchDIBits`, `RegCreateKeyExA`, `RegSetValueExA`, `RegOpenKeyExA`, `RegCloseKey`; keep DDraw dynamic and `GetCursorInfo` out. Do not add `GetDeviceCaps`.
- [ ] **Step 2: Run app import gates.** `bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m3_view/z98view.exe 9x`, `... /tmp/p5m3_wall/z98wall.exe 9x`, and `... /tmp/p5m3_zip/z98zip.exe 9x` only if z98zip was built. Each must print `IMPORT GATE PASS (9x)`.
- [ ] **Step 3: Run native matrix 30/30 and corpus classification.** Use `ZIG=/tmp/p5m3_std/zig1_5_clean`; `bash scripts/corpus/classify "$ZIG" /tmp/p5m3_corpus.txt`; record new dirs and require 0 ICE/0 CRASH. Run the 30-entry dump/gcc/link loop from `docs/sf/QUICK_REF.md`.
- [ ] **Step 4: Write operator checklist.** 1024x768 wallpaper, resolution matrix, offline cache, fetch, watermark, viewer, ZIP optional; hardware PENDING.
- [ ] **Step 5: Commit.** `git commit -m "docs(p5m3): add Win9x M3 operator notes"`.

---

### Task 20: Final review and hardware STOP

**Files:**
- Read: all M3 changes
- Modify: only review fixes

**Interfaces:**
- Consumes: Tasks 0-19.
- Produces: final verdict and operator STOP.

- [ ] **Step 1: Re-run focused evidence.** Codec fixtures, full gate, seed v166, viewer/wall tiers, z98zip tier only if built, import gates, matrix, corpus.
- [ ] **Step 2: Dispatch the SDD final reviewer.** Review spec, plan, stdlib, apps, kit, seed, docs.
- [ ] **Step 3: Fix Critical/Important only.** Any stdlib fix reopens Task 11 and rotates a new seed.
- [ ] **Step 4: STOP for operator Win98.** Record PENDING; no merge/push until signoff.

---

### Task 21: `z98wall` top-right calendar overlay + credit config

**Files:**
- Modify: `examples/z98/z98wall/wall.zig`, `main.zig`, `cache.zig`, `wall.ini.sample`
- Modify: `examples/z98/z98wall/README.md`, `WIN98.md`, `tests/compose_test.zig`, `tests/tier_wall.sh`
- Modify: `lin_bin/cookbook.md`
- Modify: `scripts/win32_cross/check_win9x_imports.sh` (add `GetLocalTime`)
- Regenerate: `lin_bin/p5m4_kit` (existing p5m4 generator; copy to `zig1_start` after merge)

**Interfaces:**
- Consumes: seed v166; `std_time` civil helpers; local `GetLocalTime`; `wall.ini`.
- Produces: top-right calendar watermark, local PC date, optional `credit=`, no compile-time DATE/CREDIT.

Calendar policy:
- scale 1x at width <=800, 2x above; margin `max(8,w/64)`.
- top-right: month/year title (uppercase), weekday header `S M T W T F S`, 7-column grid, 6 rows, correct first weekday, days 1..30/31.
- cell `20*scale` x `18*scale`; today gets a filled white disc (`r=9*scale`) with the day number transparent (snapshot cell, draw disc, restore glyph pixels from the snapshot).
- optional `credit=` line under the calendar, right-aligned, same scale; empty default.
- local date from `GetLocalTime`; add a local `WinSystemTime`/extern in `main.zig` and `GetLocalTime` to the 9x KERNEL32 whitelist. `wall.zig` stays headless and takes a `Date {year,month,day}`.
- Interlaced PNG remains unsupported; document it.

- [ ] **Step 1: Write RED tests.** `compose_test.zig` with fixed dates: a 31-day month, a 30-day month, February 2024 (leap, 29), and a Sunday-start alignment case. Assert top-right bounds, month header, weekday header, every day cell, current-day disc, transparent-number pixels, and empty/non-empty credit. Update the five-resolution table. `tier_wall.sh` must still pass.
- [ ] **Step 2: Implement the calendar.** Replace `DATE`/`CREDIT` and bottom-left layout in `wall.zig`; add month names, `daysInMonth`, first-weekday, top-right layout, disc/restore, credit. Change `compose` to accept the date and credit. Add `GetLocalTime` and date plumbing in `main.zig`; parse `credit=` in `cache.zig`; update `wall.ini.sample`.
- [ ] **Step 3: Docs/import.** Update z98wall README/WIN98/cookbook: top-right calendar, local date, `credit=`, and the Adam7/interlaced-PNG limit. Add `GetLocalTime` to the 9x import whitelist.
- [ ] **Step 4: Run GREEN.** `TIER_WALL`, `TIER_WALL_COLLECTION`, `TIER_WALL_FETCH`, `TIER_WALL_RESIDENT`, and the 9x import gate for z98wall.
- [ ] **Step 5: Regenerate kit.** Run the p5m4 generator with seed v166; verify the MinGW wrappers build and the kit contains no EXE/log/zip. Do not commit the ignored kit.
- [ ] **Step 6: Commit.** `example(p5m3): add z98wall calendar overlay`.

---

### Task 22: `z98view` clearer open/unsupported messages + interlaced-PNG limit

**Files:**
- Modify: `examples/z98/z98view/main.zig`, `README.md`, `WIN98.md`, `tests/tier_view.sh`
- Create: `examples/z98/z98view/tests/fixtures/img_interlaced.png`
- Modify: `lin_bin/cookbook.md`

**Interfaces:**
- Print `Opening <FORMAT> image...` before decode (uppercase format from sniff; `Opening image...` for unknown).
- Sniff `unsupported` -> existing `unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM`.
- Decoder `Unsupported` (e.g. interlaced PNG, progressive JPEG) -> `unsupported image feature; convert to a basic non-interlaced PNG, JPEG, or BMP`.
- `unknown`/`BadHeader` -> `unreadable image` unchanged.
- Document Adam7 interlaced PNG as unsupported; do not convert the user's file in the app.

- [ ] **Step 1: Write RED tests.** Add a tiny interlaced PNG fixture and tier assertions for `Opening PNG image...` and the new unsupported-feature line. Keep all existing messages/exit behavior.
- [ ] **Step 2: Implement messages.** Print the opening line after sniff; split decoder `Unsupported` from `BadHeader`/`unknown`.
- [ ] **Step 3: Docs.** Add the interlaced-PNG limit to z98view README/WIN98/cookbook.
- [ ] **Step 4: Run GREEN.** `TIER_VIEW` and the viewer tier with the interlaced fixture.
- [ ] **Step 5: Commit.** `example(p5m3): clarify z98view open failures`.

---

### Task 23: `-fsafe`/`-ffast` startup and trap investigation (read-only)

**Files:**
- Read/test only; report under `.superpowers/sdd/.../task-23-report.md`.

- [ ] **Step 1: Determine the current z98view emission mode** (`-osw`/`-fsafe`/`-ffast`) and the kit compile flags.
- [ ] **Step 2: Build z98view in both modes** and measure startup-to-`--esc-test` under Wine/Xvfb with a small PNG. Record wall-clock.
- [ ] **Step 3: Build/run the M1-M3 apps** (z98view, z98wall, z98zip) with `-fsafe` and `-ffast`; check for traps, `-fsafe` runtime checks, and regressions.
- [ ] **Step 4: Report** the exact commands, timings, trap evidence, and a recommendation. No code changes without operator approval.

---

## Self-review

- **Spec coverage:** M3 sections 1-14 map to Tasks 0-20; preflight is Task 0 and speed Task 1; stdlib freeze/STD_README is Task 11; Task 10a adds the pre-freeze screen/wallpaper adapters; apps, kit, integration, final STOP are Tasks 12-20. Post-M3 Tasks 21-23 add the calendar, clearer viewer messages, and the `-fsafe`/`-ffast` startup investigation.
- **Reuse:** `std_inflate` and public `std_font8x16` are explicitly dropped; `std_deflate`/`std_bmp`/`std_gdi_capture`/`std_shell` adapt; nine new modules only.
- **Counts:** v161 start 88/87/70; v162 expected 97/96/79; v166 retains 97/96/79; 15 new stdlib fixtures expected 404 total. If a task adds an extra fixture, Task 11 derives the exact count.
- **Interfaces:** `Image` is RGBA8; all decoders and `std_bmp.read` produce it; `std_image` does not import codecs; `std_json` is iterative; no app imports another app's assets.
- **Win9x:** wallpaper BMP only; no stretch; wrappers no `cd /d`; DDraw dynamic; hardware PENDING.
- **Review Focus:** resolution, memory, C89/toolchain, Win9x, corrupt/offline, kit usability all have owning tests.

## Execution handoff

Plan is complete and saved. Review the spec and plan. Recommended execution: subagent-driven development, one fresh implementer and reviewer per task, with the Task 0 preflight gate before any product code. Stop after plan approval; no implementation starts until the operator confirms.
