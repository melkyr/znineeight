# DDraw STOP review

Target: Windows 98, Pentium 4, DirectDraw7 (`hardware=win98-p4-dd7`)

Packages:
- baseline manifest sha256: `944c49080d60b9e8538a8909c2a92dfc8be09c9e3963e853ce430fc311e97906` (2026-12-22)
- shared_v184 manifest sha256: `21b780354902f64a031a0cd64cc67a3c8959a48fdac23386dbd5b72f2f14c9ae` (2026-12-22)
- fixed point: `f6f7fc8adecc6c38802e2acfa04000aa`
- verification: both packages `verify_ddraw_stop_package.sh` `36 passed, 0 failed`; CRLF COMMAND.COM-safe target commands; Win9x import gates pass; kit manifest 20 prebuilt apps; v183/v184 seed provenance verified.

Target measurement artifacts (main-checkout `lin_bin/ddrawstop/`):
- `lin_bin/ddrawstop/baseline/00.txt` — 36 `PRESENT_METRIC` lines, ends `DONE`, no error lines
- `lin_bin/ddrawstop/shared_v184/00.txt` — 36 `PRESENT_METRIC` lines, ends `DONE`, no error lines
- `lin_bin/ddrawstop/{baseline,shared_v184}/out_s1.fb..out_s4.fb` — all eight byte-identical, sha256 `2b8eb9b578d14f956ac179bcefe26788075fe7041c1401c05ae283e109d2bfa9`

## Metrics matrix (schema-v2 TSV)

All lines use `version=2` and `hardware=win98-p4-dd7`; baseline uses `mode=legacy`, shared uses `mode=shared`. `memory` rows are headless; `glyph` rows are windowed cell; `gdi` rows are windowed pixel.

Key comparison (shared/baseline total; µs):

| App | Scenario / presenter | Baseline total | Shared total | Ratio | Baseline present | Shared present | Baseline→Shared mem 
|---|---:|---:|---:|---:|---:|---:|---:|
| z9edit | cell_typing memory | 84,853 | 135,315 | 1.59x | 150 | 86,956 | 787,327→947,631 |
| z9edit | cell_typing glyph | 1,065,798 | 286,198 | **0.27x** | 73,717 | 153,861 | 787,327→947,631 |
| z9edit | cell_scroll glyph | 2,693,926 | 1,615,807 | **0.60x** | 2,558 | 1,423,031 | 804,189→964,493 |
| z9edit | cell_theme glyph | 1,049,316 | 2,510,681 | 2.39x | 3,029 | 2,070,545 | 787,327→947,631 |
| z9edit | cell_idle glyph | 23,593 | 63,008 | 2.67x | 866 | 41,810 | 787,327→947,631 |
| gfx_demo | cell_full glyph | 941,866 | 41,346 | **0.04x** | 2,940 | 31,807 | 0→0 |
| gfx_demo | cell_idle glyph | 1,998 | 26,866 | 13.45x | 679 | 26,666 | 0→0 |
| z98view | pixel_pan gdi | 877,245 | 1,149,905 | 1.31x | 28,980 | 521,315 | 8,000,000→8,000,000 |
| z98view | pixel_scale gdi | 877,692 | 1,204,087 | 1.37x | 28,972 | 574,165 | 8,000,000→8,000,000 |
| z9gb | pixel_scale scale1 gdi | 3,175,866 | 4,185,441 | 1.32x | 120,379 | 1,001,433 | 0→0 |
| z9gb | pixel_scale scale2 gdi | 3,257,114 | 7,445,024 | 2.29x | 188,737 | 4,264,876 | 0→0 |
| z9gb | pixel_scale scale3 gdi | 3,278,025 | 12,646,920 | 3.86x | 216,035 | 9,461,242 | 0→0 |
| z9gb | pixel_scale scale4 gdi | 3,315,534 | 19,955,854 | **6.02x** | 252,700 | 16,766,677 | 0→0 |
| present_bench | pixel_pan memory | 1,011,316 | 540,269 | **0.53x** | 152 | 208 | 77,312→1,024 |
| present_bench | pixel_scale memory | 1,158,707 | 539,444 | **0.47x** | 153 | 181 | 77,312→1,024 |
| present_bench | pixel_pan gdi | 1,037,745 | 1,084,967 | 1.05x | 28,948 | 545,932 | 77,312→1,024 |
| present_bench | pixel_scale gdi | 1,179,099 | 1,140,682 | 0.97x | 28,872 | 600,719 | 77,312→1,024 |

