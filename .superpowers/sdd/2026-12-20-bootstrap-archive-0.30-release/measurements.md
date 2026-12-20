# Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" — Task 10 Fresh v183 Measurements

**Label: seed v183 / Z98 0.30.0 — COMPLETED.** Every required row passed
(rc=0, no `error[`, canonical 48 `.c` + 49 `.h`, two-hop closure at the
required md5). The optional deep-input evidence was completed and PII/PIII
estimates are included below. The Task 10 Step 3 release verification gates
PASS. No STOP condition remains.

**Spill-ladder `-s6` ruling history:** the first `-s6 -mm128` attempt hit
`memory limit exceeded: pool limit=131072K pool=131156K` /
`ICE: out of memory at allocator.zig:28` (rc=3, 0 C/H emitted) and Task 10 was
hard-stopped. Its raw logs are preserved under
`measurements/ladder6/mm128_oom/`. The operator ruled on 2026-12-20 to use
`-mm160` for `-s6` only (consistent with the `-s6` pool note in the 0.21.2
`CHANGELOG.md`), keeping `-s2`..`-s5` at `-mm128`; the completed `-s6` rows
below use `-mm160`.

## 1. Reference compiler and closure

Exact build command (repo root, committed seed v183 archive):

```sh
FIXED_POINT_MD5=f6f7fc8adecc6c38802e2acfa04000aa \
  bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/rel030_build
```

Build log: `measurements/build_from_seed.log` (full stdout+stderr). Closure lines:

```text
[seed] hop1 binary md5: f6f7fc8adecc6c38802e2acfa04000aa
[seed] hop2 binary md5: f6f7fc8adecc6c38802e2acfa04000aa
[seed] two-hop closure OK: hop1 == hop2 == f6f7fc8adecc6c38802e2acfa04000aa
[seed] recorded fixed point OK: f6f7fc8adecc6c38802e2acfa04000aa
```

- **Binary used for every measurement:** `/tmp/rel030_build/zig1_5_clean`
- **Binary md5 / fixed point:** `f6f7fc8adecc6c38802e2acfa04000aa`
- hop1 == hop2; `/tmp/rel030_build/hop2/zig1_hop2` has the same md5.
- File type: ELF 32-bit LSB pie executable, Intel 80386.
- Generator output: `/tmp/rel030_build/gen` has 52 `.c` + 51 `.h` raw
  (48 canonical module `.c` + 49 canonical `.h`; the 4 extra `.c` are
  `zig_runtime.c`, `zig_pal.c`, `zig_nocrt.c`, `c_exit.c`; the 2 extra `.h`
  are `zig_compat.h`, `zig_runtime.h`). `/tmp/rel030_build/lib` has 130 files.
- Committed seed v183 archive md5: `87cc316158d6f5c59240387a04c43cda`.
- Environment: `measurements/environment.txt` (AMD Ryzen 7 7700X, 16 logical
  CPUs, Debian, gcc 12.2.0, GNU time; execution date 2026-12-20 UTC).
- Baseline HEAD before Task 10: `a104d896a8dba5088a3c96865c7cf1416cdfec06`.

## 2. Method and count convention

- Wall = `Elapsed (wall clock) time`; RSS = `Maximum resident set size (kbytes)`.
- Every row was run **3 times**; reported values are median of 3. Raw per-run
  values are listed below and in `measurements/summary.tsv`.
- Completed rows: `rc=0`, zero `error[` lines, canonical 48 `.c` + 49 `.h`
  (raw 52 `.c` + 51 `.h`).
- Raw per-run logs are stored under `measurements/<row>/run<run>/` with
  `command.txt`, `stdout.txt`, `stderr.txt`, `time.txt`, and `result.txt`
  (E runs also keep `dump_command.txt`, `dump_stdout.txt`, `dump_stderr.txt`).
- Large `/tmp` emitted-C directories remain in `/tmp/rel030_measure/` and were
  not copied into the repository.

Exact command templates (per-run exact commands in each `command.txt`):

```sh
# D-safe
/usr/bin/time -v -o <D>/time.txt \
  /tmp/rel030_build/zig1_5_clean -s0 \
  --dump-c89 --output-dir <D>/out sf/src/main.zig

# D-fast
/usr/bin/time -v -o <D>/time.txt \
  /tmp/rel030_build/zig1_5_clean -s0 -ffast \
  --dump-c89 --output-dir <D>/out sf/src/main.zig

# Row E: fresh dump into <D>/out, then emitted build script in that dir
( cd <D>/out && /usr/bin/time -v -o <D>/time.txt \
  sh build_target.sh linux zig1_next )

# Spill ladder n=0..6 (-mm128 for n=2..5; -mm160 for n=6 per operator ruling)
/usr/bin/time -v -o <D>/time.txt \
  /tmp/rel030_build/zig1_5_clean -s$n [-mm128|-mm160] \
  -ffast --markers --track-memory --dump-c89 \
  --output-dir <D>/out sf/src/main.zig
```

