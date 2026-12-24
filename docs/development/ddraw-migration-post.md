# DDraw Migration Post-Substrate Freeze (Task S1)

Status: shared CPU cell/pixel presentation substrate and all Phase C/M
migrations are frozen for the operator STOP. **No Win98/Pentium 4/DirectDraw7
hardware metrics are claimed here.** Every timing/RSS/BSS number below is
Linux-hosted evidence (Wine-inclusive where noted) or a PE image size; operator
target runs and the S2 decision remain mandatory.

## Frozen seed v184 provenance

- Seed: **v184** (rotated shared CPU stdlib), capture date 2026-12-22,
  packaging base HEAD `83eb2c17e0525f130e8e4076ad09ae30621817d1`.
- Fixed point: `f6f7fc8adecc6c38802e2acfa04000aa` (unchanged; gcc-only rebuild
  of archive C verified by `archive_seed.sh`).
- `release/seed/zig1-seed.tgz` md5: `7cd8286ad0ac62b75265d59586614aaf`.
- `release/seed/zig1_seed_w9.zip` md5: `0ef86df606c179ef8e19ebde302e2045`.
- Archive `lib/`: 132 std `.zig` files (includes `std_cell.zig` and
  `std_present.zig`); `lib/manifest.md5` md5
  `b5f08cf7c902d0f0d1ebcfd0b24a838a`; archive manifest matches current
  `sf/src/std*.zig` manifest byte-for-byte.
- Archive `gen/`: 48 `.c` + 49 `.h` (13,488,153 bytes); Windows companion
  `win/`: 52 `.c` + 51 `.h`.
- Rotation command:
  `bash scripts/seed/archive_seed.sh /tmp/ddraw_s1_v183_seed/zig1-seed/zig1 /tmp/ddraw_s1_seed_gen release/seed/zig1-seed.tgz --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip`
  (v183 seed binary `f6f7fc8adecc6c38802e2acfa04000aa`, fresh repo-root
  `-ffast --dump-c89` output; entry prepended to `release/seed/CHANGELOG.md`).

## Frozen STOP packages (git-ignored under `lin_bin/ddraw_stop/`)

Package generation:
`bash scripts/win32_cross/prepare_ddraw_stop_package.sh shared /tmp/ddraw_s1_v184/zig1_5_clean <out>`
(compiler built by `build_from_seed.sh` from the rotated v184 archive, two-hop
closure `hop1 == hop2 == f6f7fc8adecc6c38802e2acfa04000aa`). The generator
verifies seed label/archive md5/lib manifest md5+count against
`release/seed/CHANGELOG.md`; `baseline` (v183) remains fail-closed to the
frozen baseline and `shared` (v184) now passes the same provenance fail-closed
path. Manifest `command=` lines use each package's mode: baseline freezes
`legacy`, shared freezes `shared` (including host-Wine comment examples).

| | baseline (frozen E3) | shared_v184 (S1) |
|---|---|---|
| path | `lin_bin/ddraw_stop/baseline/` | `lin_bin/ddraw_stop/shared_v184/` |
| label / seed | `baseline` / `v183` | `shared` / `v184` |
| manifest.txt sha256 | `944c49080d60b9e8538a8909c2a92dfc8be09c9e3963e853ce430fc311e97906` | `21b780354902f64a031a0cd64cc67a3c8959a48fdac23386dbd5b72f2f14c9ae` |
| package files (incl. manifest) | 3139 (3138 sha256 lines) | 3210 (3209 sha256 lines) |
| `manifest.txt` source_head | `ac60a1f31c07bd6ec514a60d9709f6beb99f1b35` | `83eb2c17e0525f130e8e4076ad09ae30621817d1` |
| `verify_ddraw_stop_package.sh` | 36 passed, 0 failed | 36 passed, 0 failed |
| `test_ddraw_stop_hooks.sh` | E3 24 passed, 0 failed | 24 passed, 0 failed |