Full schema-v2 lines:

### Baseline (`legacy`)

```text
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_typing	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=63	runs=60	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=60	scroll_us=0	paint_us=56949	present_us=150	total_us=84853	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_typing	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=63	runs=1340	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=1340	fills=60	scroll_us=0	paint_us=967929	present_us=73717	total_us=1065798	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_mouse_move	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=306	present_us=150	total_us=21785	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_mouse_move	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1442	present_us=745	total_us=23206	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_scroll	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=1206	runs=562	presents=22	skips=8	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=44	scroll_us=11687	paint_us=153660	present_us=150	total_us=194636	mem_bytes=804189
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_scroll	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=1206	runs=2138	presents=22	skips=8	glyph_blits=0	glyph_hits=0	glyph_misses=2138	fills=44	scroll_us=11554	paint_us=2650933	present_us=2558	total_us=2693926	mem_bytes=804189
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_theme	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=60000	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=60	scroll_us=0	paint_us=20350	present_us=150	total_us=40622	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_theme	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=60000	runs=1290	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=1290	fills=60	scroll_us=0	paint_us=1026179	present_us=3029	total_us=1049316	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=301	present_us=150	total_us=21658	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1401	present_us=866	total_us=23593	mem_bytes=787327
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_full	app=gfx_demo	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=38400	runs=300	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=300	scroll_us=0	paint_us=5946	present_us=150	total_us=6484	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_full	app=gfx_demo	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=38400	runs=300	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=300	fills=780	scroll_us=0	paint_us=938479	present_us=2940	total_us=941866	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=gfx_demo	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=150	present_us=150	total_us=507	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=gfx_demo	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1077	present_us=679	total_us=1998	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_pan	app=z98view	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=847736	present_us=28980	total_us=877245	mem_bytes=8000000
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=z98view	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=848173	present_us=28972	total_us=877692	mem_bytes=8000000
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=2991524	present_us=120379	total_us=3175866	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=3004283	present_us=188737	total_us=3257114	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=2998894	present_us=216035	total_us=3278025	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=3000840	present_us=252700	total_us=3315534	mem_bytes=0
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_typing	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=402	present_us=155	total_us=1398	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_mouse_move	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=150	present_us=150	total_us=535	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_scroll	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=5400	runs=90	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=90	scroll_us=2750	paint_us=2739	present_us=150	total_us=15943	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_full	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=330	scroll_us=0	paint_us=5962	present_us=150	total_us=12379	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_theme	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=330	scroll_us=0	paint_us=5677	present_us=150	total_us=12241	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=150	present_us=150	total_us=536	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_pan	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1010727	present_us=152	total_us=1011316	mem_bytes=77312
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1158115	present_us=153	total_us=1158707	mem_bytes=77312
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_typing	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=30	fills=0	scroll_us=0	paint_us=20753	present_us=1217	total_us=22471	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_mouse_move	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=2438	present_us=709	total_us=3402	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_scroll	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=360	fills=330	scroll_us=176	paint_us=1135942	present_us=2046	total_us=1148498	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_full	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=360	fills=330	scroll_us=0	paint_us=1121544	present_us=1898	total_us=1129882	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_theme	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=38400	runs=360	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=360	fills=330	scroll_us=0	paint_us=1504472	present_us=3244	total_us=1514168	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=cell_idle	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1515	present_us=691	total_us=2460	mem_bytes=3840
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_pan	app=present_bench	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1008365	present_us=28948	total_us=1037745	mem_bytes=77312
PRESENT_METRIC	version=2	mode=legacy	scenario=pixel_scale	app=present_bench	hardware=win98-p4-dd7	presenter=gdi	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1149799	present_us=28872	total_us=1179099	mem_bytes=77312
```

