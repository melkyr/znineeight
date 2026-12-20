> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 compiler — open defects

Tracks only **open** compiler defects found while building the example programs.
Fixed defects and closed investigations were removed at Phase 2.5 Task 6
(2026-10-29); their history lives in git and the SDD reports. IDs are stable —
deleted numbers are not reused. Next free slot: **D39**.

Open: **D21**.

Closed at the 2026-12-03 compiler critical-defect fixes closeout (IDs preserved,
not renumbered, sections kept below for history): **D17, D18, D22, D23, D24,
D25, D26, D28**. **D31** was closed after the closeout by F10 (`af2b5460`,
2026-12-04) and finalized by F11/Task 24b (v156 fixed point `9b0f17fb…`) with
pointer-to-array destination coverage; see its section. D24's untyped-field
wording is narrowed at closure; string-literal→slice element coercion is
recorded separately as **D30** (not folded into D24). F4b (same-module
extern-bodied alias) and Task 14a/H (header-declared same-module extern alias)
are recorded in the closeout notes. Task 18/F9
(v155) extended the D17/D25 array-value transport to array-field and deref
returns, optional returns, array parameters and call arguments, nested arrays,
and async array stores; F2's original local-source shapes were correct and were
not changed (F9 extends coverage, not a rebaseline). F10/F11 (v156) kept
D17/D25 generalized under the final array-copy sink transport and closed D31.
D29 and D30 remained open at v156. **D20** was closed by the 2026-12-16
compiler-defect F2 (`fix(sema): make initializer error mark search iterative`;
fixed point `3b5b0637f362ff3a290fe8c540384a9b`); see its section.
**D30** was closed by the 2026-12-16 compiler-defect F4
(`fix(sema): record string-literal array element slice coercion`; fixed point
`c186ca9b9048b2b252cb8866e5a50277`); see its section. **D29** was closed by the
2026-12-16 compiler-defect F5 (`fix(c89): reserve Z98_ array result name and
reject conflicts`; fixed point `66498e65434d59f876cf01939c3bb45a`); see its
section. **D16** was closed for the parity decision by the 2026-12-16
compiler-defect F6 (`fix(sema): reject mixed statement switch prongs`; fixed
point `31b7f92d9b40d0e49d065ccca1a290f7`), adopting Item 2 and retaining Items 1,
3, 4, and 5 as explicitly documented Z98 divergences; see its section.
**D19** was closed by the 2026-12-16 compiler-defect F7a–F7e
(`fix(lower): accept module-member discard with warning`; fixed point
`7165b807fae260ea4d1b6f7e70b4f716`), approving F7a–F7d and Option 5A
(accept direct module discards with `warning[3023]`; 0 frozen-1124 class
movers); see its section. **D35** was closed by the 2026-12-16
compiler-defect F8 (`fix(lower): type undefined struct and union literal
fields`; fixed point `21441eaa2970ca2de3a8243bc02f9c0d`, hop2 == hop3),
approving Option A array-field skip, duplicate-type tagged-union
`field_name_id` preservation (operator ruling A expanded emitted-C movers),
and Option D1 docs; see its section. **D32/D33/D37/D38** were closed by the
2026-12-16 compiler-defect F10a–F10d
(`fix(type-resolver): enforce owning-module lexical constant binding`,
`fix(comptime): unify lexical binding in expression evaluators`,
`fix(comptime): guard function bindings and thread switch owners`,
`test(comptime): close lexical binding regressions`; fixed point
`2981cae618af0969d0543e84e7c3ff75`, hop2 == hop3), implementing the unified
lexical-binding-precedes-evaluability (LBPE) contract: owning-module-only
`type_resolver` constant evaluation with iterative module-alias resolution and
intermediate `pub` visibility, shared `comptime_eval` ident resolution across
all five scans with local runtime-binding decline and declaration-owner
isolation, per-function local-binding guard in `phase_ComptimeEvaluation`,
declaration-owner switch-case threading, and `const_init_eval` owner
propagation; 0 frozen-1124 movers, pin 478 unchanged, eight emission pins
unchanged; see their sections. **D34** was closed by the 2026-12-16
compiler-defect F9 (`fix(catch): reject valueless consumed catch fallbacks`;
fixed point `a7741dbec122b8877b53b4262308fd3c`, hop2 == hop3), adopting
operator-approved Option B: consumed non-void `catch` rejects valueless
continuing fallbacks/unproved wrappers with diagnostic GREEN (R2 corpus
`FAIL → GREEN`, zero frozen-1124 classification movers, pin 478); see its section.

Open-defect repro normalization and root-cause investigation are tracked by the
R/I/F plan `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md`;
R-phase `repro/mi_matrix` repros are recorded under the
`## Compiler defect R/I repros (2026-12-15)` section of
`repro/mi_matrix/EXPECTED_FAIL.md`.

_(Add new entries at the next free slot as they are found; entries are doc-only
unless a compiler fix is separately authorized.)_

---


## D16 — Parity decision: assignment-expression/switch semantics beyond option (d)

**Status:** CLOSED for the parity decision (2026-12-16, F6/D16 Item 2; ID
preserved). Operator DR-gate ruling: adopt Zig 0.17 behavior for Item 2 (mixed
statement switches) and retain Items 1, 3, 4, and 5 as explicitly documented Z98
divergences. Historical investigation record follows; D15 is closed for
value-result switches by Task 9k.

**Durable repro:** `repro/compiler_defects/D16_assignment_switch_parity/`.

**R7 mi_matrix parity probes:** `repro/mi_matrix/d16_assignment_switch_parity_xmod/`
(`main.zig` + four probe files; check/dump rc 0 with 5 `.c` for assignment-ending
block, mixed statement switch, and typed assignment-ended blocks; rc 2
`error[3000]` for comptime selector; rc 2 `error[20]` for `anyerror`; no runtime
`expected.txt` until G1; Zig 0.17 oracle and commands in `NOTES.md`).

**F6 post-fix closure (2026-12-16):** self-host fixed point
`31b7f92d9b40d0e49d065ccca1a290f7` (hop1 == hop2, explicit hop3 == hop2).
Operator DR-gate ruling: adopt Item 2, retain Items 1, 3, 4, and 5. Item 2
rewrites `semaOrelseFallbackIsValueless` as an iterative `while` with unchanged
accept/reject shape semantics, normalizes switch prongs with `bt != TYPE_NORETURN`
and that predicate to `TYPE_VOID`, and removes only the `sw_is_stmt_expr` MIX
bypass (`sw_is_stmt_expr` keeps the expected-type/undetermined guards for nested
statement switches). `stdlib_tls_alpn_xmod` `.closed`/`else` prongs migrate to
`{ _ = failTls(mode); }`. `mixed_stmt_switch.zig` plus new
`regress/{mixed_assign_value,mixed_int_bool,typed_value_assign}.zig` reject with
rc 2, 0 `.c`, one level-0 `error[3000]` (`type mismatch in switch expression --
prong type may not be compatible with the switch expression type`) in both
modes; `regress/nested_stmt_{i32,f32,undetermined}.zig`, `main.zig`,
`typed_assign_block.zig`, and `voiddecl_switchexpr_xmod` accept in both modes
with unchanged root C/runtime; `comptime_selector.zig` (`error[3000]`) and
`anyerror_type.zig` (`error[20]`) retain their rejects. Retained documented Z98
divergences: Item 1 assignment-ending unlabeled blocks take the LHS type (not
`void`); Item 3 comptime-known selectors still analyze every prong; Item 4
`anyerror` remains unsupported (`!T`/explicit error sets); Item 5 typed
assignment-ended `?i32`/`E!i32` blocks remain accepted. Full 1461-dir check/dump
sweep: F5->F6 zero rc/emitted-C changes, 0 frozen-1124 movers, 0 8-pin movers,
`expected_dirs.txt` 478 unchanged; TLS argless golden/safe/live ALPN all pass.


**Why this is a decision, not a bug by itself.**
Z98’s current behavior is stable for valid code. The 35 reproducible statement
switches remain accepted; D15’s 12 valid expected-type cases are fixed; the five
mixed value-switch negatives remain rejected. The divergences below appear in
contexts Zig treats as statements or as comptime-pruned arms, and changing the
root typing is a multi-file semantic change with no demonstrated pipeline gain.

**Parity questions in this D16 decision (Item 2 fixed by F6; Items 1, 3, 4, and 5 retained).**
1. **Assignment expression / assignment-ending block.** Z98
   `semanticAnalyzerResolveAssign` returns the LHS type. Zig has no assignment
   expression; an assignment-ending block is `void`. Retained Z98 divergence
   (F6 removed the MIX bypass; `sw_is_stmt_expr` now only guards expected-type
   and undetermined paths for nested statement switches).
2. **Mixed statement switches.** Fixed by F6/D16 Item 2: valueless/assignment
   prongs normalize to `void` and the `sw_is_stmt_expr` MIX bypass is removed, so
   `switch (v) { 0 => 1, else => true }` now rejects `error[3000]` (historical
   v179 accepted it).
3. **Comptime-known selector.** Zig analyzes only the taken prong and accepts an
   untaken mismatching prong; the D15 spec rule (“each prong assignable”) rejects
   it. This is a Zig/spec disagreement, not a clear Z98 bug.
4. **`anyerror`.** Zig accepts it; Z98 rejects `error[20]` in both pre-D15 and
   current. Pre-existing keyword/type limitation.
5. **Typed assignment-ended blocks.** `const y: ?i32 = { g = 1; };` and the
   `E!i32` form are accepted by Z98 (no diagnostic in the current probe); Zig
   rejects them. This is a pre-existing typed-init diagnostic gap, not
   introduced by D15.

**Evidence gathered (do not minimize).**

- **Task 9j — Zig 0.17.1 parity, 119 probes.**
  - Oracle: Zig 0.17.1, archive `sha256 3581863e…`, binary `sha256 58959f01…`.
  - Zig semantics: assignment is a statement; assignment-ending block is
    `void`; `const y: ?i32 = { g = 1; };` rejects.
  - 12/12 valid corpus switches and 35/35 expected-type-sensitive matrix cells:
    accept under Zig and pre-D15, reject under interim D15.
  - 5/5 mixed value negatives: reject under Zig/current, accept pre-D15.
  - `stmt_mixed_int_bool` / `stmt_mixed_int_void`: reject under Zig, accept
    current.
  - Comptime-known mixed selector: Zig accepts (untaken prong not analyzed);
    spec/current reject.
  - `anyerror!i32`: Zig accepts; Z98 `error[20]` in both pre-D15 and current.
- **Task 9l — assignment/void audit, 28 Zig probes, 1278 corpus, 185 switch entries.**
  - Global assignment-void is not safe as two sema lines: 27 emission diffs
    before lowering fixes; 2 after compound-assign; 1 after async frame sizing.
  - Couplings: `lowerCompoundAssignRest` in `sf/src/lower.zig`
    (compound-assignment op-temp typing); `scanFrameLocals` in
    `sf/src/async_analysis.zig` (frame sizing). Async frames moved:
    `mud_server` 712→720; `z9torr` 12808→12688 in variant A.
  - Switch-only option (c): 12/12 D15 cases, 34/35 reproduced statement entries,
    statement-switch emission byte-identical, **19** expected value-switch
    coercion shifts, one genuine `stdlib_tls_alpn_xmod` fixture migration.
  - Count discrepancy: 38 reported vs 35 reproduced statement entries; three
    remain unaccounted and are not claimed fixed.
  - `z15/z16` typed optional/error-union assignment-block false accepts remain
    warning-only (superseded 2026-11-17: the current probe emits no diagnostic at
    all — see the re-verification below).
- **Task 9k — option (d), value-result switches only.**
  - Kept `sw_is_stmt_expr`; expected-type-first only for value-result switches.
  - 12/12 corpus, 35/35 matrix, 5/5 negatives; mixed statement switches remain
    accepted; statement-switch emission unchanged.
  - 19 expected value-switch emission shifts accepted.
- **Task 9f final — D4 revalidation, 1278 corpus.**
  - Against pre-Task-9 base, **31** emission diffs:
    **19** Task 9k value-switch shifts + **12** D15-recovered
    `*_err_switch`/`*_null_switch` cases.
  - All 31 are value-result switches; no statement switch and no non-switch entry.
  - `rc_mismatch=0`; 12/12 recovered cases emit C; 30/31 diffs are in frozen-1124.
  - **Certified by Task 9f.1 (`e8a300db`):** 31/31 gcc `-m32 -std=c89`
    compile; 29/31 direct run with identical base/final rc+stdout; 2/2
    compile-only entries equal under the fixture’s intentional `getp` stub;
    12/12 recovered cases match pre-D15 Z98; 0 statement-switch C changes.
    `z9play` is mixed value+statement, but only its value-result `return switch`
    emission changed; no statement-switch C changed.
  - D4 revalidates 0/0; suites green; D16 remains open.

**Task 3b-D current-compiler re-verification (2026-11-17).** Binary
`/tmp/zig3bC_r1/zig1_5_clean` (md5 `0f72ce60ae90f426696b47a6826a3061`); probes
under `/tmp/t3bD/`; `--check -ffast` and `--dump-c89 -ffast --output-dir <out>`
rc and `.c` count recorded. None of the five sub-items now matches Zig; all are
kept.

- (a) assignment-ending block still takes the LHS type:
  `const block: i32 = { g = 2; };` (`/tmp/t3bD/d16a/main.zig`) check/dump rc=0,
  5 `.c`. Bool-typed twin `/tmp/t3bD/d16a_bool/main.zig` emits `warning[3000]`
  (`source: i32`, `target: bool`) and still rc=0/5 `.c`; confirmed a warning, not
  an error (`/tmp/zig3bC_r1/zig1_5_clean --check -ffast
  /tmp/t3bD/d16a_bool/main.zig` → rc=0, same text; `--dump-c89` → rc=0, 5 `.c`).
  Zig rejects because the block is `void`. A bare `(g = 1)`
  (`/tmp/t3bD/d16a_paren/main.zig`, check/dump rc=2, 0 `.c`) is a parse
  `error[2000] expected ')' but found token` (Z98 also has no assignment
  expression), so only the block typing diverges.