Each run used a fresh `D=/tmp/rel030_measure_<case>_<n>` directory.

## 3. D-safe (`-s0`, default `-fsafe`)

| Run | Wall (s) | Max RSS (kB) | rc | canonical `.c`/`.h` | `error[` | Log dir |
|---|---:|---:|---:|---:|---:|---|
| 1 | 11.50 | 22056 | 0 | 48 / 49 | 0 | `measurements/dsafe/run1/` |
| 2 | 11.43 | 22188 | 0 | 48 / 49 | 0 | `measurements/dsafe/run2/` |
| 3 | 11.40 | 22468 | 0 | 48 / 49 | 0 | `measurements/dsafe/run3/` |
| **Median** | **11.43** | **22188** | **0** | **48 / 49** | **0** | — |

Emission-set md5 (sorted `.c`/`.h` names+contents; all 3 identical):
`1d2d244b366b0d1b78bba624dd0b6acb`.

## 4. D-fast (`-s0 -ffast`, self-build mode)

| Run | Wall (s) | Max RSS (kB) | rc | canonical `.c`/`.h` | `error[` | Log dir |
|---|---:|---:|---:|---:|---:|---|
| 1 | 11.16 | 21360 | 0 | 48 / 49 | 0 | `measurements/dfast/run1/` |
| 2 | 11.15 | 21584 | 0 | 48 / 49 | 0 | `measurements/dfast/run2/` |
| 3 | 11.17 | 21612 | 0 | 48 / 49 | 0 | `measurements/dfast/run3/` |
| **Median** | **11.16** | **21584** | **0** | **48 / 49** | **0** | — |

Emission-set md5 (all 3 identical):
`94cce78edc2e83cee16aab1431e41424`.

## 5. Row E (gcc `-m32` compile+link of the emitted D-fast C)

Each run used a fresh `D=/tmp/rel030_measure_e_<n>`, emitted fresh C/H into
`D/out` (dump rc=0, 0 `error[`, 48 `.c` + 49 `.h`, emission md5 identical to
D-fast), then ran the emitted `D/out/build_target.sh linux zig1_next` under
`/usr/bin/time -v`.

| Run | Wall (s) | Max RSS (kB) | rc | `error` lines | `zig1_next` md5 | Log dir |
|---|---:|---:|---:|---:|---|---|
| 1 | 10.74 | 187172 | 0 | 0 | `148fd66e61072cf7607f37f33bac09c2` | `measurements/e/run1/` |
| 2 | 10.81 | 187472 | 0 | 0 | `148fd66e61072cf7607f37f33bac09c2` | `measurements/e/run2/` |
| 3 | 10.54 | 187160 | 0 | 0 | `148fd66e61072cf7607f37f33bac09c2` | `measurements/e/run3/` |
| **Median** | **10.74** | **187172** | **0** | **0** | **identical 3/3** | — |

Peak RSS ≈ 183.0 MiB. The E binary was byte-identical across all 3 runs.

## 6. Spill ladder (`-s0`..`-s6`, `-ffast --markers --track-memory`)

`pool` / `total` are copied verbatim from the `track-memory:` line in each run's
stderr; the same line appeared in all 3 runs of every level.

