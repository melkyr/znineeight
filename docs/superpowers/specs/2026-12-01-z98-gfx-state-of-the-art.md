# Z98 graphics state-of-the-art audit (stdlib paint/present)

**Status:** Task 0.1 deliverable, 2026-12-01. Research/measurement only; no
product code changed. Consumed by Task 0.2 (API/refactor gate).

**Spec:** `docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md`.
**Plan:** `docs/superpowers/plans/2026-12-01-z98-stdlib-paint-present-plan.md`.

**Evidence rule:** operator P4/Win98 is authoritative for latency, idle CPU,
and backend identity. Every Linux/Wine/Xvfb number in this document is
**host evidence only** and is not a target timing. No committed P4/Win98
`--perf` numbers exist in the repo; all such values are marked **unknown**.

---

## 1. Method and environment

- Work dir: `/workspace/znineeight/.worktrees/stdlib-paint-present`
  (branch `stdlib/paint-present`, HEAD `0dbcd8b9`).
- Seed compiler: `/tmp/seed151_build/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (Task 0 rebuild).
- Host: Linux x86_64, gcc 12.2.0 (Debian), 16 logical CPUs. Native drivers
  are built by the emitted `build_target.sh linux` with
  `-m32 -std=c89 -O0 ...` (the repo's normal native link).
- Direct-consumer runs and a host probe were executed under `/tmp` only.
  No `TIER_M1`–`TIER_M15` chain and no full `verify_stdlib.sh` was run.
- The probe uses the real `std_gfx_px_core.zig` for the "current" column and
  local candidate loops for the comparison columns. Probe source and build
  are under `/tmp/audit_t01/probe` and are not committed.
- Sources of truth for paths: `sf/src/std_gfx.zig`,
  `sf/src/std_gfx_pal.zig`, `sf/src/std_gfx_px_core.zig`,
  `sf/src/std_gfx_px.zig`, `examples/z98/z9edit`,
  `examples/z98/undersanded`, and
  `docs/superpowers/plans/2026-11-17-example-performance-baselines.md`.

---

## 2. Current-path matrix

### 2.1 Cell API → PAL

| Operation | Public entry | PAL target | Current work |
|---|---|---|---|
| Begin frame | `gfxBeginFrame` (`std_gfx.zig:300`) | `pal.beginFrame` (`std_gfx_pal.zig:1575`) | DDRAW: `back.GetDC` + `SelectObject` + `SetBkMode`. GDI: set `hdc = gdi_dc`. |
| End/present | `gfxEndFrame` (`std_gfx.zig:306`) | `pal.endFrame` (`std_gfx_pal.zig:1642`) | DDRAW: `back.ReleaseDC`, `GetClientRect`, `ClientToScreen`, one full-client `primary.Blt(...DDBLT_WAIT)` (`:1681`). GDI: `presentGdi` (`:1594`), one full-client window-DC `BitBlt` (`:1625`). |
| Clear | `gfxClear` (`std_gfx.zig:312`) | `pal.fillRect` (`std_gfx_pal.zig:1704`) | Fills `MAX_CELLS` = 20,000 cell bytes always (`:62`, `:314-317`), then `pal.fillRect(cols*cw, rows*ch, bg, bg)`: one background `FillRect` (`:1708`) plus four one-pixel border `FillRect`s (`:1716-1719`) because `pw>2 and ph>2`. |
| Fill rect | `gfxFillRect` (`std_gfx.zig:324`) | `pal.fillRect` | Clears only the clipped `w*h` cell range (`:333-338`), then the same 1+4 `FillRect` sequence. With `fg == bg` the four borders are redundant. |
| Draw text | `gfxDrawText` (`std_gfx.zig:347`) | `pal.drawText` (`std_gfx_pal.zig:1723`) | Splits the run into `TEXT_CHUNK=256` chunks (`:359-368`). Per chunk: one background `FillRect` (`:1732`), then per glyph **two** `BitBlt`s (`:1752-1753`), mask `SRCAND` then color `SRCPAINT`. Fallback path is a single `TextOutA` (`:1735`, `:1755`) reachable when the atlas DCs are missing or when either glyph `BitBlt` fails (`:1752-1755`); `open` fails instead if `buildAtlas` fails. |
| Atlas build | `buildAtlasInto` (`std_gfx_pal.zig:1181`) | GDI | Once at open: 95 glyphs × 16 colors × 2 DCs = **3,040 `TextOutA` calls** in the two atlases (`:1216-1232`). This is startup, not per-frame. |
| Restore | `gfxCellRestore` (`std_gfx.zig:92`) | `pxIsLost`/`pxRestore` (`std_gfx_pal.zig:817`, `:809`) | Restores `primary` and `back` only when `IsLost` says so. z9edit does not call it; UnderSanded calls it on focus-gained (`loop_gfx.zig:196`). |

### 2.2 Cell consumer call counts (analytic, reference frames)

z9edit, 80×25, 40 B/line, 24 content rows, plain single-color text
(`main.zig:227-238`, `main.zig:426-460`, `ui.zig:683-690`, `ui.zig:933`,
`ui.zig:798-852`):

- Clean/idle frame: `gfxBeginFrame` + `gfxEndFrame` only (no `uiPaint`);
  the stdlib still executes one full-client `Blt` and the DD GetDC/ReleaseDC
  pair. The loop repeats every `sleepMs(16)`, so ~62.5 full presents/s while
  idle (`main.zig:460`).
- Dirty frame: `gfxClear` (20,000 cell writes + 5 GDI `FillRect`) then
  ~24 body runs + ~24 gutter runs + 1 cursor + 1 status text +
  1 status `gfxFillRect` (5 more `FillRect`).
- stdlib GDI text work per drawn character remains **2 `BitBlt`s** no matter
  how the app groups runs. For the 40 B/line case that is about
  `2 × (960 body + ~96 gutter + 1 cursor + ~20 status) ≈ 2.15k BitBlt/frame`
  and about 60 background `FillRect`s. For 75-character lines the same frame
  grows to about `3.8k BitBlt`.
- Before the app-side run grouping recorded in the performance baseline
  (`2026-11-17-example-performance-baselines.md:370`), the same reference
  frame issued **986 `gfxDrawText` calls**; run grouping reduced the call
  count, not the per-glyph `BitBlt` count.

UnderSanded cell fallback, 80×30 (`frame_gfx.zig:76-89`):

- `blitScreen`: 1 `gfxBeginFrame`, 1 `gfxClear`, 30 `gfxDrawText` (one full
  80-cell row each), 1 `gfxEndFrame`.
- stdlib work: clear 5 `FillRect`; 30 `(1 FillRect + 160 BitBlt)` =
  ~35 GDI `FillRect` + **4,800 `BitBlt`**; then one full present `Blt`.

### 2.3 Px API → core/wrapper

| Operation | Public entry | Core/wrapper path | Current work |
|---|---|---|---|
| Fill | `gfxPxFill` (`std_gfx_px.zig:156`) | `core.pxCoreFill` (`std_gfx_px_core.zig:111`) | Nested `yy/xx` loops, one `storePixel` per pixel (`:105`, `:129`). `storePixel` does two byte stores. |
| Blit part | `gfxPxBlitPart` (`std_gfx_px.zig:186`) | `core.pxCoreBlitPart` (`std_gfx_px_core.zig:134`) | Per-pixel index load, key compare, LUT load, `storePixel` (`:188-193`). Clip math is once per call, not per pixel. |
| Blit | `gfxPxBlit` (`std_gfx_px.zig:171`) | `core.pxCoreBlit` (`std_gfx_px_core.zig:198`) | Delegates to `pxCoreBlitPart` with the full sprite. |
| Glyph solid | app `drawRunOpaque` (`render_art.zig:356`) | `core.pxCoreBlit1bpp` (`std_gfx_px_core.zig:206`) | Called once per glyph. Per glyph: clip, then 8×16 bit tests and `storePixel(fg/bg)` (`:229-244`). |
| Glyph transparent | app `drawRunTransparent` (`render_art.zig:368`) | `core.pxCoreBlit1bppT` (`std_gfx_px_core.zig:250`) | Called once per glyph. Per glyph: clip, then 8×16 bit tests; writes only set bits (`:274-284`). |
| Present | `gfxPxPresent` / `gfxPxPresentRects` (`std_gfx_px.zig`) | `pal.pxPresentRect` (`std_gfx_pal.zig:943`) or `pal.pxGdiPresent565` (`:964`) | Format-gated: one `primary.Blt` per rect with `DDBLT_WAIT` (`:956-960`) only for a 565 primary; non-565 binds to GDI. `gfxPxPresentRects` coalesces caller rects (touching-only; the log band may merge) into `[33]` and presents each merged group once. Bind uses `fallback = isNull(primary) or !pxPrimaryIs565(primary)` (`std_gfx_px.zig`); a real DD failure on 565 switches to GDI with one `gfxPx: backend=gdi` log. |
| Restore | `gfxPxRestore` (`std_gfx_px.zig:250`) | `pal.pxRestore`/`pxCreate565` | Recreates the 565 offscreen if lost (`:263-274`), restores primary, re-arms the same format gate, and sets `needs_full_repaint` via `pxCoreMarkRestored` (`std_gfx_px_core.zig:88-91`). |

### 2.4 Px consumer call counts (analytic, 640×480)

Top-level page, full repaint with resident background
(`frame_gfx.zig:310-344`, `render_art.zig:400-444`):

- `renderPageChrome`: one `pxCoreFill` 640×480 (307,200 pixel stores), one
  background `pxCoreBlit` 640×480 (307,200 key/LUT iterations), and two
  rows (row 0 + row 29) of transparent ink = 320 `pxCoreBlit1bppT` calls.
- Body: 28 rows in 4 chunks of 7; each `renderPageBand` does one band fill,
  one band background `pxCoreBlitPart`, and `count*80*2` transparent glyph
  calls. Totals for the body: ~286,720 fill pixels, ~286,720 background
  pixels, **4,480 glyph blits**.
- Whole page: ~614,400 fill pixel stores + ~614,400 background pixel
  iterations + **4,800 glyph blits** (each glyph loop is 128 bit tests).
- Presents: status-row band + full 640×480 + one rect per chunk = **6 driver
  presents** (`frame_gfx.zig:322-340`).

Incremental page (`frame_gfx.zig:248-305`):

- Always re-renders and presents row 29 (`:253-260`) even when row 29 did not
  change. Then one `renderPageBand` and one `presentRect` per dirty band
  (`:287-303`). Minimum per frame is therefore 2 presents even with no dirty
  rows.

Fight dirty frame (`frame_gfx.zig:166-223`):

- `renderScreen(full=false)` paints dirty widgets; the log band is *always*
  presented (`:206-215`) plus up to `MAX_PRESENT=32` dirty rects
  (`render_art.zig:139`). Worst case **33 driver presents/frame** on a frame
  where only a few widgets changed.

### 2.5 Backend identity (current code)

- Cell: startup-only selection in `pal.open` (`std_gfx_pal.zig:1501-1542`).
  GDI is chosen by `Z98_GFX_SOFTWARE=1`, `screenDepth() < 8`, or any failed
  DirectDraw open step; otherwise DDRAW. Exactly one
  `gfx: backend=ddraw|gdi` line is logged (`:1538-1541`).
- Cell observed under Wine/Xvfb (Task 0, evidence only): `gfx: backend=ddraw`,
  `Blt hr=0x0` for `tier_gfx.sh` and `tier_edit_gui.sh`.
- Px: `bind` arms DD only for a 565 primary
  (`fallback = isNull(primary) or !pxPrimaryIs565(primary)`); a non-565 primary
  binds directly to GDI and logs `gfxPx: backend=gdi`. A real DD present
  failure on 565 switches to GDI, logs `gfxPx: backend=gdi` once, and retries
  that frame through GDI (`std_gfx_px.zig:279-287`). Backend evidence goes to
  process stdout via `io.write`, the same stream cell `logLine` uses; the
  collector reads stdout for both. The px probe (`run_px_probe.sh`) could not build
  in this audit because the cross harness does not pass `-I sf/src` and the
  probe imports `std_gfx_px` by bare name (Task 0 concern C1). That include
  gap is Task 0.2 work, not fixed here.
- P4/Win98 backend identity for both cell and px: **unknown** (no committed
  hardware log). Operator evidence is required.

---

## 3. Technique comparison

### 3.1 Cell text: `TextOutA`/`ExtTextOutA` vs atlas `BitBlt` vs cached line

| Option | Mechanism | Current cost | Notes |
|---|---|---|---|
| Atlas `BitBlt` (current) | 1 background `FillRect` + 2 `BitBlt`/glyph | ~2 GDI blits per character | Uses the same `SYSTEM_FIXED_FONT` that built the atlas (`std_gfx_pal.zig:1474`, `:1225-1230`). Pixel-stable by construction. |
| Direct `TextOutA` per run | `SetTextColor` + `TextOutA` once per run | 1 GDI call per run, but no background fill | Background must still be filled separately unless the caller already filled the cell row. Risk: direct text may rasterize differently from the atlas. Must be proven pixel-identical or gated by an atlas fallback. |
| `ExtTextOutA` per run | `ETO_OPAQUE` with a background color and a run rect | 1 GDI call per run, including background | Best call-count candidate. Same raster-drift risk as `TextOutA`. Bg must match `COL_BG`/selection colors exactly. |
| Cached line | Render the run once into a line bitmap, then one `BitBlt` per run | 1 text call + 1 blit per changed run | Safest if direct text drifts: keeps atlas/font raster, collapses per-glyph blits to one. Costs a line-sized back bitmap and cache invalidation on theme/font. |

`std_gfx_pal.zig:1723-1763` already has a single-run `TextOutA` fallback, so
the API can keep `gfxDrawText` while swapping the per-glyph loop for one call.
The z9edit reference frame would move from ~2.1k `BitBlt` to ~50 GDI text
calls; the UnderSanded cell row would move from 160 `BitBlt` to 1 call.

### 3.2 Cell present: full vs clean-skip vs present-rect

| Option | Current cost | Gain / risk |
|---|---|---|
| Full present (current) | One full-client `Blt` every call, even clean | Simple; costs a full surface copy at 62.5 Hz in idle z9edit (`main.zig:460`). |
| Clean-frame skip | Zero driver work when the frame is clean | Largest idle win for z9edit. Must add a forced-present path for first frame, resize, focus-gained, restore, and occlusion; otherwise stale pixels. Needs a `gfxRequestPresent`-style API. |
| Present rect | One `Blt` of a damaged rect/row | Good for sparse updates; needs dirty-rect tracking in the cell layer (the cell API is cell-based, not pixel-rect based). Risk of overdraw/underdraw and clipping mistakes. z9edit already paints whole rows, so per-row present is the natural shape. |
| Restore/focus | `gfxCellRestore` exists but z9edit never calls it | Any skip policy must force a present after focus/restore. UnderSanded already calls `gfxCellRestore` on focus (`loop_gfx.zig:196`). |

### 3.3 Px fill: per-pixel vs `u16` span vs `u32` pair vs row copy

Measured on the host probe (`/tmp/audit_t01/probe/probe.zig`, real
`pxCoreFill` for "current"):

| Technique | 640×480 fill, `-O0` | 640×480 fill, `-O2` | Relative (`-O2`) |
|---|---:|---:|---:|
| current per-pixel `storePixel` | 22.9 ms | 8.67 ms | 1.00× |
| `u16` span (inline two byte stores) | 15.3 ms | 6.45 ms | 1.34× |
| aligned `u32` pair | 5.9 ms | 2.30 ms | 3.77× |

The `u32` pair must preserve little-endian 565 byte order, handle a one-pixel
head to 4-byte alignment, and handle a trailing odd pixel. It is an internal
fast path, no API change.

Row copy applies when a source row is already 565 (a pre-expanded sprite or a
template fill row). For an indexed+LUT `Sprite` the current code must still
read the index and apply the LUT/key.

### 3.4 Px blit: per-pixel vs keyed run vs row copy

Probe, 16×16 opaque sprite copy, 4,000 iterations:

| Technique | `-O0` per call | `-O2` per call | Relative (`-O2`) |
|---|---:|---:|---:|
| current keyed+LUT per pixel (`pxCoreBlitPart`) | 33.0 µs | 12.75 µs | 1.00× |
| row copy from a pre-expanded 565 source | 8.25 µs | 3.00 µs | 4.25× |

A pure row copy is only valid for **opaque 565** data. Keyed sprites need
either a per-row key scan (row copy when the row has no key; keyed loop
otherwise) or a 565 source plus a transparency mask. This is the largest
measured px win but needs a cached/expanded sprite representation or an
opaque-only fast path.

### 3.5 Px glyphs: per-glyph vs glyph-run

Probe, repeating an 8×16 glyph, real `pxCoreBlit1bpp` for "current":

| Case | `-O0` per unit | `-O2` per unit | Relative (`-O2`) |
|---|---:|---:|---:|
| 80-glyph row, per-glyph calls | 1.37 ms | 0.519 ms | 1.00× |
| 80-glyph row, one run call | 1.09 ms | 0.436 ms | 1.19× |
| 2,400-glyph page, per-glyph calls | 41.0 ms | 15.6 ms | 1.00× |
| 2,400-glyph page, per-row runs | 32.9 ms | 13.1 ms | 1.19× |

The host probe measures the call/clip overhead only; it does not yet skip
blank glyphs or use span writes inside a glyph row. A real glyph-run primitive
also enables: one clip per run instead of per cell, blank/space skip, shared
font-table indexing, and a single two-pass shadow/foreground order. The
current UnderSanded app already batches runs at the app layer
(`render_art.zig:356-376`), but each glyph still enters the stdlib
`pxCoreBlit1bpp*` and re-clips.

Pixel identity risk: the two-pass shadow order is part of the pinned page
checksums (`art_test.zig` `tPageChecksumPinned`, `tPageTransparentShadow`), so
the run primitive must preserve the same write order and clipping.

### 3.6 Px present: per-rect vs union vs full; `DDBLT_WAIT`

| Option | Current cost | Notes |
|---|---|---|
| Per-rect (current) | One driver `Blt` per caller rect; UnderSanded can issue 2–33 per frame | Simplest; scales with dirty-rect count. |
| Union | One `Blt` covering the union of dirty rects | Fewer driver calls, larger copied area. Best when rects are clustered (typical page rows/log band). Needs a present-rect/list API and clipping to client. |
| Full | One 640×480 `Blt` | Already used for full page/first frame; stable but expensive for a small update. |
| `DDBLT_WAIT` | Current DD rect present uses it (`std_gfx_pal.zig:857`) | Synchronous; avoids `DDERR_WASSTILLDRAWING` retry loops. Keep for correctness; measure input-to-first-pixel on hardware before changing. |

### 3.7 DD `Blt` vs GDI `StretchDIBits`

- DD path: one `primary.Blt` from the 565 offscreen to the primary
  (`std_gfx_pal.zig:943-960`). Fast when the primary is 565. Also supports
  `DDERR_SURFACELOST` retry (`std_gfx_px.zig:270-277`).
- GDI path: `pxGdiPresent565` locks the 565 surface, expands every pixel to a
  32bpp BI_RGB BGRX bottom-up DIB (`g_px_dib`; two `u32` stores per iteration
  plus an odd tail), unlocks, then one 1:1 `SetDIBitsToDevice` with a
  `StretchDIBits` fallback (`std_gfx_pal.zig:964`). It is entered three ways:
  (a) `bind` has no primary; (b) the primary is not 565 (format gate); (c) on
  a real DD present failure (`hr != 0`) on a 565 primary the present sets
  `s.fallback = true`, logs `gfxPx: backend=gdi` once, and presents that frame
  through GDI (`std_gfx_px.zig`).
- Requirement from the spec: DD is used only for a 565 primary; non-565 uses
  GDI, and a real 565 DD failure still transitions to GDI with an observable
  one-time log. This is the landed behavior.

### 3.8 565 / 555 / 24 / 32 bpp primaries

- The px offscreen is always 16 bpp 565 (`std_gfx_pal.zig`).
- `pxPrimaryIs565` accepts exactly `F800/07E0/001F` and gates binding: DD is
  used only for 565; 555 and 24/32 bpp primaries bind to GDI. A real DD
  present failure on 565 still transitions to GDI.
- Native `IDirectDrawSurface7::Blt` is a blitter, not a format converter; it
  does not reliably convert 565 -> 24/32bpp. Target hardware (P4/Win98,
  1024x768) evidence: 16-bit primary works; 24/32-bit primary with DD `Blt`
  gives black/white, duplicated/garbled output and an unresponsive system;
  cell `Z98_GFX_SOFTWARE=1` at 32-bit works; the OWC exe under Wine at 24-bit
  is healthy (LORE->DOCK, close rc=0). Non-565 therefore uses GDI; 555 source
  bytes still cannot simply be copied into a 555 primary without channel remap.
- Cell primary format is whatever DirectDraw created (the cell comment says
  the surface is 32-bit, `std_gfx.zig:8`); the cell atlas is a GDI
  compatible-bitmap pair, so cell text does not do per-pixel format conversion.

### 3.9 Restore / focus

- Cell: `gfxCellRestore` restores only lost surfaces (`std_gfx.zig:92-103`).
  UnderSanded uses it (`loop_gfx.zig:196`); z9edit does not, and relies on
  repaint retries instead. A clean-skip present policy must force a present
  on focus-gained, resize, restore, and first draw, or a stale window is
  visible.
- Px: `gfxPxRestore` recreates the 565 offscreen, restores the primary,
  re-evaluates `fallback`, and sets `needs_full_repaint`
  (`std_gfx_px.zig:250-284`; core flags at `std_gfx_px_core.zig:80-99`).
  UnderSanded checks `gfxPxNeedsFullRepaint` and resets it after a full
  present (`frame_gfx.zig:176-217`, `:350-364`). The present-union API must
  keep the full-repaint flag authoritative.

---

## 4. Measurements

### 4.1 Direct consumers (host, evidence only)

Commands (from the work dir; `-I sf/src` is required by Task 0 concern C1):

```sh
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/audit_t01
for t in px_core art perf px; do
  # source mapping: px_core -> px_core_test.zig, art -> art_test.zig,
  # perf -> perf_test.zig, px -> px_test.zig
  mkdir -p "$OUT/$t"
  "$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/$t" \
    examples/z98/undersanded/tests/${t}_test.zig
  sh "$OUT/$t/build_target.sh" linux "$OUT/$t/${t}_test"
  "$OUT/$t/${t}_test"