- (b) mixed statement switch accepted: `/tmp/t3bD/d16b/main.zig`
  (`switch (v) { 0 => 1, else => true }`) check/dump rc=0, 5 `.c`, no
  diagnostics. Zig rejects.
- (c) comptime-known selector still rejects the untaken mismatching prong:
  `/tmp/t3bD/d16c/main.zig` (`return switch (0) { 0 => 1, else => true };`)
  check/dump rc=2, 0 `.c`, `error[3000]` type mismatch (`source: bool`,
  `target: i32`). Zig accepts.
- (d) `anyerror!i32` still rejected: `/tmp/t3bD/d16d/main.zig` check/dump rc=2,
  0 `.c`, `error[20]: identifier 'anyerror' is not declared or imported`.
- (e) typed assignment-ended optional/error-union blocks still accepted:
  `/tmp/t3bD/d16e1/main.zig` (`const y: ?i32 = { g = 1; };`) and
  `/tmp/t3bD/d16e2/main.zig` (`const y: E!i32 = { g = 1; };`) check/dump rc=0,
  5 `.c`, no diagnostic (also under `--warn-all`). Zig rejects.

**Why it was deferred.** Full parity requires either global assignment-void
(sema + lower + async frame changes, 27→1 emission diffs, async constants) or
switch-only normalization (a special rule, 19 shifts, one fixture migration).
Neither has a demonstrated code/analysis gain over option (d), and both risk the
38 valid statement switches. The conservative decision is to keep the current
valid-code behavior and document the Zig divergence.

**What a future study must decide.**
- Whether Z98 should follow Zig’s statement/void typing at all, or keep the
  current expression-value model.
- If assignment-void is pursued: exact sema/lower/async changes, async-frame
  regression, full corpus build/run, and whether `z15/z16` become rejects.
- If switch-only is pursued: whether the special normalization is acceptable,
  the `tls_alpn` migration, and gcc build/run of all 31 shifts.
- Whether comptime-prong pruning and `anyerror` are worth separate parity work.
- Runtime/golden evidence for any future parity change; the current 31 diffs
  are certified by Task 9f.1, not a reason to revisit them.

**Workaround.** Add explicit type annotations; avoid assignment-ended blocks in
typed optional/error-union positions. Mixed statement switches with incompatible
prong types now reject (`error[3000]`); wrap a genuinely valueless prong in a
block (`{ _ = ...; }`) or avoid mixing value and valueless prongs. Full Zig parity
is not claimed (Items 1, 3, 4, and 5 remain retained divergences).

**Reference points.** `semanticAnalyzerResolveAssign`,
`semanticAnalyzerResolveSwitchExpr`, `semanticAnalyzerResolveIfExpr`,
`topExpectedTypeKind`/`topExpectedTypeId`, `typeRegistryIsAssignable`;
`sf/src/lower.zig` (`lowerCompoundAssignRest`);
`sf/src/async_analysis.zig` (`scanFrameLocals`); Task 9i `280a3b12`; Task 9j/9l/9k/9f reports;
`repro/mi_matrix/known_excluded/d15_parity/`,
`repro/mi_matrix/known_excluded/d15_assignment_void/`; DR4 report
(`.superpowers/sdd/2026-12-15-compiler-defects-ri/DR4-report.md`); Task F6.

## D17 — Optional array return emits a non-assignable C array assignment (`?[N]T`)

**Status:** CLOSED (2026-12-03, F2/F2a Task 9/9a; ID preserved; extended by
Task 18/F9 for v155 and kept generalized by F10/F11 for v156). The emitter
transports array values through hidden result parameters and never emits a plain
array assignment; the durable D17 fixture builds and runs `left right`. The
optional/checked unwrap and the D25 plain-return surfaces share the same
transport fix. F9 extended the same transport to array-field/deref returns,
optional returns, array parameters and call arguments, nested arrays, and async
stores; F10/F11 extended the shared array-copy sink family (D31) without
rebaselining D17. F2's original shapes were correct and are unchanged. History
below is the pre-fix record.

**Durable repro:** `repro/compiler_defects/D17_optional_array_return/`.

**Symptom.** A function returning `?[2][]const u8` dumps cleanly (`-ffast
--output-dir` rc=0), but the emitted C does not compile: the optional payload is
copied with a plain C assignment, and C arrays are not assignable.

**Minimal repro (Zig source shape).**

```zig
fn splitOnce(s: []const u8, sep: u8) ?[2][]const u8 {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == sep) {
            var parts: [2][]const u8 = undefined;
            parts[0] = s[0..i];
            parts[1] = s[i + 1 .. s.len];
            return parts;
        }
    }
    return null;
}
```

Command (Task 3b-D re-run):
`/tmp/zig3bC_r1/zig1_5_clean -ffast --output-dir /tmp/t3bD/d17/out /tmp/t3bD/d17/main.zig`
→ dump rc=0, then
`sh /tmp/t3bD/d17/out/build_target.sh linux /tmp/t3bD/d17/out/prog`
→ build rc=1:

```text
main_3DF5832C.c:83:17: error: assignment to expression with array type
   83 |     zT_30.value = parts;
main_3DF5832C.c:125:11: error: assignment to expression with array type
  125 |     zT_12 = zT_8.value;
```

**Classification.** Emitted-C assignment of an array-typed optional payload
(`?[N]T`, where `T` is an array or a slice-array element type). C cannot assign
arrays, so an optional unwrap/return must be emitted structurally (field copy or
`memcpy`), not as `lhs = rhs`.

**Scope / impact.** No `?[N]T` returns exist in `sf/src`, so the shipped std
surface is unaffected. Found while adding `std_str.splitOnce` (commit
`22cfbfe6`); the brief pre-authorized a shape fallback for exactly this case.

**Workaround.** Return `bool` + a 2-field out-param struct (or an
optional-of-struct `?S`). Shipped as
`pub const SplitOnce = struct { first: []const u8, second: []const u8 };` and
`pub fn splitOnce(s: []const u8, sep: u8, out: *SplitOnce) bool` in
`sf/src/std_str.zig`.

**Evidence.** Probe: `/tmp/t3bD/d17/main.zig` (repo-external; re-verified
2026-11-17 with `/tmp/zig3bC_r1/zig1_5_clean`). Task report:
`.superpowers/sdd/2026-11-12-undersanded-m01-std-audit-plan/task-2-report.md`.
Fix commit: `22cfbfe6 feat(std): str splitOnce`.

**Note.** Doc-only entry. Any compiler fix (structural optional-array
return/unwrap emission) is separately authorized and out of scope here.

---

## D18 — Indexed write to a nested array field targets a struct temporary

**Status:** CLOSED (2026-12-03, F1 Task 8; ID preserved). Lowering now composes
the original-object address for nested field arrays and recovered `*[N]T`
indexed bases. Durable D18 store/address-of print `0 0`, the indexed-base form
prints `11`, and the old D7.3 nested-chain latent miscompile is fixed (runtime
`5 6` unchanged; new nonzero-index regression `7 9`). History below is the
pre-fix record.

**Durable repro:** `repro/compiler_defects/D18_nested_array_field_store/`.

**Symptom.** A write of the form `outer.inner.arr[i] = v` dumps cleanly
(`-ffast --output-dir` rc=0), links, and runs — but the store is lost. The emitted C
copies `outer.inner` by value into a local temporary and writes that
temporary's array, so the original object is unchanged. There is no gcc
diagnostic; this is a silent **dump-time** miscompile.

**Minimal repro (Zig source shape).**

```zig
const io = @import("std_io");

const Exp = struct { hold: [4]i32, hold_n: i32 };
const State = struct { exp: Exp };

fn reset(s: *State) void {
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        s.exp.hold[i] = 0;
    }
    s.exp.hold_n = 0;
}

pub fn main() void {
    var s: State = State{ .exp = Exp{ .hold = [4]i32{ 1, 2, 3, 4 }, .hold_n = 4 } };
    reset(&s);
    io.printInt(s.exp.hold[0]); // prints 1, expected 0
    io.write(" ");
    io.printInt(s.exp.hold_n);  // prints 0 (this write is emitted correctly)
    io.write("\n");
}
```

Command (Task 3b-D re-run):
`/tmp/zig3bC_r1/zig1_5_clean -ffast --output-dir /tmp/t3bD/d18/out /tmp/t3bD/d18/main.zig`
→ dump rc=0.
`sh /tmp/t3bD/d18/out/build_target.sh linux /tmp/t3bD/d18/out/prog`
→ build rc=0. Run → `1 0` (expected `0 0`), run rc=0.

**Exact emitted C** (`main_*.c`, the `reset` function):

```text
    zT_8 = s->exp;
    zT_9 = (int*)zT_8.hold;
    zT_9[i] = zT_7;
```

`zT_8` is a by-value `Exp` temporary; the indexed store lands in the
temporary. The following `hold_n` write is emitted correctly as
`zT_15 = &s->exp; zT_15->hold_n = ...`.

**Classification.** Emitted-C nested aggregate lvalue lowering: an indexed
element store through a nested struct field uses a by-value inner-struct
temporary instead of addressing the original lvalue. Not a C compile error;
the failure is wrong behavior from valid Zig at dump time.

**Scope / impact.** Found in `game.startFight` while zeroing
`s.exp.hold[i]` field-wise; any indexed write into an array nested under a
struct field has the same shape. No `sf/src` surface is affected.

**Workaround.** Initialize the whole nested struct with a fully initialized
struct literal (`s.exp = def.Expedition{ ..., .hold = [def.MAX_PARTS]i32{
... }, ... }`) instead of per-element writes. Shipped in
`examples/z98/undersanded/game.zig` (`startFight`).

**Evidence.** Probe: `/tmp/t3bD/d18/main.zig` (repo-external; re-verified
2026-11-17 with `/tmp/zig3bC_r1/zig1_5_clean`). Dump/build both rc=0; runtime
output `1 0` vs expected `0 0`; emitted C lines above. Task report:
`.superpowers/sdd/2026-11-12-undersanded-m02-fight-core-plan/task-3-report.md`.

**Note.** Doc-only entry. Any compiler fix (base-lvalue addressing for indexed
writes into nested arrays) is separately authorized and out of scope here.

---

## D19 — Module/type values rejected in value positions (parity gap, deferred)

**Status:** CLOSED (2026-12-16, D19/F7a–F7e
`fix(lower): accept module-member discard with warning`; self-host fixed point
`7165b807fae260ea4d1b6f7e70b4f716`; ID preserved). Operator DR-gate ruling:
approve F7a–F7d diagnostics/legal-binding contracts and Option 5A for direct
module discards; historical parity-gap record retained below. Accepted
documented residual (2A): type-value detection has a fixed 8-parenthesis cap,
so 8+ parenthesis pairs around named type values bypass rejection (tracked
follow-up, not fixed under the F plan; see closure note below).

**Durable repro:** `repro/compiler_defects/D19_module_type_values/`.

**R7 mi_matrix parity probes:** `repro/mi_matrix/d19_module_type_values_xmod/`
(`main.zig` + four probe files; check rc 0 for all; dump rc 2 `error[3042]` +
`warning[3023]` for legal binding/module value/bad-member, rc 3 `error[3043]`
for `&h.sub`, rc 0 emit-invalid-C `zT_0 = i32` for `_ = i32`; no runtime
`expected.txt` until G1; Zig 0.17 oracle and commands in `NOTES.md`).

**Symptom.** Z98 rejects module values in all measured positions, including the
legal binding `const a = h.sub;`, while it silently accepts some type values in
value positions (`_ = i32;`). Zig 0.17.1 accepts module bindings and rejects
both module and type values in value positions with `expected value, found
type`.

**Measured table (Task 3b-D, 2026-11-17).** Binary
`/tmp/zig3bC_r1/zig1_5_clean` (md5 `0f72ce60ae90f426696b47a6826a3061`); each
shape in its own `/tmp/t3bD/d19/` probe with `helper.zig` containing
`pub const sub = @import("sub.zig");` and `sub.zig` containing
`pub const x: i32 = 1;`.

| Shape | `--check` rc | dump rc | `.c` | Diagnostics |
|---|---|---|---|---|
| `const a = h.sub;` | 0 | 2 | 0 | `error[3042] non-value base expression in field access` + `warning[3023] module used as value expression` |
| `_ = h.sub;` | 0 | 2 | 0 | same pair |
| `_ = &h.sub;` | 0 | 3 | 0 | `warning[3023] module used as value expression` + `error[3043] internal: unsupported address-of l-value (node 6)` |
| `_ = i32;` | 0 | 0 | 5 | none — silently accepted |
| `const g = h.sub; _ = g.nope;` | 0 | 2 | 0 | two `error[3042]` + `warning[3023]` |

The address-of row differs from the earlier controller table (which expected
the 3042/3023 pair): the current compiler emits `error[3043]` and exits 3.
The `error[3043] internal: unsupported address-of l-value (node 6)` failure is
a **separate internal-error defect**, not part of the module/type parity gap;
it is recorded under D19 for the address-of module shape without consuming a
new ID (the next free slot remains **D24**).

**Representability.** `typeRegistryGetOrCreateModule(module_id)` exists in
`sf/src/type_registry.zig` and creates a `module_type`, so module values are
representable; the gap is in expression/sema value-position handling, not the
type system.

**Zig oracle.** 0.17.1 (recorded in D16 / Task 9j; archive
`sha256 3581863e…`, binary `sha256 58959f01…`): `const a = h.sub;` is legal;
value positions reject with `expected value, found type`.

**Workaround.** Do not bind a module or type to a variable; reference members
through the module path (`h.sub.x`) or import the module directly. Doc-only
entry; any parity fix is separately authorized.

