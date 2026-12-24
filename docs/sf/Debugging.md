> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Debugging `zig1` — Current Workflow

**Audience:** developers working on the self-hosted `zig1` compiler.
`zig1` is written in Z98, rebuilt from the committed seed, and emits C89.
Retired `zig0` is archived under `archive/zig0/` and is not an oracle or build
path. Generated C has no `#line` directives.

## 1. Start with the smallest failing gate

1. Run the targeted fixture (`repro/mi_matrix/...` or `sf/src/tests/...`).
2. Run the corpus classifier or relevant compiler gate if the fixture passes.
3. Check whether the failure is current-source or seed/build related: build in a
   fresh `<out_dir>` with `scripts/seed/build_from_seed.sh`, then test again.
4. Reduce the input to the smallest program that still fails; put regression
   fixtures under `repro/mi_matrix/*_xmod/`.

Do not compare against archived `zig0` output. Expected behavior comes from
`docs/reference/Language_Spec_Z98.md`, pinned goldens, corpus classification,
and the seed/fixed-point closure.

## 2. Inspect emitted C with `--dump-c89`

```bash
ZIG=<out_dir>/zig1_5_clean
mkdir -p /tmp/dbg
"$ZIG" --dump-c89 --output-dir /tmp/dbg <entry.zig>
grep -n "function_name\|keyword" /tmp/dbg/<module>_*.c
```

For self-contained build output, use `"$ZIG" -fsafe -o /tmp/dbg <entry.zig>`
and inspect the emitted module `.c`/`.h` plus `build_target.sh`.

Useful checks:
- Confirm the expected modules/definitions were emitted (no frontend error).
- Inspect generated names: `zF_*` functions, `zT_*` types, `z_<hash>` module
  identifiers, and function labels `z_bb_N:`.
- Compile emitted C with the binding C89 flags to separate compiler emission
  bugs from C compiler/runtime failures.

## 3. Add markers for pipeline tracing

Use `pal.markerWrite` / `pal.markerWriteInt` with plain strings; no special
string-literal workaround is needed:

```zig
var m: []const u8 = "STX:N";
pal.markerWriteInt(m, node_idx);
```

Run with markers and capture stderr as binary:

```bash
"$ZIG" --markers --dump-c89 --output-dir /tmp/mk <entry.zig> 2>/tmp/markers.bin
grep -a "^STX:" /tmp/markers.bin
```

Use `grep -a`, not `strings` (which strips NUL bytes and can drop lines). Short
letter markers (`I`, `S`, `T`, `A`, `L`, `C`, `M`, `R`, `F`, `.`, `E`) trace
pipeline phases; semantic markers (`STX`, `PBD`, `IFST`, `WST`, etc.) trace
specific handlers. Compare `-fsafe` (default) and `-ffast` runs when behavior
differs.

## 4. Debug generated C with GDB

Build emitted C with debug info, then run the binary under GDB:

```bash
mkdir -p /tmp/z1gdb
"$ZIG" --dump-c89 --output-dir /tmp/z1gdb <entry.zig>
gcc -m32 -g -O0 -std=c89 -Wno-long-long -Wno-pointer-sign \
  -I /tmp/z1gdb /tmp/z1gdb/*.c -o /tmp/z1gdb/prog
gdb --args /tmp/z1gdb/prog <program args>
```

Because there are no `#line` directives, GDB shows generated C: break on
`zF_*`/`zT_*` symbols or `<module>_*.c` line numbers found with `grep -n`.
Backtraces identify the phase/module; inspect local values and map generated
symbols back to Z98 source by searching the module and function name.

## 5. Memory and crash diagnosis

- `-fsafe` traps on safety failures; `@panic` prints `panic: <msg>` to stderr
  then traps. A dump rc >= 128 indicates a compiler crash or abort.
- Run `"$ZIG" --markers --track-memory -ffast --dump-c89 --output-dir /tmp/m
  <entry.zig>` to inspect pool/perm/mod/scratch totals.
- Spill ladder: `-s0`..`-s6` trade disk for RAM; `-s2`..`-s5` need `-mm128`,
  and `-s6` needs `-mm160` to avoid pool-limit ICE (rc=3).
- For stack-depth issues, test at a small stack (`ulimit -s 1024`) and reduce
  the expression/recursion shape; parser nesting is capped at 12 and semantic
  expression chains at 130 (`error[3077]`).
- Windows/GUI faults: reproduce under Wine/Xvfb with the app tier script first;
  separate real Win98 hardware behavior (operator-only) from host failures.

## 6. Editing and regressions

- Use `edit` (exact strings) or `fastedit` (re-read line range first; edit
  bottom-to-top; no Python/sed bulk transforms).
- Never use `git checkout -- <file>` to remove diagnostics; it discards fixes.
- After a fix, run the minimal fixture, targeted gates, and relevant runtime
  tests; record evidence (command output/exit codes). For compiler changes,
  verify seed closure/fixed point and required pin/gate checks.

## 7. Quick checklist

- [ ] Reproduced with a minimal input.
- [ ] Confirmed backend/frontend stage using `--dump-c89`, markers, or gdb.
- [ ] Distinguished expected diagnostics from ICE/crash.
- [ ] Fixed at the owning pass, not in generated C.
- [ ] Added/updated fixture and ran runtime/gate evidence.
- [ ] Checked memory/stack impact with `--track-memory` / small-stack test.
