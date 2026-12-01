# Task 0.1 report — State-of-the-art audit (Z98 stdlib paint/present)

**Status:** DONE_WITH_CONCERNS
**Date:** 2026-12-01
**Work dir:** `/workspace/znineeight/.worktrees/stdlib-paint-present`
**Branch:** `stdlib/paint-present`
**BASE/HEAD at start:** `0dbcd8b9` (`docs(stdlib): paint/present preflight`)

## What I did

Followed the brief steps 1–5:

1. Built the current-path matrix for cell text/present/clear and px
   fill/blit/glyph/present/backend, with file:line/symbol references and
   analytic per-frame call counts for z9edit, the UnderSanded cell fallback,
   full/incremental pages, and fight dirty frames.
2. Compared the required era-correct techniques: atlas `BitBlt` vs
   `TextOutA`/`ExtTextOutA` vs cached line; full present vs clean-skip vs
   present-rect; per-pixel vs `u16` span vs `u32` pair vs row copy;
   per-glyph vs glyph-run; DD `Blt` vs GDI `StretchDIBits`; 565/555/24/32bpp
   primaries; restore/focus.
3. Measured with the four allowed direct px consumers, a host-only Z98 probe
   under `/tmp`, and the existing Task 0/Task 0.1 evidence. Marked Wine/Xvfb
   as evidence-only and P4/Win98 as unknown.
4. Ranked recommendations by expected gain, risk, compatibility, and
   API/refactor need.
5. Committed only the audit document with the plan's exact message.

No product code changed. No compression tools. No subagents. No destructive
git. No `TIER_M1`–`TIER_M15` and no full `verify_stdlib.sh`.

## Deliverable

- `docs/superpowers/specs/2026-12-01-z98-gfx-state-of-the-art.md` (new, 419
  lines).
- This report (untracked, not part of the commit).

## Current-path matrix (summary)

### Cell

- `gfxBeginFrame` (`std_gfx.zig:300`) → `pal.beginFrame`
  (`std_gfx_pal.zig:1575`): DDRAW back-DC acquire + font/bk setup; GDI just
  binds `gdi_dc`.
- `gfxEndFrame` (`std_gfx.zig:306`) → `pal.endFrame`
  (`std_gfx_pal.zig:1642`): DDRAW releases the back DC and does one
  full-client `primary.Blt` with `DDBLT_WAIT` (`:1681`); GDI does one
  full-client window-DC `BitBlt` (`presentGdi`, `:1594`, `:1625`).
- `gfxClear` (`std_gfx.zig:312`) always clears `MAX_CELLS` = 20,000 cells
  (`std_gfx.zig:62`, `:314-317`) and calls `pal.fillRect` with `bg == fg`.
  `pal.fillRect` emits one background `FillRect` plus four one-pixel border
  `FillRect`s (`std_gfx_pal.zig:1708`, `:1716-1719`) = 5 GDI calls when
  `pw>2 and ph>2`.
- `gfxFillRect` (`std_gfx.zig:324`) clears the clipped cell rect then the
  same 1+4 `FillRect` sequence.
- `gfxDrawText` (`std_gfx.zig:347`) chunks at 256 bytes; `pal.drawText`
  (`std_gfx_pal.zig:1723`) emits one background `FillRect` per chunk plus
  two `BitBlt`s per glyph (mask `SRCAND` + color `SRCPAINT`,
  `:1752-1753`). The one-call `TextOutA` path (`:1735`, `:1755`) is used when
  the atlas DCs are missing or either glyph `BitBlt` fails; `open` fails if
  `buildAtlas` fails.
- Atlas open cost: 95 glyphs × 16 colors × 2 DCs = 3,040 `TextOutA` calls
  (`std_gfx_pal.zig:1216-1232`), once per open.
- `gfxCellRestore` (`std_gfx.zig:92`) exists; UnderSanded calls it on focus
  (`loop_gfx.zig:196`); z9edit does not.

Reference call counts:

