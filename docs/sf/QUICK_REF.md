> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 Compiler Quick Reference

## Current release / archive status

**Current release:** Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"
(2026-12-20 UTC, seed v183). See [RELEASENOTES.md](../../RELEASENOTES.md),
[CHANGELOG.md](../../CHANGELOG.md), and [release/seed/CHANGELOG.md](../../release/seed/CHANGELOG.md).
0.30.0 ships Linux/C/source/seed/kit artifacts only; Windows/Win9x compiler
binaries are waived/excluded (`W32_WAIVER.md`, no Win9x binary claim).
Retired `zig0` material lives in [archive/zig0/README.md](../../archive/zig0/README.md);
it is not an active build/test input.

## Runtime & safety essentials

- **`-fsafe` is default** (cast/div-mod/shift/null-unwrap/index-OOB/overflow
  checks plus `undefined` poison); `-ffast` disables checks. `@panic`/`unreachable`
  trap in both modes (`@panic` prints `panic: <msg>` to stderr).
- **Mutable `for` capture:** `for (xs) |*item|` binds a pointer into iterable
  storage; `item.*`/`item.field` write through it. Range iterables, copied array
  values, and unresolvable element types reject with `error[3078]`.
- **CWD spill collision:** `zig1` writes `.zig1_*.tmp` files in CWD. Run compiler
  invocations sequentially or in separate CWDs; parallel runs can corrupt dumps
  and hashes.
- `std.arena.alloc` returns `ArenaError![*]u8`; use `try`/`catch`, not `orelse`
  (`error[3016]`).

## Seed build

Current seed: **v185** (rotated D3D7 presentation stdlib + D6 compatibility, 2026-12-23). Full seed
facts and rotation recipes are in `release/seed/CHANGELOG.md` and the archive's
`zig1-seed/SEED_README.txt`.

- fixed point: `f6f7fc8adecc6c38802e2acfa04000aa`
- archive md5: `f01e27206e5f9a653d29d15bd545b48a`
- Win9x zip md5: `a3c3d8ef40a8c82332f2ffb79c37556d`
- `lib/`: 133 std `.zig` (manifest md5 `ff7e182af594ea94b1f6223a56ea0f97`)
- fixture pin: 539 dirs (`scripts/stdlib/expected_dirs.txt`)

```bash
# Build compiler under test into a fresh directory
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out_dir>
# -> <out_dir>/zig1_5_clean + <out_dir>/lib/
```

Gate on the printed closure line; seed build creates a fresh `<out_dir>`.
Self-emission must run from the repo root with relative `sf/src/main.zig`.

The Win9x companion zip unpacks to `zig1-seed-w9/{README.txt,lib/,win/}`. Run
`build_owc_crt.bat` (OpenWatcom static CLIB canonical), `build_target_crt.bat`
(MSVC 6), or `build_mingw_crt.bat`/`build_mingw_nocrt.bat` in `win/`; copy
`prog.exe` to `..\zig1.exe`. See the seed README for full details.

## Compile, emit, and run

Use a fresh output directory per compiler state. The current recipe is:

```bash
ZIG=<out_dir>/zig1_5_clean
mkdir -p /tmp/emit
"$ZIG" -fsafe -o /tmp/emit <entry.zig>   # self-contained C89 tree + build_target.sh
( cd /tmp/emit && sh build_target.sh linux prog )
/tmp/emit/prog
```

- `-o DIR` emits all needed module `.c`/`.h`, runtime support, and
  `build_target.sh`; `build_target.sh` is the normal build path.
- Direct `--dump-c89` single-file debugging still needs repo support:
  ```bash
  "$ZIG" --dump-c89 <entry.zig> > /tmp/x.c
  gcc -m32 -std=c89 -Wno-long-long -Wno-pointer-sign -I sf/src/include \
    /tmp/x.c sf/src/include/zig_runtime.c sf/src/include/zig_pal.c -o /tmp/x
  ```
- `--check <entry.zig>` runs import resolution + semantic analysis + analyzers
  (no emission; exits 0 clean / 2 errors). It ignores `-o`/`--output-dir`/`-d`
  and leaves existing `.zig1_*.tmp` scratch files in CWD.
- Examples import `std` via `<exe_dir>/lib/`; use a compiler built by
  `build_from_seed.sh` (it installs `lib/`), or pass `--lib-dir`.

### Windows (`-osw`) build

Target is Win9x/NT 32-bit. `@import("std")` pulls `std_net`, so MinGW links need
`-lwsock32`; emitted `build_target.sh mingw` includes it. For no-CRT console or
GUI apps, use the cross harness with explicit target/libs:

```bash
DUMP_TARGET="-osw" EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh "$ZIG" <entry.zig> <workdir> <out.exe>
bash scripts/win32_cross/check_win9x_imports.sh <out.exe> 9x
```

For GUI Wine/Xvfb evidence use `examples/z98/z9edit/tests/tier_edit_gui.sh` or
`examples/z98/gfx_demo/tests/tier_gfx.sh`; GUI only works with CRT MSVC/OWC or
MinGW CRT scripts, not OWC no-CRT. Pixel output is Wine/font-specific; real
hardware is operator-side.

### Multi-Module Build

`zig1 -o DIR <entry>` emits a self-contained tree (needed modules + runtime +
`build_target.sh`). Run the emitted script (`sh DIR/build_target.sh`); `-I .` in
`DIR` is enough. `gcc -c` must run inside `DIR` so `.o` files land there.

## Compiler limits and flags

- Type registry record is 20 B; u32 `name_id`/`payload_idx`, u16 `module_id`/
  `alignment` (65,535 modules/alignment effectively unreachable). Interning has
  no practical ceiling.
- Parser expression nesting cap: **12** (`panic: max expression recursion depth
  exceeded`); expression chains are left-associative and unaffected.
- Semantic analyzer expression-chain guard: **130 terms** -> clean
  `error[3077]`; mutable-capture reject is `error[3078]`; lowering uses an
  explicit continuation stack.
- Calling convention: `extern "stdcall"`, `extern "cdecl"`, `extern "c"`;
  bare fn default cdecl. `Z98_STDCALL`/`Z98_CDECL` live in emitted
  `zig_compat.h`; Win32 header-visible calls use direct header prototypes, while
  header-less/unmapped calls use `FS_*` typedef casts. See
  `docs/reference/Language_Spec_Z98.md` and `sf/docs/std_lib/`.
- Spill/memory: `-s0` (default, all six spills on disk) through `-s6` (all in
  RAM); emission is byte-identical. `-mm<N>` sets pool budget (default 64 MB):
  `-s0`/`-s1` fit 64 MB, `-s2`..`-s5` need `-mm128`, `-s6` needs `-mm160`
  (`-mm128` aborts rc=3). Measure with `--markers --track-memory`; bare/invalid
  `-s` errors rc=1.

## Core gates

```bash
ZIG=<out_dir>/zig1_5_clean

# Stdlib runtime fixtures + crosscheck + binding ownership
bash scripts/stdlib/verify_stdlib.sh "$ZIG"
bash scripts/stdlib/run_fixtures.sh "$ZIG"                 # all 539 pinned dirs
bash scripts/stdlib/run_fixtures.sh "$ZIG" <fixture-dir>   # targeted
bash scripts/stdlib/run_crosscheck.sh "$ZIG" <module>

# Runtime support and compiler gates
bash scripts/check_emit_support.sh "$ZIG"                  # must be 9/9
bash scripts/gen_emit_support.sh "$ZIG"                    # refresh snapshots
bash scripts/compiler/gate_strict_c89.sh --sweep "$ZIG"
bash scripts/compiler/gate_warn_clean.sh "$ZIG"
bash scripts/compiler/gate_owc_conventions.sh "$ZIG"
bash scripts/compiler/gate_win_compat.sh "$ZIG"
bash scripts/compiler/gate_win_prelude_guard.sh "$ZIG"
bash scripts/compiler/gate_lower_depth.sh "$ZIG"
bash scripts/compiler/gate_mutable_for.sh "$ZIG"
bash scripts/compiler/gate_switch_width.sh "$ZIG"
bash scripts/compiler/gate_const_rodata.sh "$ZIG"
bash scripts/compiler/gate_reserved_names.sh "$ZIG"
bash scripts/compiler/gate_builtin_names.sh
bash scripts/compiler/gate_module_member_diag.sh "$ZIG"

# Corpus and repository hygiene
scripts/corpus/classify "$ZIG" /tmp/corpus-class.txt   # one <dir> <CLASS> line per corpus dir
bash scripts/release/check_repo_hygiene.sh
bash scripts/closeout/verify_upgraded.sh "$ZIG"   # upgraded examples closeout battery
```

Stdlib fixture contract: fixtures live at
`repro/mi_matrix/stdlib_<module>_<name>_xmod/` or `stdlib_test/<name>/`;
`expected.txt` (stdout) + `expected.rc` (exit code) are required and the dir set
is pinned in `scripts/stdlib/expected_dirs.txt` (539 dirs, updated only on
intentional add/remove). `run_fixtures.sh --capture "$ZIG" <dir>` writes
observed output/rc, but refuses undeclared nonzero rc; inspect the fixture's
expected contract before committing a capture. Fixtures binding TCP ports ship
`ports.txt`; occupied ports fail the run.