Shared package verification evidence (`verify_ddraw_stop_package.sh
lin_bin/ddraw_stop/shared_v184`): 36 passed / 0 failed; CRLF command.com-safe
manifest, complete sha256 coverage, legacy/shared pairing (`shared/v184`), v184
compiler archive/lib provenance verified, 20-app kit, Win9x import gate on all
package executables. `test_ddraw_stop_hooks.sh lin_bin/ddraw_stop/shared_v184`:
24 passed / 0 failed (host-Wine schema smoke; host hardware ids only).

Baseline untouched proof: `baseline/manifest.txt` sha256 before and after S1 is
identical (`37cbc628...`), all 3138 sha256 lines verify with `sha256sum -c`
(exit 0), file count remains 3139, and baseline `verify` remained 33/0 after the
S1 generator/verifier shared-command patch. Baseline package files were never
written by S1.

Operator-authorized Win9x packaging correction: both manifests were rewritten
CRLF with `target_setup=set PRESENT_HARDWARE=win98-p4-dd7` plus direct
COMMAND.COM-safe `command=` lines (no `&&`/`cmd.exe`-only syntax), via
`scripts/win32_cross/refresh_ddraw_stop_manifest.sh`; package file sets and all
3138/3209 artifact hashes are unchanged. Both packages verify 36/0; new manifest
hashes are in the table above. `prepare_ddraw_stop_package.sh` invokes the same
helper and `verify_ddraw_stop_package.sh` enforces CRLF, line length <=900,
target_setup, and direct command syntax.

## v184 kit generation

- `lin_bin/p5_all_kit/` generated with the v184 compiler (default label
  updated to `v184 / seed v184 (rotated shared CPU stdlib)`):
  `P5_ALL_KIT OK: 20 apps, 20 prebuilt EXEs, two trees (120 wrappers, 2316 generated C/H)`.
- Generated C/H pin updated `2245 -> 2316` (+71) in
  `scripts/win32_cross/prepare_p5_all_kit.sh`; this is the derived 20-app
  source-tree count for the rotated stdlib, not a fixture/golden rebaseline.
  Per-app deltas vs the v183 baseline kit are the new shared modules:
  `std_ui` apps emit `std_cell`/`std_present` (+4 files per UI-only app, e.g.
  `z98dav`, `z98view`, `z98feed`, `z98epub`, `z98res`, `z98drop`, `z98wall`);
  cell `std_gfx` apps also emit `std_gpa`/`std_page`/`std_page_pal`/
  `std_page_prelude` (e.g. `qrtool` +9, `z98clip` +11, `z98gem`/`z98irc`/
  `z98print` +9). Non-gfx apps (`z98time`, `z98tls`, `tls_demo`, `z98zip`,
  `z98arch`, `z98sky`, `z98up`, `z98shot`) are unchanged (delta 0).
- Kit labels verified in `lin_bin/p5_all_kit/README.txt`,
  `src/README.txt`, and per-app READMEs: `seed v184 (rotated shared CPU
  stdlib)` and fixed point `f6f7fc8adecc6c38802e2acfa04000aa`.
- All 20 kit prebuilt EXEs pass `check_win9x_imports.sh <exe> 9x`
  (`kit import bad=0`); `shared_v184/kit` repeats the same 20-app/2316 C/H
  build and is covered by the package import gate.

## Post-rotation verification (untested/necessary checks only)

- `build_from_seed.sh release/seed/zig1-seed.tgz /tmp/ddraw_s1_v184`:
  `[seed] hop1 binary md5: f6f7fc8adecc6c38802e2acfa04000aa`,
  `[seed] hop2 binary md5: f6f7fc8adecc6c38802e2acfa04000aa`,
  `[seed] two-hop closure OK: hop1 == hop2 == f6f7fc8adecc6c38802e2acfa04000aa`.
- Targeted stdlib fixtures (v184 compiler, both modes):
  `run_fixtures_fast_safe.sh /tmp/ddraw_s1_v184/zig1_5_clean` over
  `stdlib_cell_surface_xmod`, `stdlib_cell_diff_xmod`,
  `stdlib_cell_scroll_xmod`, `stdlib_cell_dumps_xmod`,
  `stdlib_present_contract_xmod`, `stdlib_px_core_damage_xmod` ->
  fast `6 PASS / 0 FAIL`, safe `6 PASS / 0 FAIL`, `run_fixtures_fast_safe:
  PASS (fast=0 safe=0)`.