**F7a–F7e post-fix closure (2026-12-16).** Self-host fixed point
`7165b807fae260ea4d1b6f7e70b4f716` (hop1 == hop2, explicit hop3 == hop2), both
`-ffast` and `-fsafe` (with the accepted deep-parenthesis type-value residual
noted below). F7a reports missing members on `module_type` aliases as
marked level-0 `error[3060]` with no `3042`/`3023` cascade; F7b rejects
address-of-module operands with level-0 `error[3000]` (`cannot take the
address of a module; expected value, found module`), so `error[3043]` is never
reached; sibling `&<type>` behavior is unchanged and accepted (`_ = &i32;`
rc 0, no address-of-type diagnostic exists); F7c rejects shallow type-value
discards with level-0 `error[3000]: expected value, found type`
(`alias_value_reject_xmod` is `3000 10`), extends type-value detection to
nested module bases, and flattens `semaResolveModuleBase` into an iterative
`[16]u32` loop; F7d accepts legal
unannotated module-scope `const` module aliases with zero C storage and zero
`__module_init` store while rejecting mutable module-scope `var` bindings with
level-0 `error[3000]: cannot declare mutable variable of module type; use
'const'`. F7e implements the operator-ruled Option 5A: a direct
`_ = <module member>` discard is accepted with exactly one `warning[3023]:
module used as value expression`, no `error[3042]`, returning `TEMP_NONE`
(the trampoline field-access step and its recursive fallback share the path,
gated to direct discard RHS contexts via `lowerNodeIsDirectDiscardRhs`);
non-discard value positions such as `x = h.sub;` retain rejection (`rc=2`,
0 `.c`, `error[3042]`); `_ = a;` for a module-scope alias remains warning-free.
This is an explicit,
documented Z98 divergence from Zig 0.17.1, which rejects `_ = h.sub;`; the
frozen `repro/mi_matrix/module_as_value` fixture remains unchanged `OK`
(5 `.c`, 1× `warning[3023]`, gcc/run rc 0), with **0 frozen-1124 class
movers**.

Closure probes (both modes): `d19_module_type_values_xmod/main.zig` check/dump
rc 0, 5 `.c`, 0 warnings, build/run rc 0; `probe_module_value.zig` check/dump
rc 0, 5 `.c`, 1× `warning[3023]`, 0 `error[3042]`, build/run rc 0;
`probe_address_of_module.zig` and `probe_type_value.zig` check/dump rc 2, 0
`.c`, 1× `error[3000]`; `probe_bad_member.zig` check/dump rc 2, 0 `.c`, 1×
`error[3060]`. Legal module-scope alias controls compile/build/run with no
alias storage; module-scope `var` controls reject 1× `error[3000]`. Stdlib pin
stays 478, 8 emission pins unchanged, `module_value_*` and conditional-`@import`
fixtures unchanged, `gate_compiler_defects.sh` carries D19 accept/warn/reject
rows, and `gate_lower_depth.sh` / `gate_warn_clean.sh` /
`gate_module_member_diag.sh` pass.

**Accepted residual (2A, D19/F7c).** `semanticAnalyzerExprIsTypeValue`
(`sf/src/semantic_analyzer.zig:7746-7756`) has a fixed 8-parenthesis cap
(`guard < 8`). Eight or more parenthesis pairs around named type values
(`i32`, an alias, or `module.T`) bypass type-value detection and can pass
check/dump and emit invalid C (`zT_0 = i32;`). Affected sites include discard,
ordinary assignment, return, direct/fn-value call arguments, and module-scope
initializers. The parser permits up to 11 top-level parenthesis pairs (10 in
call arguments). This is an accepted documented residual and follow-up, not
fixed under the F plan; D19 closure provenance above is preserved.

---


## D20 — Sema error cascades only partially suppressed

**Status:** CLOSED (2026-12-16, D20/F2
`fix(sema): make initializer error mark search iterative`; self-host fixed point
`3b5b0637f362ff3a290fe8c540384a9b`; ID preserved; historical partial-fix
provenance retained below).

Task 3b-C (`f9886640 fix(sema): suppress dependent diagnostics after a level-0
error`) added `semaInitializerReportedError` (`sf/src/semantic_analyzer.zig`)
and the read-only mark query `diagnosticCollectorNodeWasMarked`
(`sf/src/diagnostics.zig`). The `decl_type == TYPE_VOID` check skips
`error[3000] cannot declare variable of type void` only when the initializer
subtree carries a `diagnosticCollectorMarkNodeOnce` mark from a level-0
diagnostic. The historical walk used kind-guarded `child_0`/`child_1` and
extras recursively, with a depth limit of 8; genuine void initializers have no
mark and still diagnose. That depth-8 fence left deep parenthesized
missing-member declarations (deep9+) cascading to `error[3000]`.

**D20/F2 root fix.** `semaInitializerReportedError(self, node_idx) bool`
(depth argument removed; sole caller updated) now uses an iterative
stack-first `[64]u32` worklist: push the initializer root, pop and test
`diagnosticCollectorNodeWasMarked` with early true, push kind-guarded
`child_0`, `child_1`, and extra children, and return false only when the
worklist empties. There is no depth-exhausted false arm and no C-stack
recursion. Only a frontier beyond 64 grows via `semanticAnalyzerAllocCopyU32` /
`semanticAnalyzerGrowCapU32` backed by the existing expected-type stack arena
(`expected_type_stack_alloc`); normal error paths remain stack-only and never
borrow `stmt_work_items`. Mark production, diagnostic rules, D19 paths,
lowering, emission, and the independent parser expression cap (12) are unchanged.

**Durable repro:** `repro/compiler_defects/D20_void_cascade/`.

**R8/F2 mi_matrix repro:** `repro/mi_matrix/d20_void_cascade_xmod/`
(`main.zig` deep9, `simple.zig` control, `deep8.zig`/`deep10.zig`,
`genuine_void.zig`/`genuine_deep8.zig` controls, `helper.zig`, `NOTES.md`).
The committed repro uses the function-local form; the module-scope
parenthesized form did not cascade on the earlier compiler. Historical v179
baseline and post-F2 GREEN diagnostics are recorded in `NOTES.md`.

**Verified post-F2 behavior (`-ffast` and `-fsafe`, `--check` and
`--dump-c89` agree; all rc=2, 0 `.c`, empty stdout):**

- `main.zig` (deep9), `deep8.zig`, `deep10.zig`: exactly one `error[3060]`
  (`no field or member function named 'nope' in module`) and no `error[3000]`.
- `simple.zig`: unchanged single `error[3060]`, no `error[3000]`.
- `genuine_void.zig`: one `error[3060]` plus one genuine `error[3000]`
  (suppression does not over-reach; an unrelated mark outside the initializer
  subtree cannot hide the genuine declaration diagnostic).
- `genuine_deep8.zig` (pure deep genuine-only control, no missing-member mark):
  0 `error[3060]` and one genuine `error[3000]` retained.

`scripts/compiler/gate_module_member_diag.sh` PASS covers the 5×`3060` reject,
combined genuine `3000`, deep8/genuine-deep8, and the valid module-member
emit/build/run control. Adjacent `var_declared_void` and `euvoid_val_catch`
retain `error[3000]` with 0 `.c`. Other `TYPE_VOID`-returning rejects were not
audited by Task 3b-C or D20/F2 and are not claimed fixed.

**Workaround.** None needed for the fixed deep-cascade shape; continue to fix
the missing member name when a member is absent.

---

## D21 — Current-source 0.15.2 references are stale (vs 0.17.1)

**Status:** OPEN (documentation debt).

**Durable repro:** `repro/compiler_defects/D21_oracle_ref_staleness/`.

**R9 mi_matrix doc-only probe:** `repro/mi_matrix/d21_oracle_ref_xmod/NOTES.md`
(documentation-only check contract; no runtime entry; current `check.sh` rc 1,
`stale 0.15.2 references: 148`).

The recorded parity oracle is **Zig 0.17.1** (D16 / Task 9j; archive
`sha256 3581863e…` in
`repro/mi_matrix/known_excluded/d15_parity/results/compilers.txt`; binary
`sha256 58959f01…` in
`repro/mi_matrix/known_excluded/d15_assignment_void/results/compilers.txt`, also
`repro/mi_matrix/known_excluded/d15_31_diff/compilers.txt`). Current source
comments/docs still contain **0.15.2** references, mostly describing behavior
rather than naming the oracle.

**Measured (Task 3b-D, 2026-11-17).**
`grep -rn '0\.15\.2' sf/src sf/docs/tech_docs docs/reference docs/sf | wc -l`
→ **131** occurrences (an earlier count of 95 is stale): `sf/src` 54,
`sf/docs/tech_docs` 34, `docs/reference` 26, `docs/sf` 17. The same
`grep -rn '0\.17\.1'` over those paths → 0.

**Impact.** Comments such as those in `sf/src/type_resolver.zig` and
`sf/src/c89_emit.zig` describe behavior as "Zig 0.15.2", which no longer names
the oracle used by the parity probes. No runtime behavior depends on the label.

**Policy.** Treat Zig 0.17.1 as authoritative for parity evidence. Do not bulk
rewrite comments/docs here: this task is doc-only for this ledger. Historical
`docs/superpowers/plans|specs` and `repro/` stay frozen.

**Workaround.** Cite the 0.17.1 oracle hashes for parity claims; treat 0.15.2
strings in current-source comments as stale metadata pending a separate
cleanup.

## D22 — OpenWatcom bare/cdecl function-pointer types are not cdecl

**Status:** CLOSED on emitted C (2026-12-03, F6 Task 13; ID preserved). Bare and
`cdecl` function-pointer typedefs now carry the explicit `Z98_CDECL` token
(`__attribute__((cdecl))` on Win32 gcc, `__cdecl` on MSVC/Watcom, empty off
Windows); explicit `stdcall` typedefs are byte-identical. Durable D22 prints `5`
and pins the emitted `(Z98_CDECL *…)` typedef. Operator OWC 1.9 hardware
evidence is still pending (Wine is supporting evidence only); history below is
the pre-fix record.
**Backend:** OpenWatcom 1.9 (Win32).

**Durable repro:** `repro/compiler_defects/D22_owc_bare_fnptr/`.

A bare function-pointer type (no explicit calling convention) is not treated as
cdecl on OpenWatcom, so indirect calls through such a pointer use the wrong
convention. The z9gb workaround shipped in `1cb44c39`: machine-code entry
points and helpers use `extern "stdcall"`, `Z98_STDCALL`-qualified
function-pointer typedefs, and callee-clean glue (`ret 4`). The general
bare/cdecl case remains unfixed; any parity fix is separately authorized.

---

## D23 — MinGW GCC 3.4.2 traps incompatible Win32 function-pointer casts

**Status:** CLOSED on emitted C (2026-12-03, F7 Task 14 + F8 Task 14c; ID
preserved). A header-visible mapped stdcall extern is now called directly (no
incompatible cast); a header-less/unmapped call keeps its cast, and an unrelated
include is gated never to enable the direct path. The `*_os` aliases map to
`net_prelude.h`, not bare `winsock.h`. Operator MinGW GCC 3.4.2/P4 evidence
(no `int $5`) is still pending; history below is the pre-fix record.

**Backend:** MinGW GCC 3.4.2 (mingw-special), Win32, Pentium 4 / Win98.

**Durable repro:** `repro/compiler_defects/D23_mingw_fnptr_cast/`.

**Root cause.** The emitted C calls Win32 imports through a cast to a
mismatched function-pointer type:

```c
zT_47 = ((zT_04A29DB2_FS_void__unsigned_c)CreateFileA)(...);
zT_24 = ((zT_4E5CC50D_FS_int_void__unsign)ReadFile)(...);
zT_24 = ((zT_4E5CC50D_FS_int_void__unsign)WriteFile)(...);
zT_38 = ((zT_4D39C164_FS_int_unsigned_cha)MoveFileA)(...);
```

GCC warns `function called through a non-compatible type`. GCC 3.4.2
replaces the call with `int $5`; the call disappears. Modern GCC warns but
still emits the call. `CloseHandle` is already emitted as a direct
`call _CloseHandle@4` and never traps. This is UB in the emitted C, not a
control-flow or block-layout problem.

**Evidence.**

- All 20 control-flow shapes (while/do/for/goto/if-else/switch/out-param/
  helper/separate TU) still had 8 `int $5` and no
  `CreateFileA`/`ReadFile`/`WriteFile`.
- Bool-lift shape 21 and bool+goto shape 23: 8 `int $5`, no calls.
- Direct-call shape 22: 4 `int $5`; `CreateFileA`, `ReadFile`, `WriteFile`,
  `MoveFileA` each present as direct `call _CreateFileA@28`,
  `_ReadFile@20`, `_WriteFile@20`, `_MoveFileA@8`.
- The remaining four traps are `exists` (`GetFileAttributesA`), `remove`
  (`DeleteFileA`), `openDir` (`FindFirstFileA`), `readDir`
  (`FindNextFileA`) — outside z9gb's open/read/write/seek/size path.
- `-mno-stack-arg-probe`, `-fno-bounds-check`, O0/O1/O2/Os, and every
  control-flow shape did not help.
- Object-name collisions were ruled out: the final shape matrix used
  distinct files and explicit `-o`; all still trapped except shape 22.
- The `function called through a non-compatible type` warnings are present
  on the P4 build.

**Why.** `std_file_pal.zig` declares these imports `extern "stdcall"`;
`std_file.zig` calls `pal.CreateFileA` etc. The emitter chooses a generic
function-pointer typedef and emits the cast form. When the cast's prototype
is not the real stdcall prototype, GCC 3.4.2 treats the call as invalid and
emits the trap.

**Fix.** Emit direct extern calls for these imports (the path already used
for `CloseHandle`), or cast to the exact compatible stdcall prototype. Do
not chase control-flow shapes. The root `std_file_428B49AE.c` is now the
direct-call shape-22 source (MD5 `4bb81fd8d991772e6539f5c3f59166e8`), and
`build_mingw_full.bat` builds `prog.exe` for the P4.

**Why an emitter fix works, and what it should look like.** The cast is
deliberate: `emitCalleeExpr` (`sf/src/c89_emit.zig:2054`) wraps a stdcall
extern in the `FS_...` fn-pointer typedef to force the ABI when the C compiler
may not have a prototype; `emitFnPtrType` (`:1810`) builds that typedef from
the Z98 types. The bug is that those Z98 types are not the Win32 C types:
`u32` → `unsigned int` vs `DWORD` = `unsigned long`; `[*]const u8` →
`unsigned char*` vs `LPCSTR` = `const char*`; `[*]u8` → `unsigned char*` vs
`LPVOID` = `void*`; `*u32` → `unsigned int*` vs `LPDWORD` =
`unsigned long*`; `*void` vs `LPSECURITY_ATTRIBUTES`/`OVERLAPPED` struct
pointers. `CloseHandle` survives because `void*`/`i32` exactly match
`HANDLE`/`BOOL`; that is the proof.