Optional stdlib stress hooks (not part of every compiler change):
`scripts/stdlib/p5m5_fuzz.sh <xml|dav|ws|rss|epub>` (10000 seeds under
`-fsafe`), `scripts/stdlib/p5m5_perf.sh <xml|flow|dav|ws|rss|apps>`, and
`scripts/stdlib/run_external_conformance.sh <xmltest|autobahn|litmus>` (SKIP
exit 0 when external corpus absent). See script headers and
`docs/development/`/`repro/p5m5/` for thresholds and provenance.

### Byte-identical compiler gate (8 pins)

Build seed first; pins are build-dependent, compare same-build runs only. Never
compare against `zig0` output.

```bash
"$ZIG" -fsafe --dump-c89 <ENTRY> | md5sum
"$ZIG" -ffast --dump-c89 <ENTRY> | md5sum
```

| Entry | `-fsafe` md5 | `-ffast` md5 |
|---|---|---|
| `examples/z98/mud_server/main.zig` | `85d9542cf7daf656853a6d85d50664eb` | `8649a5fa50469754800b5d2c9ad79510` |
| `examples/z98/game_of_life/main.zig` | `d351110487dbdca265b11565c7090779` | `c0d1feb7cec17f1b8a5cae00cf749a84` |
| `examples/z98/lisp_interpreter_curr/main.zig` | `6c912f0dcc72b23890ef19b84555de6a` | `faeef939048fb31d89fffddb5af07a3a` |
| `examples/z98/json_parser/main.zig` | `bde6b4cb37eeeba102df9337948f5485` | `f063fb31bea8c9019b8e3696f69aa61e` |

`scripts/closeout/verify_upgraded.sh <zig1>` runs the broader upgraded-example
battery and prints `CLOSEOUT OK` on success. Every emitted function contains an
unused `z_bb_0:` entry label outside TCO; `-Wunused-label` warnings for it are
expected. TCO examples (`examples/z98/tco_*`) are self-recursive; they must run
100k deep with O(1) stack and emitted C contains a `goto z_bb_0;` back-edge.

`scripts/corpus/classify` is authoritative for corpus results: gcc exit code
0 = OK, frontend error with 0 `.c` = FAIL (or documented green-guard),
dump crash/ICE markers = ICE/CRASH. Never classify by empty stderr.

## Debugging quick recipe

```bash
# Generated C with debug symbols
mkdir -p /tmp/z1dbg
"$ZIG" --dump-c89 --output-dir /tmp/z1dbg <entry.zig>
gcc -m32 -g -O0 -std=c89 -Wno-long-long -Wno-pointer-sign \
  -I /tmp/z1dbg /tmp/z1dbg/*.c -o /tmp/z1dbg/prog
grep -n "function_name" /tmp/z1dbg/<module>_*.c
gdb --args /tmp/z1dbg/prog <args>

# Markers: capture binary stderr and grep -a (NOT strings)
"$ZIG" --markers --dump-c89 --output-dir /tmp/z1mk <entry.zig> 2>/tmp/markers.bin
grep -a "^PREFIX:" /tmp/markers.bin
```

Generated C has no `#line` directives; break on `zF_*`/`zT_*` symbols or inspect
the module file directly. Full debug workflow: `docs/sf/Debugging.md`.

## Expected non-issues

- `game_of_life` emits terminal-clear escape bytes when stdout is piped; that is
  terminal behavior, not codegen.
- Remaining gcc warnings after the intentional `-Wno-*` flags are non-fatal;
  gate on errors/exit code.
- `z_bb_0:` and `-Wunused-label` are expected outside TCO.
- Never use `zig0` as an oracle; validate against corpus/goldens/fixed point.

## Documentation links

- [README.md](../../README.md) — project overview, examples, RSS/compile measurements
- [Language Spec](../reference/Language_Spec_Z98.md) — binding language reference
- [STD_README.md](../../STD_README.MD) — standard library guide
- [AGENTS.md](AGENTS.md) — canonical agent rules, memory, plan-mode policy
- [Debugging.md](Debugging.md) — current debug workflow
- [tech_docs/INDEX.md](../../sf/docs/tech_docs/INDEX.md) — as-built compiler reference
- [manuals/README.md](manuals/README.md) — project manuals
- [RELEASENOTES.md](../../RELEASENOTES.md), [CHANGELOG.md](../../CHANGELOG.md)
- [archive/zig0/README.md](../../archive/zig0/README.md) — retired bootstrap archive
- [LICENSE](../../LICENSE)