### Shared (`shared`)

```text
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=63	runs=60	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=60	scroll_us=0	paint_us=25072	present_us=86956	total_us=135315	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=63	runs=90	presents=30	skips=0	glyph_blits=93	glyph_hits=0	glyph_misses=36	fills=90	scroll_us=0	paint_us=111143	present_us=153861	total_us=286198	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_mouse_move	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=156	present_us=38806	total_us=59794	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_mouse_move	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=155	present_us=42038	total_us=64187	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_scroll	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=1206	runs=562	presents=22	skips=8	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=44	scroll_us=11604	paint_us=190001	present_us=48358	total_us=279000	mem_bytes=964493
PRESENT_METRIC	version=2	mode=shared	scenario=cell_scroll	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=1206	runs=3180	presents=22	skips=8	glyph_blits=42240	glyph_hits=0	glyph_misses=0	fills=3180	scroll_us=11789	paint_us=152318	present_us=1423031	total_us=1615807	mem_bytes=964493
PRESENT_METRIC	version=2	mode=shared	scenario=cell_theme	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=60000	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=60	scroll_us=0	paint_us=19643	present_us=43725	total_us=84968	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_theme	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=60000	runs=2250	presents=30	skips=0	glyph_blits=60000	glyph_hits=0	glyph_misses=2310	fills=2250	scroll_us=0	paint_us=420216	present_us=2070545	total_us=2510681	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=z9edit	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=150	present_us=40786	total_us=61715	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=z9edit	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=151	present_us=41810	total_us=63008	mem_bytes=947631
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=gfx_demo	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=33	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=30	scroll_us=0	paint_us=9027	present_us=27454	total_us=36874	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=gfx_demo	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=33	runs=30	presents=30	skips=0	glyph_blits=33	glyph_hits=27	glyph_misses=6	fills=30	scroll_us=0	paint_us=9137	present_us=31807	total_us=41346	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=gfx_demo	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=24634	total_us=24831	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=gfx_demo	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=26666	total_us=26866	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_pan	app=z98view	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=628031	present_us=521315	total_us=1149905	mem_bytes=8000000
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z98view	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=629367	present_us=574165	total_us=1204087	mem_bytes=8000000
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=3121305	present_us=1001433	total_us=4185441	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=3116447	present_us=4264876	total_us=7445024	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=3119992	present_us=9461242	total_us=12646920	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=z9gb	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=60	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=3123328	present_us=16766677	total_us=19955854	mem_bytes=0
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=30	scroll_us=0	paint_us=167	present_us=27504	total_us=28135	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_mouse_move	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=150	present_us=27427	total_us=27984	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_scroll	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=5400	runs=180	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=180	scroll_us=22668	paint_us=3620	present_us=34525	total_us=70923	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=1200	scroll_us=0	paint_us=9456	present_us=27279	total_us=43042	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_theme	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=1200	scroll_us=0	paint_us=9033	present_us=27371	total_us=42586	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=24802	total_us=25006	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_pan	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=539624	present_us=208	total_us=540269	mem_bytes=1024
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=present_bench	hardware=win98-p4-dd7	presenter=memory	fallback=0	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=538814	present_us=181	total_us=539444	mem_bytes=1024
PRESENT_METRIC	version=2	mode=shared	scenario=cell_typing	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=30	runs=30	presents=30	skips=0	glyph_blits=30	glyph_hits=0	glyph_misses=30	fills=30	scroll_us=0	paint_us=178	present_us=31999	total_us=32630	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_mouse_move	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=1112	present_us=27176	total_us=28700	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_scroll	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=18000	runs=588	presents=30	skips=0	glyph_blits=18000	glyph_hits=17976	glyph_misses=24	fills=588	scroll_us=270	paint_us=15109	present_us=610525	total_us=636137	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_full	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=38400	glyph_hits=38387	glyph_misses=13	fills=1200	scroll_us=0	paint_us=9388	present_us=1248007	total_us=1263837	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_theme	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=38400	runs=1200	presents=30	skips=0	glyph_blits=38400	glyph_hits=35610	glyph_misses=2790	fills=1200	scroll_us=0	paint_us=401879	present_us=1389847	total_us=1798197	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=cell_idle	app=present_bench	hardware=win98-p4-dd7	presenter=glyph	fallback=0	cells=0	runs=0	presents=0	skips=30	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=0	present_us=27133	total_us=27337	mem_bytes=14080
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_pan	app=present_bench	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=538573	present_us=545932	total_us=1084967	mem_bytes=1024
PRESENT_METRIC	version=2	mode=shared	scenario=pixel_scale	app=present_bench	hardware=win98-p4-dd7	presenter=gdi	fallback=1	cells=0	runs=0	presents=30	skips=0	glyph_blits=0	glyph_hits=0	glyph_misses=0	fills=0	scroll_us=0	paint_us=539481	present_us=600719	total_us=1140682	mem_bytes=1024
```

