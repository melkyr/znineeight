# DDraw Migration Baseline (Task E2 initial baseline)

Status: E2 initial baseline benchmark harness and host baseline recorded. This
is **not** the complete STOP baseline package; Task E3 finalizes the full
baseline package (per-app measurement hooks, z9edit/gfx_demo/z98view/
undersanded/z9gb executables, kit, and final manifest) under
`lin_bin/ddraw_stop/baseline/`.

**No Win98/Pentium 4/DirectDraw7 hardware metrics are claimed here.** Operator
hardware runs are required for STOP; all host numbers below are Linux-hosted
Wine evidence only.

## Provenance and saved artifact (git-ignored)

- Seed: **v183**; archive md5 `87cc316158d6f5c59240387a04c43cda`; fixed point
  `f6f7fc8adecc6c38802e2acfa04000aa`.
- Compiler used: `/tmp/ddraw_seed_base/zig1_5_clean` (md5
  `f6f7fc8adecc6c38802e2acfa04000aa`; matches the seed fixed point).
- Base commit: `d0d1bbacecc031b15006903299070029240fa7e2` (Task E2 commits
  `feat(common): add presentation metrics and baseline benchmark` and
  `fix(common): address E2 metrics review findings`).
- Saved preliminary bench artifact (ignored via `/lin_bin/`):
  - `lin_bin/ddraw_stop/baseline/bin/present_bench.exe`
    (sha256 `940cfa39006981c0730e2f4dd28db9c46b03e324cd920d79b54e4cedb3b82280`,
    PE32 i386 no-CRT, `check_win9x_imports.sh 9x` PASS; imports GDI32/KERNEL32/
    USER32, no DDRAW/MSVCRT).
  - `lin_bin/ddraw_stop/baseline/manifest.txt` (label/seed/fixed point/compiler/
    source head, sha256 line, build command, exact operator commands). E3 will
    finalize this manifest with the complete baseline package; do not overwrite
    the baseline package after Phase C starts.
- Build recipe used by `scripts/stdlib/run_present_metrics.sh`:
  `ROOT=<repo> DUMP_TARGET="-osw" EXTRA_CFLAGS="-O2" EXTRA_LIBS="-luser32 -lgdi32"`
  `bash scripts/win32_cross/cross_nocrt.sh <seed-v183-compiler>`
  `examples/z98/present_bench/main.zig <scratch>/work <exe>`.

## Scenario list (exact order)

`present_bench --scenario all` emits one schema-v2 line per scenario in this
canonical order:

```text
cell_typing
cell_mouse_move
cell_scroll
cell_full
cell_theme
cell_idle
pixel_pan
pixel_scale
```

Schema-v2 exact fields/order are in `examples/z98/common/present_metrics.zig`
and `examples/z98/present_bench/README.md`. `app=present_bench`.

## Host baseline metrics (NOT STOP performance/memory claims)

### Headless determinism run (memory backend)

Command (verified PASS, 9/9 script checks; `--verify` matches model hashes):

```sh
ZIG=/tmp/ddraw_seed_base/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh legacy --headless
```

Observed lines (one run; timings vary, `hardware=host-linux-wine-headless`,
`frames=30`; memory path is deterministic for counts/hashes):

```text
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_typing	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=0	total_us=20	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_mouse_move	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=0	total_us=14	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_scroll	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=5400	runs=90	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=90	scroll_us=253	paint_us=221	present_us=0	total_us=1491	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_full	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=330	scroll_us=0	paint_us=452	present_us=0	total_us=1005	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_theme	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=330	scroll_us=0	paint_us=393	present_us=0	total_us=877	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=0	total_us=10	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_pan	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=53885	present_us=0	total_us=53909	mem_bytes=77312
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=present_bench	hardware=host-linux-wine-headless	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=75622	present_us=0	total_us=75648	mem_bytes=77312
```

Deterministic `--verify` model hashes at `frames=30` (pinned in
`present_bench_test.zig`): `cell_typing=0x18a417ab`,
`cell_mouse_move`/`cell_idle`/base `=0x93beb294`, `cell_scroll=0x361dc4b1`,
`cell_full=0xb539d958`, `cell_theme=0x93beb294` (theme-independent base dump),
`pixel_pan=0x96b45275`, `pixel_scale=0x44c6e255`. These are content/hash
checks only; headless timings/counts are not STOP hardware performance.

