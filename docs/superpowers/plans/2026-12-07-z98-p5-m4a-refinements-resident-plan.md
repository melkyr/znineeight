# Z98 P5-M4A — Refinements and Resident Worker Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver M3 refinement work (metadata-first fetch, scaled JPEG/PNG, process-per-run wallpaper worker, resident launcher, QR window, z98drop QR) without PQ TLS or uploader apps.

**Architecture:** Extend the existing v166 stdlib (`std_jpeg`, `std_png`, `std_resident`, `std_shell`, `std_os`) with additive APIs; freeze once and rotate seed v167; then adapt `z98res`, `z98wall`, `z98view`, and `z98drop`. Keep the 24,000,000 B image-pipeline budget; do not claim the P5-M4 8 MB number.

**Tech Stack:** Z98 -> C89, seed-built `zig1_5_clean`, existing fixture and cross-build scripts, Win9x PE32 no-CRT, Wine/Xvfb evidence only.

**Spec:** `examples/P5-M4.txt` (Part 1 R1-R6, Part 2 memory, Addendum P10) with the current-reality amendments in this plan.

## Current-Reality Amendments

- `std_font8x16` does not exist; the verified 8x16 font lives privately in `std_image`.
- `std_http1` is the server module; the HTTP client is `std_http`.
- `std_md5` does not exist; MD5 lives in `std_crypto`.
- `std_file64` does not exist; `std_file.seek` is already `i64` and the PAL already binds `pal_file_seek64`.
- `z98wall` currently uses five GPA-backed stage allocations (source, image, JPEG scratch, compose, fit scratch) and a 24,000,000 B image-pipeline cap. Keep that cap.
- `z98wall --resident` currently runs one in-process tick via `openTest`; `z98res` does not host wall. This plan makes `z98res` spawn `z98wall.exe --once`; `--resident` remains a self-test entry point.
- `std_qr` is v1-v3, ECC L, max 53 bytes. z98drop's current URL fits, but the 53/54 boundary must be pinned. Large QR work for Bilibili belongs to M4C.
- `std_os.createProcessA` is the debugger helper: it hardcodes `DEBUG_ONLY_THIS_PROCESS` and a null working directory. M4A adds a separate non-debug spawn helper with an explicit working directory.
- LAN address discovery uses Winsock 1.1 `gethostname` + `gethostbyname` over `wsock32`. Do not add `WS2_32.DLL`/`WSAIoctl` or `IPHLPAPI.DLL`; if this cannot enumerate the required private IPv4 adapter set, STOP and amend.
- `z98res` owns its existing in-process drop task and its drop QR menu calls `showQrWindow` with that token; `z98drop --qr` is the standalone app's own real resident window/message loop. Never run two drop listeners, and never spawn `z98drop --qr` from z98res.
- The PngSuite `-fsafe` baseline is a manual `/tmp` host harness recorded in `sf/docs/tech_docs/14_p5_tool_suite.md` §9.13; it is not a committed script and it does not exercise `decodeScaled`.

## Amendment 2026-12-09 — operator rulings (M4A closure)

- **Ruling 1A:** `std_png` must use an explicit scratch arena for `RowSink`, `ScaledSink`, and `vsum`; the image arena holds only the output image. Reopen the stdlib freeze, rotate **seed v168**, and make v168 the M4A seed. M4B starts from v168 and freezes v169; M4C starts from v169 and freezes v170.
- **Ruling 2:** No full 8-tier rerun is required solely for the fast-forward merge. Run the full stdlib gate after the PNG change and the affected app tiers; the active worktree owns the integration.
- **Ruling 3:** MinGW-built artifacts in `lin_bin/p5m4_kit` are waived because the kit also contains the C sources and OWC/MSVC wrapper scripts needed for a clean rebuild.
- **Ruling 4:** Do not add an EXIF-orientation rotation test now; it is a later improvement.
- **Ruling 5:** Accept the z98drop >53-byte URL text-BMP fallback for M4A; QR v4-v6 remains M4C.
- **Ruling 6:** Add fetch eviction/refresh so `mode=fetch` continues to replace the oldest cache slot when `keep` is full.
- **Ruling 7:** Leave the RFC1918-only LAN override behavior as-is for this demo milestone.

## Task 6b: PNG scratch API and seed v168

**Files:**
- Modify: `sf/src/std_png.zig`
- Modify: PNG fixtures/callers under `repro/mi_matrix/stdlib_png_*`, `examples/z98/z98view/main.zig`, `examples/z98/z98wall/main.zig`
- Modify: seed/docs files listed in Task 6

**Interfaces:**
- `std_png.decode(src, arena, scratch, max_px) PngError!Image`
- `std_png.decodeScaled(src, arena, scratch, max_px, dst_w, dst_h) PngError!Image`
- `RowSink`, `ScaledSink`, and `vsum` are allocated from `scratch`; the output image is allocated from `arena`.
- Existing scratch consumers pass their existing 6,000,000 B scratch arena.

- [ ] Update all callers and fixtures to pass the scratch arena.
- [ ] Remove the 33 KB stack `RowSink`/`ScaledSink` and the image-arena `vsum`.
- [ ] Run the full stdlib gate and affected TIER_VIEW/TIER_WALL/TIER_WALL_COLLECTION.
- [ ] Rotate seed v168 with fixed point unchanged, 97/96/79, and docs updated.
- [ ] Commit the fix, then the seed rotation.

## Global Constraints

