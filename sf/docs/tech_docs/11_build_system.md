> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# 11 — Build System [updated: 2026-10-28 — Phase 2.5 Tasks 7 + 9: the runtime/support text has ONE hand-edited source, `sf/src/emit_support.zig`; `sf/src/include/*` + `sf/src/c_exit.c` are generated snapshots refreshed by `scripts/gen_emit_support.sh <built-zig1>` and verified by `scripts/check_emit_support.sh` (8/8). The four generated native `.bat` carry no `/Za`/`/WX`/`/za`/`/we` and now emit CRLF (`.bat`/`.lnk`/`.rsp`; `build_target.sh` stays LF); `build_mingw_crt.bat`/`build_mingw_nocrt.bat` are the gcc fallback pair and ship in the seed `win/`. New gates: `scripts/compiler/gate_crlf.sh` (Windows-facing CRLF only) and `scripts/compiler/gate_warn_clean.sh` (gcc `-m32 -std=c89 -pedantic -Wall -Werror -Wno-long-long`, sole suppression, over self-emission + shipped runtime + representative programs).] [updated: 2026-10-18 — M6 T5.3 (Win9x no-CRT): generated Windows scripts now split into `build_target_nocrt.bat`/`build_target_crt.bat` (MSVC) and `build_owc_nocrt.bat`/`build_owc_crt.bat` (OpenWatcom), with `build_target.bat`/`build_owc.bat` retained as profile-correct aliases; all are command.com/Win98-safe (single-line commands + `z98_link.rsp`/`z98_link.lnk` response files). `build_target.sh` mingw branch is 9x no-CRT by default (`-DZIG_NO_CRT -nostdlib -e,_mainCRTStartup -lgcc -lkernel32 -lwinmm`, +`-lwsock32` when net) and `-osw nt` keeps the CRT with `-DZIG_WIN_NT`. `scripts/win32_cross/check_win9x_imports.sh` is the closed-world PE import gate; `check_emit_support.sh` is 8/8 (adds `zig_nocrt.c`). See doc 13.] [updated: 2026-09-20 — refreshed against the seed bootstrap model (`release/seed/zig1-seed.tgz`, `scripts/seed/build_from_seed.sh`/`archive_seed.sh`), the binding gcc flag set, the emitted companion build scripts, and the `/tmp/fx_subfolder` current-cycle path; line references removed]

> Covers: `scripts/seed/*`, `release/seed/*`, `archive/zig0/sf/scripts/*` (archived legacy zig0 scripts)

## Summary Table

| Artifact | Count | Notes |
|----------|-------|-------|
| Build scripts | 0 active | Legacy zig0 scripts are archived under `archive/zig0/sf/scripts/` and retired; active rebuild uses the seed scripts below |
| Seed scripts | 2 | `scripts/seed/build_from_seed.sh` (forward gcc-only rebuild), `scripts/seed/archive_seed.sh` (closeout rotation) |
| Build stages (seed/forward) | 3 per hop | seed `-ffast --dump-c89` → gcc `-c` → gcc link (`zig_runtime.c`+`zig_pal.c`+`c_exit.c`) |
| Build stages (legacy, archived zig0) | 3 | g++ zig0 → zig0→C89 translation → gcc C89 compile (`archive/zig0/sf/scripts/`) |
| Test flow (legacy, archived zig0) | 3 per binary | zig0→C89 translation → gcc compile → runtime execution (`archive/zig0/sf/scripts/build_test.sh`) |
| Test binaries | 9 | test_semantic_bin, test_analyzer_bin, test_mod_reg_bin, test_sym_reg_bin, test_analyzer_integration_bin, test_memory_budget_bin, test_lower_bin, test_name_mangle_bin, dump_ir_bin |
| Emitted companion scripts | 9 | `build_target.sh` (always) + the four native `.bat` (`build_target_nocrt`/`build_target_crt`, `build_owc_nocrt`/`build_owc_crt`) + the MinGW pair (`build_mingw_crt.bat`/`build_mingw_nocrt.bat`) + two profile-correct aliases (`build_target.bat`, `build_owc.bat`) |
| Output directories | per target | `sf/build/` (legacy zig0), `/tmp/fx_subfolder/` (legacy release zig1), `sf/build/out_test_<name>/` (legacy tests), `<seed-out>/{gen,hop2,hop3,lib}` (current seed flow) |
| Canonical gcc flag set | 7 | `-m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration` (plus `-I <inc>`) — the shipped `build_target.sh` set; `gate_warn_clean.sh` separately proves the emitted set is clean under `-Wall -Werror` with only `-Wno-long-long` |
| GCC sanitizer flags | 1 | `-fsanitize=address` (release only) |