The C backend does not need to know the prototype; it needs to know whether
the C compiler will see the header declaration. It already has that signal:
`moduleClosureHasCIncludes` (`c89_emit.zig:2240`) is used by
`emitExternDeclFor` (`:2206`) to decide whether to emit an extern declaration.
The fix should reuse a **precise** version of that signal at the call site:

1. Thread the call-site module id into `emitCalleeExpr`.
2. If the module closure includes the platform prelude/Windows header that
   declares the symbol, emit `name(args)` directly; the header's `WINAPI`
   stdcall prototype is authoritative for the C call.
3. Otherwise keep `((FS_x)name)(args)`; this preserves the stdcall ABI for
   header-less externs.
4. Do not use “has any `@cInclude`” blindly: a module can include `<stdio.h>`
   without `<windows.h>`. Restrict the direct-call path to the platform
   prelude/Windows include, or add a per-extern flag that says the header
   provides the prototype.
5. The Z98 extern declaration remains the source of truth for other backends;
   `@cInclude` is a C-backend hint, not a language dependency.

This fixes every Win32 import whose header is visible, including `std_os`,
DirectDraw/DirectSound/DirectInput. It avoids modeling every C struct pointer
in Z98 and keeps the C-specific decision in the C backend.

**Option 3 is complementary, not a substitute.** Z98 has `c_char` → `char`
(`type_registry.zig:546`; `*const c_char` → `char*`, `:594`) but no
`c_ulong`/`c_long`/`c_ushort`/`c_uint`/`c_int`/`c_void`. Adding scalar aliases
improves `DWORD`/`LPCSTR`/`LPDWORD` fidelity, but `LPSECURITY_ATTRIBUTES`,
`LPOVERLAPPED`, COM/DirectX struct pointers still need exact C type names;
`void*` is not compatible with a struct pointer. Matching those in Z98 would
need opaque structs with exact C typedef names or a `c_type("...")` escape
hatch — more C-specific, not more backend-neutral. Option 3 alone cannot make
the cast types match the headers.

**Fix validation.** Add a focused emitter test: a stdcall extern declared by
an `@cInclude`d platform header emits a direct call; the same extern without
the header still emits the cast. Then regenerate and run the full battery:
dump pins, compiler/std tests, all example gates, OWC and modern GCC, then the
P4 GCC 3.4.2 build (`build_mingw_full.bat`). The shape-22 C is the current
diagnostic/workaround, not the shipping fix.

**Scope.** The other P4 object-scan counts (`std_os` 10, `std_dsound_pal` 9,
`std_ddraw_pal` 8, `cache` 3, `std_time` 2, `std_dinput_pal` 2, `std_io` 1,
`input_config` 1, `emu` 1) include other indirect casts. z9gb's headless
open/read/write path is clean with the direct `std_file`; the full windowed
showcase still needs the global emitter fix, or the same direct-call edit in
those modules.

**Not this defect.** Block dropping after `return`, stack probe, bounds
check, optimization level, and basename collisions were all tested and ruled
out.

---

## D24 — Untyped nested array literal of structs is zero-filled as int (invalid C / silent drop)

**Status:** CLOSED for the observed field materialization (2026-12-03, F3 Task
10; ID preserved). Sema now applies the expected array element type before
runtime lowering, so the durable field fixture (`run|3`) and typed/scalar rows
materialize correctly. The wording is narrowed at closure: only the observed
runtime untyped nested field literal whose elements come from helper calls /
named constants was affected; fully comptime module constants already worked,
and this closure does **not** claim every untyped field literal was zero-filled.
String-literal→slice element coercion is a separate open defect, **D30**, not
part of this closure. History below is the pre-fix record.

**Durable repro:** `repro/compiler_defects/D24_untyped_nested_array_literal/`.

**Symptom.** A struct field of array-of-struct type initialised with an untyped
nested array literal (`.cost = .{ slot(...), ... }`) dumps cleanly
(`-ffast --output-dir` rc=0) but the emitted C does not materialise the rows:
the module initializer builds a tuple temporary, discards it
(`(void)zT_1.cost;`), then zero-fills the field with a scalar
(`zT_1.cost[_j] = 0;`). For struct elements that is invalid C
(`incompatible types when assigning to type 'CostSlot' from type 'int'`); for
an element type that accepts scalar `0`, the same zero-fill would compile and
silently drop the rows (that variant was not separately probed). The observed
trigger is the runtime nested field literal whose elements come from helper
calls / named constants; fully comptime module constants already materialize
correctly and are not part of this defect.

**Minimal repro (Zig source shape).**

```zig
const CostSlot = struct { kind: i32, amt: i32 };
const ToolRow = struct { id: i32, cost: [3]CostSlot };

fn slot(kind: i32, amt: i32) CostSlot {
    return CostSlot{ .kind = kind, .amt = amt };
}
const NONE_SLOT = CostSlot{ .kind = 0, .amt = 0 };

pub const TOOLS = [_]ToolRow{
    .{ .id = 1, .cost = .{ slot(2, 3), NONE_SLOT, NONE_SLOT } }, // untyped: broken
};
pub const TOOLS_TYPED = [_]ToolRow{
    .{ .id = 1, .cost = [3]CostSlot{ slot(2, 3), NONE_SLOT, NONE_SLOT } }, // control
};
```

Command:
`/tmp/seed151_build/zig1_5_clean -ffast --output-dir /tmp/d24_probe/out /tmp/d24_probe/main.zig`
→ dump rc=0; then
`sh /tmp/d24_probe/out/build_target.sh linux /tmp/d24_probe/out/prog`
→ build rc=1:

```text
main_3DF5832C.c: In function 'zF_780653D2___module_init':
main_3DF5832C.c:127:25: error: incompatible types when assigning to type 'zT_5F22A424_CostSlot' from type 'int'
  127 |         zT_1.cost[_j] = 0;
```

plus `warning: variable 'zT_00790750_Tup_564 zT_4' set but not used` for the
discarded tuple. The explicit-type control emits an array temporary and a byte
copy instead (`zT_19` / `memcpy`-style loop) and compiles.

**Classification.** Lowering of an untyped nested array literal whose elements
come from helper calls / named constants (the observed trigger) produces a
tuple expression plus a scalar zero-fill of the array field, instead of
materialising the array. With an explicit element type the same values lower
correctly. Observed on seed v151 (md5 `a2fc81055dc1cb7a67099fe3934d22ee`),
found during Undersanded M5 Task 0 while authoring `tables_t1.zig`.

**Scope / impact.** No `sf/src` table uses untyped nested array literals, so
the shipped std surface is unaffected. In-repo workaround is effective: every
table row array carries an explicit element type
(`examples/z98/undersanded/tables_t1.zig:182+`, e.g. `[3]CostSlot{...}`), and
the content/tier gates keep it pinned. At closure the affected surface is the
observed runtime field-literal shape (struct elements: invalid C; scalar
elements: silently zeroed rows); fully comptime module constants were already
correct. String-literal→slice element coercion remains open as D30.

**Workaround.** Annotate the nested literal: `[N]T{ ... }` (the shipped tables
form).

**Evidence.** Probe `/tmp/d24_probe/main.zig` (repo-external; re-verified
2026-11-19 with seed v151). Generated `out/main_3DF5832C.c` module-init region
shows the discarded tuple and `zT_1.cost[_j] = 0;`. Discovery record:
`/tmp/undersanded-m5-ledger-final.md:50` (ruling R14).

**Note.** Doc-only. Emitting the tuple copy for untyped nested literals (or
rejecting the form with a diagnostic) is separately authorized.

---

## D25 — Returning a fixed-size array emits a C function returning an array

**Status:** CLOSED (2026-12-03, F2/F2a Task 9/9a; ID preserved; extended by
Task 18/F9 for v155 and kept generalized by F10/F11 for v156). Fixed-size array
returns use the hidden result-parameter transport; the durable D25 fixture
prints `2 6` and the out-param control is unchanged. F9 generalized the same
transport to field/deref returns, array parameters and call arguments, nested
arrays, and async stores; F10/F11 extended the shared array-copy sink family
(D31) without rebaselining D25. F2's original shapes were correct and are
unchanged. History below is the pre-fix record.

**Durable repro:** `repro/compiler_defects/D25_fixed_array_return/`.

**Symptom.** A function with return type `[N]T` dumps cleanly
(`-ffast --output-dir` rc=0) but the emitted C is invalid: the prototype is a
C function returning an array type, and the call site assigns to an array.
gcc rejects both.

**Minimal repro (Zig source shape).**

```zig
const MaterialAmt = struct { kind: i32, amt: i32 };

fn costRow() [3]MaterialAmt {
    var out: [3]MaterialAmt = [3]MaterialAmt{
        .{ .kind = 1, .amt = 2 },
        .{ .kind = 3, .amt = 4 },
        .{ .kind = 5, .amt = 6 },
    };
    return out;
}

pub fn main() void {
    var row: [3]MaterialAmt = costRow();
    ...
}
```

Command: seed v151
`-ffast --output-dir /tmp/d25_probe/out /tmp/d25_probe/main.zig` → dump rc=0;
then `sh /tmp/d25_probe/out/build_target.sh linux /tmp/d25_probe/out/prog`
→ build rc=1:

```text
main_3DF5832C.h:10:33: error: 'zF_EAC2F6BC_costRow' declared as function returning an array
main_3DF5832C.c:3:33: error: 'zF_EAC2F6BC_costRow' declared as function returning an array
main_3DF5832C.c:55:12: warning: returning 'zT_7974CA2A_MaterialAmt *' from a function with return type 'int' makes integer from pointer without a cast
main_3DF5832C.c:73:10: error: assignment to expression with array type
   73 |     zT_1 = zF_EAC2F6BC_costRow();
```

**Classification.** C cannot return or assign arrays by value, so an
array-typed return must be lowered structurally (out-param, hidden result
pointer, or copy into a caller slot). The emitter instead uses the array
typedef as the C function's return type, making both the prototype and the
call site invalid. Same C-level root as D17 (`?[N]T` optional payload copy) but
a distinct surface: D17 covers optional-array unwrapping; this covers a plain
fixed-array return and call-site assignment.

**Scope / impact.** No `sf/src` function returns a fixed array, so the shipped
std surface is unaffected. Found while adding `economy.upgradeCost`
(Undersanded M5 Task 1). Shipped workaround is
`upgradeCost(axis, tier, out: *[3]MaterialAmt) void`
(`examples/z98/undersanded/economy.zig:62`) with every call site and test on
the out-param form. D17 already blocks the optional variant.

**Workaround.** Return via out-param (`*[N]T`) or a struct wrapper; shipped
out-param.

**Evidence.** Probe `/tmp/d25_probe/main.zig` (repo-external; re-verified
2026-11-19 with seed v151). Generated `out/main_3DF5832C.h` / `.c` lines above.
Discovery record: `/tmp/undersanded-m5-ledger-final.md:51` (ruling R15).

**Note.** Doc-only. Structural array-return emission (or a reject diagnostic)
is separately authorized; a D17 fix, if taken, should cover both surfaces.

---

## D26 — Cross-module function alias (`pub const f = sub.f`) emits invalid C with an empty function typedef

**Status:** CLOSED (2026-12-03, F4 Task 11; ID preserved). Cross-module function
values are now typed as function pointers with a real typedef body; the durable
D26 fixture builds and runs with empty stdout. The same-module extern-bodied
alias was a distinct defect and is recorded separately as **F4b** (closed by
Task 11a), not part of this D26 closure. History below is the pre-fix record.

**Durable repro:** `repro/compiler_defects/D26_cross_module_fn_alias/`.

**Symptom.** A module-level const bound to a function imported from another
module type-checks and dumps, but the generated C declares an empty function
typedef and an invalid const initializer, so the C build fails. Value and
array aliases are unaffected; only function values hit this.

**Minimal repro.**
```zig
// sub/sub.zig
pub fn ping() void {}

// alias.zig
const sub = @import("sub/sub.zig");
pub const ping_alias = sub.ping;
pub fn main() void { ping_alias(); }
```
```sh
/tmp/seed151_build/zig1_5_clean -ffast --output-dir o_alias alias.zig   # rc 0
sh o_alias/build_target.sh linux o_alias/alias                        # rc 1
```

Emitted C:
```c
/* zig_special_types.h:19-21 — guard emitted, typedef BODY missing */
#ifndef ZIG_FNPTR_zT_9EF551F0_FN_void
#define ZIG_FNPTR_zT_9EF551F0_FN_void
#endif

/* alias_<hash>.h:12 */
extern zT_9EF551F0_FN_void const zG_D44F5D4E_ping_alias;

/* alias_<hash>.c:2 */
zT_9EF551F0_FN_void const zG_D44F5D4E_ping_alias = (zT_9EF551F0_FN_void)zF_165DF089_ping;
```
gcc (first errors): `expected ';' before 'const'`, `type defaults to 'int'`,
then `expected ',' or ';' before 'zF_165DF089_ping'` at the cast.

**Classification.** const-init function values (`c89_emit.zig` `CIE_FN`, around
`:2903`) are typed as the by-value `fn_type`; the fn-pointer typedef body is
not emitted (only its `ZIG_FNPTR_…` guard), and the emitted cast uses that
non-existent function type instead of a function-pointer type. The declaration
also puts `const` after an invalid type spelling. Pre-existing D17/D19/D25
surfaces are different (optional arrays, module/type values, array returns).

**Scope / impact.** Compile-time only, no runtime risk. Blocks clean module
aliasing; workaround is trivial but forces boilerplate.

**Workaround (shipped).** Forwarding wrapper functions
(`pub fn f(a) R { return sub.f(a); }`). Undersanded M9 hubs use them
(`fight.zig:21-98`, `data.zig:30-121`, `persist.zig:42-85`,
`render_term.zig:37-65`); values/arrays still alias directly
(`creatures_t1.zig:13-39`).