- Start from seed v166: fixed point `1a42993a219f5f402bd906503ba814d5`, 97 std files / 96 `std_*.zig` / by-path 79.
- No compiler feature change. D36 blocks real `-ffast` builds for z98view/z98wall; use `-fsafe` unless D36 is separately fixed.
- Focused stdlib fixtures during stdlib tasks; one full stdlib gate at Task 6; no full gate per module. Use `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" <dirs>` (the default-mode `-fsafe` harness, usable for any fixture dirs) for every safety/overflow fixture; `run_fixtures.sh` is the `-ffast` regression harness, not the safe gate.
- Standard focused command: `ZIG=/tmp/p5m4a_work/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m4a_work/lib/; bash scripts/stdlib/run_fixtures.sh "$ZIG" <task fixture dirs>`. Every app tier command must set `ZIG=/tmp/p5m4a_work/zig1_5_clean` and an explicit `OUT=/tmp/p5m4a_<tier>`; do not rely on the script defaults.
- All stdlib changes are additive; existing public signatures and wire images stay unchanged unless a task explicitly says otherwise.
- Image pipeline cap: 24,000,000 B live bytes; app decode cap 2,000,000 pixels; encoded source cap 10,000,000 B; no hidden heap.
- Scaled decode contract: source dimensions are read without a full decode; `max_px` caps the scaled output. Search `full, 1/2, 1/4, 1/8` in that order: choose the first scale whose output both covers the target and fits `max_px`; if none covers, choose the least reduction that fits `max_px` and upscale in the compose stage. Never full-decode a source larger than the app cap. The expected 4000x3000 case is 1/4, not 1/8.
- Resident worker: `z98res` spawns `z98wall.exe --once`; `z98wall --resident` remains a synchronous self-test tick only. The worker must be explicitly spawned with its application directory as cwd.
- `z98drop` must be able to display a QR/window once its listener starts. `z98res` owns its existing in-process drop task and calls `showQrWindow` directly with its own token; `z98drop --qr` is a standalone host for the standalone app. Never run two drop listeners in one process.
- Win9x output is BMP; no stretch dependency; primary monitor only.
- Part 2 memory: no local array larger than 4 KB, no multi-MB `undefined` BSS, no hidden heap; GPA-backed buffers are freed on every path. P5-M4 says `safe_checks` on in CI, off in release; D36 blocks `-ffast`, so this plan keeps `-fsafe` for all gates and release builds and records that deviation. Do not claim an off-in-release safe mode.
- Windows wrappers must be Win9x-safe: no `cd /d "%~dp0"`, no `%~dp0`, run from the app directory.
- Real Win98, OWC, and MSVC are operator gates. Wine/Xvfb are evidence only.
- No app-to-app asset copy; no stdlib duplicate modules; no destructive git; no push.
- Local merge is allowed only after this plan's review and operator approval; hardware signoff remains pending.
- Use `fastedit`/`edit`; no Python/sed/awk source rewrites.

## Review Focus

- **Worker lifetime:** no use-after-free or double-free when `z98res` spawns and reaps `z98wall`; spawn uses non-debug flags and the application directory.
- **Memory:** no static multi-MB image buffer; no local array >4 KB; 24 MB stage budget; released on every error path; safe checks enabled.
- **Fetch gate:** metadata first; reject wrong mime/pixels/bytes before downloading an image; never request NASA `hdurl`; fill `count=5` slots.
- **Scaled decode:** dimensions follow `ceil(src * num / denom)`, chroma stays aligned, `max_px` caps output, and no full-size decode remains in the viewer/wall path.
- **QR window:** `z98drop --qr` owns the resident message loop; no second pump; integer scaling only; Esc/click closes; 53/54 boundary pinned.
- **Win9x:** exact import whitelist; no new DLL without an approved owner; `wsock32` only for LAN address discovery.

---

### Task 0: M4A preflight and API audit

**Files:**
- Create: `docs/superpowers/specs/2026-12-07-z98-p5-m4a-preflight.md`
- Create: `/tmp/p5m4a_preflight/` probes (not committed)

**Interfaces:**
- Consumes: seed v166, current stdlib and apps.
- Produces: GO/NO-GO, baseline memory figures, and a confirmed API inventory.

- [ ] **Step 1: Build the work compiler.** Run `rm -rf /tmp/p5m4a_work && bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4a_work`; require hop1 == hop2 == `1a42993a219f5f402bd906503ba814d5`, 97 lib files, 96 `std_*.zig`, by-path 79. Record the values in the preflight doc; a mismatch is a STOP.
- [ ] **Step 2: Verify reusable APIs.** Read and compile probes for `std_jpeg.decode`, `std_png.decode`, `std_image.fitCrop`, `std_resident.Task/Ctx`, `std_qr.encodeBytes`, `std_http.httpGetHeadersOver/httpGetStreamOver`, `std_file.seek`, `std_gpa`, `std_os.createProcessA`, and `std_shell`. Explicitly record that `httpPostStreamBodyOver` is not used by M4A; do not probe it.
- [ ] **Step 3: Record current app baselines.** Record current z98view/z98wall/z98res/z98drop tier results, z98wall static BSS, z98res arena sizes, z98drop URL length, the `z98drop` `openTest` polling loop, and the `z98wall` 64 KiB stack local plus 4800 B row buffer. Record `strace`-free source evidence for each.
- [ ] **Step 4: Verify Z98 expressiveness.** Compile `/tmp` probes for `JpegScale`, a streamed PNG row callback, the exact `LaunchMode = enum(u8)` (not a tagged union), `std_image.Dim`, and a QR DIB buffer. Do not claim a tagged-union probe.
- [ ] **Step 5: Verify Win9x wait/spawn bindings.** Confirm `CreateProcessA`, `CloseHandle`, `TerminateProcess`, `MsgWaitForMultipleObjectsEx`; record the missing `WaitForSingleObject`/`GetExitCodeProcess` additions and the exact `CreateProcessA` flag/cwd handling. Verify `gethostname`/`gethostbyname` are available through `wsock32` and that no `WS2_32`/`WSAIoctl`/`IPHLPAPI` symbol is needed.
- [ ] **Step 6: Verify the PngSuite baseline.** Record that `sf/docs/tech_docs/14_p5_tool_suite.md` §9.13 is a manual `/tmp/pngsuite_harness/main.zig` procedure, not a committed script, and that it covers full decode only. Add a separate `decodeScaled` fixture; do not claim PngSuite covers it.
- [ ] **Step 7: Write GO/NO-GO.** If any assumption is false, STOP and amend this plan; do not implement a workaround. Include exact new fixture dirs, expected counts, and safe-mode commands.
- [ ] **Step 8: Commit docs only.** `git add docs/superpowers/specs/2026-12-07-z98-p5-m4a-preflight.md`; `git commit -m "docs(p5m4a): preflight refinements and resident"`.

---

### Task 1: Scaled JPEG decode and dimensions