---

## Function Walkthrough

### Seed Bootstrap Model (primary rebuild path)

The zig0-independent rebuild authority is the committed, rotating seed
`release/seed/zig1-seed.tgz` (git-tracked; provenance and rotation history in
`release/seed/CHANGELOG.md`). The archive's top-level `zig1-seed/` carries:
`zig1` (the seed binary), `gen/` (the seed's own self-emission C89 module set —
45 `.c` + 46 `.h` incl. `zig_special_types.h` at seed v41), top-level `c_exit.c`,
`runtime/` (the emitted mode-specific support: `zig_compat.h`, `zig_runtime.h`,
`zig_special_types.h`, `zig_runtime.c`, `zig_pal.c` — no `net_prelude.h`), `lib/`
(the 29 std `.zig`), and `SEED_README.txt` (provenance + recipes + the flag-set
rule). `sf/src` sources are NOT archived; the pinned HEAD in `CHANGELOG.md`
identifies them. The fixed point is the md5 of the gcc-rebuilt archive binary;
current values live in `release/seed/CHANGELOG.md`. The **bootstrap-staging
constraint** holds: a seed at commit N can compile only `sf/src` written in the
subset that seed already understands, so new syntax is adopted only after a new
fixed point exists, and the seed rotates at closeout.

#### `scripts/seed/build_from_seed.sh` — forward rebuild

Usage: `scripts/seed/build_from_seed.sh [--reconstruct-only] <seed> <out_dir>`
(`<seed>` = the `.tgz`, an unpacked `zig1-seed/` dir, or a dir containing one).
Run from the repo root: the dump uses the relative `sf/src/main.zig` path because
module basename-hash tokens are path-derived.

| Step | Purpose | Command |
|------|---------|---------|
| Resolve seed | Unpack a `.tgz` into `<out>/_unpack`; a seed dir is recognized by `gen/` | `tar -xzf <seed> -C <out>/_unpack` |
| Reconstruct fallback | If the seed binary is missing, rebuild the seed compiler from its own C (`--reconstruct-only` does only this) | `gcc -m32 -std=c89 -O0 -Wall ... -I <seed>/runtime -c gen/*.c`; link `runtime/zig_runtime.c` + `runtime/zig_pal.c` + `c_exit.c` |
| Dump hop | Self-emission of current `sf/src` by the seed compiler, `-ffast` | `<compiler> -ffast --dump-c89 --output-dir <dumpdir> sf/src/main.zig` |
| gcc `-c` | Compile every emitted `.c` with the canonical flag set | self-contained: `gcc -m32 -std=c89 -O0 -Wall ... -I . -c *.c`; else `-I <repo>/sf/src/include` |
| gcc link | Link the objects into the next compiler | self-contained: `gcc -m32 -O0 *.o -o <binout>`; else `*.o zig_runtime.c zig_pal.c c_exit.c` |
| std install | Copy the 29 std `.zig` (explicit list) next to the rebuilt compiler | `cp` → `<out>/lib/` |
| Closure gate | hop1 (`<out>/zig1_5_clean`) md5 == hop2 (`<out>/hop2/zig1_hop2`); if the committed seed predates current `sf/src`, require hop2 == hop3 | `md5sum` compare |

