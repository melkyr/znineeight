> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 Self-Hosted Compiler (`zig1`) – AI Agent Guidelines

**Context:** `zig1` is written in Z98, rebuilt from the committed seed
`release/seed/zig1-seed.tgz` with `gcc`, and emits C89 for 1998-era targets.
`zig0` is retired and archived under `archive/zig0/` (not an active input).
**Current release:** Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"
(2026-12-20 UTC, seed v183).

---

## 0. Overview

This document defines the rules and constraints for AI agents working on the
self-hosted Z98 compiler (`zig1`). The active plan under
`docs/superpowers/plans/` is the source of truth for current work.

### 0.1 Project Context

| Aspect | Details |
|--------|---------|
| **Compiler Source Language** | Z98 (a strict subset of Zig targeting C89) |
| **Bootstrap Compiler** | Committed seed `release/seed/zig1-seed.tgz` rebuilt with `gcc`; `zig0` is retired |
| **Target Output** | C89 source code (`.c` / `.h` files) |
| **Runtime Environment** | 32-bit Windows 9x / NT; small-memory target, 16 MB peak budget |
| **Development Host** | Linux with 32-bit gcc and MinGW-w64 cross-compilation |
| **PAL** | Platform Abstraction Layer for file I/O, socket, timing, and memory |

### 0.2 Key Documents

| Document | Purpose |
|----------|---------|
| `docs/reference/Language_Spec_Z98.md` | Binding Z98 language reference |
| `docs/sf/QUICK_REF.md` | Short verified build/compile/gate command sheet |
| `docs/sf/Debugging.md` | Current debug workflow (markers, GDB, emitted C) |
| `STD_README.MD`, `sf/docs/std_lib/` | Standard library guide and module docs |
| `sf/docs/tech_docs/INDEX.md` | As-built compiler pipeline and function reference |
| `sf/docs/initial_design/` | Design intent corpus |
| `docs/superpowers/{specs,plans}/` | Approved designs and active/historical plans |
| `RELEASENOTES.md`, `CHANGELOG.md` | Current release notes and history |
| `archive/zig0/README.md` | Retired bootstrap archive/provenance |

---

## 1. AI Agent Role: Z98 Compiler Implementer

### 1.1 Core Responsibilities

1. **Task interpretation:** follow the active plan or operator brief; do not
   batch-implement adjacent work. Plan-only requests are not execution approval.
2. **Document consultation:** read relevant `sf/docs/initial_design/`,
   `sf/docs/tech_docs/`, language spec, and active plan before coding.
3. **Constraint adherence:** respect Z98 language limits, the 16 MB compiler
   memory budget, and C89 emission requirements.
4. **Implementation:** produce clean Z98 source that follows existing patterns.
5. **Test compliance:** run targeted fixtures, runtime tests, and applicable
   plan gates; include memory evidence when allocation can change.
6. **Documentation updates:** update `sf/docs/tech_docs/` for pipeline changes,
   `docs/sf/` for operational guidance, and `sf/docs/std_lib/` for stdlib API
   changes.
7. **Ask on ambiguity:** stop and ask rather than guessing or widening scope.

### 1.1.1 Technical Documentation Maintenance

When modifying compiler pipeline code (lexer, parser, type system, semantic
analysis, static analyzers, LIR lowering, C89 emission, orchestration), update
the matching document in `sf/docs/tech_docs/`:

- Check `sf/docs/tech_docs/INDEX.md` Table A for the owning doc.
- Update signatures, descriptions, data flow, and markers.
- Add `[updated: date]` to the changed section.

### 1.1.2 Runtime Support Edits (`emit_support.zig`)

- `sf/src/emit_support.zig` is the **only hand-edited source** for emitted
  support files (`zig_compat.h`, `zig_runtime.h`, `zig_runtime.c`, `zig_pal.c`,
  `zig_nocrt.c`, `c_exit.c`, `net_prelude.h`, `std_os_prelude.h`,
  `std_time_prelude.h`, `std_page_prelude.h`). `sf/src/include/*` and
  `sf/src/c_exit.c` are generated snapshots — never hand-edit them.
- Refresh loop: edit `emit_support.zig` -> rebuild compiler from seed ->
  `bash scripts/gen_emit_support.sh <zig1>` ->
  `bash scripts/check_emit_support.sh <zig1>` must be **9/9**.
- Runtime ABI: `-fsafe` helpers (`zig_ovf_*`, `zig_wrap_*`,
  `zig_overflow_flag_*`, `zig_cast_checked_s/u`, `zig_poison_fill`) and
  `__bootstrap_*` casts are external definitions in `zig_runtime.c` with
  prototypes in `zig_runtime.h` — a link-level contract across all modules.