**Files:**
- Modify: `sf/src/std_image.zig`
- Modify: `sf/src/std_jpeg.zig`
- Create: `repro/mi_matrix/stdlib_jpeg_scale_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: current `std_jpeg.decode`, `std_image.boxDownscale` only in fixtures.
- Produces: `std_image.Dim = struct { w: i32, h: i32 }`, `JpegScale = enum(u8) { full = 1, half = 2, quarter = 4, eighth = 8 }`, `jpegDimensions(src: []const u8) JpegError!std_image.Dim`, and `decodeScaled(src: []const u8, arena: *Arena, scratch: *Arena, max_px: i32, scale: JpegScale) JpegError!Image`. `max_px` caps the scaled output, not the source. `decode` calls `decodeScaled(..., .full)`.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Cover 16x16 and 17x17 sources, 4:2:0 and 4:4:4, restart markers, scales 1/2/4/8; assert `w == ceil(src_w / scale)`, `h == ceil(src_h / scale)`, alpha 255, and the exact tolerance table: scale 1/2 max channel delta 8, scale 1/4 max 12, scale 1/8 max 20, mean delta <= 3. Compare against full decode followed by `std_image.boxDownscale`. Add a 4000x3000 source case proving `jpegDimensions` returns 4000x3000 without full decode and that `decodeScaled(.quarter, max_px=2_000_000)` succeeds at 1000x750.
- [ ] **Step 3: Run RED.** Run the focused command for `stdlib_jpeg_scale_xmod`; expect a missing symbol/compile failure.
- [ ] **Step 4: Implement dimensions and scaled IDCT.** Parse SOF to return dimensions without decoding pixels. Reuse the existing Huffman, dequant, and plane pipeline; compute scaled output dimensions with `ceil`; run a 1/2/4/8 IDCT and scaled chroma upsampling; reject only when the scaled output exceeds `max_px`. Keep restart handling and component coverage checks.
- [ ] **Step 5: Run GREEN.** Run the JPEG scale fixture and the existing JPEG decode/reject fixtures; expect all PASS. Re-run the JPEG scale fixture under the default `-fsafe` harness.
- [ ] **Step 6: Commit.** `git add sf/src/std_image.zig sf/src/std_jpeg.zig repro/mi_matrix/stdlib_jpeg_scale_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add scaled JPEG decode"`.

---

### Task 2: PNG row-streaming downscale and dimensions

**Files:**
- Modify: `sf/src/std_png.zig`
- Create: `repro/mi_matrix/stdlib_png_downscale_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: current `std_png.decode`, `std_deflate.inflateZlibStream`, `std_image.Dim`.
- Produces: `pngDimensions(src: []const u8) PngError!std_image.Dim` and `decodeScaled(src: []const u8, arena: *Arena, max_px: i32, dst_w: i32, dst_h: i32) PngError!Image` for `dst_w <= src_w` and `dst_h <= src_h`. For mixed-axis targets, callers pass `min(target, source)` per axis and compose-upscale the smaller axis; this avoids a full decode. `max_px` caps the destination. Existing `decode` is unchanged.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Cover filters None/Sub/Up/Average/Paeth, palette 1/2/4/8, 16-bit high-byte, fractional box boundaries, row-width cap, and 2M/4M pixel boundaries; assert output size and exact box averages. Add a 4000x3000 source case proving `pngDimensions` returns 4000x3000 without full decode and that `decodeScaled(1000,750,max_px=2_000_000)` succeeds. Add a mixed-axis 4000x1000 -> 1600x1000 row-downscale case that stays under 2M and is compose-upscaled to 1600x1200.
- [ ] **Step 3: Run RED.** Run the focused command for `stdlib_png_downscale_xmod`; expect a missing symbol/compile failure.
- [ ] **Step 4: Implement dimensions and streaming downscale.** Add an IHDR-only dimensions probe. Reuse the existing chunk/IDAT/row sink path; unfilter each source row, horizontally box-reduce into a bounded accumulator, vertically accumulate, and emit destination rows. Reject upscaling with `Unsupported`. Reject when destination pixels exceed `max_px`.
- [ ] **Step 5: Run GREEN.** Run the new fixture plus existing PNG decode/reject fixtures. Run the manual PngSuite §9.13 host harness separately and record that it covers full decode only; do not call it a script or claim it covers `decodeScaled`. Re-run the new fixture under the default `-fsafe` harness.
- [ ] **Step 6: Update the tech doc.** Add a short M4A note under §9.13 stating the PngSuite harness is full-decode-only and that `stdlib_png_downscale_xmod` is the scaled-path gate.
- [ ] **Step 7: Commit.** `git add sf/src/std_png.zig sf/docs/tech_docs/14_p5_tool_suite.md repro/mi_matrix/stdlib_png_downscale_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add PNG row downscale"`.

---

### Task 3: Resident launcher and process wait