| Level | Wall 1/2/3 (s) | Median wall (s) | RSS 1/2/3 (kB) | Median RSS (kB) | `pool` (K) | `total` (K) | canonical `.c`/`.h` | rc / `error[` | Log dir |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `-s0` | 12.13 / 12.13 / 12.13 | **12.13** | 21684 / 21472 / 21804 | **21684** | 19519 | 2898 | 48 / 49 | 0 / 0 | `measurements/ladder0/` |
| `-s1` | 13.28 / 13.29 / 13.30 | **13.29** | 48952 / 48760 / 48760 | **48760** | 52340 | 18269 | 48 / 49 | 0 / 0 | `measurements/ladder1/` |
| `-s2` (`-mm128`) | 13.71 / 13.71 / 13.72 | **13.71** | 100456 / 100696 / 100660 | **100660** | 120916 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder2/` |
| `-s3` (`-mm128`) | 13.71 / 13.72 / 13.67 | **13.71** | 100460 / 100416 / 100456 | **100456** | 120916 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder3/` |
| `-s4` (`-mm128`) | 13.74 / 13.74 / 13.74 | **13.74** | 103288 / 103420 / 103308 | **103308** | 123988 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder4/` |
| `-s5` (`-mm128`) | 13.76 / 13.79 / 13.75 | **13.76** | 105692 / 105744 / 105896 | **105744** | 127060 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder5/` |
| `-s6` (`-mm160`) | 13.81 / 13.73 / 13.82 | **13.81** | 108252 / 108076 / 108352 | **108252** | 131156 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder6/` |

All 21 completed ladder emissions (`-s0`..`-s6`, 3 runs each) were
byte-identical (emission-set md5 `5dcdd48e83f5e659dafbdf6319917638`). RSS rises
with spill level (`-s0` ~21.7 MB -> `-s6` ~108.3 MB peak); `pool` likewise
rises 19519K -> 131156K.

### Original `-s6 -mm128` OOM (preserved for provenance)

Before the operator ruling, the first `-s6 -mm128` run used:

```sh
/usr/bin/time -v -o /tmp/rel030_measure/ladder6_1/time.txt \
  /tmp/rel030_build/zig1_5_clean -s6 -mm128 \
  -ffast --markers --track-memory --dump-c89 \
  --output-dir /tmp/rel030_measure_ladder6_1/out sf/src/main.zig
```

It exited rc=3 with 0 `.c`, 0 `.h`, wall `0:06.69`, RSS `102424` kB. Exact final
stderr:

```text
MT
MT
MT
memory limit exceeded: pool limit=131072K pool=131156K
ICE: out of memory at allocator.zig:28
```

Raw failed logs: `measurements/ladder6/mm128_oom/` (including `STOP.txt`). Per
the operator ruling, only `-s6` moved to `-mm160` (per the 0.21.2 `CHANGELOG.md`
`-s6` `-mm160` note); `-s0`..`-s5` remain as measured above.

## 7. Optional deep-input evidence (completed)

Fixtures were generated exactly as `scripts/compiler/gate_lower_depth.sh` cases 6
and 10 (120-term runtime-valued `+` chain; 300-deep nested blocks) and run at
`ulimit -s 1024`. `-o` is the compiler's output directory. Sources are preserved
in `measurements/deep/fixtures/`.

```sh
( ulimit -s 1024 && /usr/bin/time -v -o <run>/time.txt \
    /tmp/rel030_build/zig1_5_clean -ffast \
    -o <run>/out <fixture>.zig )