**Evidence.** Probes `/tmp/m9def/{sub/sub.zig,alias.zig}` and generated C
under `/tmp/m9def/o_alias/`; discovery in
`.superpowers/sdd/2026-11-12-undersanded-m09-pixel-tier-plan/task-9-report.md:36-39`.

---

## D27 — `[ROW_MAX]T` array-length const workaround (closed: not reproduced)

**Status:** Closed — not a compiler defect (2026-11-20, seed v151).

**Reported symptom.** The kv scanner allegedly had to use literal `[80]`
instead of `[ROW_MAX]` in `parseRowKV`'s parameter and local
(`data_scan.zig:77/:81`) because `[ROW_MAX]RowField` "generated errors".

**Re-check.** Replaced both sites with `[ROW_MAX]`; `data_test` compiled
`-fsafe -W -osl` rc 0, and the generated C was correct:
`zT_F02D80A2_Arr_zT_4C1EEE25_Row*` (pointer to the array typedef). Minimal
probes also compile cleanly: same-module `[N]T` param/local, cross-module
`[m.N]T`, and array value copy/assignment (`a: [N]T = src; dst = a;`), each
dump rc 0 + build rc 0.

**Conclusion.** No compiler defect found; the `[80]` literals are unnecessary
(source of the "magic 80" smell) and can be replaced with `ROW_MAX` as
cleanup. If the original failing form reappears, record the exact snippet and
gcc diagnostic before opening a numbered defect.

**Evidence.** `/tmp/m9def/{arr_same.zig,arr_cross.zig,arr_copy.zig}` and
`/tmp/m9def/o_rowmax/` (compiled with the two `[ROW_MAX]` edits applied to a
temporary checkout, then reverted).

---

## D28 — Zero-length array const emits an empty C initializer (`{  }`)

**Status:** CLOSED on emitted C (2026-12-03, F5 Task 12; ID preserved). A
zero-length array const now emits a valid `{ 0 }` / `{ { 0 } }` initializer
under the existing `[1]` clamp with logical length 0 preserved; the durable D28
fixture emits no `{  }` and prints `0`. Operator OWC 1.9 evidence (the original
`Initializer list cannot be empty` rejection) is still pending; history below is
the pre-fix record.

**Durable repro:** `repro/mi_matrix/zero_len_array_init_xmod/`.

**Symptom.** A zero-length array const is lowered to a C array typedef of
length **1**, but its initializer is emitted empty:

```zig
pub const EMPTY = [0]T{};
```
```c
/* zig_special_types.h */
typedef zT_..._T zT_..._Arr_zT_..._T[1];

/* <module>_<hash>.c */
zT_..._Arr_zT_..._T const zG_..._EMPTY = {  };
```

The generated type is `[1]` while the initializer has no elements. GCC/mingw
accepts the empty initializer (and zero-fills the one element) with a warning
or silently; OpenWatcom 1.9 rejects it:

```text
Error! Initializer list cannot be empty
```

This blocks the OWC 1.9 leg of the M16 hardware kit (Undersanded).

**Minimal repro.**
```zig
const std = @import("std");

const Row = struct { a: i32, b: i32 };
const EMPTY = [0]Row{};

pub fn main() void {
    std.io.printInt(@intCast(i32, EMPTY.len));
    std.io.writeByte('\n');
}
```
```sh
/tmp/seed151_build/zig1_5_clean -ffast --output-dir /tmp/d28probe/out /tmp/d28probe/main.zig
sh /tmp/d28probe/out/build_target.sh linux /tmp/d28probe/out/prog   # rc 0 on GCC
```
Generated C line (`/tmp/d28probe/out/main_FC98C400.c:2`):
```c
zT_356D5354_Arr_zT_A698B51B_Row const zG_0F47254E_EMPTY = {  };
```
with `typedef zT_A698B51B_Row zT_356D5354_Arr_zT_A698B51B_Row[1];`
(`/tmp/d28probe/out/zig_special_types.h:1136`).

**Evidence.** Probe `/tmp/d28probe/{main.zig,dump.log,build.log,out/}` above.
Permanent mi_matrix fixture:
`repro/mi_matrix/zero_len_array_init_xmod/` (`main.zig`, `expected.rc` 0,
`expected.txt` `0\n`, `NOTES.md`). The fixture builds and runs green under
GCC/mingw while its generated C still contains the empty initializer.

**Scope.** Compile-time only; no runtime effect on GCC/mingw (the `[1]`
zero-fill keeps `.len == 0` for the slice consumers). In Undersanded it appears
in the generated `fallback_rows.zig` (`EMPTY` / `ENCOUNTERS`) and is consumed by
`fallback_rows.zig` / `tables_t1.zig`. The OWC gate is the only affected build.

**Workaround (example-only).** Do not emit a zero-length const initializer:
emit one explicit zero row and slice it to length zero:

```zig
pub const EMPTY = [1]def.EncounterRow{ def.EncounterRow{ .def_index = 0, .weight = 0 } };
// empty slices:
EMPTY[0..0]
```

`examples/z98/undersanded/fallback_emit.zig` emits this form and
`tables_t1.zig` returns `EMPTY[0..0]`; `fallback_rows.zig` is regenerated with
`undtool --emit-fallback`. No gameplay/data/save/RNG/phase behaviour changes.
This was the example-only pre-F5 workaround for the then-open compiler emission defect (now CLOSED on emitted C, F5 Task 12).

---

## D29 — Hidden array-result parameter collides with an exported/visible C name

**Status:** CLOSED (2026-12-16, D29/F5 `fix(c89): reserve Z98_ array result name
and reject conflicts`; self-host fixed point
`66498e65434d59f876cf01939c3bb45a`). Historical OPEN record: deferred at Task
14c, confirmed 2026-12-03 with the post-F6/F7 compiler (md5
`be22f972353a327c3eee0f36f9d32d45`), and still open at v156 (F10/F11 made no
hidden-name or export-ABI change).

**Historical failure mode before D29/F5.** The I9 durable
`d29_hidden_name_field.zig` fixture failed at runtime (`run=133`, the
hidden-name collision panic), and the R5 canonical fixture silently printed
pointer-derived garbage instead of `7 2 8`. **Durable repro:**
`repro/compiler_defects/I8_hidden_name_exported_collision/` and
`repro/mi_matrix/d29_hidden_name_exported_xmod/`.

**Symptom (pre-fix).** An internal function returning a plain fixed-size array
used a hidden C result parameter literally spelled `zT_array_result`. If the
program also emitted a C-visible identifier with the same spelling (for example
an `export var`), the hidden parameter shadowed the global inside the function
body. The program compiled with only pointer-conversion warnings and silently
printed garbage instead of the expected value.

**Minimal repro.**

```zig
const std = @import("std");

export var zT_array_result: i32 = 7;

fn makeRow(x: i32) [3]i32 {
    var out: [3]i32 = [3]i32{ zT_array_result, x, zT_array_result + 1 };
    return out;
}

pub fn main() void {
    var r: [3]i32 = makeRow(2);
    std.io.printInt(r[0]);
    std.io.write(" ");
    std.io.printInt(r[1]);
    std.io.write(" ");
    std.io.printInt(r[2]);
    std.io.write("\n");
}
```

**Historical generated C (pre-fix).** In `main_6EC195B2.c:2,4`:

```c
int zT_array_result;
void zF_9EF0EB1D_makeRow(zT_A8BEA500_Arr_int_3 *zT_array_result, int x) {
    ...
    zT_2[zT_4] = zT_array_result;      /* hidden pointer, not the global */
    zT_8 = zT_array_result + zT_7;    /* pointer arithmetic, not 8 */
```

Observed stdout was pointer-derived garbage (for example
`-6425364 2 -6425352`) where `7 2 8` is expected; the garbage varied by
run/ASLR, but the shadowing was deterministic.

**D29/F5 fix (operator-approved Option H2).** All four hidden array-result
literal sites in `sf/src/c89_emit.zig` — definition signature, `.ret_void`,
`.ret`, and `.tail_call` — now spell `Z98_array_result`. Option H2 keeps strict
ISO C89 user-namespace legality, adds zero `name_mangler.zig` edits and zero
`__az_*` exemptions, and preserves all eight emission pins; DR3's recommended
H1/`__z98_array_result` and general `__` mangling are not authorized.
Non-exported locals, parameters, fields, and members beginning `Z98_` already
go through `isRuntimeReservedName` and are remangled (`Z98_array_result` emits
as `z_Z98_array_result`). Accepted `export` and `extern` symbols stay
ABI-exact: `semanticAnalyzerGateReservedCName` in
`sf/src/semantic_analyzer.zig` rejects module- and block-scope `export`/`extern`
declarations whose name starts with `Z98_` with a marked level-0
`error[3000]` and exact messages
`exported symbol name '<name>' uses compiler-reserved 'Z98_' prefix` /
`extern symbol name '<name>' uses compiler-reserved 'Z98_' prefix`. The gate is
invoked from the module declaration loop in `sf/src/main.zig` and from the
statement walker for `var_decl` plus a new `AstKind.fn_decl` branch. General
`__*` externs such as `extern "c" fn __errno_location() *i32` remain accepted
and ABI-exact; H2 adds no `__` mangling or rejection.

**D29/F5 verification.** Both `-ffast` and `-fsafe`: canonical `expected.txt`
`7 2 8\n`, rc 0, 0 warnings, `run_fixtures.sh` PASS and `run_crypto_safe.sh`
PASS; emitted C contains `int zT_array_result;` plus hidden
`... *Z98_array_result`/`(*Z98_array_result)` and same-type tail forward
`pass(Z98_array_result, ...)`, with no old hidden spelling in D25/tail output.
All ten reserved probes under
`repro/mi_matrix/d29_hidden_name_exported_xmod/regress/` reject at check and
dump with rc 2, 0 `.c`, exactly one `error[3000]` and exact message in both
modes (including block-scope `export fn`/`extern fn`); accepted
`regress/accepted_user_local_param.zig` (prints `5 6 7 41 42 43`, emitted
`z_Z98_array_result`) and `regress/accepted_export_zT_array_result.zig` (prints
`7 2 8`, emitted `int zT_array_result;`) pass both modes warning-clean.
`I8_hidden_name_exported_collision` and I9 `d29_hidden_name_field` are green,
`F2_array_transport/array_result_name_collision.zig` stays `5 6 7`,
`F2_exported`/`F2_extern` stay fail-closed, and `extern __errno_location` plus
`test_name_mangle_bin` controls are unchanged. Fixed point
`66498e65434d59f876cf01939c3bb45a` closes `hop1 == hop2 == hop3`; gates pass
(`gate_compiler_defects.sh` OK, `gate_lower_depth.sh` 8/8 pins unchanged and OK,
`gate_warn_clean.sh` OK, `check_emit_support.sh` 9/9, `verify_stdlib.sh` 478
PASS / 0 FAIL, corpus 1461 dirs / frozen-1124 0 movers / `expected_dirs.txt`
478 unchanged). See
`repro/mi_matrix/d29_hidden_name_exported_xmod/NOTES.md` and
`repro/mi_matrix/EXPECTED_FAIL.md`.

---

## D30 — String-literal element cannot coerce to a slice in an untyped array literal

**Status:** CLOSED (2026-12-16, D30/F4 `fix(sema): record string-literal array
element slice coercion`; self-host fixed point
`c186ca9b9048b2b252cb8866e5a50277`, hop2 == hop3; ID preserved; historical
D24-closure/v179 provenance retained below).

**Durable repro:** `repro/mi_matrix/array_of_slices_literal_xmod/`.

**R6 mi_matrix durable repro (formalized in place):**
`repro/mi_matrix/array_of_slices_literal_xmod/` (historical check/dump rc 0;
gcc rc 1 `slice = unsigned char*`, runner `GCCFAIL`; GREEN
`alpha\r\n|beta\r\n`, rc 0; old bare-array-assignment symptom no longer
emitted on v179; ladder in `NOTES.md`).

**Symptom.** A runtime-lowered array literal whose direct elements are string
literals and whose expected element type is a slice (`[]const u8`) reached C
as raw pointers assigned into slice elements. The missing step was the
existing `array_to_slice` coercion record on the direct string child in both
array-literal resolvers (typed `array_init` and untyped `.{}` under a declared
`[N]T` expectation). D24's expected-element propagation and declared-array root
retyping were necessary but did not record a leaf coercion; const-init arrays
already worked through `const_init_eval`.

**Root cause and D30/F4 fix.** `recordStringLiteralArrayElemSliceCoercion` in
`sf/src/semantic_analyzer.zig` is called at the child-resolution boundaries of
`semanticAnalyzerResolveTupleLiteral` and `semanticAnalyzerResolveArrayInit`.
It records the existing `CoercionKind.array_to_slice` on a direct
`string_literal` child via `tryRecordCoercion` only when the expected element
type is a slice, the resolved child source is a pointer to a known `u8` array,
and the existing qualifier, assignability, and `classifyCoercion` checks
accept. The child's resolved `*const [N]u8` type is preserved so existing
lowering (`lowerExprCoerceResult` → `applyCoercion` → `.make_slice`) recovers
the real length. No parser, lowerer, emitter, const-init, or coercion
classification rule changed; bare-pointer conversion, explicit `@as`, and
generic element `materializeInto` are not added.

**Verified post-F4 behavior (both `-ffast` and `-fsafe`, 3x deterministic).**
Canonical and `regress/local_untyped.zig`, `typed_global.zig`,
`param_adjacent.zig`, `short_strings.zig` emit/gcc/build/run rc 0; canonical
and the first three print `alpha\r\n|beta\r\n` (14 bytes), short strings prints
`aa|bb\n`, rc 0. Emitted C carries real lengths 7/6 (alpha/beta) and 2/2
(aa/bb) with `.ptr`/`.len` slice stores and no pointer-to-slice assignment.
Adjacent positive, const-init, and qualifier/no-broadening controls are
byte-identical to the F3 compiler. Full corpus classify shows only
`repro/mi_matrix/array_of_slices_literal_xmod` moving `FAIL -> OK` (the single
authorized frozen-1124 mover); `expected_dirs.txt` stays 478, stdlib/crosscheck
478/478 with 10/10 crosscheck modules, eight pins unchanged, emit support
9/9, and all compiler gates pass.