- z9edit 80×25, 40 B/line, plain text: clean frames still present one full
  `Blt` every `sleepMs(16)` (`main.zig:460`) = ~62.5/s. Dirty frames still
  emit ~2 GDI `BitBlt` per drawn character: ~2.15k `BitBlt` + ~60
  `FillRect`/frame (about 3.8k `BitBlt` at 75-char lines). App run grouping
  reduced `gfxDrawText` calls (baseline was 986, now ~50), not the per-glyph
  blit count.
- UnderSanded cell fallback 80×30 (`frame_gfx.zig:76-89`): ~35 GDI
  `FillRect` + 4,800 `BitBlt` per full frame, then one full present `Blt`.

### Px

- `gfxPxFill` (`std_gfx_px.zig:156`) → `pxCoreFill`
  (`std_gfx_px_core.zig:111`): per-pixel `storePixel` (`:105`, `:129`).
- `gfxPxBlit`/`BlitPart` (`std_gfx_px.zig:171`, `:186`) →
  `pxCoreBlit`/`pxCoreBlitPart` (`std_gfx_px_core.zig:198`, `:134`):
  per-pixel index load, key test, LUT load, `storePixel`.
- Solid/transparent glyphs: app `drawRunOpaque`/`drawRunTransparent`
  (`render_art.zig:356`, `:368`) call `pxCoreBlit1bpp`/`1bppT`
  (`std_gfx_px_core.zig:206`, `:250`) once per glyph; each call re-clips and
  loops 8×16 bits.
- `gfxPxPresent` (`std_gfx_px.zig:204`) does one DD `primary.Blt` per rect
  (`std_gfx_pal.zig:842-857`) or per-rect GDI `StretchDIBits`
  (`:863-931`). GDI is entered two ways: at bind for non-565 primaries
  (`fallback = !pxPrimaryIs565(primary)`, `std_gfx_px.zig:68`), and for a
  565 primary after a real DD failure (`s.fallback = true`,
  `std_gfx_px.zig:236-240`). The 565 failure transition already exists.
- Restore: `gfxPxRestore` (`std_gfx_px.zig:250`) recreates the 565 offscreen,
  restores the primary, re-arms `fallback`, and sets `needs_full_repaint`
  (`std_gfx_px_core.zig:80-99`).

Reference call counts:

- Full top-level page (640×480, resident background): ~614,400 fill pixel
  stores + ~614,400 background key/LUT iterations + 4,800 transparent glyph
  blits (each 128 bit tests), and 6 present calls (status band + full frame +
  4 chunk rects).
- Incremental page: always re-renders and presents row 29, then presents one
  rect per dirty band; minimum 2 presents even with no dirty rows.
- Fight dirty frame: always presents the log band plus up to 32 dirty rects
  (`MAX_PRESENT`, `render_art.zig:139`) = worst case 33 presents.

### Backend identity

- Cell selection: `std_gfx_pal.zig:1501-1542`; GDI on
  `Z98_GFX_SOFTWARE=1`, `screenDepth() < 8`, or any failed DD open step;
  otherwise DDRAW; one `gfx: backend=ddraw|gdi` log line.
- Task 0 observed `gfx: backend=ddraw`, `Blt hr=0x0` under Wine/Xvfb for
  `tier_gfx.sh` and `tier_edit_gui.sh` (evidence only).
- Px is DD only for an exact 565 primary (`std_gfx_pal.zig:822-838`); all
  other formats take GDI. Attempting the existing `run_px_probe.sh` in this
  task failed to build because the cross harness does not pass `-I sf/src`
  and the probe imports `std_gfx_px` by bare name — the Task 0 concern C1
  include gap. Not fixed here.
- P4/Win98 backend identity for cell and px: **unknown**.

## Technique comparison (summary)

- **Cell text:** current atlas = 1 `FillRect` + 2 `BitBlt`/char.
  `ExtTextOutA` per run = 1 call/run including background; `TextOutA` per run
  = 1 call but needs a separate background fill. Cached line = 1 text + 1
  blit/run and is the safest fallback if direct raster drifts. z9edit
  reference would move ~2.1k `BitBlt` to ~50 text calls.
- **Cell present:** full `Blt` is current and correctness-simple but costs one
  full copy per idle frame. Clean-skip is the largest idle win and needs a
  forced-present path for first frame/focus/restore/resize. Present-rect is
  possible but the cell API is cell-based; z9edit paints row granularity.