```

| Fixture | Run | Wall (s) | Max RSS (kB) | rc | `error[` | Module `.c` md5 | Log dir |
|---|---|---|---:|---:|---:|---|---|
| 120-term `+` chain | 1 | 0.13 | 10368 | 0 | 0 | `3c54d399e82a599dfd463fb61c3914e2` | `measurements/deep/chain120/run1/` |
| 120-term `+` chain | 2 | 0.13 | 10376 | 0 | 0 | `3c54d399e82a599dfd463fb61c3914e2` | `measurements/deep/chain120/run2/` |
| 120-term `+` chain | 3 | 0.13 | 10424 | 0 | 0 | `3c54d399e82a599dfd463fb61c3914e2` | `measurements/deep/chain120/run3/` |
| 300-deep blocks | 1 | 0.00 | 4800 | 0 | 0 | `33fbc305af00aade1cfd4696e5f9722f` | `measurements/deep/block300/run1/` |
| 300-deep blocks | 2 | 0.00 | 4652 | 0 | 0 | `33fbc305af00aade1cfd4696e5f9722f` | `measurements/deep/block300/run2/` |
| 300-deep blocks | 3 | 0.00 | 4792 | 0 | 0 | `33fbc305af00aade1cfd4696e5f9722f` | `measurements/deep/block300/run3/` |

Both fixtures compiled cleanly at the 1 MB stack limit in all 3 repetitions.
Wall times are at the 0.01 s resolution of `/usr/bin/time` (`block300` rounds to
0.00 s); RSS is the load-bearing figure. Module `.c` is byte-identical across
runs. The raw `result.txt` aggregate `bin_md5` includes run-specific absolute
paths and is not used as the emission pin.

## 8. PII / PIII clock-scaled estimates

These are **engineering estimates**, not measurements. Method is the 0.20.0
clock-scaling method:

`T_p = T_m × f_m / f_p × k`

where `T_m` is the measured median wall time, `f_m = 4.0 GHz` (conservative
single-core figure for the reference AMD Ryzen 7 7700X), `f_p` is the target-era
representative clock (PII 300–450 MHz; PIII 700–1000 MHz), and `k = 1.0` is the
default uncertainty multiplier (clock-only lower bound). Range endpoints are the
fastest and slowest clock in each band.

| Row | Median `T_m` (s) | PII 300–450 MHz (s) | PIII 700–1000 MHz (s) |
|---|---:|---:|---:|
| D-safe | 11.43 | 101.6 – 152.4 | 45.7 – 65.3 |
| D-fast | 11.16 | 99.2 – 148.8 | 44.6 – 63.8 |
| E (gcc compile+link) | 10.74 | 95.5 – 143.2 | 43.0 – 61.4 |

**Memory-bound band:** E is the memory-bound row (~183 MB peak RSS) and will not
fit comfortably in period RAM, so paging/swap can make it scale worse than the
clock ratio. Apply the stated **1.5–3×** upper rationale to E: roughly up to
~430 s on PII and ~184 s on PIII at the worst end. D-safe/D-fast peak at only
~22 MB, so they track the clock ratio more closely and need no large
memory-bound multiplier. Verify on the operator's real VM; do not present these
as measured hardware timings.

## 9. Task 10 Step 3 — release verification gates

All commands run sequentially with `Z=/tmp/rel030_build/zig1_5_clean`; raw
transcripts under `measurements/gates/`.

| Gate | Exact command | Result | Log |
|---|---|---|---|
| stdlib gate | `bash scripts/stdlib/verify_stdlib.sh "$Z"` | **PASS**, rc=0: `run_fixtures: 532 PASS / 0 FAIL over 532 dirs`; `run_crosscheck: 10 PASS / 0 FAIL over 10 modules`; `BINDING GATE OK (130 std files; 112 by-path = 94 public/core + 17 PAL + 1 data)`; `STDLIB GATE OK` | `measurements/gates/verify_stdlib.log` |
| emit support | `bash scripts/check_emit_support.sh "$Z"` | **PASS**, rc=0: `[check] OK: 9/9 support files byte-identical to canonical (6 core + 3 conditional preludes)` | `measurements/gates/check_emit_support.log` |
| repo hygiene | `bash scripts/release/check_repo_hygiene.sh` | **PASS**, rc=0: `DISCLAIMER CHECK OK: 685 active doc(s) contain canonical sentence`; `BOOTSTRAP REF CHECK OK: 0 violations across 6676 active file(s)` | `measurements/gates/check_repo_hygiene.log` |
| app kit smoke | `ZIG="$Z" KIT=/tmp/rel030_kit bash scripts/win32_cross/prepare_p5_all_kit.sh` | **PASS**, rc=0: `P5_ALL_KIT OK: 20 apps, 20 prebuilt EXEs, two trees (120 wrappers, 2238 generated C/H)` | `measurements/gates/prepare_p5_all_kit.log` |
| app-kit import gate | `bash scripts/win32_cross/check_win9x_imports.sh <prebuilt exe> 9x` for all 20 prebuilt EXEs | **PASS**, `IMPORT GATE SUMMARY: 20/20 PASS, 0 FAIL` | `measurements/gates/app_kit_import_gate.log` |

Exact-command sidecar files:
`measurements/gates/verify_stdlib.command.txt`,
`check_emit_support.command.txt`, `check_repo_hygiene.command.txt`,
`prepare_p5_all_kit.command.txt`, `app_kit_import_gate.log`.

No source, stdlib, seed, or script edits were made. No staging artifacts were
created; `/tmp/rel030_kit` is temporary and was not copied/staged/committed. No
release docs were edited.

## 10. Raw log paths

| Item | Raw log paths |
|---|---|
| Reference build | `measurements/build_from_seed.log` |
| Environment + HEAD | `measurements/environment.txt` |
| D-safe | `measurements/dsafe/run1/`, `run2/`, `run3/` |
| D-fast | `measurements/dfast/run1/`, `run2/`, `run3/` |
| Row E | `measurements/e/run1/`, `run2/`, `run3/` |
| Ladder `-s0`..`-s6` | `measurements/ladder0/run{1,2,3}/` .. `measurements/ladder6/run{1,2,3}/` |
| Ladder `-s6 -mm128` OOM provenance | `measurements/ladder6/mm128_oom/` |
| Deep fixtures/results | `measurements/deep/fixtures/`, `measurements/deep/chain120/run{1,2,3}/`, `measurements/deep/block300/run{1,2,3}/` |
| Console transcript | `measurements/battery_console.log`, `measurements/deep_console.log` |
| Release gates | `measurements/gates/` |
| Derived summary | `measurements/summary.tsv`, `measurements/emission_md5.log` |
| Runner scripts | `measurements/run_battery.sh`, `measurements/deep_battery.sh` |