- Gates: `scripts/compiler/gate_warn_clean.sh` uses
  `gcc -m32 -std=c89 -pedantic -Wall -Werror -Wno-long-long`; the suppression is
  gcc-gate-only. `scripts/compiler/gate_crlf.sh` enforces CRLF on Windows-facing
  artifacts only (`build_target.sh` stays LF).
- Generated `.bat` scripts (MSVC/OWC x CRT/no-CRT) must not carry
  `/Za`/`/WX`/`/za`/`/we`; MinGW fallback pair is `build_mingw_crt.bat` and
  `build_mingw_nocrt.bat`.

### 1.2 Development Environment

- **Host:** Linux with 32-bit gcc (`gcc -m32`) and `i686-w64-mingw32-gcc`.
- **Compiler under test:** rebuild from committed seed into a fresh directory:
  `bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out_dir>`.
- **Git:** work integrates into `zig1_start`; never push from a milestone
  session; do not target historical `zig1_improvements`.
- **Verification:** seed/fixed-point closure, corpus classification, pinned
  goldens, stdlib fixtures/crosscheck, targeted fixtures, and applicable tiers.

### 1.3 Z98 Language Constraints (for `zig1` Source)

Binding reference: `docs/reference/Language_Spec_Z98.md`.

| Constraint | Requirement |
|------------|-------------|
| No generics / `anytype` / `@Type` | Use concrete functions and fixed containers. |
| No `@cImport` | Use `extern` declarations; `@cInclude` is supported for C headers. |
| No `comptime` parameters | Constant folding and documented builtins (`@sizeOf`, `@alignOf`, etc.) are supported. |
| Strict `i32` <-> `usize` coercion | Use `@intCast`. |
| No pointer captures (`if (opt) |*p|`) | Use `if (opt != null) { var p = &opt.value; }`. |
| `switch` requires `else` | Always include `else`; `else => unreachable` traps in both modes. |
| No method syntax | Use free functions (`fn foo(self: *T, ...)`). |
| `std.debug.print` requires a tuple | Use `.{}` for arguments. |
| Runtime global initialization | Use `pub var` + explicit `init()`; value-shaped file-scope `const` aggregates are allowed. |

### 1.4 Memory Budget Enforcement

`zig1` targets a **16 MB peak RAM** budget. Use the arena hierarchy
(`permanent`, `module`, `scratch`), pre-size hot arrays, and measure with
`--markers --track-memory` (prints pool/perm/mod/scratch totals).

---

## 2. Development Methodology & Workflow

### 2.1 Task-Driven Implementation

The active plan under `docs/superpowers/plans/` (or operator brief) is source of
truth. Mark a task complete only after:

1. Code builds from the current committed seed.
2. Targeted fixtures and required runtime tests pass.
3. Plan gates pass (corpus/goldens/stdlib/tiers as applicable).
4. Memory validation passes for affected workloads.

### 2.2 Build & Test Cycle (Linux)

Use fresh output directories. The current cycle is the committed seed; `zig0`
is retired.

```bash
# 1. Build compiler under test
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out_dir>

# 2. Emit + build + run a program (self-contained dir)
mkdir -p <dump_dir>
<out_dir>/zig1_5_clean -fsafe -o <dump_dir> <entry.zig>
( cd <dump_dir> && sh build_target.sh linux prog )
<dump_dir>/prog

# 3. Core gates
bash scripts/stdlib/verify_stdlib.sh <out_dir>/zig1_5_clean
bash scripts/check_emit_support.sh <out_dir>/zig1_5_clean
bash scripts/release/check_repo_hygiene.sh
```

Self-emission must run from the repo root with the relative `sf/src/main.zig`
path (module hashes are path-derived). Gate on the script's closure line: std-only
rotations close `hop1 == hop2`; compiler-changing rotations close
`hop2 == hop3`. Details in §9.4.

### 2.3 Testing Oracles

There is no current `zig0` differential oracle. Validate in order:

1. Seed/fixed-point closure and recorded fixed point.
2. Frozen corpus classification (`scripts/corpus/classify`) and goldens.
3. `scripts/stdlib/verify_stdlib.sh` + `run_crosscheck.sh` for stdlib changes.
4. Targeted fixtures and 3x determinism.
5. Example tiers and `-osw` import gates where applicable.

Isolate failures with markers and generated-C inspection; never compare emitted
C against archived `zig0` output.

### 2.4 Code Review & Quality Standards

- Comments: `//` single-line, `/* */` multi-line; document non-obvious logic.
- Error handling: fallible functions return `!T`; use `try`/`catch`. Use
  `@panic` for unrecoverable ICEs (stderr `panic: <msg>` then trap).