Gate: `=== [seed] Done: <out_dir> ===`. Set `FIXED_POINT_MD5=<md5>` to also gate
on the recorded fixed point. A dump is self-contained when the emitted support
`zig_runtime.c` is present, in which case only the emitted objects are linked
(never the repo runtime trio again — that would double-link).

#### `scripts/seed/archive_seed.sh` — closeout rotation

Usage: `scripts/seed/archive_seed.sh <zig1_binary> <gen_dir> <out_tgz> [--update-changelog]`.
It assembles a fresh `zig1-seed/` tree, gcc-rebuilds the archive C self-contained
to prove gcc-only rebuildability and record the fixed-point md5, packs the
tarball, and prints the provenance entry (with `--update-changelog`, prepends it
to `release/seed/CHANGELOG.md`, newest-first). `gen/` receives only the module
emission: the six emitted support files (`zig_runtime.c`, `zig_pal.c`,
`c_exit.c`, `zig_compat.h`, `zig_runtime.h`, `net_prelude.h`) are excluded,
because the three support `.c` are staged from `runtime/` (+ top-level `c_exit.c`)
and would double-link if left in `gen/`. When `gen/` is a self-emission dump
(contains `zig_runtime.c`), the mode-specific emitted support is staged into
`runtime/` so a gcc-only rebuild reproduces the archived binary's exact fixed
point; otherwise the canonical `sf/src/include` copies are used. Rotation is a
closeout-only step, and only when the plan moved the fixed point or changed the
archive `lib/` payload.

### Legacy zig0 build scripts (archived)

The former zig0 release/test/analysis scripts (`build_release.sh`, `build_test.sh`,
`build.sh`, `differential_test.sh`, `validate_c89.sh`, `memory_profile.sh`,
`parse_dbg.sh`, `parse_dbg.py`) are retired and archived under
`archive/zig0/sf/scripts/`. They built the C++98 `zig0` bootstrap compiler from
`archive/zig0/src/bootstrap/` and root `archive/zig0/src/include/`; `zig0` no
longer parses current `sf/src` and is not an active gate. Use
`scripts/seed/build_from_seed.sh` above as the only supported rebuild path.

The seed link set is `zig_runtime.c` + `zig_pal.c` + `c_exit.c` (`zig_pal.c`
alone is insufficient); the emitted C89 output links its own emitted runtime
support, not the `sf/src/include/*` snapshots directly.

### Canonical gcc flag set (binding)

The seed recipes and the emitted companion scripts all use the same canonical
`gcc -c` flag set. The self-emission fixed point reproduces **only** with `-Wall`
present: `-Wall` does not change the generated instructions, but it changes the
assembler's local-label numbering, so the linked bytes (and their md5) differ
without it. Every translation unit — emitted modules and runtime support alike —
must be compiled with `gcc -c` under the full set, never implicitly on a link line.

```
gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
    -Wno-implicit-function-declaration -I <inc> -c ...
```

Link set for self-emission C89: `zig_runtime.c` + `zig_pal.c` + `c_exit.c`
(`zig_pal.c` alone is insufficient — `undefined std_panic`/`c_exit`). The stricter
`-Wall -Wextra -O3 -fsyntax-only` warning-clean check is a separate verification
gate, never the build command.

### Release GCC flags rationale

| Flag | Purpose | Why needed |
|------|---------|------------|
| `-m32` | 32-bit target | Compiler targets 32-bit Windows 9x/NT [inference] |
| `-std=c89` | C89 standard | The emitter targets C89, must compile under C89 rules [inference] |
| `-O0` | No optimization | Easier debugging, avoids optimizer bugs on generated code [inference] |
| `-Wall` | All warnings | Catch codegen issues; part of the canonical fixed-point flag set [inference] |
| `-fsanitize=address` | ASan | Detect buffer overflows/use-after-free in release binary [inference] |
| `-Wno-long-long` | Suppress `long long` warning | C89 extension required for 64-bit types [inference] |
| `-Wno-pointer-sign` | Suppress signed/unsigned mismatch | Generated code casts freely [inference] |
| `-Wno-implicit-function-declaration` | Suppress implicit decl warnings | Generated code may use undeclared functions [inference] |
| `-Iinclude` | Include path (legacy archived) | The archived zig0 scripts used root `archive/zig0/src/include`; active headers are `sf/src/include`, emitted module headers are quote-includes in the output dir, and the compiler reaches no std module [inference] |