- **Px fill:** host probe `-O2`: current 8.67 ms per 640×480; `u16` span
  6.45 ms (1.34×); aligned `u32` pair 2.30 ms (3.77×). Alignment, LE 565
  byte order, and odd tail are the risks.
- **Px blit:** host probe `-O2`: current keyed/LUT 16×16 = 12.75 µs; row copy
  from pre-expanded 565 = 3.00 µs (4.25×). Pure row copy is opaque-only;
  keyed sprites need a per-row key scan or a transparency mask.
- **Px glyph:** host probe `-O2`: 80-glyph row current 0.519 ms vs one run
  0.436 ms (1.19×); 2,400-glyph page 15.6 ms vs 13.1 ms. The probe measures
  call/clip overhead only; a real primitive also enables blank skip and one
  clip/run. Two-pass shadow order and blank-glyph handling are pinned by art
  checksums.
- **Px present:** per-rect is current; union reduces 2–33 driver calls to one
  at the cost of a larger copied area. `DDBLT_WAIT` is already used and
  should stay until hardware input-to-first-pixel proves otherwise.
- **DD vs GDI:** DD is one `Blt`; GDI fallback expands every pixel to 24bpp
  then `StretchDIBits`. A 565 primary already transitions to GDI on a real
  DD present failure (`std_gfx_px.zig:236-240`); the defect is that non-565
  primaries take GDI at bind without a DD attempt (`:68`).
- **565/555/24/32bpp:** px offscreen is fixed 565; only exact 565 primaries
  use DD today. DD conversion on other formats is driver-dependent; keep GDI
  fallback for actual failure.
- **Restore/focus:** cell restore is opt-in and z9edit does not call it; any
  skip/rect policy must force a present. Px restore already sets
  `needs_full_repaint`; present union must preserve it.

## Measurements and commands

Environment: Linux x86_64, gcc 12.2.0, 16 logical CPUs; seed compiler
`/tmp/seed151_build/zig1_5_clean` md5
`a2fc81055dc1cb7a67099fe3934d22ee`; native link via emitted
`build_target.sh linux` (`-m32 -std=c89 -O0`). Host evidence only.

Direct consumers (all PASS), using `-I sf/src`:

```sh
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/audit_t01
mkdir -p "$OUT/px_core" "$OUT/art" "$OUT/perf" "$OUT/px"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px_core" examples/z98/undersanded/tests/px_core_test.zig
sh "$OUT/px_core/build_target.sh" linux "$OUT/px_core/px_core_test"
"$OUT/px_core/px_core_test"
# same shape for art_test.zig, perf_test.zig, px_test.zig
```

| Driver | Result | Emit / run |
|---|---|---:|
| `px_core_test` | PASS | 0.04 s / <0.01 s |
| `art_test` | PASS | 1.39 s / 3.02 s |
| `perf_test` | PASS | 1.25 s / 0.55 s |
| `px_test` | PASS | 0.59 s / 0.30 s |

Host probe (`/tmp/audit_t01/probe/probe.zig`, not committed; real
`pxCoreFill`/`pxCoreBlitPart`/`pxCoreBlit1bpp` for "current" plus local
candidate loops):

```sh
/tmp/seed151_build/zig1_5_clean -fsafe -W -osl -I sf/src \
  --output-dir /tmp/audit_t01/probe/out /tmp/audit_t01/probe/probe.zig
sh /tmp/audit_t01/probe/out/build_target.sh linux /tmp/audit_t01/probe/probe_O0
# sensitivity: gcc -m32 -std=c89 -O2 over the same emitted .c -> probe_O2
```

Three runs each, stable medians:

| Loop | Iterations | `-O0` total | `-O2` total | Derived |
|---|---:|---:|---:|---|
| full fill current | 300 | 6,856 ms | 2,603 ms | 22.9 / 8.68 ms per 640×480 |
| full fill `u16` | 300 | 4,592 ms | 1,931 ms | 15.3 / 6.44 ms |
| full fill `u32` pair | 300 | 1,772 ms | 691 ms | 5.91 / 2.30 ms |
| 16×16 keyed blit current | 4,000 | 132 ms | 51 ms | 33.0 / 12.75 µs |
| 16×16 row-copy 565 | 4,000 | 33 ms | 12 ms | 8.25 / 3.00 µs |
| 80-glyph row current | 3,000 | 4,089 ms | 1,557 ms | 1.36 / 0.519 ms |
| 80-glyph row run | 3,000 | 3,290 ms | 1,307 ms | 1.10 / 0.436 ms |
| 2,400-glyph page current | 100 | 4,098 ms | 1,558 ms | 41.0 / 15.6 ms |
| 2,400-glyph page run | 100 | 3,289 ms | 1,306 ms | 32.9 / 13.1 ms |

Probe checksum `2277120` was identical for every run and both build modes on
the exercised cases. This is a host probe, not a target timing.

Existing hardware evidence: none committed. The repo’s only perf line is the
native shape `perf frames=4 p50=2ms p95=4ms p99=4ms`
(`fixtures/perf_log.golden`). Task 0 also recorded the absence of hardware
numbers. P4/Win98 latency/backend remain operator evidence.

## Ranked recommendations

1. Px span/`u32` pair fill — 3.8× host fill throughput; internal; alignment/LE
   565/tail risk; byte-identical if correct.
2. Px row/span blit with opaque fast path — 4.25× host 16×16 copy; needs
   565-expanded source or per-row key scan; keep key/LUT semantics.
3. Cell clean-frame present skip + forced present — removes one full `Blt`
   per idle frame (~62.5/s in z9edit); needs a `gfxRequestPresent`-style API;
   must force on first frame/focus/restore/resize.
4. Cell run text via `ExtTextOutA` (atlas fallback) — ~2.1k `BitBlt` → ~50
   calls/frame; raster identity must be proven against theme goldens.
5. Px glyph-run primitive — 1.19× host glyph work plus blank skip/one clip;
   preserve two-pass shadow order and art checksums; new stdlib API.
6. Px present union — up to 33 presents → 1 on fight dirty frames; keep
   full-repaint flag and client clipping; new present-rect/list API.
7. Try DD first for non-565 primaries — large on non-565 machines if DD can
   convert; hardware-dependent; keep the existing 565 real-failure transition
   (`std_gfx_px.zig:236-240`) and GDI fallback.
8. Clear/fill-range cleanup — 20,000 → `cols*rows` cell writes; 5 → 1 GDI
   `FillRect` when `fg == bg`; low risk.
9. Cached-line text — safe atlas-quality fallback if direct text drifts;
   extra bitmap/cache invalidation.

Full detail, tables, and references are in
`docs/superpowers/specs/2026-12-01-z98-gfx-state-of-the-art.md`.

## Files changed

- Added `docs/superpowers/specs/2026-12-01-z98-gfx-state-of-the-art.md`.
- Added this report. Both are tracked and committed as of the fix pass.
  `.superpowers/sdd/.gitignore` contains `*`, so the report was force-added
  (`git add -f`) per the review instruction to commit it with the doc.

No `sf/src`, `examples/`, test, golden, or seed file changed.

## Commit

```text
docs(stdlib): gfx state-of-the-art audit
docs(stdlib): correct gfx fallback audit
```

The first commit carried the audit document; the fix commit carries the
corrected document and this report.

## Fix pass (2026-12-01 review)

**What changed (doc):**

- §2.1 Draw text: the `TextOutA` fallback is now described as reachable when
  the atlas DCs are missing **or either glyph `BitBlt` fails**
  (`std_gfx_pal.zig:1752-1755`), not only when the atlas is missing.
- §3.3 fill table: `-O0` values corrected to `22.9 ms` and `5.9 ms` to match
  the raw totals `6,856/300` and `1,772/300`.
- §3.7 DD vs GDI: split into (a) bind-time format predicate for non-565
  primaries (`std_gfx_px.zig:68`) and (b) the existing 565 real-DD-failure
  transition (`std_gfx_px.zig:236-240`, consumed at `:219`). The requirement
  text now says only the non-565 case lacks an initial DD attempt.