Missing target/scenario data:
- `undersanded` `cell_typing` and `cell_full` lines are absent from both target runs. Operator ruled **WAIVED** for S2: undersanded ran and displayed the dock/window; repeated `COMMAND.COM`/harness file-creation errors were suspected as batch/redirection harness issue, not an app result. No fabricated replacement values. Undersanded remains residual risk and must be rechecked in D5 or before any shipping claim.

## Visual/golden checks

- z9edit, gfx_demo, z98view, z9gb, present_bench: target runs completed with `DONE` and no reported error lines; z9gb `out_s1..4.fb` byte-identical baseline vs shared.
- Pixel logs: baseline reports `gfxPx: backend=ddraw` / `presenter=gdi fallback=0`; shared reports `CreateSurface(pxRgb32)`, `gfxPx: backend=gdi` / `presenter=gdi fallback=1` on z98view, z9gb and windowed present_bench pixel scenarios. Cell logs: baseline/shared DDraw `presenter=glyph fallback=0` for active cell/windowed paths.
- Undersanded visual: operator confirmed dock window/display worked; schema metrics waived as above.
- Kit 20-app visual/launch checklist: no separate per-app target log was captured in the target artifacts; no visual mismatch was reported. Accepted as residual visual-check risk under the operator `PROCEED` ruling; D5 mandatory hardware validation still applies.

## Memory

| App | arena+GPA `mem_bytes` (baseline→shared) | BSS baseline→shared (PE, bytes) | RSS | glyph cache notes |
|---|---:|---:|---|---|
| z9edit | 787,327→947,631; scroll 804,189→964,493 | 13,085,376→12,880,576 (exe); 25,668,320→25,488,800 (harness) | target RSS not captured | lazy 4 MiB 32bpp BGRX cache; windowed typing 93 blits/0 hits/36 misses |
| gfx_demo | 0→0 | 502,560→458,272 | target RSS not captured | windowed full 33 blits/27 hits/6 misses |
| z98view | 8,000,000→8,000,000 | 1,124,224→511,584 | target RSS not captured | pixel path; no glyph cache |
| z9gb | 0→0 | 9,944,544→10,351,424 | target RSS not captured | pixel path; no glyph cache |
| present_bench | headless cell 3,840→14,080; pixel workspace 77,312→1,024 | 1,119,360→506,752 | target RSS not captured | windowed scroll 18,000 blits/17,976 hits/24 misses; theme 38,400/35,610/2,790 |
| undersanded | waived (not captured) | 10,862,176→10,409,952 | target RSS not captured | waived |
| z98print (kit) | n/a | 34,350,624→34,146,240 | n/a | BSS <= `PRE_BSS=35431968` |