### Legacy zig0 flag differences (archived)

The old zig0 release/test flag differences and ASan-only release build are
archived history under `archive/zig0/sf/scripts/`; the current seed flow uses
the canonical flag set above.

### Emitted Companion Build Scripts

The compiler writes companion build scripts into the output dir alongside the
self-contained emitted tree (emitter details in 08 §6.1). `build_target.sh` is
emitted always; `build_target.bat` (MSVC `cl`) and `build_owc.bat` (OpenWatcom
`wcc386`/`wlink`) only for the Windows target (`-osw` / `--target windows`).
Each enumerates the reachable module `.c` files first and the runtime sources
`zig_runtime.c`/`zig_pal.c`/`c_exit.c` last (deterministic link order), and adds
the winsock library iff a `net_prelude.h` c-include was emitted.

| Script | Toolchain | Compile flags | Link | Warnings |
|--------|-----------|---------------|------|----------|
| `build_target.sh` | `gcc` (linux) / `i686-w64-mingw32-gcc` (mingw) | `-m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration -I .` | `-m32 -O0` (linux) / `-m32` (mingw), `... -o "$OUT" $LIBS`; `LIBS=-lwsock32` iff net emitted | none (`-Werror` not used) |
| `build_target.bat` | MSVC `cl` | `/c /Za /W3 /WX /DZIG_WIN32 /I .` | `link /subsystem:console kernel32.lib ... [wsock32.lib] /out:%OUT%` | `/WX` (warnings-as-errors; documented removable) |
| `build_owc.bat` | OpenWatcom `wcc386`/`wlink` | `wcc386 /za /we /dZIG_WIN32 /i=. ...` | `wlink system console op q opt stack=65536 file ... [library wsock32] name %OUT%` | `/we` (warnings-as-errors; documented removable) |

`build_target.sh` takes `[TARGET] [OUT]` (default target `linux`, default output
`prog`/`prog.exe`); the `.bat` scripts take `[OUT]`.

### Output Directory Isolation

| Directory | Script | Binary | Cleanup |
|-----------|--------|--------|---------|
| `<seed-out>/{gen,hop2,hop3}` | `build_from_seed.sh` | `zig1_5_clean`, `zig1_hop2`, `zig1_hop3` | `rm -rf <out>` at start [inference] |

Legacy zig0 output directories (`sf/build/`, `/tmp/fx_subfolder/`,
`sf/build/out_test_<name>/`) belong to the archived scripts under
`archive/zig0/sf/scripts/` and are not active build targets.

**Why isolation matters** (`AGENTS.md §9.1`): the emitter writes `.c` / `.h` files per module. Different builds emit different file sets. Stale files from a previous build cause C89 type mismatch errors (`unknown type name 'Slice_*'`). Each target gets its own `rm -rf` + `mkdir -p`.

### Verification Scripts and Gates

| Test Type | Command | Verifier |
|-----------|---------|----------|
| Legacy zig0 gates (archived) | `archive/zig0/sf/scripts/` | Retired historical scripts; not active gates [inference] |
| Seed rebuild | `bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out>` | `=== [seed] Done: <out> ===`; `<out>/zig1_5_clean` md5 == recorded fixed point [inference] |
| C89 validation | `bash scripts/compiler/gate_strict_c89.sh` | gcc `-fsyntax-only` all pass [inference] |
| Byte-identical gate | zig1 `--dump-c89` output vs parent/seed `--dump-c89` output | `md5sum` match [inference] |
| Corpus gate | 818 dirs under `repro/mi_matrix/` (817 carry `main.zig`) | `repro/mi_matrix/EXPECTED_FAIL.md` manifest (per-dir expected stdout + rc) [inference] |
| Compile-only gate | `gcc -m32 -std=c89 -c` on zig1 output | gcc rc=0 [inference] |