done
```

Results (2026-12-01, host):

| Driver | Result | Emit / run wall | Notes |
|---|---|---:|---|
| `px_core_test` | PASS | 0.04 s / <0.01 s | 10 cases |
| `art_test` | PASS | 1.39 s / 3.02 s | 34 cases, checksums pinned |
| `perf_test` | PASS | 1.25 s / 0.55 s | 8 cases |
| `px_test` | PASS | 0.59 s / 0.30 s | 6 cases, `art_fight_checksum=0x8e103355` |

These validate the current px contract; they are not paint throughput
benchmarks. `art_test`'s 3.02 s is mostly test logic, not a single frame.

### 4.2 Host probe (evidence only)

Probe: real `std_gfx_px_core.zig` plus local candidate loops. Build:

```sh
/tmp/seed151_build/zig1_5_clean -fsafe -W -osl -I sf/src \
  --output-dir /tmp/audit_t01/probe/out /tmp/audit_t01/probe/probe.zig
sh /tmp/audit_t01/probe/out/build_target.sh linux /tmp/audit_t01/probe/probe_O0
# sensitivity build: gcc -m32 -std=c89 -O2 ... same emitted .c, probe_O2
```

Three runs each at `-O0` and `-O2`; the table in §3.3–§3.5 uses the stable
medians (run-to-run spread <2% except fill current). Raw totals:

| Loop | Iterations | `-O0` total | `-O2` total |
|---|---:|---:|---:|
| full fill current | 300 | 6,856 ms | 2,603 ms |
| full fill `u16` | 300 | 4,592 ms | 1,931 ms |
| full fill `u32` pair | 300 | 1,772 ms | 691 ms |
| 16×16 keyed blit current | 4,000 | 132 ms | 51 ms |
| 16×16 row-copy 565 | 4,000 | 33 ms | 12 ms |
| 80-glyph row current | 3,000 | 4,089 ms | 1,557 ms |
| 80-glyph row run | 3,000 | 3,290 ms | 1,307 ms |
| 2,400-glyph page current | 100 | 4,098 ms | 1,558 ms |
| 2,400-glyph page run | 100 | 3,289 ms | 1,306 ms |

Probe checksum was identical (`2277120`) across all runs and both build modes,
so the candidate loops produced the same sampled bytes for the exercised
cases. This is a host x86_64 probe, not a Win98/P4 timing.

### 4.3 Existing hardware evidence

- No committed P4/Win98 `--perf` numbers exist. Task 0 recorded the same
  absence (`examples/z98/undersanded/NOTES.md:4951-4956`).
- The only committed perf number is the native shape line
  `perf frames=4 p50=2ms p95=4ms p99=4ms`, which matches
  `examples/z98/undersanded/tests/fixtures/perf_log.golden`; it is a native
  host baseline, not target latency.
- Cell backend under Wine/Xvfb is `ddraw` (Task 0); px and P4/Win98 backend
  identity are unknown.

---

## 5. Ranked recommendations

Rank order is risk-adjusted for the spec's byte/pixel-identical contract.
All are stdlib-level except where noted; none changes app scheduling or
composition.

| Rank | Candidate | Expected gain | Risk | Compatibility | API/refactor |
|---:|---|---|---|---|---|
| 1 | Px span/`u32` pair fill | 3.8× fill throughput (host `-O2`); removes ~2 byte stores/pixel | Alignment (head/tail), little-endian 565 order, clip edge cases | Byte-identical if written correctly; no consumer change | Internal helper only; no public API change |
| 2 | Px row/span blit with opaque fast path | 4.25× opaque 16×16 copy (host `-O2`); more for full backgrounds | Key transparency and LUT must stay exact; needs 565-expanded source or per-row key scan | Byte-identical only if key/LUT semantics preserved | May add/keep a Sprite fast-path flag or pre-expanded cache; 0.2 must freeze shape |
| 3 | Cell clean-frame present skip + forced present | Removes one full-client `Blt` per idle frame (z9edit ~62.5/s) | Stale window after occlusion/focus/restore/resize if force is wrong | Visible behavior unchanged when force is complete; goldens unaffected | Needs `gfxRequestPresent`-style force API (0.2) |
| 4 | Cell run text via `ExtTextOutA` per run (atlas fallback) | ~2.1k `BitBlt` → ~50 text calls per z9edit reference frame; 160 `BitBlt` → 1 call per 80-cell row | Raster drift vs the atlas; bg/selection colors must match exactly | Pixel-identical only if proven; spec allows retaining atlas and batching at run level | Keep `gfxDrawText`; internal primitive choice; 0.2 must freeze proof/fallback |
| 5 | Px glyph-run primitive | 1.19× glyph work on host probe (call/clip overhead) plus blank skip and one clip/run; reduces 2,400–4,800 calls/page to 30–60 | Two-pass shadow order and blank-glyph handling pinned by art checksums | Byte-identical if write order/clip preserved | New stdlib glyph-run API; UnderSanded call-site adoption only |
| 6 | Px present union/coalesce | Up to 33 driver presents → 1 union for fight dirty frames; fewer for page bands | Larger copied area; must clip to client and keep full-repaint flag | Pixel output unchanged; only driver call count changes | New present-rect/list or union API; 0.2 freezes one-union vs list |
| 7 | Try DD first for non-565 primaries | **REJECTED on target hardware.** A 555/24/32 primary attempted a DD `Blt` instead of bind-time GDI, but the native blitter does not convert 565→24/32 reliably | **Failed P4/Win98:** 24/32-bit primary normal run gives black/white, duplicated/garbled output, and an unresponsive system; 16-bit works; cell software fallback at 32-bit works; Wine OWC exe at 24-bit is healthy | Restore the format gate: DD only for 565; non-565 uses GDI; keep the 565 real-failure transition and GDI fallback | Internal predicate/state change; no public API |
| 8 | Clear/fill-range cleanup | Clear 20,000 → `cols*rows` cell writes; `fillRect` 5 → 1 GDI `FillRect` when `fg == bg` | None material; terminal/grid output must stay identical | Byte-identical | Internal only; optional API to expose dirty state |
| 9 | Cached-line text fallback | 1 text + 1 blit per run if direct text drifts | Extra bitmap, theme/font cache invalidation | Atlas-quality pixels by construction | Internal alternative under the same `gfxDrawText` |

**Why rank 1–2 first:** they are the largest measured wins, need no public API
change, and their compatibility risk is contained by the existing px tests
(`px_core_test`, `art_test`) plus the pinned page/fight checksums.

**Why cell text is rank 4:** the call-count win is large, but pixel identity
against the atlas is a gate the spec makes mandatory. `ExtTextOutA` should be
proven against the theme goldens or the atlas-backed run path must be kept.

**Why DD-first was rank 7 and is now rejected:** it only changed the non-565
bind path; the 565 path already falls back on a real DD failure. Hardware
later showed the premise is false: `IDirectDrawSurface7::Blt` is a blitter, not
a format converter, so 565 -> 24/32bpp is not portable and failed on the
target (24/32-bit primary black/white/duplicated/garbled/unresponsive; 16-bit
works; cell software fallback at 32-bit works; Wine OWC exe at 24-bit healthy).
The landed fix restores the format gate (`!pxPrimaryIs565` -> GDI) and keeps
the deterministic 565 DD path plus its real-failure GDI fallback.

---

## 6. Unknowns / not measured

- P4/Win98 keystroke-to-screen latency, idle CPU, and backend identity:
  **unknown**. No committed `--perf` or `errors.log` hardware artifact.
- Real DD `Blt` conversion behavior on 555/24/32 bpp primaries: **rejected**;
  target hardware showed it is not a reliable 565 -> 24/32 format converter.
  Non-565 uses GDI.
- Direct `TextOutA`/`ExtTextOutA` raster identity vs the atlas on the target
  font/DC: **not measured here**; must be proven or fallback-gated.
- Px `SetDIBitsToDevice` (BGRX) / `StretchDIBits` fallback cost on the target:
  **not measured**; the code path is two-pixel `u32` expansion plus one GDI
  present.
- Wine/Xvfb cell backend result (`ddraw`) is evidence only and is not a
  target guarantee.

---

## 7. References

- `sf/src/std_gfx.zig:92`, `:300`, `:306`, `:312`, `:324`, `:347`
- `sf/src/std_gfx_pal.zig:763`, `:789`, `:822`, `:842`, `:863`, `:1181`,
  `:1373`, `:1501`, `:1575`, `:1594`, `:1642`, `:1704`, `:1723`
- `sf/src/std_gfx_px_core.zig:105`, `:111`, `:134`, `:198`, `:206`, `:250`,
  `:318`
- `sf/src/std_gfx_px.zig:54`, `:68`, `:115`, `:204`, `:219`, `:250`
- `examples/z98/z9edit/main.zig:227`, `:426`; `examples/z98/z9edit/ui.zig:685`,
  `:798`, `:933`
- `examples/z98/undersanded/frame_gfx.zig:76`, `:116`, `:166`, `:234`,
  `:248`, `:310`, `:391`
- `examples/z98/undersanded/render_art.zig:246`, `:356`, `:368`, `:385`,
  `:400`, `:430`, `:437`, `:920`
- `examples/z98/undersanded/perf.zig:12`, `:148`
- `docs/superpowers/plans/2026-11-17-example-performance-baselines.md:34`,
  `:333-392`
- `.superpowers/sdd/2026-12-01-z98-stdlib-paint-present-plan/task-0-report.md`
