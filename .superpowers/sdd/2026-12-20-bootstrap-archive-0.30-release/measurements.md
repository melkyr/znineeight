# Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" — Task 10 Fresh v183 Measurements

**Label: seed v183 / Z98 0.30.0 — BLOCKED / HARD STOP.**
Task 10 was halted during the required spill ladder at `-s6 -mm128`: the
compiler exceeded its 128 MiB memory pool limit and exited rc=3
(`memory limit exceeded: pool limit=131072K pool=131156K`,
`ICE: out of memory at allocator.zig:28`) with 0 emitted C/H files.
Per the Task 10 / 0.21.0 Task 2 STOP rule and the operator hard-stop
constraint, no flag, script, source, stdlib, or seed change was made and no
measurement was substituted or skipped. The remaining required/optional
measurements and Step 3 release verification were **not run** after the STOP.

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
- Every required row was to run 3 times; medians below are median of 3 for
  completed rows only.
- Completed dump runs: `rc=0`, zero `error[` lines, canonical 48 `.c` + 49 `.h`
  (raw 52 `.c` + 51 `.h`).
- Raw per-run logs are stored under `measurements/<row>/run<run>/` with
  `command.txt`, `stdout.txt`, `stderr.txt`, `time.txt`, and `result.txt`
  (E runs also keep `dump_command.txt`, `dump_stdout.txt`, `dump_stderr.txt`).
  Large `/tmp` emitted-C directories remain in `/tmp/rel030_measure/` and were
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

# Spill ladder n=0..6 (-mm128 for n>=2)
/usr/bin/time -v -o <D>/time.txt \
  /tmp/rel030_build/zig1_5_clean -s$n [-mm128] \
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
stderr; the same line appeared in all 3 runs of every completed level.

| Level | Wall 1/2/3 (s) | Median wall (s) | RSS 1/2/3 (kB) | Median RSS (kB) | `pool` (K) | `total` (K) | canonical `.c`/`.h` | rc / `error[` | Log dir |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `-s0` | 12.13 / 12.13 / 12.13 | **12.13** | 21684 / 21472 / 21804 | **21684** | 19519 | 2898 | 48 / 49 | 0 / 0 | `measurements/ladder0/` |
| `-s1` | 13.28 / 13.29 / 13.30 | **13.29** | 48952 / 48760 / 48760 | **48760** | 52340 | 18269 | 48 / 49 | 0 / 0 | `measurements/ladder1/` |
| `-s2` (`-mm128`) | 13.71 / 13.71 / 13.72 | **13.71** | 100456 / 100696 / 100660 | **100660** | 120916 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder2/` |
| `-s3` (`-mm128`) | 13.71 / 13.72 / 13.67 | **13.71** | 100460 / 100416 / 100456 | **100456** | 120916 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder3/` |
| `-s4` (`-mm128`) | 13.74 / 13.74 / 13.74 | **13.74** | 103288 / 103420 / 103308 | **103308** | 123988 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder4/` |
| `-s5` (`-mm128`) | 13.76 / 13.79 / 13.75 | **13.76** | 105692 / 105744 / 105896 | **105744** | 127060 | 18272 | 48 / 49 | 0 / 0 | `measurements/ladder5/` |
| `-s6` (`-mm128`) | 6.69 (run1; STOP) | **n/a** | 102424 (run1) | **n/a** | **131156** (limit 131072) | n/a | **0 / 0** | **3** / 0 | `measurements/ladder6/run1/` |

All 18 completed ladder emissions (`-s0`..`-s5`, 3 runs each) were
byte-identical (emission-set md5 `5dcdd48e83f5e659dafbdf6319917638`).

### HARD STOP: `-s6 -mm128` failure (exact output)

Command (`measurements/ladder6/run1/command.txt`):

```sh
/usr/bin/time -v -o /tmp/rel030_measure/ladder6_1/time.txt \
  /tmp/rel030_build/zig1_5_clean -s6 -mm128 \
  -ffast --markers --track-memory --dump-c89 \
  --output-dir /tmp/rel030_measure/ladder6_1/out sf/src/main.zig
```

Result (`measurements/ladder6/run1/result.txt`): `rc=3`, 0 `.c`, 0 `.h`, 0
`error[` lines. `/usr/bin/time -v`: wall `0:06.69`, RSS `102424` kB, exit
status 3. Final stderr lines:

```text
MT
MT
MT
memory limit exceeded: pool limit=131072K pool=131156K
ICE: out of memory at allocator.zig:28
```

The required `-mm128` pool cap (131072K) was exceeded by 84K at `-s6` on
current v183 `sf/src/main.zig` (the prior v129/v132 ladder `-s6` recorded
130646K/130658K under the same cap). `run_battery.sh` stopped immediately
after `ladder6_1` (`STOP: /tmp/rel030_measure/ladder6_1 rc=3`,
`measurements/STOP.txt`); `ladder6_2` and `ladder6_3` did not run.

## 7. Optional deep-input evidence and PII/PIII estimates — NOT RUN

- **Deep-input evidence (0.21.0 Task 2 Step 5):** NOT RUN. `deep_battery.sh`
  was prepared but not executed because the required spill ladder hit the hard
  STOP above. No deep-input result is claimed.
- **PII/PIII estimates (0.21.0 Task 2 Step 6):** NOT RUN/computed because the
  required measurement set did not complete and the task is stopped. No
  clock-scaled estimates are claimed.

## 8. Release verification gates (Task 10 Step 3) — NOT RUN

NOT RUN due to the Step 2 hard STOP; no gate status is claimed:

- `bash scripts/stdlib/verify_stdlib.sh "$Z"` — NOT RUN
- `bash scripts/check_emit_support.sh "$Z"` — NOT RUN
- `bash scripts/release/check_repo_hygiene.sh` — NOT RUN
- app-kit import gate / `prepare_p5_all_kit.sh` smoke with `ZIG="$Z"` — NOT RUN

No source, stdlib, seed, or script edits were made. No staging artifacts were
created. No release docs were edited.

## 9. Raw log paths

| Item | Raw log paths |
|---|---|
| Reference build | `measurements/build_from_seed.log` |
| Environment + HEAD | `measurements/environment.txt` |
| D-safe | `measurements/dsafe/run1/`, `run2/`, `run3/` |
| D-fast | `measurements/dfast/run1/`, `run2/`, `run3/` |
| Row E | `measurements/e/run1/`, `run2/`, `run3/` |
| Ladder `-s0`..`-s5` | `measurements/ladder0/run{1,2,3}/` .. `measurements/ladder5/run{1,2,3}/` |
| Ladder `-s6` STOP | `measurements/ladder6/run1/` |
| Console transcript | `measurements/battery_console.log` |
| STOP marker | `measurements/STOP.txt` |
| Derived summary | `measurements/summary.tsv`, `measurements/emission_md5.log` |
| Runner scripts | `measurements/run_battery.sh`, `measurements/deep_battery.sh` (deep not run) |