**Historical symptom (seed v179).** An array literal whose elements are string
literals and whose expected element type is `[]const u8` stayed a
compile-time C FAIL (`slice = unsigned char*`) despite check/dump rc 0. The
coercion was already a separate typed-and-untyped gap before F3 and was recorded
independently at the D24 closure.

**Historical workaround.** Write an explicit element type plus an explicit
slice value, or use an array of pointers/structs and build slices explicitly.

---

## D31 — Array-copy sink family: C-adjusted array parameters copied the pointer object

**Status:** CLOSED (2026-12-04, F10 `af2b5460`, finalized by F11/Task 24b;
final compiler md5 `9b0f17fb245692bd4a93bc8008d4ef7c`; ID preserved).
Reproduced and inventoried by Task 19/R10, root-caused and frozen by I10,
implemented by F10, and extended by F11/Task 24b's pointer-to-array destination
coverage. All 20 legal-Zig corpus fixtures (`repro/mi_matrix/d31_*_xmod/`) and
the Z98-only off-corpus async row source now dump/build/run rc 0 with empty
stdout under the focused defect gate; forced-byte array-element copies replace
the former pointer-object copies and illegal C89 array assignments. Non-array
array-field sources now fail closed (`error[3043]`) instead of zero-filling.
History below is the pre-F10 record, with F10/F11 results in the table. Full
ladder, exact figures, emitted-C evidence, and corpus movement are in
`docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md`.

**Symptom (pre-F10).** F9 made the shared array-value copy helper source-form
aware (`arraySourceFormForTemp`/`emitArrayValueCopy`), but several legacy array
sinks still spelled the source as `&src` unconditionally. For a C-adjusted array
parameter (`[N]T` emitted as `T*`; `[N][M]T` emitted as `T (*)[M]`) `&src` was
the pointer object, not the array value. The result was either a silent wrong
copy (the field/index/global received pointer bytes plus adjacent stack bytes)
or an illegal C89 array assignment. The first wrong pass was the C89 emitter,
at `sf/src/c89_emit.zig:350-384` (`emitFieldAssign`), `:8081-8093`
(`.assign_field`), `:8095-8136` (`.assign_index`), `:8431-8505`
(`.store_field`), and the nested `.store_global` arm at `:8297-8327`, plus the
two lower representation-fact losses recorded by I10.

**Durable repros.** The 20 corpus fixtures are legal Zig 0.17 shapes; official
Zig 0.17.1 builds and runs them rc 0. The async row source is Z98-only and
off-corpus. `expected.rc`/`expected.txt` encode the desired green behavior. The
F10/F11 gate runs each fixture through dump, Linux build, and run.

| Subcase | Durable path | F10/F11 result |
|---|---|---|
| 1D array parameter -> struct field | `repro/mi_matrix/d31_array_param_to_field_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| nested array parameter -> struct field | `repro/mi_matrix/d31_nested_array_param_to_field_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| 1D array parameter -> indexed row | `repro/mi_matrix/d31_array_param_to_row_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| nested array parameter -> indexed row | `repro/mi_matrix/d31_nested_array_param_to_row_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| nested parameter -> pointer-to-struct field | `repro/mi_matrix/d31_array_param_to_ptr_field_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| nested parameter -> global | `repro/mi_matrix/d31_nested_array_param_to_global_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| row copy from nested parameter | `repro/mi_matrix/d31_array_param_row_copy_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| 1D parameter -> union payload | `repro/mi_matrix/d31_array_param_union_payload_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| 1D parameter -> local (control) | `repro/mi_matrix/d31_array_param_to_local_xmod/` | green, empty stdout |
| 1D parameter -> global (control) | `repro/mi_matrix/d31_array_param_to_global_xmod/` | green, empty stdout |
| by-value `for` over parameter (control) | `repro/mi_matrix/d31_array_param_for_value_xmod/` | green, empty stdout |
| 1D parameter -> optional field (control) | `repro/mi_matrix/d31_array_param_optional_field_xmod/` | green, empty stdout |
| stored-source row copy | `repro/mi_matrix/d31_stored_source_row_copy_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| stored-source union payload | `repro/mi_matrix/d31_stored_source_union_payload_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| stored-source nested `*S` field store | `repro/mi_matrix/d31_stored_source_nested_ptr_field_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| stored-source optional field (control) | `repro/mi_matrix/d31_stored_source_optional_field_xmod/` | green, empty stdout |
| stored-source controls | `repro/mi_matrix/d31_stored_source_controls_xmod/` | green, empty stdout |
| row sources: field/optional/tagged-union/global/indexed row/`*S`/`*[N]T`/return | `repro/mi_matrix/d31_row_sources_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| value struct field + untagged union store | `repro/mi_matrix/d31_value_union_stores_xmod/` | dump 0 / build 0 / run 0, empty stdout |
| pointer-to-array destinations: `p[0] = a` / `p.* = a` | `repro/mi_matrix/d31_ptr_array_destinations_xmod/` | dump 0 / build 0 / run 0, empty stdout; non-array tuple source fails closed (`error[3043]`) |
| async row source (Z98-only, off-corpus) | `repro/compiler_defects/D31_array_copy_sinks/async_row_source.zig` | dump 0 / build 0 / run 0, empty stdout |

Representative emitted C (F10/F11, from the durable fixtures):

```c
/* C-adjusted parameter -> field: source is `a`, not `&a` */
((unsigned char*)&zT_1.f)[_j] = ((unsigned char*)a)[_j];

/* C-adjusted parameter -> indexed row */
((unsigned char*)&zG_2A37B398_rows[zT_2])[_i] = ((unsigned char*)a)[_i];

/* nested parameter -> *S field: destination-sized forced-byte loop */
while (_j < sizeof(s->f)) {
    ((unsigned char*)&s->f)[_j] = ((unsigned char*)a)[_j];
}

/* 1D parameter -> union payload: destination-sized forced-byte loop */
while (_j < sizeof(zT_1.payload.f._0)) {
    ((unsigned char*)&zT_1.payload.f._0)[_j] = ((unsigned char*)a)[_j];
}
```

**Boundaries recorded by R10.** Local `.assign`, 1D `.store_global`, `.store`
through a pointer, `.wrap_optional`, hidden returns, `.load`/`.load_field`,
field/deref aggregation, and the by-value `for` item were already green before
F10 and remain green. F10 extends the same source-form/forced-byte policy to the
former union-payload, nested `.store_field`, nested `.store_global`,
`.assign_index`, `.assign_field`, `emitFieldAssign`, row-copy, and lower
return/tagged-union fact paths. Optional unwrap `.?` is a separate Z98 parse gap
(`error[2000]`), and the async store/load shape is Z98-only (not legal official
Zig 0.17), so neither was forced into the durable legal-Zig corpus; the async row
source is gated separately.

**Workaround (historical, pre-F10).** For the source-form-specific subcases
(basic field, indexed row, global, local, optional field), copying the parameter
into a stored local array first avoided the bug; stored union payload, nested
`*S` field store, and row-copy had no source-level avoidance. F10 removes the
need for this avoidance across the closed subcases. D31 is closed; any new
array-sink shape should be filed separately.

---

## D32 — app-local const shadows an imported module const during type resolution

**Status:** CLOSED (2026-12-16, F10a–F10d/D32; ID preserved). Was OPEN (parked
2026-12-04; no compiler fix authorized). Found while building `qrtool` on the
M1 trusted-base branch; app-side workaround used.

**Durable repro:** `repro/compiler_defects/D32_module_const_first_match/`.

**R1 mi_matrix durable repro:** `repro/mi_matrix/d32_module_const_shadow_xmod/`
(`main.zig` current RED `D32 main=2`, GREEN `D32 main=5`; `control.zig` `5`).

**Symptom.** An app-local constant with the same spelling as a constant in an
imported module changes the imported module’s compile-time type. In the repro,
`lib.zig` has `pub const MAX_CELLS: usize = 4` and `S.cells: [MAX_CELLS]u8`;
`main.zig` declares a local `const MAX_CELLS: usize = 1` and imports `lib`.
The compiler folds `lib.S.cells` to `[1]u8`, so `@sizeOf(lib.S)` prints `2`
instead of `5`. `control.zig`, with no local collision, prints `5`. Both
compile and run with rc 0, so this is a silent wrong-type/size bug.

**First wrong state.** `sf/src/type_resolver.zig:1198` (`evalConstIntFull`,
`ident_expr` arm) falls back to `symbolLookupAllModules`, which scans every
module symbol table and returns the first matching name without preferring the
constant’s owning module. The all-module first-match helper is
`sf/src/type_resolver.zig:1428`. Emitted C in the repro contains
`zT_BAAAF94F_Arr_unsigned_char_1 cells;` for the imported `S`.

**Workaround.** Use unique app-local spellings (for example `QRTOOL_MAX_CELLS`
instead of bare `MAX_CELLS`) so the app-local constant cannot shadow an imported
module’s constant. `qrtool` uses `QRTOOL_MAX_CELLS` for this reason; after the
D38 rename `QR_MAX_CELLS` belongs to `std_qr`.

**Possible fix (not authorized).** Resolve bare constants in the owning module
first, and only then use the all-module fallback; alternatively require module
qualification when the name is ambiguous. Needs a compiler plan and full
compiler battery.

**F10a–F10d closure (2026-12-16).** Type-evaluator LBPE in `type_resolver.zig`:
`TypeResolveEnv` gains `local_binding_names`/`local_binding_count`;
`evalConstIntFull` resolves local const → local runtime binding decline →
owning module only, fails closed on `MODULE_ID_NONE`, and evaluates module
declaration initializers under a declaration-owner child env with caller local
scopes cleared; `symbolLookupAllModules` is deleted; `evalConstModuleOfExpr` is
iterative `[16]u32` with intermediate `pub` visibility checks;
`populateTypePayload` receives the owning module id. `d32_module_const_shadow_xmod`
passes both modes (`D32 main=5\n`, `control.zig` `5\n`, emitted C `[4]`),
legacy `D32_module_const_first_match` passes, and
`regress/d32_foreign_same_name_control.zig` prints `5 2`. Eleven non-frozen
`examples/z98` modules with same-name cross-module const leakage were fixed
under F10a (authorized movers; 0 frozen-1124 movers). Self-host fixed point
`2981cae618af0969d0543e84e7c3ff75`, hop2 == hop3. No emitter/mangler or
out-of-scope type-name/module-alias scan edits.

---

## D33 — `@intCast` binds a same-named parameter to an imported module const

**Status:** CLOSED (2026-12-16, F10a–F10d/D33; ID preserved). Was OPEN
(2026-12-07, seed v165; no compiler fix authorized). Found while implementing
the `z98view` 2,000,000-pixel app cap; a stdlib parameter-rename workaround was
used and shipped in seed v166.

**Durable repro:** `repro/mi_matrix/d33_intcast_param_shadow_xmod/`
(current RED `D33=0`, GREEN `D33=1`).

**Symptom.** A function parameter named `max_pixels` is ignored when the same
function imports a module with `pub const max_pixels`. Inside
`@intCast(i64, max_pixels)` the compiler resolves the identifier to the imported
module constant (`std_image.max_pixels = 4_000_000`), not the parameter, and
emits the parameter as `(void)max_pixels;`. The passed cap is silently discarded.
Affected frozen-v165 source lines:
`sf/src/std_bmp.zig:194`, `sf/src/std_png.zig:171`, `sf/src/std_gif.zig:399`,
`sf/src/std_tga.zig:204`, `sf/src/std_pnm.zig:111`. The imported constant is
`sf/src/std_image.zig:28` (`pub const max_pixels: i32 = 4000000;`).

**Minimal two-module repro** (transient under `/tmp`, not committed):

```zig
// scope_other.zig
pub const max_pixels: i32 = 4000000;
pub const Image = struct { w: i32 };
// scope_mid.zig
const o = @import("scope_other.zig");
const Image = o.Image;
pub fn f(src: []const u8, max_pixels: i32) i32 {
    _ = src;
    _ = Image{ .w = 1 };
    const npix: i64 = 7;
    if (npix > @intCast(i64, max_pixels)) return 1;
    return 0;
}
// main calls f("x", 5): expected 1 (7 > 5); actual returned value is 0.
```

Emitted C from the repro:

```c
int Z98_CDECL zF_..._f(..., int max_pixels) {
    (void)max_pixels;                                  /* parameter dropped */
    if ((unsigned char)(npix > (zT_...i64)(4000000)))  /* module const used */
```

With a different imported constant name (`pub const foo`) the same function
emits `(zT_...i64)max_pixels` and returns 1; the name collision is the trigger.
Expected result 1 vs actual 0.

**Root cause.** Identifier resolution in the `@intCast` operand prefers the
imported module's public constant over the same-named local parameter. The
parameter is then considered unused and emitted as a void cast. This is a
name-resolution defect, not a codec defect: the same five decoders honor a
differently named cap (`max_px`). `std_jpeg` is unaffected because it stores the
cap in `d.max_pixels` and tests `d.max_pixels` (`sf/src/std_jpeg.zig:521`).

**Impact.** In frozen v165 the BMP/PNG/GIF/TGA/PNM decoders ignore every caller
cap and always use the 4,000,000 library constant. The M3 apps pass
`max_pixels = 2_000_000` to bound memory; that 2M app cap was ineffective for
these five formats (JPEG was safe). Existing stdlib fixtures passed the 4M cap,
so they never exposed it.

**Workaround.** Rename the parameter to `max_px` in the five decoders and keep
`@intCast(i64, max_px)`. Caller signatures and types are unchanged; the
4,000,000 library constant and all other logic are untouched. Shipped as
`fix(std): avoid D33 decoder cap shadowing` and rotated into seed v166. Avoid
naming a parameter or local the same as an imported public constant used in
`@intCast` until the compiler is fixed.

**Possible fix (not authorized).** In expression name resolution (at minimum the
`@intCast` operand), bind a function parameter/local before falling back to an
imported module's public constant; add a same-named parameter-vs-import
regression to the compiler battery. Needs a compiler plan and the full compiler
gate battery.