**Files:**
- Modify: `sf/src/std_resident.zig`
- Modify: `sf/src/std_resident_pal.zig`
- Modify: `sf/src/std_os.zig`
- Modify: `sf/src/std_os_pal.zig`
- Create: `repro/mi_matrix/stdlib_resident_launch_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create Windows-only fixture: `repro/mi_matrix/win_m4a_resident_launch_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt` (Linux fixture only)
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Modify: `examples/z98/z98res/tests/tier_res.sh`

**Interfaces:**
- Consumes: `std_os.terminateProcess`, `std_os.closeHandle`, `std_shell.exeDir`.
- Produces: `spawnProcessA(app: *const void, cmd: [*]u8, cwd: *const void, startup: *void, info: *void, flags: u32) i32` in `std_os`, always using `CREATE_NO_WINDOW` for z98wall/z98drop and an explicit cwd, never `DEBUG_ONLY_THIS_PROCESS`; `LaunchMode = enum(u8) { in_process = 0, spawn_wait = 1, spawn_detached = 2 }`; `MenuItem`; `LaunchError`; `ResError.MenuParse`; `residentLaunch`; `residentMenuLoad`; and a running-PID singleton table.

```zig
pub const MenuItem = struct {
    label: [48]u8,
    exe: [64]u8,
    args: [96]u8,
    command_id: u32,
    mode: LaunchMode,
    timeout_ms: u32,
    singleton: bool,
};
pub const LaunchError = error{ SpawnFailed, AlreadyRunning, TimedOut, PathFailed };
pub const LaunchIo = struct {
    spawn: fn (app: *const void, cmd: [*]u8, cwd: *const void, startup: *void, info: *void, flags: u32) i32,
    wait: fn (info: *void, timeout_ms: u32) i32,
    exit_code: fn (info: *void) u32,
    terminate: fn (info: *void) void,
    close: fn (info: *void) void,
};
pub fn residentLaunch(r: *Resident, item: *const MenuItem, io: *const LaunchIo) LaunchError!u32;
pub fn residentMenuLoad(r: *Resident, ini_path: []const u8) ResError!void;
```

`Resident` gains `menu: [8]MenuItem`, `menu_count: usize`, `pids: [8]u32`, `pid_count: usize`, and `handles: [8]*void` for detached singletons. `ResError` gains `MenuParse`. The caller owns `STARTUPINFO`/`PROCESS_INFORMATION` storage and the cwd/command buffers during the spawn call; `residentLaunch` copies the process handle into the side table. `io.close` closes handles only after a process is reaped or a wait-mode launch finishes. `residentLaunch` builds the executable path from `exeDir`, uses `io.spawn` with cwd = exe dir, enforces singleton, routes `in_process` via `dispatchMessage(WM_COMMAND, command_id, 0)`, waits/detaches, terminates on timeout, and updates the PID/handle table. For `spawn_detached` with `singleton`, `residentLaunch` calls `wait(handle, 0)` on each later launch; if it reports exit, it calls `io.close` and clears both PID and handle. The Linux fixture supplies a fake `LaunchIo` so `spawn_wait`, `spawn_detached`, `AlreadyRunning`, and `TimedOut` are all reachable without Win32.

- [ ] **Step 1: Add the Linux fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the menu/singleton fixture.** Parse `[menu.0]`-style INI; assert labels/exe/args/command_id/mode/timeout/singleton; reject missing exe, unknown mode, duplicate numbers; assert `AlreadyRunning`, `TimedOut`, `SpawnFailed`, and in-process command dispatch with the fake `LaunchIo`.
- [ ] **Step 3: Run RED.** Run the focused command for `stdlib_resident_launch_xmod`; expect missing symbols.
- [ ] **Step 4: Add OS bindings and whitelist.** Add `WaitForSingleObject` and `GetExitCodeProcess` declarations/helpers and `spawnProcessA`; use `MsgWaitForMultipleObjectsEx` + message pump while waiting; terminate on timeout. Add exactly `WaitForSingleObject` and `GetExitCodeProcess` to the Win9x whitelist now, and update `tier_res.sh` expectations so Task 7 is not blocked.
- [ ] **Step 5: Implement the launcher.** Implement the API above, including cwd and non-debug flags, singleton table, menu parsing, and failure logging.
- [ ] **Step 6: Run GREEN.** Run the focused fixture and existing resident fixtures; then build and run the Windows/Wine fixture with the exact command recorded in its NOTES: `bash scripts/win32_cross/cross_nocrt.sh ...` (use the repo cross helper) and run the PE under Wine; assert the `expected.txt` output and `expected.rc`.
- [ ] **Step 7: Commit.** `git add sf/src/std_resident.zig sf/src/std_resident_pal.zig sf/src/std_os.zig sf/src/std_os_pal.zig repro/mi_matrix/stdlib_resident_launch_xmod repro/mi_matrix/win_m4a_resident_launch_xmod scripts/stdlib/expected_dirs.txt scripts/win32_cross/check_win9x_imports.sh examples/z98/z98res/tests/tier_res.sh`; `git commit -m "feat(std): add resident launcher"`.

---

### Task 4: Resident QR window

**Files:**
- Modify: `sf/src/std_resident.zig`
- Modify: `sf/src/std_resident_pal.zig`
- Create: `repro/mi_matrix/stdlib_qr_dib_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create Windows-only fixture: `repro/mi_matrix/win_m4a_qr_window_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt` (Linux fixture only)

**Interfaces:**
- Consumes: `std_qr.encodeBytes`, `std_qr.QrCode`.
- Produces: `pub fn showQrWindow(r: *Resident, url: []const u8, caption: []const u8) ResError!void` creates a non-blocking `std_gfx_px.gfxPxOpen` window and returns; `pub fn pollQrWindow(r: *Resident) bool` drains that window's events without a second message pump; `pub fn closeQrWindow(r: *Resident) void`; `pub fn renderQrDib(qr: *const std_qr.QrCode, scale: u32, out: []u8) usize` in `std_resident` (pure, caller buffer, no allocation); `pub const QR_DIB_MAX_BYTES: usize = 512 * 4 * 512;` The resident loop calls `pollQrWindow` each iteration, so there is no nested `GetMessage` pump. `std_gfx_px`/`std_gfx_pal` own the window and GDI resources, and no new GDI symbols are introduced. Caption text uses `gfxPxGlyphRun` with a local `GlyphFont` built from `std_image.GLYPHS` (8x16, first 32, count 95), so no new public font API is required. `renderQrDib` is used only for the BMP fallback and the DIB fixture; it writes a caller buffer, never a static `undefined` BSS. `check_win32_bindings.sh` is unchanged unless a symbol is actually added.

- [ ] **Step 1: Add the DIB fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing DIB fixture.** Encode a fixed URL, render at scales 4, 5, and 6, assert 24-bit bottom-up DIB size/stride, quiet zone, module colors, integer-only scaling, and that `renderQrDib` fills exactly the returned byte count. Add a 512x512 bound case and reject overflow.
- [ ] **Step 3: Run RED.** Run the focused command for `stdlib_qr_dib_xmod`; expect missing symbols.
- [ ] **Step 4: Implement window and DIB.** Open a non-blocking `std_gfx_px.gfxPxOpen` window sized to QR + quiet zone + caption strip, fill QR modules with `gfxPxFill`, draw the caption with `gfxPxGlyphRun` using the local `GlyphFont`, and expose `pollQrWindow`/`closeQrWindow` for the resident loop. Do not call `gfxPxWaitEvent` or start a second pump. `renderQrDib` writes the caller buffer for the BMP fallback and fixture; no static DIB BSS and no new GDI bindings.
- [ ] **Step 5: Run GREEN.** Run the DIB fixture and existing QR fixtures; then build/run the Windows/Wine window fixture with the exact cross-build and Wine commands recorded in its NOTES, asserting `expected.txt`/`expected.rc` and that Esc/click closes without a nested pump.
- [ ] **Step 6: Commit.** `git add sf/src/std_resident.zig sf/src/std_resident_pal.zig repro/mi_matrix/stdlib_qr_dib_xmod repro/mi_matrix/win_m4a_qr_window_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add resident QR window"`.