Memory notes: schema `mem_bytes` is harness-local arena/GPA workspace and excludes static BSS and the lazy 4 MiB cell glyph cache; BSS values are PE image sizes from the frozen package docs; target RSS was not captured in target artifacts. No new hidden memory ceiling was introduced; operator accepted these gaps under the `PROCEED` ruling.

## Worth / decision

Operator judgment: shared CPU cell substrate wins large glyph redraws (z9edit typing 3.7x, scroll 1.7x, gfx_demo full 22.8x) and some headless pixel work, but regresses small/idle/theme cell updates and pixel scaling because shared target pixel paths use RGB32/GDI fallback (`fallback=1`) while baseline legacy uses DDraw `px565` (`fallback=0`). z9gb scale 4 is 6.02x slower (`3.32s→19.96s`), matching the observed z9gb slowdown. The operator ruling is to **PROCEED** to conditional D3D7 work with strict targets that must recover/beat baseline pixel scaling and avoid cell regressions; partial migration is not authorized by this ruling.

Decision: **PROCEED**

If STOP: plan ends after S (no Phase D, no v185).

If PROCEED:
- Approved D3D7 performance/memory targets:
  - Availability: target D3D7 runs must report `presenter=d3d7`, `fallback=0`; fallback only in forced/absent-device tests; unexpected target fallback fails D5 validation.
  - z9gb `pixel_scale` windowed `total_us` at scales 1/2/3/4 must be <= baseline legacy values `3,175,866 / 3,257,114 / 3,278,025 / 3,315,534 µs` respectively, with `presenter=d3d7 fallback=0`.
  - z98view `pixel_pan` / `pixel_scale` windowed `total_us` must be <= baseline `877,245 / 877,692 µs`, with `presenter=d3d7 fallback=0`.
  - D3D7 cell windowed scenarios must have `total_us` <= baseline legacy `total_us` and <= current shared CPU `total_us` where shared is lower (`min(baseline, shared)`); no idle/mouse/theme regression.
  - Memory: D3D7 atlas <= 128 KiB CPU (A8R8G8B8 preferred 128 KiB; verified A4R4G4B4/A1R5G5B5 64 KiB fallbacks; CPU mask 4 KiB; total allocation bounded); D3D7 allocations bounded, restored and freed on close; target process RSS must not exceed baseline legacy by more than 1 MiB for z9gb/z98view; report target RSS/BSS/`mem_bytes` at D5. Exceeding target requires STOP review.
  - All target timing/memory criteria use the same `hardware=win98-p4-dd7`, same package/harness conditions and `--verify` passes.
- Approved pixel scaling filter (nearest/bilinear) and correctness criteria:
  - **Nearest-neighbor** (`filter=0`) is the approved D3D7 scaling filter for scales 1..4; bilinear is not approved.
  - Unscaled and nearest-scaled output must match CPU/GDI nearest output pixel-exactly; z9gb framebuffer/readback and z98view/undersanded goldens/BMP geometry/esc behavior remain unchanged; cell D3D7 output must be pixel-exact to CPU on target.
  - D3 target-format clarification (operator ruling 2026-12-22, Option A; amended 2026-12-23): D3D7 cell/RGB565 keeps the 16bpp 565 offscreen target; RGB32 pixel presentation keeps a 32bpp BGRX source texture and uses a primary-matched render target in the same static D3D7 state (16bpp 565 when the primary is 565; 32bpp BGRX when the primary is 32bpp), presented by direct same-format Blt with no system-memory staging or VRAM readback. RGB32 exactness tests must use non-565-representable values on an unpresented 32bpp BGRX offscreen target; the presented 32bpp-texture->565-target/primary path is verified separately.