- Naming: `snake_case` functions/variables, `PascalCase` types.
- No dead code or unguarded debug prints; remove before commit unless behind a
  `const DEBUG = false;` guard.

### 2.5 Review Hardening (MANDATORY)

1. **Skip/deviation = BLOCKED.** A subagent skipping a contracted step or
   deviating from contract must report `BLOCKED` (never `DONE`) and halt; the
   controller stops before committing any deviation.
2. **Reviewer independence.** Reviewer prompts must not instruct "do not flag",
   pre-judge severity, or shield findings. The controller adjudicates in-loop;
   operator rules on plan conflicts.
3. **Runtime gates mandatory.** Fix-task gates include runtime execution of
   affected programs; compile-only verification is insufficient.
4. **Important/Critical loop.** Every Important or Critical finding gets a fix
   subagent + re-review, or an explicit operator ruling.
5. **Evidence required.** Verification claims must cite file:line or command
   output; unevidenced claims are treated as false.

---

## 4. Communication Protocol

Task prompts should provide: task title/plan reference, deliverable summary,
relevant spec/plan/tech docs, binding constraints (Z98 subset, memory, seed/gates),
and exact deliverables (files, fixtures, docs, commit message).

---

## 5. Debugging & Troubleshooting

Use the current ladder; detailed commands are in `docs/sf/Debugging.md` and
`docs/sf/QUICK_REF.md`.

1. Targeted unit/fixture and corpus result.
2. Compare against pinned goldens/fixed point (never `zig0`).
3. `--dump-c89` inspection of emitted C; minimize reproducer.
4. `--markers` / `pal.markerWriteInt` tracing; compare `-fsafe` vs `-ffast`.
5. GDB on generated C (`zF_*`/`zT_*` symbols; no `#line` directives).
6. Isolate the pass before changing compiler logic; never guess silently.

---

## 6. Testing Requirements

Every code submission includes:

- Targeted fixture(s) for new behavior (`repro/mi_matrix/*` and/or
  `sf/src/tests/`).
- Integration test using a current `examples/z98/` program when applicable.
- Memory validation for allocation-affecting changes.
- Required plan gates (corpus/goldens/stdlib/tiers).

### 6.1 Reference Programs

Current reference programs live under `examples/z98/` (including all apps/tools
listed in `README.md`). Retired bootstrap examples are preserved under
`archive/zig0/` and are not active tests. Feature-heavy references include
`game_of_life` (tagged unions/switch), `mud_server` (slices/coroutines/net),
`lisp_interpreter_curr` (TCO/error unions/arenas), `json_parser` (optionals),
`mandelbrot` (floats/externs), and `lzw` (compression/file I/O).

---

## 8. Session Memory Persistence

Use `mnemoria`; the old `memory_recall`/`memory_remember` API is retired. This
section is the canonical memory convention reference.

```bash
mnemoria --path .opencode/memory timeline --limit 20
mnemoria --path .opencode/memory search "keyword" --limit 40
mnemoria --path .opencode/memory stats
```

Always pass `--path .opencode/memory`; without it `mnemoria` opens/creates a
different near-empty store. Store one logical fact per entry, single-line, with
file references. Entry types: `decision`, `discovery`, `intent`, `problem`,
`pattern`, `success`.

```bash
mnemoria --path .opencode/memory add \
  --agent my-agent-name \
  --type discovery \
  --summary "Brief description" \
  "Detailed content with file references"
```

### 8.4 Plan Writing & Plan-Mode Write Permissions

- Use `superpowers:writing-plans` for multi-step plans; save tracked plans under
  `docs/superpowers/plans/`.
- `.opencode/plans/` is legacy/untracked scratch.
- Plan mode is **READ-ONLY** for tracked project/code state; `mnemoria add` and
  `compress` are permitted. Write plans/edits only in build mode.

---

## 9. Build System

### 9.1 Output Directory Isolation (CRITICAL)

Compiler and emitted-C builds need isolated output directories. Never reuse a
directory across compiler states: stale `.c`/`.h` files cause C89 errors.
`build_from_seed.sh` creates a fresh `<out_dir>`; emitted `--dump-c89` requires
an existing `--output-dir`.

When a seed build fails, inspect current source first: missing `@import`, wrong
module alias, or stale `<out_dir>/lib/`. Do not revert to retired `zig0`.

### 9.2 Build Scripts

| Script | Purpose |
|--------|---------|
| `scripts/seed/build_from_seed.sh` | Rebuild `sf/src` from committed seed; writes `<out_dir>/zig1_5_clean` + `lib/` |
| `scripts/seed/archive_seed.sh` | Assemble/rotate `release/seed/zig1-seed.tgz`; closeout only |