- Archive lib smoke: running `stdlib_cell_surface_xmod` with the unpacked v184
  archive's own `zig1-seed/zig1` + `zig1-seed/lib` -> `1 PASS / 0 FAIL`
  (proves the shipped archive lib resolves `std_cell`/`std_present`).
- `run_crosscheck.sh /tmp/ddraw_s1_v184/zig1_5_clean`: 10 PASS / 0 FAIL.
- `check_win32_bindings.sh`: `BINDING GATE OK (132 std files; 114 by-path =
  96 public/core + 17 PAL + 1 data)` (`std files 132, std_*.zig 131,
  re-exports 17, PAL 17, data 1`).
- Fixture discovery pin: `scripts/stdlib/expected_dirs.txt` has 538 entries
  and equals the actual `repro/mi_matrix/stdlib_*` + `stdlib_test/*` set
  exactly (C1/C2/C5 added `stdlib_cell_{surface,diff,scroll,dumps}`,
  `stdlib_present_contract_xmod`, `stdlib_px_core_damage_xmod`; C5 added one
  fixture to the prior 537; no pin edit needed in S1).
- `run_gfx_consumers.sh` refresh list already includes `std_cell`, `std_present`,
  `std_gfx*`, `std_ui`, `std_ddraw*`; no S1 edit needed. `sf/docs/std_lib/`
  `cell.md`, `present.md`, `gfx.md`, `ui.md` already document C1-C6/M6 APIs,
  ownership, fixtures, and legacy status; no S1 content change needed.
- Prior task reports retained for the full Phase C/M tier matrix per operator
  ruling (not rerun): C1 (`0e54f361b`), C2 (`9072c7cec`), C3 (`4980b953e`),
  C4 (`07c00d693`), C5 (`6b3981d02`), C5 corrective (`efafc4c95`), C6
  (`db4e9ee35`), M1 (`42e7d9d7d`), M2 (`db6b7fc6a`), M3 (`9abfeb2f0`), M4
  (`70dc75eb1`), M5 (`df393b726`), M6 (`83eb2c17e`). M1 corrective preserved
  `PRE_BSS=35431968`; M6 backend fixtures 22/0, z9gb tiers, popup tiers,
  `run_gfx_consumers` 7/0, and targeted stdlib/crosscheck/bindings pass.
  ROM-dependent z9gb skips remain disclosed there.

## Post host metrics (host-linux-wine, NOT STOP data)

All lines below are from the final `shared_v184` package binaries with
`--mode shared --verify`, `frames=30` (`z9gb` frames=60), host hardware ids,
one host run each (timings vary; counts/hashes deterministic). Commands:
from the shared package root:

```sh
PRESENT_HARDWARE=host-linux-wine-headless wine bin/present_bench.exe --mode shared --scenario all --headless --frames 30 --verify
PRESENT_HARDWARE=host-linux-wine-headless wine bin/z9edit_harness.exe --present-bench --headless --mode shared --scenario all --frames 30 --verify
PRESENT_HARDWARE=host-linux-wine-headless wine bin/gfx_demo.exe --present-bench --headless --mode shared --scenario all --frames 30 --verify
PRESENT_HARDWARE=host-linux-wine-headless wine bin/z98view.exe fixtures/img_big.png --present-bench --headless --mode shared --scenario all --frames 30 --verify
PRESENT_HARDWARE=host-linux-wine-headless wine bin/z9gb.exe --headless --rom data/minimal.gb --scale 1 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out out_s1.fb
PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s "-screen 0 1024x768x24" wine bin/present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify
PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s "-screen 0 1024x768x24" wine bin/undersanded/under.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify
PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s "-screen 0 1024x768x24" wine bin/z9gb.exe --windowed --rom data/minimal.gb --scale 4 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out out_s4.fb
```