- Required alignment/hardware validation acceptance (operator ruling 2026-12-22, Option B — single final D5 hardware round):
  - D3D7 operator hardware validation is deferred to D5; D1-D4 proceed on host/headless/forced-fallback checks and commit per task.
  - D5 final operator Win98/Pentium 4/DirectDraw7 validation must include single-glyph alignment (`--d3d7-align`), batched cell pixel-exactness (`--d3d7-cell-check`), pixel scaling/filter exactness, fallback/restore/scroll, and performance/memory vs STOP targets, recorded in `docs/development/ddraw-d3d7-validation.md`; missing/failing D5 evidence = STOP-present.
- Fallback/lost-device requirements: chain `D3D7 -> glyph/CPU -> GDI -> memory`; transparent fallback on open/device/surface/texture/present failure/loss; full repaint on restore; existing CPU/GDI/memory paths preserved.
- Operator hardware validation requirement for D5: **mandatory**; missing/failing target evidence = STOP-present; seed v185 only after D5 validation passes.

Operator acceptance gaps recorded: undersanded schema metrics waived; 20-app kit visual checklist and target RSS not separately captured; operator ruled PROCEED with these residual risks.

Sign-off: operator ruling `PROCEED` recorded 2026-12-22 (session).
Amendment: operator ruling 2026-12-22 (Option B) moved the D2 single-glyph hardware checkpoint into the single mandatory final D5 hardware validation matrix; all other approved targets/fallback/filter requirements remain unchanged.
Amendment: operator ruling 2026-12-22 (Option A, D3; presented-target rule amended 2026-12-23): originally kept 16bpp 565 for cell/RGB565 and used a format-matched 32bpp BGRX offscreen target for RGB32 pixel presentation; the 2026-12-23 amendment below changes the presented RGB32 target to primary-matched format with direct same-format Blt.
Amendment: operator ruling 2026-12-22 (D5 final package/kit) authorizes mode `final`/seed v185 STOP-package tooling updates and minimal handoff contents: benchmark runtime exes/ini/config/data/fixtures/assets + manifest/README/COMMAND.COM-safe validation script under ignored `lin_bin/ddraw_stop/final_v185/`; slim kit generator with prebuilt apps + ini/config + CRLF README + OWC/MSVC/MinGW compilation source/wrappers + per-app README (no tests/fixtures/cookbook/unused duplicates).
Amendment: operator ruling 2026-12-22 (Task D6 compatibility; target-gate wording amended 2026-12-23): adopt capability-based DirectDraw7 acquisition (DirectDrawCreateEx preferred + legacy fallback, no OS/DX/GPU checks), runtime HAL/primary-matched-render-target/32bpp-offscreen-exactness/texture-POT capability gates with transparent fallback, and metric-driven D3D7 cell geometry from actual GDI cw/ch within the 8x16 atlas-slot range; D6 folds stdlib changes into uncommitted v185 rotation in place (no v186) and runs focused verification only; seed v185 commit remains gated on D5 target PASS.
Amendment: operator ruling 2026-12-23 (D6R13 atlas formats): adopt runtime-selected D3D7 atlas formats with A8R8G8B8 preferred/default (128 KiB), verified A4R4G4B4 and A1R5G5B5 fallbacks (64 KiB each), per-open CreateSurface + returned-desc validation + actual alpha-render self-test, one selected format per open, re-probe on restore/loss, no color-key, and 4 KiB CPU mask; if all candidates fail use the existing glyph/CPU -> GDI -> memory presenter fallback with honest fallback reporting. D5 target validation remains mandatory (missing/failing evidence = STOP-present) and seed v185 commit remains gated on D5 target PASS.
Amendment: operator ruling 2026-12-23 (Option A amendment, D3): keep the 32bpp BGRX RGB32 source texture, but match the presented D3D7 render target to the primary format (16bpp 565 when the primary is 565; 32bpp BGRX when the primary is 32bpp) and present by direct same-format Blt with no system-memory staging or VRAM readback; cell/RGB565 keep the 16bpp 565 target. Verify non-565-representable RGB32 exactness on an unpresented 32bpp BGRX offscreen target and separately verify the presented 32bpp-texture->565-target/primary path; all other targets remain unchanged.