```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out_dir>
bash scripts/seed/archive_seed.sh <zig1_binary> <gen_dir> release/seed/zig1-seed.tgz --update-changelog
```

### 9.3 Manual Build Commands

No manual bootstrap build exists. Retired `zig0` material is preserved in
`archive/zig0/` and is not an active input. Use the seed recipe; `<out_dir>/zig1_5_clean`
is the compiler under test. `--dump-c89` requires a pre-created output directory.

### 9.4 Seed Model (SEEDMIG)

`zig1` rebuilds independently of `zig0` from tracked
`release/seed/zig1-seed.tgz`; provenance/rotation history is in
`release/seed/CHANGELOG.md` and the seed README. Current seed: **v183** (Z98 0.30.0):

- fixed point `f6f7fc8adecc6c38802e2acfa04000aa`
- archive md5 `87cc316158d6f5c59240387a04c43cda`; Win9x companion zip md5
  `d458c3babcb71ae0869765dd2f075811`
- `gen/`: 48 `.c` + 49 `.h` (13,488,153 bytes)
- `lib/`: 130 std `.zig` + `lib/manifest.md5` (manifest md5
  `c4d2cc2d2b3cbc662dd9f3d033cb75f0`)
- fixture pin: 532 dirs (`scripts/stdlib/expected_dirs.txt`)
- `runtime/`: `zig_compat.h`, `zig_runtime.h`, `zig_special_types.h`,
  `zig_runtime.c`, `zig_pal.c`, `zig_nocrt.c`; no `net_prelude.h`

Rules:

1. Begin every plan with a seed rebuild; gate on closure line (`hop1 == hop2`
   for std-only rotations, `hop2 == hop3` for compiler-changing rotations).
2. New compiler code must use constructs the current seed understands.
3. `sf/src` may adopt new syntax only after a new fixed point exists.
4. Rotate the seed at plan closeout when fixed point or `lib/` payload changes,
   via `scripts/seed/archive_seed.sh`; prepend provenance to seed CHANGELOG.
5. The seed lives under `release/seed/` (tracked), never `/tmp`.

Plan convention: "Reference compiler rebuilt per the seed model
(`release/seed/`); rotate the seed at closeout via
`scripts/seed/archive_seed.sh`."

**Binding gcc flag set:** every `gcc -c` uses
`gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration -I <inc>`.
Fixed point `f6f7fc8a…` reproduces only with `-Wall`. Self-emission links
`zig_runtime.c`, `zig_pal.c`, `c_exit.c` (plus `zig_nocrt.c` for `ZIG_NO_CRT`);
`-Wextra -O3 -fsyntax-only` is a separate verification gate, not the build
command. Exact recipes live in
`release/seed/zig1-seed.tgz::zig1-seed/SEED_README.txt`.

---

## X. Debugging Protocol for `zig1`

### X.1 PAL Diagnostic First

Before instrumenting a pipeline issue, verify `pal.stderr_write` works from the
target module. If the diagnostic channel is broken, fix that first.

### X.2 Markers

For pipeline tracing use short markers via `pal.markerWrite` /
`pal.markerWriteInt` (for example `"I"`, `"S"`, `"T"`, `"A"`, `"L"`, `"C"` for
phase boundaries, and `STX`/`PBD`/`IFST`/`WST` for semantic tracing). Extract
with `grep -a`, never `strings`.

### X.3 Forbidden: Python/Bulk Scripts for Code Editing

Do not use Python, regex-based shell, or `sed -i` to modify Z98 source. These
can corrupt newline/string literals and cannot be safely reverted. Use `edit`
(exact `oldString`/`newString`) or `fastedit` (line ranges), one edit at a time.
Never use `git checkout -- <file>` to erase diagnostics; it also discards fixes.

### X.5 String Literals

String literals are `*const [N]u8` and coerce to `[]const u8`, `[*]const u8`,
or `*const u8`. `pal.stderr_write("hello");` is valid; mutable `[]u8` targets
still need a mutable buffer.

### X.6 QUICK_REF and Memory

Consult `docs/sf/QUICK_REF.md` before build/debug/gate work. For memory use
`mnemoria --path .opencode/memory` (see §8).

### X.7 Editing with `fastedit`

- Re-read the target region immediately before each `fastedit`; line numbers
  shift after edits.
- Make multiple edits bottom-to-top so higher line numbers stay valid.
- Insert-before via `end_line = start_line - 1` is unsupported; replace the
  anchor line with `[new content + original anchor line]`.
- Match sibling indentation; run the relevant seed/fixture/gate checks after
  edits.
- Heed duplicate-function-name warnings after inserting extracted helpers.

---

**End of Guidelines.** Agents must follow this document, the active plan, and
the repository docs referenced above.