**References.** Task 12 report,
`.superpowers/sdd/2026-12-06-z98-p5-m3-codecs-pixels-plan/task-12-report.md`
(§Root cause and emitted C); P5-M3 design §6/§9,
`docs/superpowers/specs/2026-12-06-z98-p5-m3-codecs-pixels-design.md`; seed v165;
Task 11d report.

**F10a–F10d closure (2026-12-16).** The five all-module ident scans in
`comptime_eval.zig` now share `comptimeEvalResolveIdent` (LBPE: local const →
local runtime-binding decline → owning module only; fail-closed
`MODULE_ID_NONE`) with declaration-owner isolation on module-const recursion;
`ComptimeEval` carries `local_binding_names`/`local_binding_count`;
`semaComptimeEvalInit` and `const_init_eval.classifyScalar` pass owning module
id/local bindings; `phase_ComptimeEvaluation` adds the flat per-function
local-binding guard while keeping `local_consts = null` (F10c).
`d33_intcast_param_shadow_xmod` passes both modes (`D33=1\n`), emitted C casts
the parameter `max_pixels` (no `(4000000)` in `scope_mid`), and the `regress/`
probes cover same-module shadow rejects (`error[3057]`, no pre-sema
`error[3000]`), nested `[_][M]T`/local dimensions,
`comptimeIntUntypedType`, float/operand-type paths, and cross-module
`const_init_eval` scalars. F10b authorized 5 non-frozen D33/D37/D38 emitted-C
movers; 0 frozen movers, pin 478 unchanged. The fix is evaluator/front-end,
not `c89_emit.zig`/`name_mangler.zig`.

---

## D34 — Indirect destination `out.* = fallible() catch { noreturn(); }` emits `aggregate = pointer`

**Status:** CLOSED (2026-12-16, D34/F9 `fix(catch): reject valueless consumed
catch fallbacks`; Option B; self-host fixed point
`a7741dbec122b8877b53b4262308fd3c`, hop2 == hop3; ID preserved; historical
seed-v166/v179 provenance retained below). The former runtime contract was
retired by operator Option B: the unchanged `main.zig` wrapper-call fixture is
now a clean front-end negative test (`--check`/emit/dump rc 2, one
`error[3000]: catch fallback can continue without a value required by this
catch` at line 7, zero `.c`, corpus `FAIL → GREEN`), enforced by durable gate
`D34_catch_consumed_reject`; direct-terminator and matrix controls live under
`repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/` (see
`repro/mi_matrix/d34_catch_noreturn_indirect_xmod/NOTES.md`).

**Historical R2 mi_matrix durable repro:**
`repro/mi_matrix/d34_catch_noreturn_indirect_xmod/` (historical dump rc 0; gcc
rc 1 `aggregate = pointer`; retired runtime GREEN `D34=7`, rc 0).

**Symptom.** A fallible call assigned through a pointer destination with a
`catch { noreturn(); }` error path dumps cleanly (`--dump-c89` rc 0, no
diagnostic) but the emitted C assigns the pointer `out` to an aggregate
temporary, so gcc rejects it with a type error. The error path is unreachable,
but the emitted C must still be type-correct.

**Minimal repro.** `/tmp/d34/main.zig`:

```zig
const std = @import("std");
const S = struct { a: i32 };
fn die() noreturn { std.os.exit(0); }
fn f() error{Bad}!S { return error.Bad; }
fn decode(out: *S) void {
    out.* = f() catch {
        die();
    };
}
pub fn main() void {
    var s: S = undefined;
    decode(&s);
}
```

Commands:

```sh
mkdir -p /tmp/d34/out
cd /tmp/d34
/tmp/p5m3_std/zig1_5_clean --dump-c89 --output-dir out main.zig
# rc=0, no diagnostic

gcc -m32 -std=c89 -pedantic -Wall -I out -c out/main_3DF5832C.c -o main.o
# rc=1
```

Expected: dump rc 0 and gcc rc 0. Actual gcc error:

```text
out/main_3DF5832C.c:36:12: error: incompatible types when assigning to type 'zT_D60C1322_S' from type 'zT_D60C1322_S *'
```

Emitted C (suffixes may vary; use `out/main_*.c`):

```c
/* decode */
void Z98_CDECL zF_B345874F_decode(zT_D60C1322_S* out) {
    zT_4E757CD1_EU_32 zT_1;
    unsigned char zT_2;
    zT_D60C1322_S zT_3;
    zT_D60C1322_S zT_4;
    zig_poison_fill((void*)&zT_1, (unsigned int)sizeof zT_1);
    zT_1 = zF_E30C2799_f();
    zT_2 = zT_1.is_error;
    if (zT_2) goto z_bb_1; else goto z_bb_2;
    z_bb_1: ;
    zF_D86296D1_die();
    zT_3 = out;              /* pointer assigned to struct temp */
    goto z_bb_3;
    z_bb_2: ;
    zT_4 = zT_1.data.payload;
    zT_3 = zT_4;
    goto z_bb_3;
    z_bb_3: ;
    *out = zT_3;
    return;
}
```

**Smallest affected shape.** Indirect destination
`out.* = fallible() catch { noreturn(); };` where `out: *T` and `T` is
aggregate. A one-field struct is enough; `T = i32` only warns about
pointer-to-int conversion. Plain `const x = fallible() catch { noreturn(); };`
compiles but reads uninitialized `x` on the unreachable path:

```c
z_bb_1: ;
zF_D86296D1_die();
zT_3 = x;        /* type-correct, but reads uninitialized x */
goto z_bb_3;
...
x = zT_3;
```

**Workaround (app-local).** Return a never-returned value from a helper function
instead of a `catch { noreturn(); }` block (as `z98view` does), or decode through
an out-parameter/status path rather than assigning `out.*` inside the catch. The
workaround is app-local; no compiler fix is authorized.

**References.** Repro artifact
`.superpowers/sdd/2026-12-06-z98-p5-m3-codecs-pixels-plan/task-13a-repros.md`;
Task 13 report
`.superpowers/sdd/2026-12-06-z98-p5-m3-codecs-pixels-plan/task-13-report.md`
(§Implementation notes / Z98 subset); seed v166; compiler
`/tmp/p5m3_std/zig1_5_clean`.

---

## D35 — `undefined` struct-literal field with non-int field type emits `field = int_temp`

**Status:** CLOSED (2026-12-16, D35/F8 `fix(lower): type undefined struct and
union literal fields`; self-host fixed point
`21441eaa2970ca2de3a8243bc02f9c0d`, hop2 == hop3; ID preserved; historical
seed-v166/v179 provenance retained below).

**R3 mi_matrix durable repro:** `repro/mi_matrix/d35_undefined_struct_field_xmod/`
(historical dump rc 0; gcc rc 1 `slice = int`; GREEN `1`, rc 0; post-F8 PASS
in both modes).

**Symptom.** A struct-literal field initialized with `undefined` where the field
type is not `int` dumps cleanly (`--dump-c89` rc 0, no diagnostic) but the
emitter creates an `int` temporary and assigns it to the field, so gcc rejects
it with a type error. `undefined` is legal; the field should be
poison-filled/uninitialized with a correctly typed temp or no scalar assignment.

**Root cause and D35/F8 fix.** `lowerStructInitLoop` delegated every
non-array `undefined_literal` field to context-free `lowerExprStep`, which
allocated a `TYPE_UNDEFINED` (`int`) temp. F8 resolves the declared field type
across `struct_type`, `tagged_union_type`, `union_type`, and
`packed_union_type`; dispatches `TYPE_VOID` with no temp/store while still
assigning the tagged-union tag and guarding the struct post-store against
`TYPE_VOID` (preserving side effects of non-undefined void expressions); keeps
the Option A array-field skip across all four aggregate kinds; and calls the
F3-shared `lowerTypedUndefined(self, field_type)` for every other field before
the direct post-store. Tagged-union payload `.assign_field` now carries
`.field_name_id = fi_name_id`, and `lowerRecordFacts` preserves a non-zero
`af.field_name_id` for tagged-union payload bases, fixing duplicate-type
variant selection for both `undefined` and non-`undefined` literals (operator
ruling A). `dceFieldIsArray` in `sf/src/c89_emit.zig` now returns true only for
true `array_type` fields, removing the spurious `(void)` prefix on normal
struct packed-struct fields.

**Mode contract (Option D1).** User code must treat `undefined` as
uninitialized and never rely on it being zero. Under `-fsafe` (default),
non-array struct/union literal fields are typed and byte-filled with `0xAA` via
`zig_poison_fill`; `array_type` literal fields retain the explicit Option A
skip when a sibling field initializes the literal. Under `-ffast`, Z98 omits
`zig_poison_fill` and retains deterministic C89 zero-initialization (`= 0;` /
`= {0};` / typed array zero loops) for reproducibility.

**Verified post-F8 behavior (both `-ffast` and `-fsafe`, 3x deterministic,
GCC `-Werror` clean).** Canonical and the 20-probe `regress/` matrix
(slice/pointer/fnptr/ordinary/nested/anonymous/local/module/return/optional/
error-union/tuple/void/tagged/untagged/packed/wide-narrow/array/out-of-scope)
all emit/gcc/build/run rc 0. Emitted C has exact typed safe temps with
full-size poison, fast declaration zeroing, `.payload.b._0` for duplicate
tagged variants, no `error[3043]` for union array fields, and no `(void)` on
normal packed-struct fields. Full corpus classify: only
`repro/mi_matrix/d35_undefined_struct_field_xmod FAIL -> OK`, 0 frozen-1124
classification movers, 0 ICE/CRASH. Operator ruling A authorized emitted-C
movers: 6 frozen-1124 (`arena_multi_inst_xmod`, `voiddecl_tagprobe_xmod`,
`voiddecl_xmodtype_xmod`, `capture_prong_str_literal_xmod`,
`switch_expr_payload_capture_xmod`, `repro/tagged_union_same_type`),
stdlib/shared (`stdlib_tls12_ems_scsv_xmod`, `stdlib_json_events_xmod`,
`stdlib_json_limits_xmod`, `stdlib_tcpip_dns_xmod`, `stdlib_tcpip_tcp_xmod`,
`stdlib_tcpip_udp_xmod`, `stdlib_wg_handshake_xmod`, `stdlib_wg_transport_xmod`,
`stdlib_wireguard_cross_xmod`, `stdlib_wireguard_rng_xmod`), and examples
(`z9dbg`, `z98sky`, `z98up`, `z98wall`); array-field fixtures remain
byte-identical. Gates: `gate_lower_depth.sh` PASS (0 pin moves),
`verify_stdlib.sh` 478 PASS + 10/10 crosscheck, `check_emit_support.sh` 9/9,
`gate_warn_clean.sh` PASS, `gate_compiler_defects.sh` PASS. Option D1 docs
updated in `Language_Spec_Z98.md`, `c89_emission.md`,
`Caveats_and_Workarounds.md`, `07_lir_lowering.md`, and the rebuilt Volume II
manual pages/dist.

**Minimal repro.** `/tmp/d35/main.zig`:

```zig
const std = @import("std");
const S = struct { a: i32, b: []const u8 };
pub fn main() void {
    var s: S = undefined;
    s = S{ .a = 1, .b = undefined };
    std.io.printInt(s.a);
    std.io.write("\n");
}
```

Commands:

```sh
mkdir -p /tmp/d35/out
cd /tmp/d35
/tmp/p5m3_std/zig1_5_clean --dump-c89 --output-dir out main.zig
# rc=0, no diagnostic

gcc -m32 -std=c89 -pedantic -Wall -I out -c out/main_3DF5832C.c -o main.o
# rc=1
```

Expected: `undefined` is legal; the field should be poison-filled/uninitialized
with a correctly typed temp or no scalar assignment; gcc should compile. Actual
gcc error:

```text
out/main_3DF5832C.c:21:14: error: incompatible types when assigning to type 'zT_8F083A69_Slice_zT_0B42B2F8_u' from type 'int'
```

Emitted C (suffixes may vary; use `out/main_*.c`):

```c
void Z98_CDECL zF_EA90E208_main(void) {
    zT_D60C1322_S zT_1;
    zT_D60C1322_S zT_2;
    int zT_3;
    int zT_4;
    int zT_5;                              /* undefined field temp is int */
    ...
    zT_3 = 1;
    zT_4 = (int)zT_3;
    zT_2.a = zT_4;
    zig_poison_fill((void*)&zT_5, (unsigned int)sizeof zT_5);
    zT_2.b = zT_5;                         /* slice field = int temp */
    s = zT_2;
    ...
}
```

**Smallest affected shape.** Struct-literal field initializer
`s = S{ .a = 1, .b = undefined };`. A whole-value `var s: S = undefined;` does
not hit this; it lowers to a poison-filled aggregate temporary.

**Historical workaround (before F8).** Do not initialize a non-int struct-literal
field with `undefined`; give it an explicit correctly typed value, or use the
whole-value `var s: S = undefined;` form, which does not hit this path. The
Task 13 apps decode through an out-parameter/status path instead. This
app-local workaround was used before F8 fixed the lowering path.

**References.** Repro artifact
`.superpowers/sdd/2026-12-06-z98-p5-m3-codecs-pixels-plan/task-13a-repros.md`;
Task 13 report
`.superpowers/sdd/2026-12-06-z98-p5-m3-codecs-pixels-plan/task-13-report.md`
(§Implementation notes / Z98 subset); seed v166; compiler
`/tmp/p5m3_std/zig1_5_clean`.

## D36 — `-ffast` lowers aggregate `return undefined` to a scalar zero

**Status:** CLOSED (2026-12-16, D36/F3 `fix(lower): type aggregate undefined
returns in fast mode`; self-host fixed point
`04cfb11fc683a0e0a3ec22cd67fe1001`, hop2 == hop3; ID preserved; historical
seed-v166/v179 provenance retained below).

**R4 mi_matrix durable repro:** `repro/mi_matrix/d36_fast_return_undefined_xmod/`
(historical `-ffast` dump rc 0, gcc rc 1 `aggregate = int` scalar zero;
`-fsafe` dump/gcc/build/run rc 0; GREEN `D36=ok`, rc 0; post-F3 PASS in both
modes).