`present_bench` shared headless:

```text
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=30	scroll_us=0	paint_us=0	present_us=1999	total_us=2021	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_mouse_move	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=1815	total_us=1841	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_scroll	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=5400	runs=180	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=180	scroll_us=1600	paint_us=241	present_us=2575	total_us=5266	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=1200	scroll_us=0	paint_us=662	present_us=1986	total_us=3223	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_theme	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=1200	scroll_us=0	paint_us=669	present_us=1969	total_us=3190	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=1808	total_us=1822	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_pan	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=39320	present_us=0	total_us=39345	mem_bytes=1024
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=38301	present_us=0	total_us=38329	mem_bytes=1024
```

Per-app shared headless (`z9edit`, `gfx_demo`, `z98view`, `z9gb`):

```text
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=z9edit	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=63	runs=60	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=60	scroll_us=0	paint_us=2160	present_us=3345	total_us=7230	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_mouse_move	app=z9edit	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=2681	total_us=4297	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_scroll	app=z9edit	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=1206	runs=562	presents=22	skips=8	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=44	scroll_us=1077	paint_us=15300	present_us=3339	total_us=22166	mem_bytes=964493
PRESENT_METRIC	version=2	mode=shared	scenario=cell_theme	app=z9edit	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=60000	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=60	scroll_us=0	paint_us=1530	present_us=2870	total_us=5924	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=z9edit	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=2680	total_us=4306	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=gfx_demo	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=33	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=30	scroll_us=0	paint_us=575	present_us=1772	total_us=2370	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=gfx_demo	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=1605	total_us=1626	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_pan	app=z98view	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=39439	present_us=0	total_us=39466	mem_bytes=8000000
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z98view	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=39423	present_us=0	total_us=39454	mem_bytes=8000000
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z9gb	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=233606	present_us=5489	total_us=239178	mem_bytes=0
```

`present_bench` shared windowed:

```text
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=30	glyph_hits=0	glyph_misses=30	fills=30	scroll_us=0	paint_us=0	present_us=4589	total_us=4623	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_mouse_move	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=2422	present_us=2195	total_us=4654	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_scroll	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=18000	runs=588	presents=30	skips=0	glyph_blits=18000	glyph_hits=17976	glyph_misses=24	fills=588	scroll_us=0	paint_us=1396	present_us=52123	total_us=54397	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=38400	glyph_hits=38387	glyph_misses=13	fills=1200	scroll_us=0	paint_us=699	present_us=101716	total_us=103219	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_theme	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=38400	glyph_hits=35610	glyph_misses=2790	fills=1200	scroll_us=0	paint_us=523235	present_us=107153	total_us=630940	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=2005	total_us=2019	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_pan	app=present_bench	hardware=host-linux-wine-windowed	presenter=gdi	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=43395	present_us=20780	total_us=64213	mem_bytes=1024
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=present_bench	hardware=host-linux-wine-windowed	presenter=gdi	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=42430	present_us=148200	total_us=190674	mem_bytes=1024
```

Per-app shared windowed (`undersanded`, `z9gb` scale 4):

```text
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=undersanded	hardware=host-linux-wine-windowed	presenter=gdi	fallback=1	cells=33	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=30	scroll_us=0	paint_us=5227	present_us=15944	total_us=21197	mem_bytes=74611
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=undersanded	hardware=host-linux-wine-windowed	presenter=gdi	fallback=1	cells=72000	runs=900	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=30	scroll_us=0	paint_us=509825	present_us=442839	total_us=952690	mem_bytes=74611
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z9gb	hardware=host-linux-wine-windowed	presenter=gdi	fallback=0	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=230875	present_us=462759	total_us=1004561	mem_bytes=0
```

Host shared meanings: `presenter=memory`/`fallback=0` headless; windowed
host DDraw cell presenter `glyph`/`fallback=0` (glyph cache hits/misses/blits
reported); windowed host pixel `gdi`/`fallback=0`; `undersanded` windowed
host reports `presenter=gdi fallback=1` (its host fallback path). These are
host observations only; no Win98/P4/DD7 numbers are implied.