---

### Task 5: LAN address selection

**Files:**
- Modify: `sf/src/std_net.zig` (address-list API; reuse existing `gethostname`/`gethostbyname`)
- Modify: `sf/src/std_shell.zig`
- Modify: `sf/src/std_shell_pal.zig`
- Create: `repro/mi_matrix/stdlib_shell_lan_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create Windows-only fixture: `repro/mi_matrix/win_m4a_lan_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt` (Linux fixture only)
- Modify: `examples/z98/z98res/tests/tier_res.sh`, `examples/z98/z98drop/tests/tier_drop.sh`
- Modify: `scripts/win32_cross/prepare_p5_m4_kit.sh`

**Interfaces:**
- Consumes: existing `std_shell` error set, `std_net` Winsock 1.1 startup/bindings, and the platform PAL.
- Produces: `std_net.localAddresses(out: *[8]std_net.IpAddr) usize` (reuse `gethostname`/`gethostbyname`; no duplicate externs); `std_shell.lanCandidates(out: *[8]std_net.IpAddr) usize`; `std_shell.selectLanAddress(addrs: []const std_net.IpAddr, override_ip: []const u8, out: []u8) ?[]const u8`; `std_shell.lanAddress(out: []u8, override_ip: []const u8) ?[]const u8`. Winsock 1.1 only; do not use `WSAIoctl`, `WS2_32.DLL`, or `IPHLPAPI.DLL`. If multiple candidates exist and no override is set, apps show a picker; no silent “null” ambiguity.

- [ ] **Step 1: Add the Linux fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Cover loopback-only, 10.x, 172.16-31.x, 192.168.x, multiple adapters, `0.0.0.0`, DNS-order variation, an explicit INI override, and a picker candidate list. Assert the selector never returns loopback, link-local, or `0.0.0.0`.
- [ ] **Step 3: Run RED.** Run the focused command for `stdlib_shell_lan_xmod`; expect missing symbols.
- [ ] **Step 4: Implement selection and enumeration in `std_net`/`std_shell`.** Add the address-list API in `std_net` (reusing the existing bindings) and the pure selector/picker candidates in `std_shell`. Add `-lwsock32` to the z98res/z98drop tiers and the kit only where the linker requires it; do not add a new DLL.
- [ ] **Step 5: Run GREEN.** Run the Linux fixture, existing shell/net fixtures, the Windows/Wine fixture with exact NOTES commands, `check_win9x_imports.sh`, and the affected app link checks.
- [ ] **Step 6: Commit.** `git add sf/src/std_net.zig sf/src/std_shell.zig sf/src/std_shell_pal.zig repro/mi_matrix/stdlib_shell_lan_xmod repro/mi_matrix/win_m4a_lan_xmod scripts/stdlib/expected_dirs.txt examples/z98/z98res/tests/tier_res.sh examples/z98/z98drop/tests/tier_drop.sh scripts/win32_cross/prepare_p5_m4_kit.sh`; `git commit -m "feat(std): add LAN address selection"`.

---

### Task 6: Full stdlib gate and seed v167

**Files:**
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh` seed comments
- Modify: `scripts/stdlib/check_win32_bindings.sh`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Create: `/tmp/p5m4a_gate/` logs (not committed)

**Interfaces:**
- Consumes: Tasks 1-5 stdlib changes.
- Produces: frozen seed v167 and verified gates before any app work.

- [ ] **Step 1: Run the full stdlib gate once.** `bash scripts/stdlib/run_fixtures.sh "$ZIG"`; expect the pinned dir count plus exactly five new Linux fixture dirs (`stdlib_jpeg_scale_xmod`, `stdlib_png_downscale_xmod`, `stdlib_resident_launch_xmod`, `stdlib_qr_dib_xmod`, `stdlib_shell_lan_xmod`), 0 failures.
- [ ] **Step 2: Run the safe-mode gates.** Run the default `-fsafe` harness for the new JPEG/PNG/resident/shell fixtures and the existing crypto/JPEG/PNG fixtures; record `safe_checks` and trap counts. `run_fixtures.sh` alone is not sufficient.
- [ ] **Step 3: Run crosscheck after the last fixture dir is added.** `ZIG=/tmp/p5m4a_work/zig1_5_clean; bash scripts/stdlib/run_crosscheck.sh "$ZIG"`; expect 10/10.
- [ ] **Step 4: Run binding and emit gates.** `bash scripts/stdlib/check_win32_bindings.sh`; run the emit gate used by recent seeds; record exact counts. Std file counts must remain 97/96/79 (no new std modules).
- [ ] **Step 5: Rotate the seed.** Use the existing seed archive workflow from the v164/v165/v166 rotations; expect fixed point unchanged, 97 lib files, lib byte-identical to `sf/src`, and exact archive/zip/manifest md5s recorded.
- [ ] **Step 6: Update the docs and tech doc.** Record seed v167, archive/zip/manifest md5s, std file counts, fixed point, new fixtures, the PngSuite full-decode-only caveat, and the scaled-path fixture in README/STD_README/QUICK_REF/CHANGELOG/tech doc.
- [ ] **Step 7: Commit.** `git add README.md STD_README.MD docs/sf/QUICK_REF.md release/seed/CHANGELOG.md sf/docs/tech_docs/14_p5_tool_suite.md scripts/seed scripts/stdlib/check_win32_bindings.sh release/seed`; `git commit -m "chore(p5m4a): freeze stdlib and rotate seed v167"`.

---

### Task 7: z98wall worker mode

**Files:**
- Modify: `examples/z98/z98wall/main.zig`
- Modify: `examples/z98/z98wall/wall.zig`
- Modify: `examples/z98/z98wall/cache.zig`
- Modify: `examples/z98/z98wall/README.md`, `WIN98.md`
- Modify: `examples/z98/z98wall/tests/tier_wall*.sh`