**Symptom.** A function returning an aggregate (struct/slice/array) with
`return undefined;` dumped cleanly under `-ffast`, but the emitted C assigned a
scalar `0` to the aggregate temporary and gcc rejected it. `-fsafe` emitted a
poison fill and compiled.

**Root cause and D36/F3 fix.** Generic `undefined_literal` lowering created a
`TYPE_UNDEFINED` temp and recorded a fast `.undefined_const{type_id =
TYPE_UNDEFINED}`; return lowering later retyped only the hoisted temp, so the
emitter selected the scalar-zero fallback from the stale instruction field.
`lowerTypedUndefined(self, target_type)` in `sf/src/lower.zig` now allocates a
`target_type` temp, emits `.poison_init` under `-fsafe`, and under `-ffast`
emits typed `.undefined_const` only for `array_type` (other types leave the
hoisted temp for the emitter's `= 0`/`= {0}` declaration initializer).
`lowerStmtLeafReturn` uses it only for direct `undefined_literal` aggregate
return types (struct/union/tagged-union/packed-union/tuple/array/slice/optional/
error-union); scalar direct returns keep the existing path byte-identically.
`lowerStmtLeafVarDecl` was refactored to the same helper with byte-identical
emitted C. The helper is shared for the later D35/F8 struct-init work.

**Mode contract.** `-fsafe` (default) byte-fills the full typed temporary with
`0xAA` via `zig_poison_fill`; `-ffast` retains deterministic zeroing
(`= {0}` declaration init for struct/slice, typed element zero loop for arrays,
`= 0` for scalars), with no poison call and no invalid scalar-to-aggregate
assignment.

**Verified post-F3 behavior (both `-ffast` and `-fsafe`, 3x deterministic,
GCC `-Werror` clean).** Canonical and seven `regress/` controls
(`direct_struct`, `direct_slice`, `direct_array`, `typed_local_struct`,
`typed_local_slice`, `typed_local_array`, `direct_scalar`) emit/gcc/build/run
rc 0; canonical stdout `D36=ok\n`, rc 0. Safe contains full-size
`zig_poison_fill`; fast struct/slice contain `= {0};` and fast array contains
the typed zero loop. Typed-local and scalar emitted main C is byte-identical to
the pre-F3 baseline. Adjacent `safe_undefined_direct_xmod`,
`safe_undefined_agg_xmod`, `safe_undefined_poison_xmod`,
`undef_arr_struct_literal`, `tu_uninit_data_void`, and
`array_inferred_len_decl_reject_xmod` remain unchanged. Full corpus classify
shows only `repro/mi_matrix/d36_fast_return_undefined_xmod` moving
`FAIL -> OK`; frozen-1124 has 0 movers and `expected_dirs.txt` stays 478.

**Historical minimal repro (seed v166/v179).**

```zig
const S = struct { a: i32, b: i32 };
fn f() S { return undefined; }
pub fn main() void { const s = f(); if (s.a == 123456) {} }
```

Commands (historical):

```sh
mkdir -p /tmp/d36/out
cd /tmp/d36
/tmp/p5m3_std/zig1_5_clean -ffast --dump-c89 --output-dir out main.zig
gcc -m32 -std=c89 -pedantic -Wall -I out -c out/main_*.c -o main.o
```

Expected: dump and gcc both succeed. Historical gcc error:
`error: incompatible types when assigning to type 'zT_..._S' from type 'int'`.
Historical emitted C: `-fsafe` `zig_poison_fill((void*)&zT_0, (unsigned
int)sizeof zT_0); return zT_0;`; `-ffast` `zT_0 = 0; return zT_0;`.

**Historical impact (seed v166; not rerun by F3).** Real `-ffast` z98view and
z98wall cross-builds failed (4 and 2 sites at the time; z98zip unaffected). The
fast-mode timing in the Task 23 report used a diagnostic patched build, not a
valid shipping artifact. No `-fsafe` traps were observed. At F3 source
inspection, z98view still had four aggregate direct-undefined returns
(`main.zig:182,192,560,566`) and z98wall three (`main.zig:347,410,929`);
z98zip has none.

**Remaining release work.** Keep shipping `-fsafe` until real fast z98view and
z98wall cross-builds, the z98zip control, runtime tiers, and fresh
startup/decode/fit benchmarks pass; F3 did not run those app builds or timings,
so general fast/safe performance remains unestablished.

**References.** Task 23 report
`.superpowers/sdd/2026-12-06-z98-p5-m3-codecs-pixels-plan/task-23-report.md`
§2a/§2b; I4 report
`.superpowers/sdd/2026-12-15-compiler-defects-ri/I4-report.md`; source sites
`examples/z98/z98view/main.zig` and `examples/z98/z98wall/main.zig`; seed v166;
D34/D35 are distinct lowering defects.

## D37 — Cross-module function-local name collision in an array index expression

**Status:** CLOSED (2026-12-16, F10a–F10d/D37; ID preserved). Was OPEN
(2026-12-08, seed v166; no compiler fix authorized).

**Durable repro:** `repro/mi_matrix/d37_local_module_const_index_xmod/`
(current RED `error[3062]: index 61 outside array of length 8`; GREEN
`D37=8 36 61`).

**Symptom.** The full gate fixture
`repro/mi_matrix/stdlib_pathfind_plus_xmod/main.zig` fails at
`sf/src/std_net.zig:899` on `out[count] = all[i];` with
`error[3062]: index 61 outside array of length 8` during `--dump-c89`. The same
compiler and tree with the base `std_net.zig` (before the Task 5 LAN addition)
passes. Calling `lanCandidates` directly from a small program passes, and
renaming its local `count` makes the failing fixture pass.

**Root cause.** Identifier resolution binds the `count` local inside
`std_net.lanCandidates` to the same-spelled module-level
`pub const count: u32 = 61` in
`repro/mi_matrix/stdlib_pathfind_plus_xmod/vectors_data.zig:6`, so the index
expression evaluates with 61 and trips `error[3062]`. The fixture imports `std`
and `std_pathfind`; `sf/src/std_pathfind.zig` only has function-local `count`
variables (`:315,:427,:454,:784`), so it is not the concrete 61 source. There is
no `@intCast` in `lanCandidates`, so this is **not** D33; it is recorded as a
distinct cross-module/local collision (related class to D32/D33).

**Impact.** Adding a new function with a generic local name can break unrelated
fixtures at emit time even when the new function's own focused fixture passes.

**Workaround.** Unique-prefix all identifiers inside `lanCandidates` and keep
`stdlib_pathfind_plus_xmod` in the gate. Renaming `count` alone was proven
sufficient, but unique prefixes reduce recurrence.

**Possible fix (not authorized).** Bind function parameters/locals before any
other-module symbol fallback for index/expression name resolution; add a
cross-module same-named-local regression to the compiler battery.

**References.**
`.superpowers/sdd/2026-12-07-z98-p5-m4a-refinements-resident-plan/task-6-report.md`;
`.superpowers/sdd/2026-12-07-z98-p5-m4a-refinements-resident-plan/task-5-report.md`;
D32/D33; seed v166.

**F10a–F10d closure (2026-12-16).** The shared `comptime_eval` LBPE resolver
declines foreign-module fallback, `semaComptimeEvalInit` binds local runtime
bindings, and `phase_ComptimeEvaluation`'s flat per-function guard keeps the
runtime local `count` unbound from foreign `helper.count`; slice-bound fold
consumers inherit LBPE so parenthesized runtime bounds decline and preserve
`-fsafe` traps. `d37_local_module_const_index_xmod` passes both modes
(`D37=8 36 61\n`; emitted C casts runtime `(int)count` and prints `(int)61`);
`regress/` probes cover float/operand-type collisions and
`slice_paren_ident_main`/`slice_paren_cast_main` (fast `len=-5`, safe SIGTRAP
rc 133). `stdlib_pathfind_plus_xmod` runtime golden passes both modes (emitted
C moved to runtime `count`, authorized F10b mover); corpus class `FAIL → OK`,
0 frozen-1124 movers, pin 478 unchanged.

## D38 — Cross-module unqualified top-level constant resolves to the first emitted module

**Status:** CLOSED (2026-12-16, F10a–F10d/D38; ID preserved). Was OPEN
(2026-12-09, seed v169; source rename workaround applied in
`std_mlkem`/`std_mldsa`/`std_slhdsa`; no compiler fix authorized. 2026-12-11
recurrence in `std_ui`/`std_gfx`/`std_qr` fixed by the same unique-prefix
workaround pending seed v176.)

**Symptom.** `std_mlkem.MAX_K` (4), `std_mldsa.MAX_K` (8), and
`std_slhdsa.MAX_K` (35) are same-spelled module-top-level constants. When one
program emits more than one of those modules, the emitter's C output uses the
*first emitted module's* value for every unqualified `MAX_K` reference. A
program that imports `std_mlkem` before `std_mldsa` therefore emits ML-DSA's
fixed arrays with length 4 instead of 8; the verifier then writes past the
array end (stack out-of-bounds) while parsing a real ML-DSA-65/87 signature.
The reverse order undersizes SLH-DSA's 35-entry arrays when ML-DSA is emitted
first.

The same collision applies to other shared top-level scalars. `std_mlkem.Q`
(3329) and `std_mldsa.Q` (8380417) share a spelling: with `std_mlkem` imported
first, an inlined ML-DSA modulus comparison emitted the literal `3329`, so
valid ML-DSA KAT vectors failed even after the `MAX_K` rename. `N` happens to
be 256 in both modules and the shared array/type symbols (`Zetas`, `Poly`) are
emitted with module-hashed C names, so only the differing scalar values caused
observable corruption.

**Durable repro.** `repro/mi_matrix/stdlib_mldsa_kat_xmod/main.zig` imports
`std_mlkem.zig` before `std_mldsa.zig`; `stdlib_slhdsa_kat_xmod/main.zig`
imports `std_mldsa.zig` before `std_slhdsa.zig`. With the pre-rename constants
the emitted C shows the wrong array lengths and the valid KAT vectors fail (or
trap) under `-fsafe`; with the unique-prefixed constants both vectors pass in
either import order. `examples/z98/z98tls/main.zig` reproduced the same defect
before the rename (it previously pinned `std_slhdsa` first as a workaround).

**R1 local-module durable repro:** `repro/mi_matrix/d38_cross_module_const_order_xmod/`
declares same-named top-level `K`/`Q` and distinct arrays in local modules;
hostile import order leaks the first module's values/sizes (current RED
`D38=4 4 3329 3329`, GREEN `D38=4 8 3329 8380417`).

**Root cause.** The frozen emitter resolves an unqualified identifier in
generated C by first-match across emitted module symbols, not by the owning
module's lexical scope. Top-level constants in different modules share one C
namespace keyed only by spelling; the first emitted definition wins for all
later uses. This is a distinct cross-module top-level constant collision (the
same resolution class as D32/D33, but at module scope rather than an
app-local const or `@intCast` binding).

**Impact.** Any two std modules that declare a same-spelled top-level constant
can silently corrupt each other's fixed-size buffers depending on import
order. Here it is a real stack OOB in PQ signature verification; the earlier
SLH-first import was only a safe-by-luck ordering because 35 happens to be the
largest bound.

**Workaround.** Unique-prefix the colliding module-top-level constants:
`MLKEM_MAX_K = 4`, `MLDSA_MAX_K = 8`, `SLH_MAX_K = 35`, and `MLKEM_Q = 3329`,
and update every use. The hostile import-order fixtures above pin that each
module uses its own true bound and modulus. Do not rely on import order. (The
shared `N = 256` and the module-hashed `Zetas`/`Poly` type symbols did not
cause observable corruption and were left unchanged.)

**Recurrence: `std_ui`/`std_gfx`/`std_qr` (2026-12-11).** All three modules
declared a private/public top-level `MAX_CELLS`: `std_ui` 4000, `std_gfx`
20000, `std_qr` 1681. With `std_ui` emitted first, `std_qr`'s fixed arrays and
public bound resolved to 4000 instead of 1681; the reverse order undersized
the UI grid. The durable repro is
`repro/mi_matrix/stdlib_ui_qr_order_xmod/main.zig`, which imports `std_ui`
before `std_qr` and asserts both unique bounds and their array sizes. The
workaround is `UI_MAX_CELLS`, `GFX_MAX_CELLS`, and `QR_MAX_CELLS` with every
use, fixture, and `qrtool` test updated; import order must not matter.

**Future compiler fix.** Resolve unqualified top-level identifiers against the
declaring module's symbol table before any first-match global fallback (or
mangle module-top-level constants with the module prefix in emitted C); add
cross-module same-named top-level constant fixtures to the compiler battery.

**References.** `.superpowers/sdd/2026-12-07-z98-p5-m4b-pq-tls-plan/task-14-report.md`;
`.superpowers/sdd/2026-12-07-z98-p5-m4b-pq-tls-plan/task-15-report.md`;
D32/D33; seed v169.

**F10a–F10d closure (2026-12-16).** D38's root causes were front-end/evaluator,
not emitter/mangler: `type_resolver` owning-module resolution fixes `[K]`
(`d38_k_only_sizes` `4 8`), shared `comptime_eval` LBPE fixes `Q`, `const_init_eval`
propagates the declaring owner, `phase_ComptimeEvaluation` guards function
locals, and `lowerSwitchCaseItemConstDecl`/`ConstValue`/enum walk thread
declaration owners (F10a/F10b/F10c). `d38_cross_module_const_order_xmod` passes
both modes (`D38=4 8 3329 8380417\n`; emitted C has `[4]`/`[8]` arrays and
`(3329)`/`(8380417)`); reverse import order prints `D38rev=4 8 3329 8380417`.
Qualified chain/visibility/non-module-base and switch-case owner/alias/hidden
probes match the DR7 contracts. `c89_emit.zig`/`name_mangler.zig` are unchanged
and no qualified `field_access` folding was added to `comptime_eval`; 0
frozen-1124 movers, pin 478 unchanged, self-host fixed point
`2981cae618af0969d0543e84e7c3ff75`, hop2 == hop3.