### Host Wine/Xvfb windowed smoke (evidence only)

Command (verified PASS, 9/9 script checks; `--verify` cell grid dumps pass;
windowed pixel hash compare is not comparable in legacy and skipped per README):

```sh
ZIG=/tmp/ddraw_seed_base/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh legacy --windowed
```

Observed (one host Wine run; `hardware=host-linux-wine-windowed`, `frames=30`;
not Win98/P4/DD7 STOP data): cell scenarios report `presenter=glyph`,
`fallback=0` (DDraw primary path); pixel scenarios report `presenter=gdi`,
`fallback=1` (host Wine primary is not 565, so the legacy GDI fallback is
active). Cell `runs`/`fills`/`glyph_misses` come from `gfxTestWork` after prime
reset (`glyph_hits=0` legacy default). Host observed lines:

```text
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_typing	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=30	fills=0	scroll_us=0	paint_us=537	present_us=1599	total_us=2171	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_mouse_move	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=3034	present_us=60	total_us=3133	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_scroll	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=360	fills=330	scroll_us=0	paint_us=80461	present_us=1956	total_us=83308	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_full	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=360	fills=330	scroll_us=0	paint_us=78920	present_us=1898	total_us=81399	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_theme	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=360	fills=330	scroll_us=0	paint_us=650347	present_us=2430	total_us=653396	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=present_bench	hardware=host-linux-wine-windowed	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=322	present_us=31	total_us=382	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_pan	app=present_bench	hardware=host-linux-wine-windowed	presenter=gdi	fallback=1	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=60671	present_us=46203	total_us=106913	mem_bytes=77312
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=present_bench	hardware=host-linux-wine-windowed	presenter=gdi	fallback=1	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=85774	present_us=45348	total_us=131160	mem_bytes=77312
```

Host memory note: `mem_bytes` is the measured local `std_gpa.Gpa` high-water
requested bytes for the harness model workspace (3840 B cell model; 77312 B
pixel image+LUT), not legacy static BSS surfaces/atlases. Report BSS/RSS
separately at STOP; host RSS includes Wine/loader overhead and is caveated.

## Operator run commands (Win98/Pentium 4/DirectDraw7 target)

Set the target id before running so `hardware=` is recorded:

```bat
set PRESENT_HARDWARE=win98-p4-dd7
```

Baseline executable: `bin\present_bench.exe` under the baseline package
directory (manifest sha256 verified). Headless determinism/count/hash check:

```bat
bin\present_bench.exe --mode legacy --scenario all --headless --frames 30 --verify
```

Authoritative windowed target run (real display/backend; not under Wine):

```bat
bin\present_bench.exe --mode legacy --scenario all --windowed --frames 30 --verify
```

The baseline `manifest.txt` records the Win98 target command form
(`set PRESENT_HARDWARE=win98-p4-dd7&&bin\present_bench.exe ...`; no trailing
space in the env value), not a Linux `wine` command; host Wine evidence
commands are listed separately in comments with host-only
`PRESENT_HARDWARE=host-linux-wine-*` ids.

Individual scenario runs use the same command with
`--scenario <cell_typing|cell_mouse_move|cell_scroll|cell_full|cell_theme|cell_idle|pixel_pan|pixel_scale>`
in that canonical order. On a Linux host with Xvfb/Wine (evidence only):

```sh
PRESENT_HARDWARE=host-linux-wine-windowed \
  xvfb-run -a -s "-screen 0 1024x768x24" wine bin/present_bench.exe \
  --mode legacy --scenario all --windowed --frames 30 --verify
```

Operator must record the actual target schema-v2 lines, presenter/fallback
values, visual/functional checks, and separate BSS/RSS/arena+GPA measurements
in the STOP review (`docs/development/ddraw-stop-review.md`, E3/S2). No fake
or pre-filled hardware values are permitted; missing target evidence is
STOP-present. Shared-mode benchmarking and post-migration comparison are
implemented in C6/M tasks and are intentionally absent from this baseline.