---

## Data Flow

```
Seed flow (forward):
release/seed/zig1-seed.tgz ──► seed zig1 -ffast --dump-c89 --output-dir <out>/gen sf/src/main.zig
                              ──► gcc -c (canonical flags) ──► gcc link ──► <out>/zig1_5_clean
                              (hop2 re-dumps + relinks; hop1 md5 must equal hop2)
```

**Reference oracle:** the committed seed compiler at the recorded fixed point is
the reference for `--dump-c89` comparison; the retired zig0 flow is archived
under `archive/zig0/sf/scripts/`.

```
seed zig1 ──► target .c ──► gcc ──► binary
```

---

## Debugging

- **`Makefile` not found** — there is no Makefile. Use the seed model (`bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out>`); legacy zig0 scripts are archived under `archive/zig0/sf/scripts/`.
- **`gcc` outputs warnings** — expected. Suppressed by `-Wno-long-long`, `-Wno-pointer-sign`, `-Wno-implicit-function-declaration`. Only `error:` count matters. Gate on nonzero exit, not stderr emptiness.
- **Legacy zig0 missing** — `zig0` and its archived scripts under `archive/zig0/sf/scripts/` are retired; use the seed model.
- **Stale `.c` / `.h` errors** (`unknown type name 'Slice_*'`) — always `rm -rf` the output directory before a dump. Check the seed `<out>` tree for leftovers; legacy output directories belong to the archived scripts.
- **`-Werror`** — not used in the shell build scripts. Warnings do not cause build failure. The emitted MSVC/OpenWatcom companion scripts *do* enable warnings-as-errors (`/WX`, `/we`), documented as removable.
- **`-pedantic`** — not used by the active build scripts. `scripts/compiler/gate_strict_c89.sh` runs the strict C89 validation pass; the legacy validator is archived under `archive/zig0/sf/scripts/`.
- **`zig1-dump` build disabled** — the commented-out section in the archived legacy `build_release.sh` is intentionally dead. Do NOT re-enable; `main_dump.zig` has a pre-existing break.
- **Legacy test harness** — the archived `archive/zig0/sf/scripts/build_test.sh` ran 9 tests; it is retired and not an active gate.
- **ASan in release only** — the archived legacy `build_release.sh` used `-fsanitize=address`; active seed builds do not use ASan.
- **`-m32` requires 32-bit multilib** — on Debian/Ubuntu: `sudo apt install gcc-multilib g++-multilib`.

---

## Known Issues

- **Legacy zig0 scripts are archived and retired.** `zig0`'s frozen C++ front end rejects newer syntax (it aborts at `main.zig`'s `@intToPtr`); their source is preserved under `archive/zig0/sf/scripts/` and is not an active gate. The seed model (`build_from_seed.sh`) is the only working rebuild path.
- **Legacy `-Iinclude` was vestigial.** The archived zig0 scripts referenced root `archive/zig0/src/include`; active headers live in `sf/src/include`. Generated module headers are quote-includes in the output dir and the compiler reaches no std module, so no angle-bracket prelude needs the path.
- **Legacy `archive/zig0/sf/scripts/build.sh` is archived history.** It built `zig0` at the repo root, linked with a non-existent root include path, and predates the self-contained output model; it is not part of the active gates.
- **`archive_seed.sh` copies `lib/` from the working tree, not HEAD**, so an archive's `lib/` payload can correspond to a different revision than its binary/gen (seed v41 records this: binary/gen at HEAD `1b1371ba`, `lib/` from working tree `ba9aa6ae`).