- §3.8 555/24/32 bullet: states the bind-time GDI choice and the existing 565
  failure transition.
- Ranked rec #7: re-scoped to "Try DD first for non-565 primaries"; it no
  longer implies the 565 failure transition needs to be invented. The
  "Why DD-first is rank 7" paragraph says the same.

**What changed (report):** the summary/matrix/DD-vs-GDI/recommendation text
was aligned with the corrected diagnosis above.

**Covering verification commands and output:**

```text
$ sed -n "201,203p;218,221p;236,240p" sf/src/std_gfx_px.zig
// Present requires an unlocked surface. DD path = one 1:1 Blt with the primary
// clipper; any failure at >=16bpp switches to the px-only GDI fallback.
    if (s.fallback) {
        // GDI ignores the primary, and the px offscreen is system memory (it
        // does not become lost), so this path needs no DDERR retry.
    if (hr == 0) return;
    s.fallback = true;
    if (!pal.pxGdiPresent565(s.win, s.px_surface, x, y, w, h)) {
        warnPresent(s, "dd+gdi");
    }

$ sed -n "1752,1755p" sf/src/std_gfx_pal.zig
        if (BitBlt(st.hdc, dx, py, iw, ih, st.atlas_mask_dc, sx, sy, SRCAND) == 0
            or BitBlt(st.hdc, dx, py, iw, ih, st.atlas_color_dc, sx, sy, SRCPAINT) == 0) {
            _ = SetTextColor(st.hdc, paletteRgb(st.theme, fg));
            _ = TextOutA(st.hdc, px, py, s.ptr, @intCast(i32, s.len));

$ grep -n "real DD present failure\|Try DD first\|bind today" docs/superpowers/specs/2026-12-01-z98-gfx-state-of-the-art.md
247:  (b) for a 565 primary, a real DD present failure sets `s.fallback = true`
252:  enter GDI only on a real DD present failure or unsupported surface, and make
261:  (`7C00/03E0/001F`) and 24/32 bpp primaries take the GDI path at bind today.
377:| 7 | Try DD first for non-565 primaries | Lets a 555/24/32 primary attempt a DD `Blt` instead of bind-time GDI, avoiding per-pixel 565→24 conversion and `StretchDIBits` when the driver can convert | DD conversion is driver-dependent; may fail on old Win9x drivers | Must keep the existing 565 real-failure transition (`std_gfx_px.zig:236-240`) and GDI fallback | Internal predicate/state change; no public API if backend stays internal |

$ awk 'BEGIN{printf "%.6f %.6f\n", 6856/300, 1772/300}'
22.853333 5.906667
```

`22.853333` rounds to `22.9 ms`; `5.906667` rounds to `5.9 ms`.

The raw probe totals behind the arithmetic are in §4.2 of the audit:
`6,856 ms` (current fill, 300 iterations) and `1,772 ms` (`u32` pair,
300 iterations) at `-O0`.

## Concerns

**C1 (inherited, Task 0 C1).** The cross harness does not pass `-I sf/src`;
the existing `run_px_probe.sh` therefore cannot build its bare-name
`std_gfx_px` import. I recorded the failure and did not fix it. Task 0.2 owns
the include-path freeze. Direct px native drivers were run with `-I sf/src`
as Task 0 documented.

**C2 (no hardware perf).** There are still no committed P4/Win98 `--perf`
numbers or backend logs. All target latency/idle/backend values are marked
unknown, not invented. Wine/Xvfb `backend=ddraw` is evidence-only.

**C3 (text raster identity unproven).** Direct `TextOutA`/`ExtTextOutA`
against the atlas was not measured on the target. The audit recommends
`ExtTextOutA` only behind a pixel-identity proof; otherwise keep an
atlas-backed run/cached-line path. Task 0.2 must freeze the choice.

**C4 (z9edit does not call `gfxCellRestore`).** UnderSanded calls it on focus;
z9edit relies on present retries. This is an app/API integration question for
0.2; no app code was changed here.

**C5 (px probe backend not observed).** Because of C1, this audit could not
run the existing px Wine probe to log px backend identity. The code path is
recorded from source; target identity stays operator evidence.