**Interfaces:**
- Consumes: seed v167 and the existing z98wall config/collection/fetch paths.
- Produces: `z98wall.exe --once` with no image argument is the worker entry point and performs one configured rotation/fetch tick; `z98wall.exe --once <image>` remains a local override; `z98wall --resident` remains a synchronous self-test tick only. The existing five GPA-backed stages (source, image, JPEG scratch, compose, fit scratch) are freed on every path; no local array >4 KB; no multi-MB BSS.

- [ ] **Step 1: Write failing worker and memory assertions.** Add tier checks that no-arg `--once` performs one configured tick and exits, `--once <image>` still works, `--resident` performs one tick and exits, `gpaDeinit` is reached, and the linked PE has no multi-MB image BSS. Add a source/objdump assertion that these existing locals are gone or GPA-backed: `main.zig` 64 KiB local, `main.zig` 4200 B `abs_buf`, `main.zig` 4800 B `row_buf`, `Manifest` locals in `main.zig`, `wall.zig` 5760 B row buffer, and `cache.zig` 20 KiB+ locals.
- [ ] **Step 2: Run RED.** Run `tier_wall.sh` and `tier_wall_resident.sh`; expect current behavior to mismatch.
- [ ] **Step 3: Implement worker behavior and memory remediation.** Make no-arg `--once` run one configured tick; keep the existing five GPA-backed stage allocations, free source/scratch after decode and compose, call `gpaDeinit` on success and every error path (route cleanup through one helper instead of direct `os.exit`), move the 64 KiB/4200 B/4800 B/`Manifest` locals to GPA/arena, bound `wall.zig` and `cache.zig` locals to <=4 KB, and ensure all error paths print a reason and exit without leaving a worker alive.
- [ ] **Step 4: Run GREEN.** Run `tier_wall.sh`, `tier_wall_collection.sh`, `tier_wall_fetch.sh`, `tier_wall_resident.sh`; expect PASS, including a no-arg `--once` case and the stack/BSS assertions.
- [ ] **Step 5: Commit.** `git add examples/z98/z98wall`; `git commit -m "example(p5m4a): make z98wall a worker"`.

---

### Task 8: z98res process-per-run wall and menu

**Files:**
- Modify: `examples/z98/z98res/main.zig`
- Modify: `examples/z98/z98res/README.md`, `WIN98.md`
- Create: `examples/z98/z98res/resident.ini.sample`
- Modify: `examples/z98/z98res/tests/tier_res.sh`
- Create: `examples/z98/z98res/tests/tier_res_launch.sh`

**Interfaces:**
- Consumes: Task 7 no-arg `z98wall.exe --once`, `std_resident.residentLaunch`, `residentMenuLoad`, `std_shell.exeDir`, Task 4 `showQrWindow`, existing in-process drop token.
- Produces: z98res launches no-arg `z98wall.exe --once` with a 120 s bounded wait and cwd = exe dir; after the first wall launch it arms `WALL_TIMER_MS = 6*60*60*1000` via `resident.timerSet` and re-launches on each `WM_TIMER`; loads `[menu.N]`; keeps clock/drop/shot in-process. The drop QR menu entry calls `showQrWindow` directly with the in-process drop token; z98res never spawns a second drop listener. It does not launch `z98drop --qr`.

- [ ] **Step 1: Write the failing launch tier.** Assert `resident.ini` menu entries load; no-arg `z98wall.exe --once` is spawned with cwd; a timeout terminates; exit code is logged; a second singleton worker is refused; `--self-test` spawns nothing; the wall timer is armed once with `6*60*60*1000` ms and a simulated `WM_TIMER` re-launches the worker; the drop QR menu entry calls `showQrWindow` with the in-process token and does not start a second listener.
- [ ] **Step 2: Run RED.** Run `bash examples/z98/z98res/tests/tier_res_launch.sh`; expect failure because wall is not spawned.
- [ ] **Step 3: Add the wall task, timer, menu loader, LAN picker, and in-process QR action.** Use `spawn_wait` 120000 ms, explicit cwd, `MsgWaitForMultipleObjectsEx` pump, singleton, tray tip/log. After the first wall launch, arm `WALL_TIMER_MS`; on `WM_TIMER` re-launch. Add the drop QR menu action via `showQrWindow` and call `pollQrWindow` each resident loop iteration; never call `gfxPxWaitEvent`. Add a LAN picker using `lanCandidates` when multiple private addresses exist; persist the choice as `lan_ip=`. Create `resident.ini.sample` with the exact `[menu.N]` keys (wall + drop QR + LAN picker).
- [ ] **Step 4: Run GREEN.** Run `tier_res.sh` and `tier_res_launch.sh`; expect PASS, with Wine evidence only.
- [ ] **Step 5: Commit.** `git add examples/z98/z98res`; `git commit -m "example(p5m4a): add resident launcher and wall worker"`.

---

### Task 9: Metadata-first fetch and streaming download

**Files:**
- Modify: `examples/z98/z98wall/fetch.zig`
- Modify: `examples/z98/z98wall/cache.zig`
- Modify: `examples/z98/z98wall/main.zig`
- Modify: `examples/z98/z98wall/wall.ini.sample`
- Modify: `examples/z98/z98wall/tests/cache_test.zig`
- Modify: `examples/z98/z98wall/tests/fetch_test.zig`
- Modify: `examples/z98/z98wall/tests/tier_wall_fetch.sh`