## Memory (host-only, NOT STOP ceiling)

PE `.bss` from `i686-w64-mingw32-size` (bytes), baseline package vs shared
package; compile RSS reused from the completed M2/M3 tier reports (no S1 source
change to z9edit/gfx_demo; tiers not rerun per operator ruling); host RSS from
`/usr/bin/time -v` on the shared headless/windowed runs above (Wine-inclusive;
caveated).

| Artifact / run | baseline BSS | shared BSS | notes |
|---|---:|---:|---|
| `bin/z9edit.exe` | 13085376 | 12880576 | GUI visual smoke |
| `bin/z9edit_harness.exe` | 25668320 | 25488800 | bench harness |
| `bin/gfx_demo.exe` | 502560 | 458272 | shared cell surface |
| `bin/z98view.exe` | 1124224 | 511584 | RGB32 pixel path |
| `bin/z9gb.exe` | 9944544 | 10351424 | pixel/shared + emulator |
| `bin/present_bench.exe` | 1119360 | 506752 | schema-v2 harness |
| `bin/undersanded/under.exe` | 10862176 | 10409952 | production GUI path |
| `kit/prebuilt/z98print/z98print.exe` | 34350624 | 34146240 | shared kit EXE <= `PRE_BSS=35431968` (unchanged gate) |

- Compile RSS (M2/M3): z9edit `tier_edit.sh` 6136 KiB; `tier_edit_gui.sh`
  DDraw 8352 KiB / forced GDI 8408 KiB; gfx_demo `tier_gfx.sh` 8316 kB (forced
  GDI 8280 kB). All < 16 MB.
- Shared host runtime RSS (final runs; `/usr/bin/time -v`, Wine-inclusive):
  present_bench headless 12276 kB / windowed 34656 kB; z9edit headless 11924
  kB; gfx_demo headless 11740 kB; z98view headless 18224 kB; z9gb headless
  15868 kB / windowed scale 4 47592 kB; undersanded windowed 32680 kB.
- `mem_bytes` in schema lines is the local harness GPA high-water/workspace
  (shared cell 14080 B; shared pixel 1024 B; z9edit post arena ~947631 B /
  scroll 964493 B; z98view 8000000 B). It excludes static BSS/atlases and the
  lazy 4 MiB cell glyph cache (C4 Option B: 8192 × 512 B precomposed 32bpp
  entries plus lazy GPA-owned tag state, allocated on first windowed shared
  present and freed on `gfxClose`). Host windowed glyph runs show cache
  activity (`glyph_hits`/`glyph_misses`/`glyph_blits`); report glyph-cache
  active state separately at S2. z98print `PRE_BSS=35431968` was not
  rebaselined.

## Operator STOP commands (Win98/Pentium 4/DirectDraw7 target)

Run from the package root on the target machine. The shared package
`lin_bin/ddraw_stop/shared_v184/manifest.txt` now carries exact shared-mode
`command=<app>|<scenario>|shared|<display>|...` lines and checksums; the frozen
baseline package manifest retains legacy-mode commands for the baseline runs.
On Win98 `COMMAND.COM`, run each manifest's `target_setup=` value once per
prompt (`set PRESENT_HARDWARE=win98-p4-dd7`, no trailing space), then run the
text after the fourth `|` on each `command=` line directly; manifests are CRLF
and avoid `&&`/`cmd.exe`-only syntax. Host
`PRESENT_HARDWARE=host-linux-wine-*` commands in manifests are comment-only.

Verify package contents (host or target):

```sh
( cd <out_dir> && tr -d '\r' < manifest.txt | grep -E '^[0-9a-f]{64}  ' > /tmp/ddraw_stop_sha256 \
  && sha256sum -c /tmp/ddraw_stop_sha256 )
awk -F'|' '!/^#/ && NF >= 6 {print $4}' kit/manifest.txt   # 20 prebuilt app EXEs
```

Baseline package (legacy; frozen E3 manifest/doc): z9edit harness
`--mode legacy` all five scenarios headless+windowed; gfx_demo `cell_full` /
`cell_idle` headless+windowed; z98view `pixel_pan`/`pixel_scale` windowed;
undersanded `cell_typing`/`cell_full` windowed; z9gb scales 1..4 windowed;
present_bench legacy headless/windowed; kit visual/launch checklist. Exact
commands are in `docs/development/ddraw-migration-baseline.md` and
`lin_bin/ddraw_stop/baseline/manifest.txt`.

Shared package (`shared_v184`; exact lines in its `manifest.txt`):

```bat
set PRESENT_HARDWARE=win98-p4-dd7
bin\z9edit_harness.exe --present-bench --headless --mode shared --scenario cell_typing --frames 30
set PRESENT_HARDWARE=win98-p4-dd7
bin\z9edit_harness.exe --present-bench --windowed --mode shared --scenario cell_typing --frames 30
```

Run the same headless/windowed pair for `cell_mouse_move`, `cell_scroll`,
`cell_theme`, `cell_idle` (canonical order). gfx_demo:

```bat
set PRESENT_HARDWARE=win98-p4-dd7
bin\gfx_demo.exe --present-bench --headless --mode shared --scenario cell_full --frames 30
set PRESENT_HARDWARE=win98-p4-dd7
bin\gfx_demo.exe --present-bench --windowed --mode shared --scenario cell_full --frames 30
```

Repeat for `cell_idle`. z98view windowed (decoded fixture in `fixtures\`):

```bat
set PRESENT_HARDWARE=win98-p4-dd7
bin\z98view.exe fixtures\img_big.png --present-bench --windowed --mode shared --scenario pixel_pan --frames 30
set PRESENT_HARDWARE=win98-p4-dd7
bin\z98view.exe fixtures\img_big.png --present-bench --windowed --mode shared --scenario pixel_scale --frames 30
```

undersanded GUI frame path (`bin\undersanded\` content staged beside `under.exe`):

```bat
set PRESENT_HARDWARE=win98-p4-dd7
bin\undersanded\under.exe --present-bench --windowed --mode shared --scenario cell_typing --frames 30
set PRESENT_HARDWARE=win98-p4-dd7
bin\undersanded\under.exe --present-bench --windowed --mode shared --scenario cell_full --frames 30
```

z9gb scales 1..4 windowed (synthetic ROM; `--verify`; `--fb-out`), plus
production headless count/hash:

```bat
set PRESENT_HARDWARE=win98-p4-dd7
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 1 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out out_s1.fb
set PRESENT_HARDWARE=win98-p4-dd7
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 2 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out out_s2.fb
set PRESENT_HARDWARE=win98-p4-dd7
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 3 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out out_s3.fb
set PRESENT_HARDWARE=win98-p4-dd7
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 4 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out out_s4.fb
bin\z9gb.exe --headless --rom data\minimal.gb --scale 1 --frames 60 --fb-out headless_s1.fb
```

present_bench aggregate shared mode:

```bat
set PRESENT_HARDWARE=win98-p4-dd7
bin\present_bench.exe --mode shared --scenario all --headless --frames 30 --verify
set PRESENT_HARDWARE=win98-p4-dd7
bin\present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify
```

Kit visual/launch smoke: verify `kit/manifest.txt` lists the 20 prebuilt apps,
launch each from `kit/prebuilt/<app>/<app>.exe` with the fast command in
`kit/cookbook.md`, and record screen/visual result and baseline-vs-shared match
at STOP. Kit apps are `z98time, qrtool, z98res, z98drop, z98shot, z98view,
z98wall, z98zip, z98tls, tls_demo, z98arch, z98sky, z98up, z98clip, z98gem,
z98irc, z98print, z98dav, z98feed, z98epub`.

Operator must record actual target schema-v2 lines, presenter/fallback values,
visual/functional checks, and separate BSS/RSS/arena+GPA measurements in
`docs/development/ddraw-stop-review.md` (S2). Missing/incomplete target
evidence is STOP-present; no fabricated numbers are permitted.