**Interfaces:**
- Consumes: `std_http.httpGetHeadersOver`, `httpGetStreamOver`, `std_json`, `std_crypto.crc32`, `std_file`, `std_gpa`.
- Produces: `Mime = enum(u8) { unknown=0, jpeg=1, png=2, gif=3, bmp=4, tga=5, pnm=6, unsupported=7 }`; `FetchItem = struct { id: [64]u8, id_len: usize, url: [512]u8, url_len: usize, title: [128]u8, title_len: usize, credit: [128]u8, credit_len: usize, width: i32, height: i32, bytes: u32, mime: Mime, source: Source }`; sentinels `width=0`, `height=0`, `bytes=0`, `mime=unknown`. `FetchList = struct { items: [*]FetchItem, len: usize, cap: usize }` is allocated from GPA/arena, never a stack array. `FetchOutcome = struct { status: FetchStatus, filled: usize, slot: usize }`, where `status` is keep/updated/not_modified/error, `filled` is 0..5, and `slot` is the newest slot main should decode (or `keep` when none). `downloadToFile(t, url, path, buf, out_bytes, out_mime) FetchError!void` streams to a temp file with a caller buffer of exactly 16 KiB, rejects a known `Content-Length > 10_000_000` before reading, and enforces the running cap. `fetchOnce` fills up to `min(keep, 5)` free slots in one run and returns `FetchOutcome`. Module-scope `WIKI_BUCKETS = [_]i32{320,640,800,1024,1280,2560}`, `fn snapBucket(need: i32) i32`; `fn wikimediaFeatured(...) FetchError![]u8` and `fn wikimediaImageInfo(..., need_width: i32, ...) FetchError!FetchItem` are the only Wikimedia request helpers.

- [ ] **Step 1: Write the failing fetch/cache tests.** Assert NASA never selects `hdurl`; NASA array + `count=5&thumbs=true` yields five items; `fetchOnce` fills five slots and dedupes ids; Wikimedia performs a featured-feed request followed by an `imageinfo` request with `iiprop=url|size|mime` and `iiurlwidth` bucket snapping; wrong mime/over-cap is rejected before an image GET; `Content-Length` over cap is rejected before reading; `downloadToFile` writes exactly the bytes and enforces the 16 KiB buffer; UA is `Z98Wall/1.0 (<http_contact>)` and `Accept: image/jpeg,image/png`. Assert `FetchList` storage is GPA/arena, `Manifest` locals in `fetch.zig`/`main.zig` are GPA/arena, and no stack array exceeds 4 KB.
- [ ] **Step 2: Run RED.** Run `tier_wall_fetch.sh`; expect failures.
- [ ] **Step 3: Extend the config, item, manifest, and parsers.** Add `http_contact` to `wall.ini`/sample with default empty; require it for Wikimedia and fail as unsupported if absent. Add the metadata fields to `FetchItem` and the cache manifest (`width`, `height`, `bytes`, `mime`), with tests for round-trip and defaults. Parse static/custom metadata, NASA arrays and `count=5`, NASA `url`-only selection, and the Wikimedia featured-feed + `imageinfo` flow. Add the module-scope bucket table `320/640/800/1024/1280/2560` and snap up. Keep `bytes` in `u32` (10 MB cap fits).
- [ ] **Step 4: Implement metadata gates, streaming, and dedup.** Check mime/pixels/bytes before the image GET when metadata exists; for NASA, state in the log/tests that only `media_type`/URL extension and `Content-Length` are available. Stream the image to a temp file, verify CRC, then move it into the slot; skip duplicate ids; keep the last wallpaper on failure; preserve 304 handling and backoff. Update `main.zig` to allocate the 16 KiB download buffer from GPA/arena, pass `FetchList`/`FetchOutcome`, decode `out.slot` on `updated` (or keep the last wallpaper otherwise), and free every path.
- [ ] **Step 5: Run GREEN.** Run `tier_wall_fetch.sh` and the existing fetch/cache tests; expect PASS. Run the default `-fsafe` harness for the new fetch/streaming fixtures.
- [ ] **Step 6: Commit.** `git add examples/z98/z98wall`; `git commit -m "example(p5m4a): add metadata-first fetch"`.

---

### Task 10: z98view scaled decode

**Files:**
- Modify: `examples/z98/z98view/main.zig`
- Modify: `examples/z98/z98view/tests/budget_test.zig`
- Modify: `examples/z98/z98view/README.md`, `WIN98.md`
- Modify: `examples/z98/z98view/tests/tier_view.sh`

**Interfaces:**
- Consumes: `std_jpeg.jpegDimensions`, `std_jpeg.decodeScaled`, `std_png.pngDimensions`, `std_png.decodeScaled`, `std_image.fitCrop`, `std_gfx_px`.
- Produces: viewer logs/returns the chosen path (`jpeg-scale=1/2`, `png-downscale=WxH`, or `full`) through a test seam; other formats keep full decode. The window target is `min(image, work area)` capped at 1600x1200.

- [ ] **Step 1: Write failing tier cases.** Cover a large JPEG where 1/2 covers the window and fits 2M; a 4000x3000 JPEG where 1/4 fits 2M and requires compose upscale; a large PNG that streams down; GIF/BMP/TGA/PNM unchanged; work areas 640x480, 800x600, 1024x768, 1280x1024, 1600x1200; a zero/tiny work-area fallback to 640x480 with a logged reason. Assert the exact chosen scale/path, not just the final BMP.
- [ ] **Step 2: Run RED.** Run `tier_view.sh`; expect failures.
- [ ] **Step 3: Implement scale selection.** Read source dimensions first. Search `full, 1/2, 1/4, 1/8` in that order; choose the first scale whose output both covers the target and fits `max_px=2_000_000`. If none covers and fits, choose the least reduction that fits `max_px` (so 4000x3000 is 1/4) and let `fitCrop` upscale in the compose arena. Use PNG row downscale when at least one axis shrinks and the destination fits; for a mixed-axis target pass `min(target, source)` per axis and compose-upscale the smaller axis. Otherwise full decode only if it fits `max_px`; log the chosen path. Reject only when no scaled/full path fits the 24 MB budget.
- [ ] **Step 4: Run GREEN.** Run `tier_view.sh` and `budget_test.zig`; expect TIER_VIEW PASS and an observable scale log for every case.
- [ ] **Step 5: Commit.** `git add examples/z98/z98view`; `git commit -m "example(p5m4a): use scaled decode in z98view"`.

---

### Task 11: z98wall scaled decode

**Files:**
- Modify: `examples/z98/z98wall/main.zig`
- Modify: `examples/z98/z98wall/wall.zig`
- Modify: `examples/z98/z98wall/tests/tier_wall*.sh`
- Modify: `examples/z98/z98wall/tests/compose_test.zig`

**Interfaces:**
- Consumes: Task 1, Task 2, Task 9.
- Produces: wallpaper decodes at the screen target through the same selection policy as Task 10; PNG uses row downscale, JPEG uses scaled IDCT; chosen path is logged; 24 MB budget unchanged.

- [ ] **Step 1: Write failing tier cases.** Cover 640x480, 800x600, 1024x768, 1280x1024, 1600x1200; a large JPEG that fits at 1/2; a 4000x3000 JPEG that fits only at 1/4 and then upscales; a large PNG row-downscale; exact compose/BMP bytes for each; and an observable log of the chosen scale/path.
- [ ] **Step 2: Run RED.** Run `tier_wall.sh` and `tier_wall_collection.sh`; expect failures.
- [ ] **Step 3: Implement target-sized decode.** Compute target from `GetSystemMetrics`, read source dimensions, apply the Task 10 selection policy, keep FILL composition and calendar overlay unchanged, and reject only when no scaled/full path fits the 24 MB budget. Log `scale=1/2|1/4|1/8|full` and `png-downscale`.
- [ ] **Step 4: Run GREEN.** Run TIER_WALL, COLLECTION, FETCH, RESIDENT; expect PASS, including the logged scale cases.
- [ ] **Step 5: Commit.** `git add examples/z98/z98wall`; `git commit -m "example(p5m4a): use scaled decode in z98wall"`.

---

### Task 12: z98drop QR window

**Files:**
- Modify: `examples/z98/z98drop/drop.zig`
- Modify: `examples/z98/z98drop/main.zig`
- Modify: `examples/z98/z98drop/README.md`
- Modify: `examples/z98/z98drop/tests/tier_drop.sh`

**Interfaces:**
- Consumes: Task 4 `showQrWindow`, Task 5 `lanAddress`, existing token/`qrUrl`.
- Produces: standalone `z98drop.exe --qr` starts a real `std_resident.open` + `run` host with the drop task ticked by `WM_TIMER`; after the listener starts it calls `showQrWindow` for `http://HOST:PORT/?t=TOKEN`. Normal headless mode keeps `openTest`. If the URL exceeds 53 bytes or the window cannot open, it logs the reason and uses a z98drop-local BMP export. z98res owns its own in-process drop QR via Task 8; Task 12 does not modify z98res.

- [ ] **Step 1: Write the failing tier assertions.** Assert the QR URL contains the token; `--qr` enters the real resident path and opens the window; normal mode still uses `openTest`; no download/sent line is added; a 53-byte URL passes; a 54-byte URL falls back to BMP with a logged reason; long host and 5-digit port cases are covered. Add a source/objdump assertion that the 16 KiB `body` locals in `drop.zig` are GPA/arena-backed.
- [ ] **Step 2: Run RED.** Run `tier_drop.sh`; expect failure.
- [ ] **Step 3: Implement QR action, local BMP fallback, and stack remediation.** Add `--qr` foreground mode using `resident.open`/`resident.run`, with `drop.poll` driven by `WM_TIMER`; select the LAN address via `lanAddress(out, lan_ip)`; if multiple candidates exist, log the candidate list and use `lan_ip` or the first private address (the z98res picker owns interactive selection); call `showQrWindow` and `pollQrWindow` from the resident loop; close cleanly on window close/Esc. Move the 16 KiB `body` locals to GPA/arena. Add a z98drop-local BMP export for the fallback. Add `-lgdi32` to `tier_drop.sh` and update the 9x import gate for the z98drop PE.
- [ ] **Step 4: Run GREEN.** Run `tier_drop.sh`; expect PASS, with Wine window evidence only. Run `check_win9x_imports.sh` on the z98drop PE.
- [ ] **Step 5: Commit.** `git add examples/z98/z98drop`; `git commit -m "example(p5m4a): show z98drop QR"`.

---

### Task 13: Kit, imports, matrix, and final review

**Files:**
- Modify: `scripts/win32_cross/prepare_p5_m4_kit.sh`
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Modify: `lin_bin/README.md`, `lin_bin/cookbook.md`
- Verify: all app tiers, import gates, matrix, corpus
- Create: `/tmp/p5m4a_final/` logs (not committed)

**Interfaces:**
- Consumes: Tasks 1-12.
- Produces: M4A-ready kit and evidence.

- [ ] **Step 1: Update the kit generator.** Add z98res and z98drop to the app/variant manifest (not just z98view/z98wall/z98zip); add the required `gdi32`/`wsock32` libs per app; keep source-only output; rebuild MinGW wrappers; `LOG CHECK OK`.
- [ ] **Step 2: Verify the import whitelist.** Confirm Task 3 already added exactly `WaitForSingleObject` and `GetExitCodeProcess`; keep `MsgWaitForMultipleObjectsEx`, `CreateProcessA`, and `TerminateProcess` owned. Confirm no `WS2_32`/`WSAIoctl`/`IPHLPAPI` symbol was added.
- [ ] **Step 3: Run import gates.** `bash scripts/win32_cross/check_win9x_imports.sh <exe> 9x` for z98view/z98wall/z98res/z98drop; expect PASS.
- [ ] **Step 4: Run the app tiers.** Run TIER_VIEW, TIER_WALL, TIER_WALL_COLLECTION, TIER_WALL_FETCH, TIER_WALL_RESIDENT, TIER_RES, TIER_RES_LAUNCH, TIER_DROP; record results. Include the long-URL/long-outdir and Windows/Wine fixture commands in the evidence.
- [ ] **Step 5: Run the memory/safety audit.** Check `size`/`objdump` for multi-MB BSS; scan app sources for local arrays >4 KB; run the default `-fsafe` tiers and record no traps/panics. Record the D36 deviation: P5-M4 says `safe_checks` off in release, but `-ffast` is unbuildable, so release also uses `-fsafe` until D36 is fixed. Do not claim an off-in-release safe mode.
- [ ] **Step 6: Run matrix/corpus.** 30/30 matrix; corpus counts recorded; new dirs classified.
- [ ] **Step 7: Update docs.** README/WIN98/cookbook/QUICK_REF seed v167 facts and M4A limits; record hardware PENDING and the PngSuite full-decode-only caveat.
- [ ] **Step 8: Commit.** `git add scripts/win32_cross lin_bin docs examples/z98`; `git commit -m "docs(p5m4a): add M4A kit and operator notes"`.
- [ ] **Step 9: Review.** No merge until this plan's SDD review is clean and the operator approves; hardware remains PENDING.
