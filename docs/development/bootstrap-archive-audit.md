> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Bootstrap Archive and Repository Hygiene Audit (Task 1)

Audit date: 2026-12-20
Repository: `/workspace/znineeight`
Branch: `zig1_start`
Baseline HEAD: `19af51e0d0d73eecf44da6aa7f67c89e6135bb1a`
Plan: `docs/superpowers/plans/2026-12-20-bootstrap-archive-0.30-release-plan.md` (Task 1)
Spec: `docs/superpowers/specs/2026-12-20-bootstrap-archive-0.30-release-design.md`

This report is the Task 1 classification and audit matrix freeze. No files were moved, archived, edited, or cleaned by Task 1; only this new report was created and committed. Operator decisions are recorded as `NONE` (no decision requested).

## 1. Baseline (Step 1)

### 1.1 Git baseline

Command: `git rev-parse HEAD` -> `19af51e0d0d73eecf44da6aa7f67c89e6135bb1a`
Command: `git rev-parse --abbrev-ref HEAD` -> `zig1_start`

`git status --short` at baseline:

```
A  docs/development/bootstrap-archive-audit.md
?? docs/superpowers/plans/2026-12-20-bootstrap-archive-0.30-release-plan.md
?? docs/superpowers/plans/2026-12-20-ddraw-shared-presentation-plan.md
?? docs/superpowers/plans/2026-12-20-y2038-time-plan.md
?? docs/superpowers/specs/2026-12-20-bootstrap-archive-0.30-release-design.md
?? docs/superpowers/specs/2026-12-20-ddraw-shared-presentation-design.md
?? docs/superpowers/specs/2026-12-20-y2038-time-design.md
```

Untracked files to preserve untouched (future/generated plans/specs; excluded from Task 1 scope/commit):

- `docs/superpowers/plans/2026-12-20-bootstrap-archive-0.30-release-plan.md`
- `docs/superpowers/plans/2026-12-20-ddraw-shared-presentation-plan.md`
- `docs/superpowers/plans/2026-12-20-y2038-time-plan.md`
- `docs/superpowers/specs/2026-12-20-bootstrap-archive-0.30-release-design.md`
- `docs/superpowers/specs/2026-12-20-ddraw-shared-presentation-design.md`
- `docs/superpowers/specs/2026-12-20-y2038-time-design.md`

### 1.2 Seed v183 facts (from spec; archive/zip md5 re-verified)

| Fact | Value | Verification |
|---|---|---|
| Seed version | v183 (P5M5 post-audit stdlib batch) | spec |
| Fixed point | `f6f7fc8adecc6c38802e2acfa04000aa` | spec |
| Seed archive md5 | `87cc316158d6f5c59240387a04c43cda` | `md5sum release/seed/zig1-seed.tgz` = `87cc316158d6f5c59240387a04c43cda` |
| Win9x zip md5 | `d458c3babcb71ae0869765dd2f075811` | `md5sum release/seed/zig1_seed_w9.zip` = `d458c3babcb71ae0869765dd2f075811` |
| `gen/` | 48 `.c` + 49 `.h` (13,488,153 bytes) | spec |
| `lib/` | 130 std `.zig` | spec |
| `lib/` manifest md5 | `c4d2cc2d2b3cbc662dd9f3d033cb75f0` | spec |
| Fixture pin | 532 dirs | spec |

### 1.3 Active file counts at baseline

| Path | Tracked files |
|---|---:|
| `(all tracked)` | 8399 |
| `src/bootstrap/**` | 46 |
| `src/include/**` | 53 |
| `src/runtime/**` | 2 |
| `examples/zig0/**` | 147 |
| `examples/z98/**` | 1307 |
| `examples/build_target.sh + .bat` | 2 |
| `test/**` | 30 |
| `tdocs/**` | 79 |
| `tests/**` | 500 |
| `tests/analyzers/**` | 63 |
| `tests/bugs/**` | 11 |
| `tests/c89_validation/**` | 9 |
| `tests/integration/**` | 118 |
| `tests/import/**` | 2 |
| `tests/nasty_z0_bugs/**` | 12 |
| `tests/unit/**` | 4 |
| `tests/*.cpp + *.hpp + *.h` | 269 |
| `tests/*.zig` | 9 |
| `docs/**` | 616 |
| `docs/design/**` | 12 |
| `docs/reference/**` | 15 |
| `docs/tech_debt/**` | 4 |
| `docs/testing/**` | 4 |
| `sf/docs/**` | 85 |
| `sf/docs/.gitkeep` | 1 (included in `sf/docs/**` 85) |
| `sf/lib/**` | 1 |
| `sf/tests/**` | 2 |
| `sf/scripts/**` | 8 |
| `sf/src/**` | 251 |
| `sf/src/include/**` | 13 |
| `sf/src/tests/**` | 37 |
| `scripts/**` | 224 |
| `repro/**` | 4752 |
| `repro_xmod/**` | 22 |
| `stdlib_test/**` | 31 |
| `.superpowers/**` (tracked; excluded from active scans/disclaimers) | 215 |

### 1.4 Required reads/evidence used

- Read `sf/docs/INDEX.md`, `docs/superpowers/specs/2026-10-29-phase35-defects-design.md`, `docs/superpowers/plans/2026-10-29-phase35-defects-plan.md`, `README.md`, `docs/sf/AGENTS.md`, `docs/sf/QUICK_REF.md`, plus active scripts/tiers/source inventory and spec/plan policies.
- `git grep -F` for `tests/bugs` (path/basenames): no active refs; `git grep -F repro_xmod`: no active refs; `git grep -F tests/build_target`/`test_hello.sh`: no active refs outside archived/legacy files.
- `git grep` for provenance lines and anchored audit results recorded in Sections 3-4.
- Tracked `.superpowers/**` (215 files) are SDD reports/ledgers excluded from active classification, dependency scans, and the disclaimer requirement per spec; they are not archived or edited. The untracked future DDraw/y2038/bootstrap plan/spec files are also preserved untouched.

## 2. Classification Matrix (Step 2)

Column `operator decision` is `NONE` for every row; no ambiguity required operator resolution. Disposition meanings: `keep` stays active (Task 4/5/6/7/8 may edit scoped text), `archive` moves verbatim with `git mv` in Task 2 or 3, `rewrite` edits active file in the named task, `split` preserves original bytes in archive and creates a trimmed active copy.

| path | category | disposition | active refs | evidence | operator decision |
|---|---|---|---|---|---|
| src/bootstrap/** (46 files) | root bootstrap C++98 source | archive (Task 2) | reference/uses only in archive-bound bootstrap/legacy files (`test.bat`, `scripts/memory/analyze_compiler_memory.sh`, bootstrap docs, old tests); no kept active compiler/gate input | Retired zig0 C++ compiler; active compiler is `sf/src/**` seeded by v183. Provenance allowlist entries in `sf/src` are comments only. | NONE |
| src/include/** (53 files) | root bootstrap C++ headers | archive (Task 2) | bootstrap C++ sources/tests and bootstrap docs; no active gate/script reads root headers | Root C++ headers including `zig_compat.h`/`zig_runtime.h`/`zig_special_types.h`; current generated snapshots live in kept `sf/src/include/**`. | NONE |
| src/runtime/** (2 files) | root bootstrap runtime C | archive (Task 2) | legacy bootstrap docs/status notes (`examples/z98` NOTES, `repro` notes, `docs/sf/tech_docs`); active tooling uses `sf/src/include/**` emitted runtime | Retired zig0 runtime (`net_runtime.c`, `zig_runtime.c`); policy forbids active use. | NONE |
| examples/zig0/** (147 files) | bootstrap examples/oracle | archive (Task 2) | historical refs in active docs/NOTES and old example scripts (rewrite Task 5); not referenced by active tiers/gates | Legacy zig0 oracle examples; current examples live in kept `examples/z98/**`. | NONE |
| examples/build_target.sh | generated bootstrap example build script | archive (Task 2) | none active | Generated zig0 build script referencing root `src/include`; no active refs. | NONE |
| examples/build_target.bat | generated bootstrap example build script | archive (Task 2) | none active | Generated zig0 Win32 build script referencing root `src/include`; no active refs. | NONE |
| README_zig0_bootstrap.md | root bootstrap document | archive (Task 2) | legacy/bootstrap docs only; `README.md` links to `README_zig0_bootstrap.md` and `docs/Building.md` (Task 5 rewrite) | Retired bootstrap guide; active `README.md` links to it (Task 5 rewrite to archive). | NONE |
| Agents.md | root bootstrap document | archive (Task 2) | legacy/bootstrap docs only; `README.md` links to `README_zig0_bootstrap.md` and `docs/Building.md` (Task 5 rewrite) | Pre-self-host bootstrap agent guide; references `scripts/clean*`/`setup*`, `examples/zig0`, legacy paths; superseded by `docs/sf/AGENTS.md`. | NONE |
| AI_tasks.md | root bootstrap document | archive (Task 2) | legacy/bootstrap docs only; `README.md` links to `README_zig0_bootstrap.md` and `docs/Building.md` (Task 5 rewrite) | Bootstrap-era task log referencing root `src/`/`test/`/`docs/design`; historical. | NONE |
| codegen_quick_refactor.MD | root bootstrap document | archive (Task 2) | legacy/bootstrap docs only; `README.md` links to `README_zig0_bootstrap.md` and `docs/Building.md` (Task 5 rewrite) | Bootstrap codegen refactor notes referencing root `src/bootstrap`; historical. | NONE |
| missing_features_for_jsonparser.md | root bootstrap document | archive (Task 2) | legacy/bootstrap docs only; `README.md` links to `README_zig0_bootstrap.md` and `docs/Building.md` (Task 5 rewrite) | Bootstrap-era notes; no active refs; historical. | NONE |
| test_suite_status_forward.md | root bootstrap document | archive (Task 2) | legacy/bootstrap docs only; `README.md` links to `README_zig0_bootstrap.md` and `docs/Building.md` (Task 5 rewrite) | Bootstrap-era test status; references root `src/bootstrap`; historical. | NONE |
| build.bat | root legacy zig0 script | archive (Task 2) | none active (bare `build_target.sh`/`.bat` mentions in active files refer to compiler-emitted scripts in dump dirs, false-positive allowed) | Legacy root build/test/clean script; no kept active gate invokes it. | NONE |
| build_target.bat | root legacy zig0 script | archive (Task 2) | none active (bare `build_target.sh`/`.bat` mentions in active files refer to compiler-emitted scripts in dump dirs, false-positive allowed) | Legacy root build/test/clean script; no kept active gate invokes it. | NONE |
| build_target.sh | root legacy zig0 script | archive (Task 2) | none active (bare `build_target.sh`/`.bat` mentions in active files refer to compiler-emitted scripts in dump dirs, false-positive allowed) | Legacy root build/test/clean script; no kept active gate invokes it. | NONE |
| clean.bat | root legacy zig0 script | archive (Task 2) | none active (bare `build_target.sh`/`.bat` mentions in active files refer to compiler-emitted scripts in dump dirs, false-positive allowed) | Legacy root build/test/clean script; no kept active gate invokes it. | NONE |
| run_all_tests.bat | root legacy zig0 script | archive (Task 2) | none active (bare `build_target.sh`/`.bat` mentions in active files refer to compiler-emitted scripts in dump dirs, false-positive allowed) | Legacy root build/test/clean script; no kept active gate invokes it. | NONE |
| test.bat | root legacy zig0 script | archive (Task 2) | none active (bare `build_target.sh`/`.bat` mentions in active files refer to compiler-emitted scripts in dump dirs, false-positive allowed) | Legacy root build/test/clean script; no kept active gate invokes it. | NONE |
| sf/scripts/build.sh | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Builds zig0 via root `src/bootstrap`/`src/include`; old pipeline. | NONE |
| sf/scripts/build_release.sh | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Builds zig0 from root `src/bootstrap` and compiles with root include paths; retired. | NONE |
| sf/scripts/build_test.sh | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Builds/runs old zig0-based `sf/src/tests` binaries; retired. | NONE |
| sf/scripts/differential_test.sh | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Differential zig0-vs-zig1 script with default old example path; retired. | NONE |
| sf/scripts/memory_profile.sh | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Old `/tmp/fx_subfolder`/zig1 profiling wrapper with default `$ROOT/test/hello.zig`; retired. | NONE |
| sf/scripts/validate_c89.sh | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Generic C89 syntax validator but no active refs except stale `sf/docs/tech_docs/11_build_system.md` table; legacy `sf/scripts` location; superseded by `scripts/compiler/gate_strict_c89.sh`. | NONE |
| sf/scripts/parse_dbg.sh | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Decodes obsolete marker shapes; expects old `B:/A:/P<root>:...` protocol not current `P0:lc=`/`A:`/`RS`/`nodes=` markers; no active refs. | NONE |
| sf/scripts/parse_dbg.py | legacy sf/scripts tooling | archive (Task 2) | no kept active gate/script invokes it; stale refs only in active docs (`sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md`, `Other_arch_supp.md`) handled Task 5 | Decodes obsolete marker shapes; no active refs; legacy `sf/scripts` tree. | NONE |
| sf/lib/std.zig | bootstrap-only std library stub | archive (Task 2) | no active refs in kept `sf/src`/scripts/gates; `sf/src` uses its own current modules; header comment says compiled by zig0 | Bootstrap std stub (`std.debug/mem/io/ArrayList/eql` placeholders); inspect/confirmed bootstrap-only; archive Task 2. | NONE |
| sf/tests/test_lexer_integer_decimal.zig, sf/tests/test_runner.zig | bootstrap-era sf test files | archive (Task 3) | no active refs in kept scripts/gates/current tests; current `sf/src/tests/**` and `sf/src/util/lexer_tests.zig` use current sources | `sf/tests/` contains stale bootstrap/early-zig1 test harness files (matching old milestone task descriptions); `sf/tests/test_lexer_integer_decimal.zig` and `test_runner.zig` are unreferenced; archive both Task 3. | NONE |
| scripts/memory/analyze_compiler_memory.sh | legacy compiler memory tooling | archive (Task 2) | referenced only from archived root `Agents.md`; no active refs | Builds zig0 from root `src/bootstrap` and writes root `test/memory_analysis`; retired. | NONE |
| scripts/clean_binaries.sh | legacy bootstrap cleanup/setup script | archive (Task 2) | only archived root `Agents.md` describes them; no active refs | Hardcodes both legacy root `build`/`bin`/`zig0` model; Task 1 confirms archive. | NONE |
| scripts/clean_binaries.bat | legacy bootstrap cleanup/setup script | archive (Task 2) | only archived root `Agents.md` describes them; no active refs | Hardcodes both legacy root `build`/`bin`/`zig0` model; Task 1 confirms archive. | NONE |
| scripts/setup_clean_env.sh | legacy bootstrap cleanup/setup script | archive (Task 2) | only archived root `Agents.md` describes them; no active refs | Hardcodes both legacy root `build`/`bin`/`zig0` model; Task 1 confirms archive. | NONE |
| scripts/setup_clean_env.bat | legacy bootstrap cleanup/setup script | archive (Task 2) | only archived root `Agents.md` describes them; no active refs | Hardcodes both legacy root `build`/`bin`/`zig0` model; Task 1 confirms archive. | NONE |
| scripts/closeout/verify_upgraded.sh | active current closeout gate | keep active (rewrite Task 4) | referenced by active `README.md` (lines 121,252,847,1069) and `docs/sf/QUICK_REF.md` (640,1336) as current gate | Invokes current examples/z98 lisp/rogue upgraded and stdlib fixtures/gates; only stale `/tmp/fx_subfolder/zig1` default (line 27) and `examples/zig0` echo/comment lines (7,9,17,21,211,309,329,336) need Task 4 update; keep active. | NONE |
| scripts/** other active scripts (218 files; see counts) | active tooling tiers/scripts | keep active; Task 4 stale-default cleanup | active seeds/stdlib/compiler/corpus/win32_cross/self_compile/fixtures scripts | All other tracked `scripts/` files are active; dependency scan finds zero forbidden refs outside archived legacy scripts and self-excluded report/gate. Task 4 removes stale `/tmp` defaults at `scripts/stdlib/verify_stdlib.sh:35` and `scripts/win32_cross/prepare_p5_all_kit.sh:28` in addition to `scripts/closeout/verify_upgraded.sh`. | NONE |
| docs/design/** (12 files) | bootstrap design documents | archive (Task 3) | references from archived root bootstrap docs + active `sf/docs/INDEX.md`/tech_docs/manuals (Task 5) | Bootstrap/zig0 design corpus; language spec `docs/reference/Language_Spec_Z98.md` remains active. | NONE |
| docs/reference/Caveats_and_Workarounds.md | mixed bootstrap/self-host caveats doc | split/rewrite (Task 3) | active docs may link caveats; current self-host §0 active | Preserve unchanged original bytes at `archive/zig0/docs/reference/Caveats_and_Workarounds.md`; create trimmed active file with §0 self-host content only; removes bootstrap `src/include/platform.hpp` reference; add canonical disclaimer to active file. | NONE |
| docs/reference/Language_Spec_Z98.md | living language specification | keep active | active docs reference it; current self-host binding spec | Kept active untouched by archive moves. | NONE |
| docs/reference/builtins.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/c89_emission.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/compilation_model.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/cross_compatibility_tests.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/function_signatures_c89.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/generic_functions_c89.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/multi_file_considerations.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/name_collision_rules.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/name_mangling.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/runtime_api.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/template_instantiation_detection.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/z98_bootstrap_manual.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/reference/RELEASENOTES_0.12.1.md | bootstrap reference doc | archive (Task 3) | active docs/manuals/repro notes reference several (Task 5 rewrite to archive/current); no active code/gate dependency | Bootstrap/zig0 reference document listed in plan/spec; archive original bytes unchanged. | NONE |
| docs/zig1_memory_profile.md | bootstrap zig0 memory profile | archive (Task 3) | no active refs; contains bootstrap `zig0` profile and `tests/hello.zig` | Bootstrap-era profiling report; archive. | NONE |
| docs/development/msvc6_compatibility.md | bootstrap C++98/MSVC6 compatibility guide | archive (Task 3) | no active refs found; carries canonical disclaimer | Describes C++98 bootstrap constraints/MSVC6 compatibility; no active tooling uses it; archive original unchanged. | NONE |
| docs/tech_debt/** (4 files) | bootstrap C++ tech-debt notes | archive (Task 3) | references from archived bootstrap docs only; no active refs | Parser/typechecker/static-analyzer debt tracks C++ bootstrap; archive. | NONE |
| docs/testing/** (4 files) | bootstrap test documentation | archive (Task 3) | references `tests/`/`tests/integration`/`tests/c89_validation` and `src/include`; no active refs | Bootstrap C++ test suite docs; archive. | NONE |
| docs/Building.md | bootstrap build guide | archive (Task 3) | active `README.md` line 778 and `RELEASENOTES.md` line 696 reference it (Task 5 rewrite target/archive pointer) | Describes zig0 build with root `src/include`/`src/bootstrap`; archive. | NONE |
| docs/sf/** (AGENTS.md, QUICK_REF.md, Debugging.md, manuals/**, zig0_zig1_matriuska_bug.md) | active self-host operational/user docs | keep active; Task 5/6/7/8 edits | current workflow docs; `AGENTS.md`/`QUICK_REF.md` referenced throughout; manuals active | Keep; Task 5 rewrites stale bootstrap refs, Task 6 adds disclaimer, Tasks 7/8 amend AGENTS/QUICK_REF; ignored untracked `docs/sf/std_additions.txt` preserved untouched. | NONE |
| sf/docs/INDEX.md | active self-host docs index | keep active; Task 5 rewrite | top-level self-host docs index | Contains stale zig0 future-packing deferral and wrong `docs/sf/std_lib/`; Task 5 removes deferral and adds archive layout pointers. | NONE |
| sf/docs/.gitkeep | keep-placeholder in active sf/docs tree | keep active | none (directory placeholder) | Empty tracked placeholder for active `sf/docs/`; keep untouched/not archived. | NONE |
| sf/docs/{tech_docs/**,initial_design/**,std_lib/**} (79 files) | active self-host design/tech/std docs | keep active; Task 5/6 edits | current observed implementation/design/std docs; active refs in code/plans | Keep; Task 5 fixes stale legacy refs; Task 6 adds disclaimers to 76 missing docs. | NONE |
| sf/docs/zig0_bootstrap_manual.md | bootstrap sf doc/history | archive (Task 3) | historical refs in bootstrap docs/other archived docs; no active code/gate refs | Bootstrap-era manual/milestones/memory audit; archive original bytes unchanged. | NONE |
| sf/docs/memory_audit_m0.md | bootstrap sf doc/history | archive (Task 3) | historical refs in bootstrap docs/other archived docs; no active code/gate refs | Bootstrap-era manual/milestones/memory audit; archive original bytes unchanged. | NONE |
| sf/docs/milestone0.md | bootstrap sf doc/history | archive (Task 3) | historical refs in bootstrap docs/other archived docs; no active code/gate refs | Bootstrap-era manual/milestones/memory audit; archive original bytes unchanged. | NONE |
| sf/docs/milestone_lisp_gaps.md | bootstrap sf doc/history | archive (Task 3) | historical refs in bootstrap docs/other archived docs; no active code/gate refs | Bootstrap-era manual/milestones/memory audit; archive original bytes unchanged. | NONE |
| test/** (30 files) | root bootstrap test fixtures | archive (Task 3) | referenced by archived `scripts/memory/analyze_compiler_memory.sh`/bootstrap docs only | Root bootstrap `.zig`/`phase1_mangling` fixtures and generated scripts; archive Task 3. | NONE |
| tdocs/** (79 files) | bootstrap test-suite batch docs | archive (Task 3) | references from archived `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md` and historical `CHANGELOG.md:202` (Task 5 rewrite) | Historical batch_details docs; archive Task 3. | NONE |
| tests/analyzers/**/*.zig (61 files) + tests/analyzers/NOTES.md | active analyzer fixture corpus | keep active | referenced directly by kept `sf/src/tests/test_analyzer_bin.zig` (61 fixture paths) | Active analyzer fixtures; do not move. `NOTES.md` missing disclaimer -> Task 6. | NONE |
| tests/analyzers/self_test_dive.md | historical bootstrap deep dive | archive (Task 3) | only historical mention in active `tests/analyzers/NOTES.md:57`; no fixture refs | Historical C++-bootstrap deep dive describing `src/bootstrap/lifetime_analyzer.cpp`; not a fixture; archive Task 3. | NONE |
| tests/bugs/** (11 files incl. build_target.*) | inactive bootstrap-generated fixture/test dir | archive (Task 3) | verified zero refs with `git grep` (path and basenames) in active scripts/docs/tests | No active refs; archive Task 3 per plan. Generated build scripts reference root `src/include`. | NONE |
| tests/c89_validation/** (9 files) | bootstrap C++/historical test tree | archive (Task 3) | refs only in archived docs/tests; `.zig` fixtures unreferenced by active scripts | Bootstrap test sources/fixtures; archive Task 3; includes no active `.zig` fixture references. | NONE |
| tests/integration/** (118 files) | bootstrap C++/historical test tree | archive (Task 3) | refs only in archived docs/tests; `.zig` fixtures unreferenced by active scripts | Bootstrap test sources/fixtures; archive Task 3; includes no active `.zig` fixture references. | NONE |
| tests/import/** (2 files) | bootstrap C++/historical test tree | archive (Task 3) | refs only in archived docs/tests; `.zig` fixtures unreferenced by active scripts | Bootstrap test sources/fixtures; archive Task 3; includes no active `.zig` fixture references. | NONE |
| tests/nasty_z0_bugs/** (12 files) | bootstrap C++/historical test tree | archive (Task 3) | refs only in archived docs/tests; `.zig` fixtures unreferenced by active scripts | Bootstrap test sources/fixtures; archive Task 3; includes no active `.zig` fixture references. | NONE |
| tests/unit/** (4 files) | bootstrap C++/historical test tree | archive (Task 3) | refs only in archived docs/tests; `.zig` fixtures unreferenced by active scripts | Bootstrap test sources/fixtures; archive Task 3; includes no active `.zig` fixture references. | NONE |
| tests/build_target.sh, tests/build_target.bat | generated bootstrap test build scripts | archive (Task 3) | none active | Generated build scripts for bootstrap tests; archive Task 3. | NONE |
| tests/test_hello.sh | bootstrap test helper script | archive (Task 3) | only archived `docs/zig1_memory_profile.md`/`tests/hello.zig` context; no active refs | Builds `zig0` from root `src/bootstrap`; archive Task 3. | NONE |
| tests/*.cpp, tests/*.hpp, tests/zig_runtime.h (269 files) | bootstrap C++ unit/integration test sources | archive (Task 3) | referenced by archived `tests/build_target.*`, `test.bat`, archived docs; includes root `src/include`/`src/runtime` | All root bootstrap C++ tests; archive Task 3. | NONE |
| tests/*.zig (9 files) | root misc bootstrap/historical tests | archive (Task 3) | no active refs; `tests/hello.zig` only referenced by archived `docs/zig1_memory_profile.md` and `tests/test_hello.sh`; other files unreferenced (one stale import of nonexistent `examples/lisp_interpreter_curr`) | Archive Task 3; no active `.zig` test entrypoint references found. | NONE |
| tests/import/import_deep_dive.md | bootstrap test note/history | archive (Task 3) | none active; references root `src/bootstrap`/`src/include`/`src/runtime` | Historical bootstrap deep-dive/notes; archive Task 3. | NONE |
| tests/import/zig0_resolveCallSite_bug.md | bootstrap test note/history | archive (Task 3) | none active; references root `src/bootstrap`/`src/include`/`src/runtime` | Historical bootstrap deep-dive/notes; archive Task 3. | NONE |
| tests/integration/import_repro/bug_deep_dive.md | bootstrap test note/history | archive (Task 3) | none active; references root `src/bootstrap`/`src/include`/`src/runtime` | Historical bootstrap deep-dive/notes; archive Task 3. | NONE |
| tests/integration/import_repro/zig0_import_issue.md | bootstrap test note/history | archive (Task 3) | none active; references root `src/bootstrap`/`src/include`/`src/runtime` | Historical bootstrap deep-dive/notes; archive Task 3. | NONE |
| tests/integration/zig1_ast_memory.md | bootstrap test note/history | archive (Task 3) | none active; references root `src/bootstrap`/`src/include`/`src/runtime` | Historical bootstrap deep-dive/notes; archive Task 3. | NONE |
| tests/integration/zig1_memory_consumption.md | bootstrap test note/history | archive (Task 3) | none active; references root `src/bootstrap`/`src/include`/`src/runtime` | Historical bootstrap deep-dive/notes; archive Task 3. | NONE |
| tests/nasty_z0_bugs/nasty_bugs_zig0.md | bootstrap test note/history | archive (Task 3) | none active; references root `src/bootstrap`/`src/include`/`src/runtime` | Historical bootstrap deep-dive/notes; archive Task 3. | NONE |
| repro_xmod/** (22 files) | inactive cross-module repro tree | archive (Task 3) | verified zero refs via `git grep -F repro_xmod` across tracked active tree (outside historical plans) | No active script/gate/docs/mi_matrix references; outside canonical corpus; archive Task 3 with explicit disposition. | NONE |
| examples/z98/** (1307 files) | active example applications/tests/docs | keep active; Task 5/6 edits | active tiers/gates and docs; stale refs include `lisp_interpreter_{curr,upgraded}/b_nativ_exp.bat` and `rogue_mud{,_upgraded}/missing_features_rmud.md` (`-I`/`/I` root include paths) handled Task 5 | Keep all active examples; Task 5 updates stale include/doc refs; disclaimers added Task 6. | NONE |
| examples/README.md, examples/compiler_defects.md, examples/tls_issue.md, examples/torrent_example_defects.md, examples/Refactor std-examples.md | active example project docs | keep active; Task 5/6 edits | active examples docs; referenced by scripts/README/docs | Keep; missing disclaimers handled Task 6; `Refactor std-examples.md` stale bootstrap ref Task 5. | NONE |
| repro/** (4752 files) | active repro/corpus fixtures/docs | keep active; Task 5/6 edits | active corpus/gates (`repro/mi_matrix`, `repro/compiler_defects`, `repro/vol2_defects`, `repro/p5m5`, etc.); includes `repro/mi_matrix/union_emission_layout_xmod/NOTES.md:50` repo-absolute `src/runtime` ref handled Task 5 | Keep all active repro; Task 5 rewrites stale historical refs in NOTES/EXPECTED_FAIL/fixtures; Task 6 disclaimers. | NONE |
| stdlib_test/** (31 files) | active stdlib runtime fixtures | keep active | active `scripts/stdlib` fixtures; 31 files | Keep active; fixture goldens excluded from disclaimer discovery. | NONE |
| sf/src/** (251 files; includes `sf/src/include/**` 13 and `sf/src/tests/**` 37) | active self-hosted zig1 compiler/stdlib/runtime snapshots/tests | keep active | all active build/seed/tiers/gates; provenance comments allowlisted | Do not move; only six provenance allowlist hits; active compiler/stdlib unchanged. | NONE |
| .superpowers/** (215 tracked files) | tracked SDD reports/ledgers | keep untouched; excluded from archive/scans/disclaimer requirement | excluded by spec from active scans and disclaimer discovery; not active project build/test input | Per spec `.superpowers/**` reports/ledgers stay untouched and are not archived or edited; counted in baseline for coverage. | NONE |
| docs/superpowers/{plans,specs,reviews}/** (351 files) | historical plans/specs/reviews | keep untouched | historical records only; excluded from active scans/disclaimer requirement | Do not edit historical records per policy; future DDraw/y2038 due files kept untouched and excluded from scope. | NONE |
| release/seed/** (CHANGELOG.md + seed archives) | active release seed docs/artifacts | keep active (CHANGELOG disclaimer Task 6) | active release seed v183; archives unchanged | `release/seed/CHANGELOG.md` missing disclaimer -> Task 6; seed archives not moved/rotated. | NONE |
| root active docs README.md, CHANGELOG.md, STD_README.MD, RELEASENOTES.md, LICENSE, .gitignore | active repo docs/config | keep active; Task 5/6/12/13 edits | root docs referenced/current | Keep; stale bootstrap links cleaned Task 5; disclaimers added Task 6 except LICENSE/.gitignore not prose docs. | NONE |
| docs/development/bootstrap-archive-audit.md | new Task 1 audit report | keep active (created this task) | self-excluded from dependency scan; carries canonical disclaimer | This audit; active and disclaimer-present. | NONE |

### 2.1 Explicitly kept-active list

| Path | Reason / active reference |
|---|---|
| `sf/src/** (incl. sf/src/include/**, sf/src/tests/**)` | active compiler/stdlib/generated runtime/test sources; never moved |
| `examples/z98/**` | active examples/tiers/gates |
| `repro/** (active corpus/repro)` | active corpus/repro/gates |
| `stdlib_test/**` | active stdlib fixtures |
| `tests/analyzers/** (.zig fixtures + NOTES.md)` | referenced by sf/src/tests/test_analyzer_bin.zig |
| `docs/reference/Language_Spec_Z98.md` | binding language spec |
| `docs/reference/Caveats_and_Workarounds.md (trimmed active copy)` | current self-host §0 only after split |
| `docs/sf/**` | active operational/user docs (AGENTS/QUICK_REF/manuals/etc.) |
| `sf/docs/INDEX.md, sf/docs/.gitkeep, sf/docs/tech_docs/**, sf/docs/initial_design/**, sf/docs/std_lib/**` | active self-host docs |
| `docs/superpowers/{plans,specs,reviews}/**` | historical records untouched |
| `scripts/closeout/verify_upgraded.sh` | active closeout gate; Task 4 updates stale default/echo lines |
| `root active docs README.md, CHANGELOG.md, STD_README.MD, RELEASENOTES.md` | active root docs |
| `examples/README.md, examples/compiler_defects.md, examples/tls_issue.md, examples/torrent_example_defects.md, examples/Refactor std-examples.md` | active example docs |
| `release/seed/CHANGELOG.md + release seed archives` | active seed docs/artifacts |
| `docs/development/bootstrap-archive-audit.md` | this active audit report |

### 2.2 Archive candidate manifest rows (summary)

| Archive candidate | Planned destination (Task 2/3; not moved yet) | File count | Disposition |
|---|---|---:|---|
| `src/bootstrap/**` | `archive/zig0/src/bootstrap/**` | 46 | archive |
| `src/include/**` | `archive/zig0/src/include/**` | 53 | archive |
| `src/runtime/**` | `archive/zig0/src/runtime/**` | 2 | archive |
| `examples/zig0/**` | `archive/zig0/examples/zig0/**` | 147 | archive |
| `examples/build_target.sh` | `archive/zig0/examples/build_target.sh` | 1 | archive |
| `examples/build_target.bat` | `archive/zig0/examples/build_target.bat` | 1 | archive |
| `root bootstrap docs (README_zig0_bootstrap.md, Agents.md, AI_tasks.md, codegen_quick_refactor.MD, missing_features_for_jsonparser.md, test_suite_status_forward.md)` | `archive/zig0/<same root path>` | 6 | archive |
| `root legacy scripts (build.bat, build_target.bat, build_target.sh, clean.bat, run_all_tests.bat, test.bat)` | `archive/zig0/<same root path>` | 6 | archive |
| `sf/scripts/** (8 files: build.sh, build_release.sh, build_test.sh, differential_test.sh, memory_profile.sh, validate_c89.sh, parse_dbg.sh, parse_dbg.py)` | `archive/zig0/sf/scripts/**` | 8 | archive |
| `scripts/memory/analyze_compiler_memory.sh; scripts/clean_binaries.{sh,bat}; scripts/setup_clean_env.{sh,bat}` | `archive/zig0/scripts/**` | 5 | archive |
| `docs/design/**` | `archive/zig0/docs/design/**` | 12 | archive |
| `docs/reference/Caveats_and_Workarounds.md (unchanged original)` | `archive/zig0/docs/reference/Caveats_and_Workarounds.md` | 1 | archive |
| `docs/reference bootstrap docs (12 files listed in matrix) + RELEASENOTES_0.12.1.md` | `archive/zig0/docs/reference/**` | 13 | archive |
| `docs/zig1_memory_profile.md, docs/development/msvc6_compatibility.md, docs/Building.md` | `archive/zig0/<same path>` | 3 | archive |
| `docs/tech_debt/**` | `archive/zig0/docs/tech_debt/**` | 4 | archive |
| `docs/testing/**` | `archive/zig0/docs/testing/**` | 4 | archive |
| `sf/docs/{zig0_bootstrap_manual,memory_audit_m0,milestone0,milestone_lisp_gaps}.md` | `archive/zig0/sf/docs/*.md` | 4 | archive |
| `sf/lib/std.zig` | `archive/zig0/sf/lib/std.zig` | 1 | archive (Task 2) |
| `sf/tests/test_lexer_integer_decimal.zig, sf/tests/test_runner.zig` | `archive/zig0/sf/tests/**` | 2 | archive (Task 3) |
| `test/**` | `archive/zig0/test/**` | 30 | archive |
| `tdocs/**` | `archive/zig0/tdocs/**` | 79 | archive |
| `tests bootstrap files/dirs (all tests/** except tests/analyzers/** .zig and tests/analyzers/NOTES.md)` | `archive/zig0/tests/**` | 438 | archive |
| `repro_xmod/**` | `archive/zig0/repro_xmod/**` | 22 | archive |

### 2.3 Non-candidate / inline classification notes

- `tests/bugs/**` verified inactive (no active refs) -> archive Task 3, including `tests/bugs/build_target.sh`/`.bat`; `tests/analyzers/**` `.zig` fixtures are active (referenced by `sf/src/tests/test_analyzer_bin.zig`) and are not archived.
- `repro_xmod/**` explicit disposition: archive Task 3 (22 `.zig` files, zero references in active scripts/gates/docs/corpus).
- Generated `build_target.*` scripts: root `build_target.sh`/`.bat`, `examples/build_target.*`, `tests/build_target.*`, `tests/bugs/build_target.*`, `test/phase1_mangling/build_target.*`, and `examples/zig0/**/build_target.*` are bootstrap/generated legacy scripts and are archived; active `examples/z98/**/build_target.*` and compiler-emitted dump-dir `build_target.*` references remain valid/active.
- `scripts/closeout/verify_upgraded.sh` kept active per plan; Task 4 only updates stale default/echo lines.
- `docs/reference/Caveats_and_Workarounds.md` split preserves unchanged original bytes in archive and creates active §0-only copy (Task 3).
- `sf/lib/std.zig` (bootstrap-only std stub) archives Task 2; `sf/tests/{test_lexer_integer_decimal,test_runner}.zig` (bootstrap-era unreferenced sf test files) archive Task 3; `sf/docs/.gitkeep` stays active. Tracked `.superpowers/**` (215 files) is excluded from classification/archive/scan/disclaimer sets per spec.

## 3. Disclaimer Matrix (Step 3)

Canonical sentence (exact):

```text
Z98 is an independent project and is not affiliated with the official Zig project.
```

### 3.1 Discovery and exclusion rules

Discovery set at baseline: every tracked `*.md`/`*.MD` file **plus active non-Markdown README/NOTES prose docs** (tracked manual HTML README pages `docs/sf/manuals/pages/en/readme.html` and `docs/sf/manuals/pages/root/readme.html`), excluding historical `docs/superpowers/{plans,specs,reviews}/**`, archived originals under `archive/zig0/**` (except `archive/zig0/README.md`), `.superpowers/**` (215 tracked reports/ledgers), `.git/**`, `lin_bin/**`, `release/staging/**`, and fixture expectation/golden files (`expected*.txt`, `*.golden`). This report (`docs/development/bootstrap-archive-audit.md`) is active, included, and carries the sentence. Task 4's disclaimer gate must include these two active prose HTML README paths explicitly (in addition to `*.md`/`*.MD`) or the requirement can otherwise miss them.

- Baseline discovery before this report existed: **842 docs = 32 present / 810 missing** (`840` Markdown docs + `2` active HTML README pages).
- Including this new report: **843 docs = 33 present / 810 missing**.
- Archive-bound docs in discovery: **22 present / 137 missing** (after Task 2/3 moves, archived originals are exempt; see per-row action).
- Historical docs excluded from discovery: **351 total = 0 present / 351 missing** (plans 202, specs 143, reviews 6; all historical, not edited).

### 3.2 Known gap rows (must appear; also in full table below)

| path | present | action |
|---|---|---|
| `CHANGELOG.md` | no | Task 6 add canonical sentence |
| `STD_README.MD` | no | Task 6 add canonical sentence |
| `docs/sf/AGENTS.md` | no | Task 6 add canonical sentence |
| `docs/sf/QUICK_REF.md` | no | Task 6 add canonical sentence |
| `sf/docs/INDEX.md` | no | Task 6 add canonical sentence |
| `release/seed/CHANGELOG.md` | no | Task 6 add canonical sentence |
| `examples/README.md` | no | Task 6 add canonical sentence |
| `examples/compiler_defects.md` | no | Task 6 add canonical sentence |
| `examples/tls_issue.md` | no | Task 6 add canonical sentence |
| `docs/zig1_memory_profile.md` | no | Archive Task 3 (bootstrap doc); archived original exempt (do not edit) |
| `tests/analyzers/NOTES.md` | no | Task 6 add canonical sentence |
| `scripts/self_compile/README.md` | no | Task 6 add canonical sentence |
| `scripts/stdlib/ws_sha1_scope_fixture/README.md` | no | Task 6 add canonical sentence |
| `docs/sf/manuals/pages/en/readme.html` | no | Task 6 add canonical sentence (active prose HTML README; Task 4 gate must cover) |
| `docs/sf/manuals/pages/root/readme.html` | no | Task 6 add canonical sentence (active prose HTML README; Task 4 gate must cover) |

### 3.3 Historical/archive gaps reported separately

- Historical `docs/superpowers/{plans,specs,reviews}/**`: 351 missing / 351 (0 present); left untouched by policy. Breakdown: plans 202, specs 143, reviews 6.
- Archived-original candidates (pre-move, currently in active discovery): 137 missing / 159. These move to `archive/zig0/**` in Tasks 2-3 and are exempt as archived originals; new `archive/zig0/README.md` (Task 2) must carry the canonical sentence; active `docs/reference/Caveats_and_Workarounds.md` replacement must carry it.
- Non-Markdown active prose HTML README pages: `docs/sf/manuals/pages/en/readme.html` and `docs/sf/manuals/pages/root/readme.html` both lack the canonical sentence; Task 6 adds it. Task 4 gate must explicitly include these two paths (or document a precise exemption; audit recommends inclusion) because the `*.md`/`*.MD` glob alone misses them.
- Historical/archive gaps are not edited into historical plans/specs/reviews or archived originals.

### 3.4 Full discovery matrix (path | present | action)

| path | present | action |
|---|---|---|
| `AI_tasks.md` | no | Archive Task 2 (root bootstrap document); archived original exempt (do not edit) |
| `Agents.md` | no | Archive Task 2 (root bootstrap document); archived original exempt (do not edit) |
| `CHANGELOG.md` | no | Task 6 add canonical sentence |
| `README.md` | yes | NONE (already present) |
| `README_zig0_bootstrap.md` | yes | Archive Task 2 (root bootstrap document); archived original exempt (do not edit) |
| `RELEASENOTES.md` | yes | NONE (already present) |
| `STD_README.MD` | no | Task 6 add canonical sentence |
| `codegen_quick_refactor.MD` | no | Archive Task 2 (root bootstrap document); archived original exempt (do not edit) |
| `docs/Building.md` | yes | Archive Task 3 (bootstrap doc); archived original exempt (do not edit) |
| `docs/design/AST_Parser.md` | yes | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/Bootstrap_type_system_and_semantics.md` | yes | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/C89_Codegen.md` | yes | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/COMPATIBILITY.md` | no | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/CompilationPipeline.md` | no | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/ControlFlowLifter.md` | no | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/DESIGN.md` | yes | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/Lexer.md` | yes | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/NETWORKING.md` | no | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/TypeChecker.md` | no | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/Z98_BOOTSTRAP_CAPABILITIES.md` | no | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/design/static_analyzers.md` | no | Archive Task 3 (bootstrap design docs); archived original exempt (do not edit) |
| `docs/development/bootstrap-archive-audit.md` | yes | NONE (created with canonical disclaimer) |
| `docs/development/msvc6_compatibility.md` | yes | Archive Task 3 (bootstrap doc); archived original exempt (do not edit) |
| `docs/reference/Caveats_and_Workarounds.md` | no | Task 3 split: archive original unchanged; add canonical sentence to new active §0 copy |
| `docs/reference/Language_Spec_Z98.md` | yes | NONE (already present) |
| `docs/reference/RELEASENOTES_0.12.1.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/builtins.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/c89_emission.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/compilation_model.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/cross_compatibility_tests.md` | no | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/function_signatures_c89.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/generic_functions_c89.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/multi_file_considerations.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/name_collision_rules.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/name_mangling.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/runtime_api.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/template_instantiation_detection.md` | yes | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/reference/z98_bootstrap_manual.md` | no | Archive Task 3 (bootstrap reference doc); archived original exempt (do not edit) |
| `docs/sf/AGENTS.md` | no | Task 6 add canonical sentence |
| `docs/sf/Debugging.md` | no | Task 6 add canonical sentence |
| `docs/sf/QUICK_REF.md` | no | Task 6 add canonical sentence |
| `docs/sf/manuals/README.md` | no | Task 6 add canonical sentence |
| `docs/sf/manuals/pages/en/readme.html` | no | Task 6 add canonical sentence (active prose HTML README; Task 4 gate must cover) |
| `docs/sf/manuals/pages/root/readme.html` | no | Task 6 add canonical sentence (active prose HTML README; Task 4 gate must cover) |
| `docs/sf/zig0_zig1_matriuska_bug.md` | no | Task 6 add canonical sentence |
| `docs/tech_debt/parser_lexer.md` | no | Archive Task 3 (bootstrap tech-debt notes); archived original exempt (do not edit) |
| `docs/tech_debt/static_analyzers.md` | no | Archive Task 3 (bootstrap tech-debt notes); archived original exempt (do not edit) |
| `docs/tech_debt/type_checker_debt.md` | no | Archive Task 3 (bootstrap tech-debt notes); archived original exempt (do not edit) |
| `docs/tech_debt/typechecker_memory.md` | no | Archive Task 3 (bootstrap tech-debt notes); archived original exempt (do not edit) |
| `docs/testing/TESTING.md` | yes | Archive Task 3 (bootstrap test docs); archived original exempt (do not edit) |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md` | no | Archive Task 3 (bootstrap test docs); archived original exempt (do not edit) |
| `docs/testing/c89_validation.md` | yes | Archive Task 3 (bootstrap test docs); archived original exempt (do not edit) |
| `docs/testing/integration_tests.md` | yes | Archive Task 3 (bootstrap test docs); archived original exempt (do not edit) |
| `docs/zig1_memory_profile.md` | no | Archive Task 3 (bootstrap doc); archived original exempt (do not edit) |
| `examples/README.md` | no | Task 6 add canonical sentence |
| `examples/Refactor std-examples.md` | no | Task 6 add canonical sentence |
| `examples/compiler_defects.md` | no | Task 6 add canonical sentence |
| `examples/tls_issue.md` | no | Task 6 add canonical sentence |
| `examples/torrent_example_defects.md` | no | Task 6 add canonical sentence |
| `examples/z98/days_in_month/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/days_in_month/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/demo/tls_demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/demo/tls_demo/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/demo/tls_demo/caconv/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/demo/wireguard_demo/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/demo/wireguard_demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/fibonacci/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/fibonacci/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/func_ptr_return/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/func_ptr_return/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/game_of_life/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/game_of_life/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/game_of_life/missing_features_gol.md` | no | Task 6 add canonical sentence |
| `examples/z98/gfx_demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/heapsort/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/heapsort/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/hello/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/hello/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/json_parser/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/json_parser/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/json_parser_upgraded/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/json_parser_upgraded/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/json_parser_workaround/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/json_parser_workaround/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_adv/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_adv/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_curr/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_curr/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_curr/missing_features_lisp.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_curr/stress_expressions.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_upgraded/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_upgraded/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_upgraded/demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_upgraded/missing_features_lisp.md` | no | Task 6 add canonical sentence |
| `examples/z98/lisp_interpreter_upgraded/stress_expressions.md` | no | Task 6 add canonical sentence |
| `examples/z98/lzw/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/lzw/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/mandelbrot/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/mandelbrot/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/mud_server/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/mud_server/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/mud_server/demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/mud_server/missing_features_mud.md` | no | Task 6 add canonical sentence |
| `examples/z98/prime/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/prime/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/qrtool/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/qrtool/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/quicksort/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/quicksort/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/bugs_dive.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/docs/DESIGN.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/docs/WEEK_BY_WEEK.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/docs/Z98_WORKAROUNDS.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud/missing_features_rmud.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/bugs_dive.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/docs/DESIGN.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/docs/WEEK_BY_WEEK.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/docs/Z98_WORKAROUNDS.md` | no | Task 6 add canonical sentence |
| `examples/z98/rogue_mud_upgraded/missing_features_rmud.md` | no | Task 6 add canonical sentence |
| `examples/z98/sort_strings/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/sort_strings/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/tco_defer/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/tco_defer/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/tco_factorial/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/tco_factorial/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/tco_return_try/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/tco_return_try/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/undersanded/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/undersanded/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/undersanded/tests/fixtures/economy_full.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98arch/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98arch/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98clip/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98clip/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98dav/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98dav/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98dav/tests/fixtures/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98dav/tests/fixtures/golden/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98drop/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98epub/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98epub/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98epub/tests/fixtures/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98epub/tests/fixtures/golden/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98feed/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98feed/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98feed/tests/fixtures/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98feed/tests/fixtures/golden/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98gem/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98gem/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98irc/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98irc/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98print/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98print/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98res/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98res/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98shot/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98sky/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98sky/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98time/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98time/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98tls/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98tls/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98tls/tests/fixtures/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98up/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98up/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98view/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98view/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98wall/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98wall/WIN98.md` | no | Task 6 add canonical sentence |
| `examples/z98/z98zip/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9dbg/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9edit/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9gb/KNOWN_GAPS.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9gb/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9gb/testdata/golden/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9gb/testdata/roms/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9git/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9play/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9play/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9torr/NOTES.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9torr/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9torr/demo/README.md` | no | Task 6 add canonical sentence |
| `examples/z98/z9zstddecomp/README.md` | no | Task 6 add canonical sentence |
| `examples/zig0/fibonacci/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/func_ptr_return/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/game_of_life/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/game_of_life/missing_features_gol.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/heapsort/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/hello/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lisp_interpreter/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lisp_interpreter_curr/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lisp_interpreter_curr/missing_features_lisp.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lisp_interpreter_curr/stress_expressions.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lisp_interpreter_diag/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lisp_interpreter_diag/missing_features_lisp.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lisp_interpreter_diag/stress_expressions.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/lzw/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/mandelbrot/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/mud_server/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/mud_server/missing_features_mud.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/prime/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/quicksort/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/rogue_mud/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/rogue_mud/bugs_dive.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/rogue_mud/docs/DESIGN.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/rogue_mud/docs/WEEK_BY_WEEK.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/rogue_mud/docs/Z98_WORKAROUNDS.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/rogue_mud/missing_features_rmud.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `examples/zig0/sort_strings/README.md` | no | Archive Task 2 (bootstrap example tree); archived original exempt (do not edit) |
| `missing_features_for_jsonparser.md` | no | Archive Task 2 (root bootstrap document); archived original exempt (do not edit) |
| `release/seed/CHANGELOG.md` | no | Task 6 add canonical sentence |
| `repro/addr_of_deref/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/anon_init_if_arm/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/anon_init_var_decl/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/capture_rename/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D16_assignment_switch_parity/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D17_optional_array_return/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D18_nested_array_field_store/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D19_module_type_values/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D20_void_cascade/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D21_oracle_ref_staleness/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D22_owc_bare_fnptr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D23_mingw_fnptr_cast/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D24_untyped_nested_array_literal/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D25_fixed_array_return/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D26_cross_module_fn_alias/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D28_zero_length_array_const/README.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/D32_module_const_first_match/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/compiler_defects/README.md` | no | Task 6 add canonical sentence |
| `repro/comptime_fold_typed_payload/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/comptime_i64_big_negative/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/comptime_i64_negative/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/comptime_signed_divmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/comptime_signed_negate/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/deref_store_param_addr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/deref_store_scalar_addr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/for_in_array/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/for_in_counter/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/index_compound_store/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/EXPECTED_FAIL.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/anon_errset_comparison/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/anon_init_orelse_rhs/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/arena_multi_inst_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/array_manyptr_type/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/array_of_slices_literal_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/array_tagged_union_read/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/array_value_copy/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/async_frame_global_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/async_frame_structret_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/async_wrapper_eu_payload_ok_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/catch_block_implicit_expr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_array_size_gap/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_binop_not_folded/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_compare_reject_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_const_chain/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_float_compare_reject_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_if_noelse_deadarm_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_lower_ignores_fold/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/comptime_u64_fold_overflow/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/conditional_import_if_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/conditional_import_lazy_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/conditional_import_switch_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/console_builtin_test/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/copied_tag_compare_reject_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/cred_hygiene_bad_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/cred_hygiene_good_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d16_assignment_switch_parity_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d19_module_type_values_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d20_void_cascade_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d21_oracle_ref_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d29_hidden_name_exported_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_for_value_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_optional_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_row_copy_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_to_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_to_global_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_to_local_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_to_ptr_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_to_row_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_array_param_union_payload_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_nested_array_param_to_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_nested_array_param_to_global_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_nested_array_param_to_row_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_ptr_array_destinations_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_row_sources_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_stored_source_controls_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_stored_source_nested_ptr_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_stored_source_optional_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_stored_source_row_copy_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_stored_source_union_payload_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d31_value_union_stores_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d32_module_const_shadow_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d33_intcast_param_shadow_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d34_catch_noreturn_indirect_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d35_undefined_struct_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d36_fast_return_undefined_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d37_local_module_const_index_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/d38_cross_module_const_order_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/dup_optptr_field_emit/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/dup_val_field_emit/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_array_copy_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_assign_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_assoc_chain_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_capture_control_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_catch_labeled_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_conflation_control_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_enum_ext_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_enum_switch_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_global_alias_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_labeled_ctrl_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_local_dedup_cap_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_lower_crash_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_mangler_collision_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_misc_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_no_member_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_opt10_assign_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_opt_fptr_wrap_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_orelse_block_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_orelse_control_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_orelse_labeled_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_orelse_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_pal_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_request_member_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_sibling_payload_catchcap_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_sibling_payload_ifcap_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_sibling_payload_nestedarm_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_sibling_payload_scale_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_sibling_payload_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_temp_index_drift_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_tu_switch_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_type_storage_control_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_type_storage_extern_struct_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_type_storage_extern_threealias_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_type_storage_extern_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_call_control_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_call_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_temp_control_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_temp_enum_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_temp_multi_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_temp_payload_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_temp_scale_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_void_temp_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/emission_zT_undeclared_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/enum_u64_max_ok_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/errset_cross_set_compare/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/extern_runtime_symbol_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/field_store_drop/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fn_ptr_local_bare/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fn_ptr_signature_ok_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fn_ptr_signature_reject_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fn_ptr_struct_field/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fn_varargs_body/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fn_varargs_unsupported/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fnptr_opt_aggregate_coerce_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/fnptr_opt_aggregate_emit_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/func_ptr_return_type/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/global_null_init_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/ice_literal_overflow/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/import_extern_c/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/inferred_errorset_fnptr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/inferred_errorset_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/intcast_range_check/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/io_builtin_test/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/iswindows_deadarm_cond_if_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/iswindows_deadarm_errunion_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/iswindows_deadarm_prune_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/cdecl_def_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d14_http2_wrapper_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d14_original_http2_eu/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d14_sync_tail_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d14_tail_http2_wrapper_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d14_two_level_matrix/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d15_31_diff/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d15_assignment_void/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/d15_parity/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/expected_type_contract/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/expected_type_contract/results/compilers.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/lazy_import_fold_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/lazy_import_unparsable_dead_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/nested_agg_write_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/stdcall_def_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/stdout_order_ok/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/known_excluded/switch_value_mixed_type_repro/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/labeled_stmt_unhandled/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/load_global_array_copy/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/lzw_builtin_call_crash/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/lzw_cross_module_error_set/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/lzw_error_set_member_comparison/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/lzw_error_set_typedef/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/lzw_eu_return_mismatch/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/lzw_local_var_undeclared/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/manifest.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/mingw_app_libs_missing_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/mingw_log_separation_origin_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/mingw_longlong_c89_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/mingw_z98drop_crash_provenance_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/mod_silent_drop_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/module_as_value/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/module_const_fn_call/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/module_pub_var_int/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/module_pub_var_struct/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/module_untyped_array_init_ok_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/module_var_mutable/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/nested_field_store_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/nested_field_store_xmod2/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/net_builtin_test/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/opt_extern_ptr_file/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/opt_slice_null/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/opt_slice_null_multi/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/opt_slice_null_return/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/opt_slice_null_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/owc_cdecl_def_fnptr_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/owc_extern_def_cross_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/owc_extern_def_selfdecl_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/owc_injected_proto_prefix_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_array_type_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_discard_if_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_many_ptr_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_selfblok_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_shadow_local_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_slice_expr_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_specifier_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_strict_comma_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_switch_comma_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_trailing_comma_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_value_if_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_value_if_xmod_cross/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_wrap_arith_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/parsergap_zeroarr_slice_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/pathnorm_dup_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/plat_stubs_missing_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/ptr_to_int_void_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/ptrcast_slice_field_type/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/ptrcast_slice_field_void/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/ptrcast_slice_field_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/ptroint_arena_offset/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/sat_i64_mul/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/sat_signed_battery/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/self_embed_optional_cycle/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/shadow_related_span_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/sizeof_struct_union_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/slice_index_field_store_oob_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/slice_index_field_store_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/slice_of_array_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/slice_of_slice_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/std_import_bare_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_aes256gcm_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_bmp_read_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_clipboard_filter_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_dav_ops_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_dav_perf_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_dav_propfind_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_dav_redirect_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_deflate_gzip_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_epub_chapter_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_epub_limits_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_epub_links_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_epub_spine_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_epub_toc_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_epub_workspace_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_flow_limits_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_flow_offset_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_flow_paginate_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_flow_perf_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_flow_wrap_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_gemini_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_gif_decode_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_html_caps_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_html_elements_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_html_flow_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_html_table_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_html_tolerance_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_http_continue_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_http_put_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_image_font_blend_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_image_resize_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ipp_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_irc_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_iso8601_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_jpeg_decode_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_jpeg_reject_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_jpeg_scale_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_json_events_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_json_limits_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_jsonw_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_mldsa_core_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_mldsa_kat_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_mlkem_core_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_mlkem_kat_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_owc_literal_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_owc_nameblob_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_png_decode_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_png_downscale_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_png_encode_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_png_reject_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_pngenc_fixed_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_pnm_decode_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_pq_hybrid_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_pq_roots_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_pq_test_registry_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ps_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_pwg_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_qr_dib_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_qr_large_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_resident_launch_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_rss_atom_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_rss_dates_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_rss_limits_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_rss_markup_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_rss_perf_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_rss_rss_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_rss_stream_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_shake_kat_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_shell_lan_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_slhdsa_core_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_slhdsa_kat_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tga_decode_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_time_date_http_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_time_date_rfc3339_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tls13_aes256_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tls_hrr_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tls_large_chain_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tls_line_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tls_pq_fallback_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tls_pq_handshake_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_tls_tofu_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_flags_panic_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_pager_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_progress_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_qr_order_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_qr_order_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_table_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_tree_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ui_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_upload_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_wg_transport_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ws_fragments_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ws_frames_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ws_fuzz_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ws_handshake_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ws_limits_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ws_perf_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_ws_replay_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_x509_pq_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_x509_pss_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_attrs_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_carry_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_encoding_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_fuzz_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_limits_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_ns_xmod/PROVENANCE.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_ns_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_parser_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_perf_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_security_xmod/PROVENANCE.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_xml_security_xmod/README.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/stdlib_zip_extract_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/strictzig_brace_if_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_expr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_labeled/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_mixed_kinds/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_multi/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_nested/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_nodefault/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_single/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_while/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_xmod_expr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_xmod_nodefault/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_char_xmod_while/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_mixed_case_argtype/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_on_error_anon/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/switch_on_error_named/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tagged_payload_store_reject_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tagged_payload_whole_reassign_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tagged_tag_member_shadow_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tagged_tag_sugar_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tagged_union_cmp_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tu_field_store_ptr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tu_ptrcast_copy/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/tu_uninit_data_void/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/typeres_unhandled_node/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/undef_arr_struct_literal/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/union_emission_layout_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/union_keyword_tag_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/union_literal_nested_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_boundary_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_boundary_xmod_err/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_chain_r2/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_count_r3/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_ifexpr_ctl_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_ifexpr_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_mimic_r6v2/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_nested_r5/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_payload_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_struct_xmod_r1/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_switchexpr_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_tagprobe_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_u64cast_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_volume_r4/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/voiddecl_xmodtype_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/widthbits_union_intconst_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m2_gdi_gfx_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m2_shell_gfx_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m2_shell_resident_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m3_px_variable_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m3_screen_metrics_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m3_wallpaper_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m4a_lan_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m4a_qr_window_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m4a_resident_launch_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m4c_clipboard_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m4c_file64_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_m4d_gfx_scroll_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/win_postm4d_shell_binding_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/wrap_signed_battery/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/xmod_amp_arena_union_store/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/xmod_field_store_index/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/xmod_global_field_access/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/xmod_pub_const_global/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/zT_missing_fwd_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/mi_matrix/zero_len_array_init_xmod/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/negative_intcast_ice/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/optional_null_vardecl_init/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/dav/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/epub/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/flow/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/fuzz/dav/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/fuzz/epub/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/fuzz/rss/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/fuzz/ws/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/fuzz/xml/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/html/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/perf/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/rss/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/ws/README.md` | no | Task 6 add canonical sentence |
| `repro/p5m5/xml/README.md` | no | Task 6 add canonical sentence |
| `repro/paren_compound_store/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/paren_deref_store/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/switch_capture_name_reuse/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/tagged_union_anon_return/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/tagged_union_payload/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/tagged_union_same_type/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/tagged_union_slice_payload/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D01_defer_segfault/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D02_enum_switch_ranges/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D03_missing_else/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D04_tuple/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D05_slice_to_manyptr/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D06_float_union/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D07_nontuple_print/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D08_errset_capture/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D09_bare_union_offsetof/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D10_single_ptr_index/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D11_qualified_capture/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/D12_const_discard_slice/NOTES.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/README.md` | no | Task 6 add canonical sentence |
| `repro/vol2_defects/S01_print_nontuple_args/NOTES.md` | no | Task 6 add canonical sentence |
| `scripts/self_compile/README.md` | no | Task 6 add canonical sentence |
| `scripts/stdlib/ws_sha1_scope_fixture/README.md` | no | Task 6 add canonical sentence |
| `sf/docs/INDEX.md` | no | Task 6 add canonical sentence |
| `sf/docs/initial_design/AI_TASKS_sf.md` | no | Task 6 add canonical sentence |
| `sf/docs/initial_design/AST_LIR_Lowering_p2.md` | no | Task 6 add canonical sentence |
| `sf/docs/initial_design/AST_PARSER_p2.md` | yes | NONE (already present) |
| `sf/docs/initial_design/COMPLEMENT.md` | no | Task 6 add canonical sentence |
| `sf/docs/initial_design/Design_p2.md` | yes | NONE (already present) |
| `sf/docs/initial_design/ERROR_HANDLING_p2.md` | no | Task 6 add canonical sentence |
| `sf/docs/initial_design/Import_Symbol_reg.md` | no | Task 6 add canonical sentence |
| `sf/docs/initial_design/LIR_C89_Emission_p2.md` | no | Task 6 add canonical sentence |
| `sf/docs/initial_design/Lexer_sf.md` | yes | NONE (already present) |
| `sf/docs/initial_design/RUNTIME_PAL_p2.md` | yes | NONE (already present) |
| `sf/docs/initial_design/STATIC_ANALYZERS_p2.md` | yes | NONE (already present) |
| `sf/docs/initial_design/TEST_HARNESS_p2.md` | yes | NONE (already present) |
| `sf/docs/initial_design/TYPE_SYSTEM_p2.md` | yes | NONE (already present) |
| `sf/docs/initial_design/z98_external.md` | no | Task 6 add canonical sentence |
| `sf/docs/memory_audit_m0.md` | no | Archive Task 3 (bootstrap sf doc); archived original exempt (do not edit) |
| `sf/docs/milestone0.md` | no | Archive Task 3 (bootstrap sf doc); archived original exempt (do not edit) |
| `sf/docs/milestone_lisp_gaps.md` | no | Archive Task 3 (bootstrap sf doc); archived original exempt (do not edit) |
| `sf/docs/std_lib/_template.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/asn1.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/async_stream.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/bits_math.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/cipher.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/codecs.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/collections.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/crypto.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/dav.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/debug_map.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/deflate.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/ecc.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/epub.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/flow.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/fold.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/gemini.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/gfx.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/hpa.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/html.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/http.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/io.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/ipp.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/irc.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/memory.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/net.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/noise.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/num.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/os_time.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/pathfind.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/physics.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/ps.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/pwg.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/rand.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/rss.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/tcpip.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/text.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/tls.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/ui.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/wireguard.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/ws.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/x509.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/xml.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/z9dbg.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/z9edit.md` | no | Task 6 add canonical sentence |
| `sf/docs/std_lib/zstd.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/00_lexer_parser.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/00_shared_infra.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/01_import_resolution.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/02_symbol_registration.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/03_type_resolution.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/04_comptime_eval.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/05_semantic_analysis.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/06_static_analyzers.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/07_lir_lowering.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/08_c89_emission.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/09_pipeline_orchestration.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/10_c_runtime.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/11_build_system.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/12_async_coroutines.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/13_windows_support.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/14_p5_tool_suite.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/Additional_C_emitters.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/INDEX.md` | no | Task 6 add canonical sentence |
| `sf/docs/tech_docs/Other_arch_supp.md` | no | Task 6 add canonical sentence |
| `sf/docs/zig0_bootstrap_manual.md` | no | Archive Task 3 (bootstrap sf doc); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_1.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_10.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_11.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_12.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_13.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_14.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_15.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_16.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_17.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_18.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_19.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_2.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_20.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_21.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_22.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_23.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_24.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_25.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_26.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_27.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_28.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_29.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_3.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_30.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_31.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_32.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_33.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_34.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_35.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_36.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_37.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_38.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_39.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_4.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_40.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_41.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_42.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_43.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_44.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_45.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_46.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_47.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_48.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_49.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_5.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_50.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_51.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_52.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_53.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_54.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_55.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_56.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_57.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_58.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_6.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_60.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_61.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_62.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_63.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_65.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_66.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_67.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_68.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_69.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_7.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_70.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_71.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_72.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_73.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_74.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_75.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_7_debug.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_8.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_80.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_9.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_9a.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_9b.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details_9c.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `tdocs/tests/batch_details__bugs.md` | no | Archive Task 3 (bootstrap tests/docs); archived original exempt (do not edit) |
| `test_suite_status_forward.md` | no | Archive Task 2 (root bootstrap document); archived original exempt (do not edit) |
| `tests/analyzers/NOTES.md` | no | Task 6 add canonical sentence |
| `tests/analyzers/self_test_dive.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |
| `tests/import/import_deep_dive.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |
| `tests/import/zig0_resolveCallSite_bug.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |
| `tests/integration/import_repro/bug_deep_dive.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |
| `tests/integration/import_repro/zig0_import_issue.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |
| `tests/integration/zig1_ast_memory.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |
| `tests/integration/zig1_memory_consumption.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |
| `tests/nasty_z0_bugs/nasty_bugs_zig0.md` | no | Archive Task 3 (bootstrap tests); archived original exempt (do not edit) |

## 4. Bootstrap Dependency Matrix and Provenance Allowlist (Step 4)

### 4.1 Scan scope and anchored rules

Scanned baseline tracked files (excluding historical `docs/superpowers/{plans,specs,reviews}/**`, tracked `.superpowers/**` (215 files), `.git/**`, `lin_bin/**`, `release/staging/**`) across active trees and candidate trees: `sf/src`, `sf/scripts` (all legacy), `sf/lib`, `sf/tests`, `scripts`, `examples/z98`, `examples/zig0` (candidate), active `repro`, `stdlib_test`, active/candidate `tests`, active/candidate `docs`, `sf/docs`, root files. Gate script (future Task 4) and this audit report are self-excluded by policy.

Forbidden tokens searched (anchored root tokens, not substrings):

- `src/bootstrap/`, `src/include/`, `src/runtime/`, `examples/zig0/`, `test/`, `tdocs/`, `docs/design/`
- explicit bootstrap `docs/reference/` files: `builtins.md`, `c89_emission.md`, `compilation_model.md`, `cross_compatibility_tests.md`, `function_signatures_c89.md`, `generic_functions_c89.md`, `multi_file_considerations.md`, `name_collision_rules.md`, `name_mangling.md`, `runtime_api.md`, `template_instantiation_detection.md`, `z98_bootstrap_manual.md`, `RELEASENOTES_0.12.1.md` (`Language_Spec_Z98.md` and `Caveats_and_Workarounds.md` explicitly allowed)
- `README_zig0_bootstrap.md`, `docs/Building.md`, `sf/docs/zig0_bootstrap_manual.md`

Anchoring rule used for this audit: match only when the token is at start-of-line or preceded by whitespace, quote, `` ` ``, `(`/`[`/`{`, `=`, comma, colon, `;`, `<`/`>`, `|`, `*`, `!`, `-`, or `./`; a bare `/` before the token does **not** match, so `sf/src/include` never matches root `src/include`. In addition, the scanner recognizes compiler-option and repo-absolute prefixes before a root token: `-I`/`-i`, `/I`/`/i`, and `/workspace/znineeight/` (seen as `/Isrc/include`, `-Isrc/include`, and `/workspace/znineeight/src/runtime/` in active/legacy files). For directory tokens a trailing `/` or a path/word boundary is accepted (catching `-Isrc/include`, `/Isrc/include`, and `src/include/`); `test/` requires the slash and is not matched when preceded by alnum/`_`/`.`/`/`/`-`, excluding `example.test`, `stdlib_test`, app-local `test/`, `$OUT/test/`, `self-test/once`, and `z98-test/file`. For the file tokens, an exact filename followed by non-path boundary is required. Positive prefix fixtures verified as matches: `-Isrc/include`, `/Isrc/include`, `/workspace/znineeight/src/runtime/`. Negative fixtures remain non-matches in the table below.

Anchored false-positive self-checks (literal strings; all must be non-matches):

| Sample | Forbidden token | Result |
|---|---|---|
| `sf/src/include/zig_runtime.h` | `src/include/` | NON-MATCH (PASS) |
| `stdlib_test/foo` | `src/include/` | NON-MATCH (PASS) |
| `examples/z98/foo/test/bar` | `test/` | NON-MATCH (PASS) |
| `$OUT/test/bar` | `test/` | NON-MATCH (PASS) |
| `https://example.test/fixture` | `test/` | NON-MATCH (PASS) |
| `__bootstrap_foo` | `src/bootstrap/` | NON-MATCH (PASS) |

Anchor self-check failures: **0**. Additional policy exemptions: `sf/src/tests`, `stdlib_test`, app-local `test/` directories, `$OUT/test/`, `example.test` URLs, `__bootstrap_*` identifiers, `archive/zig0/...` historical doc links (post-Task 2/3), emitted compiler-generated `build_target.sh`/`.bat` invocations inside dump dirs, gate script and audit report self-exclusion.

Raw anchored hits in baseline scan: **592** = **6 provenance-allowlisted** + **10 false-positive** + **576 disposition hits** (**345 individual rows in §4.4** + **231 hits in grouped exact-line rows of §4.4.1**). Prefix-normalized recount added 231 previously missed `-I`/`/I`/repo-absolute hits (no new active code/script/gate dependency; active kept refs assigned Task 5, legacy refs archived). No unaccounted active code/script/gate dependency remains.

### 4.2 Provenance allowlist (non-executable, exact entries)

| file:line | matched token | category | allowlist decision / action | exact line snippet |
|---|---|---|---|---|
| `sf/src/emit_support.zig:525` | `src/include/` | provenance-only comment/string | PROVENANCE ALLOWLIST: `sf/src/emit_support.zig` emitted-comment string referencing `src/include/zig_runtime.h`; not a read/import path; no action. | `c89_mod.bufferedWriterWrite(writer, "   Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185),\\n");` |
| `sf/src/emit_support.zig:642` | `src/include/` | provenance-only comment/string | PROVENANCE ALLOWLIST: same emitted-comment string; no action. | `c89_mod.bufferedWriterWrite(writer, "   Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185),\\n");` |
| `sf/src/include/zig_runtime.c:78` | `src/include/` | provenance-only comment/string | PROVENANCE ALLOWLIST: generated `sf/src/include/zig_runtime.c` comment referencing root oracle header; non-executable; no action. | `Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185),` |
| `sf/src/include/zig_runtime.h:85` | `src/include/` | provenance-only comment/string | PROVENANCE ALLOWLIST: generated `sf/src/include/zig_runtime.h` comment referencing root oracle header; non-executable; no action. | `Copied from the zig0-oracle header (src/include/zig_runtime.h:96-185),` |
| `sf/src/semantic_analyzer.zig:4915` | `src/bootstrap/` | provenance-only comment/string | PROVENANCE ALLOWLIST: `sf/src/semantic_analyzer.zig` comment referencing `src/bootstrap/type_checker.cpp`; non-executable provenance only; no action. | `// `TypeChecker::isLValueConst` (src/bootstrap/type_checker.cpp:6470): an` |
| `sf/src/semantic_analyzer.zig:5043` | `src/bootstrap/` | provenance-only comment/string | PROVENANCE ALLOWLIST: same provenance comment; non-executable only; no action. | `// zig0's TypeChecker::isLValueConst (src/bootstrap/type_checker.cpp:6470).` |

### 4.3 False-positive rows (not root-path refs; explicit cleanup assignment)

The 7 natural-language prose occurrences and 2 active app-local comment occurrences below are **not** repository-root `test/` path references, but they still match the anchored `test/` regex. To let the Task 4 gate pass with the spec's anchored rule and no extra allowlist, Task 5 rewrites these active lines to remove the path-like `test/` token. The archived `examples/zig0` copy needs no edit (excluded after Task 2).

| file:line | matched token | status / exclusion reason | assigned action | snippet |
|---|---|---|---|---|
| `examples/Refactor std-examples.md:537` | `test/` | natural-language slash in prose (`test/...`), not a root path reference | Task 5 rewrite prose (e.g. `test artifact`) so gate passes | `risk M (test/artifact policy decision).` |
| `examples/Refactor std-examples.md:1131` | `test/` | natural-language slash in prose (`test/...`), not a root path reference | Task 5 rewrite prose (e.g. `test/repro` -> `test or repro`) | `- Before fixing, each claim should get a focused RED test/repro:` |
| `examples/z98/rogue_mud/test/dungeon_test.zig:1` | `test/` | app-local `test/` comment inside example dir; scanner cannot infer app-local context from comment text | Task 5 rewrite comment to `// dungeon_test.zig` | `// test/dungeon_test.zig` |
| `examples/z98/rogue_mud_upgraded/test/dungeon_test.zig:1` | `test/` | app-local `test/` comment inside example dir; scanner cannot infer app-local context from comment text | Task 5 rewrite comment to `// dungeon_test.zig` | `// test/dungeon_test.zig` |
| `examples/z98/undersanded/NOTES.md:1573` | `test/` | natural-language slash in prose (`test/golden`), not a root path reference | Task 5 rewrite prose (e.g. `test/golden` -> `test-golden`) | `deterministically, with a parity test/golden against `render_term`.` |
| `examples/z98/undersanded/NOTES.md:4618` | `test/` | natural-language slash in prose (`test/probe`), not a root path reference | Task 5 rewrite prose (e.g. `test/probe` -> `test-probe`) | `profile to an exact set: it gates 17 example test/probe scripts, and z9play already asserts` |
| `examples/z98/z98tls/WIN98.md:74` | `test/` | natural-language slash in prose (`test/fixture`), not a root path reference | Task 5 rewrite prose (e.g. `test/fixture` -> `test fixture`) | `- `--replay`/`--dump-hello`/`--seed` are test/fixture modes. They need no` |
| `examples/z98/z9play/NOTES.md:857` | `test/` | natural-language slash in prose (`test/hermetic`), not a root path reference | Task 5 rewrite prose (e.g. `test/hermetic` -> `test-only hermetic`) | `hermetic WAV sink on **all** platforms (test/hermetic override), else Win9x` |
| `examples/zig0/rogue_mud/test/dungeon_test.zig:1` | `test/` | app-local `test/` comment in archived example tree | None (archive Task 2; excluded from active gate) | `// test/dungeon_test.zig` |
| `sf/docs/tech_docs/Additional_C_emitters.md:35` | `test/` | natural-language slash in table cell (`test/build`), not a root path reference | Task 5 rewrite prose (e.g. `test and build`) | `\| `scripts/gen_emit_support.sh:55-70` \| Regeneration path. \| test/build \|` |

Anchored zero-match checks for listed false-positive classes: `sf/src/include` in active files -> 0 root matches; `stdlib_test` -> 0 root matches; `$OUT/test/` and app-local `test/` paths -> 0 root matches (comment/prose prose rows above are excluded); `example.test` URLs -> 0 root matches; `__bootstrap_*` identifiers -> 0 root matches. Emitted dump-dir `sh build_target.sh ...`/`build_target.bat` invocations in active docs/scripts are compiler-generated script usage, not the archived root `build_target.*`; no active reference to root legacy scripts was found beyond archived candidates/emitted-script false positives.

### 4.4 Disposition matrix (all non-allowlisted, non-false-positive hits)

| file:line | match | category / action | snippet |
|---|---|---|---|
| `AI_tasks.md:26` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `17. **Task 17:** Update `Zig0TokenType` enum in `src/include/lexer.hpp` to include all missing tokens as defined in `Lexer.md`. (DONE)` |
| `AI_tasks.md:109` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- Add TOKEN_RANGE to the Zig0TokenType enum in src/include/lexer.hpp` |
| `AI_tasks.md:110` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- Update the lexer's dot handling logic in src/bootstrap/lexer.cpp to recognize .. as TOKEN_RANGE before attempting to parse ... (ELLIPSIS)` |
| `AI_tasks.md:114` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- Modify parseFnDecl in src/bootstrap/parser.cpp to remove the restriction on empty function bodies` |
| `AI_tasks.md:119` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- Review and fix the Pratt parser (parsePrecedenceExpr) in src/bootstrap/parser.cpp to ensure correct token consumption, especially after parsing parenthesized expressions` |
| `AI_tasks.md:145` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `-In src/include/memory.hpp, verify your ensure_capacity logic: Potential Bug: If capacity is initially 0, the line size_t new_cap = capacity * 2; results in 0.    Consequence: If y` |
| `AI_tasks.md:147` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `-Lexer::match Buffer Over-read In src/bootstrap/lexer.cpp: The Issue: bool Lexer::match(char expected) typically checks source[current] == expected. If current is already at EOF (e` |
| `AI_tasks.md:175` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `-String Interning Lifetime In src/bootstrap/string_interner.cpp: Verification: Does StringInterner::intern(const char* str) copy the string into the Arena? The Risk: If it just sto` |
| `AI_tasks.md:1556` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- Added NULL safety guards and `plat_print_debug` messages to all public type creation functions in `src/bootstrap/type_system.cpp`.` |
| `AI_tasks.md:1575` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- **Modification**: Verified and formalized the abstraction of statement terminators and line endings in `src/bootstrap/codegen.cpp`.` |
| `AI_tasks.md:1576` | `docs/design/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- **Documentation**: Updated `docs/design/C89_Codegen.md` to include the official standard for using `endStmt()` and `writeLine()`.` |
| `AI_tasks.md:1580` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- **Modification**: Refactored `src/bootstrap/codegen.cpp` to use centralized `KW_*` constants for C89 keywords.` |
| `AI_tasks.md:1583` | `docs/design/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- **Documentation**: Added a section to `docs/design/C89_Codegen.md` explaining the keyword constant infrastructure.` |
| `AI_tasks.md:1915` | `test/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `// test/lifting_memory_test.cpp` |
| `AI_tasks.md:1953` | `test/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `// test/integration/lifting_tests.zig` |
| `AI_tasks.md:1999` | `test/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `test/lifting_basic.cpp` |
| `AI_tasks.md:2347` | `docs/design/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- **Documentation**: Updated `docs/design/C89_Codegen.md` to reflect the specialized helper.` |
| `AI_tasks.md:2370` | `docs/design/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- **Documentation**: Updated `docs/design/static_analyzers.md` and `docs/tech_debt/static_analyzers.md`.` |
| `Agents.md:55` | `docs/design/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `2. **Consult Documentation**: Read and comprehend relevant project documents (`docs/design/DESIGN.md`, `docs/design/Lexer.md`, `docs/design/AST_Parser.md`, etc.) before implementin` |
| `Agents.md:65` | `docs/design/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `5. **Document Changes**: Update existing documentation (e.g., `docs/design/AST_Parser.md`, `docs/design/C89_Codegen.md`, `docs/design/Bootstrap_type_system_and_semantics.md`) and a` |
| `Agents.md:327` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- `src/include/compilation_unit.hpp` - Pipeline orchestration` |
| `Agents.md:328` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- `src/include/type_checker.hpp` - Type system memory` |
| `Agents.md:329` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- `src/include/c89_feature_validator.hpp` - Rejection framework` |
| `Agents.md:330` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- `src/include/memory.hpp` - Arena allocator & MemoryTracker` |
| `Agents.md:338` | `test/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `2. **Integration test** with compiler subset (`test/compiler_subset.zig`).` |
| `CHANGELOG.md:202` | `tdocs/` | active file: Task 5 rewrite archived-path mention to `archive/zig0/...` pointer | `- **Documentation**: Added comprehensive test suite documentation in `tdocs/` and a detailed Lexer Design Specification.` |
| `README.md:8` | `README_zig0_bootstrap.md` | active file: Task 5 rewrite to `archive/zig0/...` link/archive pointer (keep active doc) | `> [README_zig0_bootstrap.md](README_zig0_bootstrap.md). This page documents the current` |
| `README.md:20` | `README_zig0_bootstrap.md` | active file: Task 5 rewrite to `archive/zig0/...` link/archive pointer (keep active doc) | `Its own guide is [README_zig0_bootstrap.md](README_zig0_bootstrap.md).` |
| `README.md:778` | `README_zig0_bootstrap.md` | active file: Task 5 rewrite to `archive/zig0/...` link/archive pointer (keep active doc) | `[README_zig0_bootstrap.md](README_zig0_bootstrap.md) and [docs/Building.md](docs/Building.md).` |
| `README.md:810` | `README_zig0_bootstrap.md` | active file: Task 5 rewrite to `archive/zig0/...` link/archive pointer (keep active doc) | `[README_zig0_bootstrap.md](README_zig0_bootstrap.md)):` |
| `README.md:880` | `README_zig0_bootstrap.md` | active file: Task 5 rewrite to `archive/zig0/...` link/archive pointer (keep active doc) | `- [README_zig0_bootstrap.md](README_zig0_bootstrap.md) — the preserved bootstrap-era (`zig0`)` |
| `README_zig0_bootstrap.md:87` | `docs/Building.md` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `Detailed instructions are available in [docs/Building.md](docs/Building.md).` |
| `README_zig0_bootstrap.md:90` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0` |
| `README_zig0_bootstrap.md:94` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -m32 -mconsole -static-libgcc -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0.exe -lwsock32` |
| `README_zig0_bootstrap.md:153` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `the sources drifted past zig0's type checker (`src/bootstrap/type_checker.cpp`, unchanged since` |
| `README_zig0_bootstrap.md:168` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `-   `src/include/zig_runtime.h`: Core runtime definitions.` |
| `README_zig0_bootstrap.md:169` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `-   `src/include/zig_compat.h`: C89/Platform compatibility macros.` |
| `README_zig0_bootstrap.md:170` | `src/include/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `-   `src/include/platform_win98.h`: Windows 9x API level enforcement (Required for Windows).` |
| `README_zig0_bootstrap.md:171` | `src/runtime/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `-   `src/runtime/zig_runtime.c`: Implementation of runtime helpers (arenas, IO, panics).` |
| `README_zig0_bootstrap.md:201` | `docs/Building.md` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- [Building Guide](docs/Building.md): Detailed toolchain setup and build instructions.` |
| `README_zig0_bootstrap.md:202` | `docs/design/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- [Design Documents](docs/design/DESIGN.md): Core architecture and Arena Allocation strategy.` |
| `README_zig0_bootstrap.md:203` | `docs/reference/c89_emission.md` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- [C89 Emission](docs/reference/c89_emission.md): How Z98 constructs map to C89.` |
| `RELEASENOTES.md:674` | `docs/reference/cross_compatibility_tests.md` | active file: Task 5 rewrite dead link targets to `archive/zig0/...`; historical text unchanged | `For detailed test results, see [Cross-Compatibility Tests](docs/reference/cross_compatibility_tests.md).` |
| `RELEASENOTES.md:695` | `docs/reference/c89_emission.md` | active file: Task 5 rewrite dead link targets to `archive/zig0/...`; historical text unchanged | `- [C89 Emission Reference](docs/reference/c89_emission.md)` |
| `RELEASENOTES.md:696` | `docs/Building.md` | active file: Task 5 rewrite dead link targets to `archive/zig0/...`; historical text unchanged | `- [Building Z98](docs/Building.md)` |
| `RELEASENOTES.md:697` | `docs/design/` | active file: Task 5 rewrite dead link targets to `archive/zig0/...`; historical text unchanged | `- [Z98 Design Philosophy](docs/design/DESIGN.md)` |
| `build.bat:5` | `src/bootstrap/` | archive candidate: Archive Task 2 (legacy root script); no active dependency | `g++ -std=c++98 -m32 -mconsole -static-libgcc -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0.exe -lwsock32` |
| `codegen_quick_refactor.MD:68` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `**Target:** Compiler source (`src/bootstrap/`).` |
| `docs/Building.md:13` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap doc); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0` |
| `docs/Building.md:21` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap doc); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -m32 -mconsole -static-libgcc -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0.exe -lwsock32` |
| `docs/design/Bootstrap_type_system_and_semantics.md:843` | `src/include/` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `The second layer of enforcement occurs within the `TypeChecker` and the type system itself. This is handled by a formal system for mapping and validating types, which is defined in` |
| `docs/design/COMPATIBILITY.md:13` | `src/include/` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `The `src/include/compat.hpp` header is the single source of truth for compiler and target abstractions. It provides:` |
| `docs/design/COMPATIBILITY.md:22` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `## Guidelines for Compiler Source (`src/bootstrap/`)` |
| `docs/design/COMPATIBILITY.md:35` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -pedantic -Wunused-parameter -Werror -Isrc/include -c src/bootstrap/*.cpp` |
| `docs/design/COMPATIBILITY.md:46` | `src/include/` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `The generated C code relies on a dedicated compatibility header, `src/include/zig_compat.h`, which provides abstractions for C89 environments:` |
| `docs/design/DESIGN.md:768` | `docs/reference/c89_emission.md` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `*   **Integer 64-bit**: Mapped to `__int64` (and `unsigned __int64`) for MSVC 6.0 compatibility. Literals use MSVC-specific suffixes `i64` and `ui64` (see `docs/reference/c89_emiss` |
| `docs/design/DESIGN.md:968` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `* **Codebase:** `src/bootstrap/*.cpp`` |
| `docs/design/NETWORKING.md:29` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap design docs); archived original bytes unchanged; no active dependency; not edited | `All networking functions are implemented in `src/bootstrap/platform.cpp` (C++) but must be accessible from the generated C code. To avoid C++ name mangling issues, all signatures i` |
| `docs/reference/Caveats_and_Workarounds.md:69` | `src/include/` | split (Task 3): preserve unchanged original bytes in archive; trimmed active §0 removes bootstrap reference | `**Requirement**: All PAL functions intended for use in Zig must be wrapped in `extern "C"` in `src/include/platform.hpp`.` |
| `docs/reference/RELEASENOTES_0.12.1.md:38` | `docs/reference/z98_bootstrap_manual.md` | archive candidate: Archive Task 3 (bootstrap reference doc); archived original bytes unchanged; no active dependency; not edited | `- **[Z98 Bootstrap Manual](docs/reference/z98_bootstrap_manual.md)**: A new comprehensive guide detailing idiomatic patterns, subset constraints, and the PAL API, with extensive ex` |
| `docs/reference/cross_compatibility_tests.md:14` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap reference doc); archived original bytes unchanged; no active dependency; not edited | `- **Command**: `g++ -std=c++98 -m32 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0_gpp`` |
| `docs/reference/cross_compatibility_tests.md:20` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap reference doc); archived original bytes unchanged; no active dependency; not edited | `src/bootstrap/string_interner.cpp:8:1: warning: this decimal constant is unsigned only in ISO C90` |
| `docs/reference/cross_compatibility_tests.md:56` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap reference doc); archived original bytes unchanged; no active dependency; not edited | `- **Command**: `clang++ -std=c++98 -m32 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0_clang`` |
| `docs/reference/cross_compatibility_tests.md:62` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap reference doc); archived original bytes unchanged; no active dependency; not edited | `src/bootstrap/string_interner.cpp:8:46: warning: integer literal is too large to be represented in type 'long' and is subject to undefined behavior under C++98, interpreting as 'un` |
| `docs/reference/cross_compatibility_tests.md:97` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap reference doc); archived original bytes unchanged; no active dependency; not edited | `- **Command**: `i686-w64-mingw32-g++ -std=c++98 -static -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0_mingw.exe`` |
| `docs/reference/z98_bootstrap_manual.md:192` | `src/runtime/` | archive candidate: Archive Task 3 (bootstrap reference doc); archived original bytes unchanged; no active dependency; not edited | `Located in `src/runtime/zig_runtime.c`, these functions provide the basis for TUI (Text User Interface) applications.` |
| `docs/sf/AGENTS.md:329` | `examples/zig0/` | active file: Task 7 remove bootstrap-era oracle wording and point to archive; keep active | `Current examples live under `examples/z98/`; `examples/zig0/` is legacy oracle` |
| `docs/sf/QUICK_REF.md:436` | `examples/zig0/` | active file: Task 8 trim legacy oracle guidance and point to archive; keep active | ``examples/zig0/mud_server` bootstrap example — the migrated `examples/z98/mud_server`` |
| `docs/sf/QUICK_REF.md:622` | `examples/zig0/` | active file: Task 8 trim legacy oracle guidance and point to archive; keep active | `Gate entries (`examples/z98/` paths, NOT `examples/zig0/`). The gate compiler is the` |
| `docs/sf/QUICK_REF.md:752` | `examples/zig0/` | active file: Task 8 trim legacy oracle guidance and point to archive; keep active | `- `examples/zig0/` is legacy oracle material only; do not use it as the current` |
| `docs/sf/manuals/pages/en/vol3-11-talking-to-c.html:481` | `docs/reference/name_mangling.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/name_mangling.md</tt>; the emitted forms above are what the` |
| `docs/sf/manuals/pages/en/vol5-12-c89-interop.html:171` | `docs/reference/name_mangling.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/name_mangling.md</tt> and` |
| `docs/sf/manuals/pages/en/vol5-12-c89-interop.html:172` | `docs/reference/c89_emission.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/c89_emission.md</tt>.` |
| `docs/sf/manuals/pages/en/vol5-12-c89-interop.html:361` | `docs/reference/c89_emission.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `the emitted forms are specified in <tt>docs/reference/c89_emission.md</tt>,` |
| `docs/sf/manuals/pages/en/vol5-12-c89-interop.html:362` | `docs/reference/name_mangling.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/name_mangling.md</tt>, and` |
| `docs/sf/manuals/pages/en/vol5-12-c89-interop.html:363` | `docs/reference/multi_file_considerations.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/multi_file_considerations.md</tt>. The build tree and its` |
| `docs/sf/manuals/pages/en/vol5-13-debugger.html:554` | `docs/reference/c89_emission.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/c89_emission.md</tt> and` |
| `docs/sf/manuals/pages/en/vol5-13-debugger.html:555` | `docs/reference/name_mangling.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/name_mangling.md</tt>, and` |
| `docs/sf/manuals/pages/en/vol5-16-port-from-c.html:432` | `docs/reference/name_mangling.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/name_mangling.md</tt> and` |
| `docs/sf/manuals/pages/en/vol5-16-port-from-c.html:433` | `docs/reference/c89_emission.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/c89_emission.md</tt>; the emitted file is the subject of` |
| `docs/sf/manuals/pages/en/vol5-18-port-from-python.html:456` | `docs/reference/name_mangling.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `sees. The mangling rules are in <tt>docs/reference/name_mangling.md</tt> and` |
| `docs/sf/manuals/pages/en/vol5-18-port-from-python.html:457` | `docs/reference/c89_emission.md` | active file: Task 5 rewrite reference target to `archive/zig0/docs/reference/...` (keep active manual) | `<tt>docs/reference/c89_emission.md</tt>.` |
| `docs/tech_debt/type_checker_debt.md:3` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tech-debt notes); archived original bytes unchanged; no active dependency; not edited | `This document tracks maintainability issues across all methods in `src/bootstrap/type_checker.cpp`. The metrics highlight areas with excessive complexity that hinder future develop` |
| `docs/testing/TESTING.md:34` | `src/include/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `The project uses a custom, minimal unit testing framework defined in `src/include/test_framework.hpp`.` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:238` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [1](../../tdocs/tests/batch_details_1.md) \|Infrastructure\|Arena Allocator, Dynamic Array, Symbol Table\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:239` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [2-3](../../tdocs/tests/batch_details_2.md) \|Lexer/Type\|AST nodes, Basic type inference, C89 integer compatibility\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:240` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [4](../../tdocs/tests/batch_details_4.md) \|Safety\|Token stability, C89 rejection of try/catch/slice\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:241` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [5](../../tdocs/tests/batch_details_5.md) \|Analyzer\|Double free, memory leaks, uninitialized free\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:242` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [6](../../tdocs/tests/batch_details_6.md) \|Type System\|Struct declarations, member access, initializer validation\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:243` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [7](../../tdocs/tests/batch_details_7.md) \|Error Handling\|Detection of error functions, try/catch/orelse cataloguing\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:244` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [8](../../tdocs/tests/batch_details_8.md) \|Comptime\|Rejection of generics, anytype, type params\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:245` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [9](../../tdocs/tests/batch_details_9.md) \|Platform\|Platform-specific IO, File, Alloc, Module derivation\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:246` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [10](../../tdocs/tests/batch_details_10.md) \|Mangler\|Simple/Generic mangling, keyword collision, determinism\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:247` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [11](../../tdocs/tests/batch_details_11.md) \|Imports\|Modular parsing, symbol lookup across files\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:248` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [12-16](../../tdocs/tests/batch_details_12.md) \|Parser\|Expression precedence, Statements, Declarations\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:249` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [17](../../tdocs/tests/batch_details_17.md) \|Validation\|C89/MSVC 6.0 strictness checks\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:250` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [18](../../tdocs/tests/batch_details_18.md) \|Switch\|Switch expressions and statement lowering\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:251` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [20](../../tdocs/tests/batch_details_20.md) \|Casts\|@ptrCast, @intCast, @floatCast validation\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:252` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [21](../../tdocs/tests/batch_details_21.md) \|Builtins\|@sizeOf, @alignOf, @offsetOf constant folding\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:253` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [25-27](../../tdocs/tests/batch_details_25.md) \|Codegen\|Local/Global variables, String literals\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:254` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [28](../../tdocs/tests/batch_details_28.md) \|Call Sites\|Resolution, Mutual recursion, Indirect call rejection\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:255` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [29-31](../../tdocs/tests/batch_details_29.md) \|Codegen\|Binary/Unary ops, Member access, Array indexing\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:256` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [32](../../tdocs/tests/batch_details_32.md) \|End-to-End\|Hello World, Prime Sieve (full pipeline)\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:257` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [33-35](../../tdocs/tests/batch_details_33.md) \|Multi-Module\|Circular imports, Private visibility, Include paths\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:258` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [36-37](../../tdocs/tests/batch_details_36.md) \|Pointers\|Multi-level pointers (**T), Many-item pointers ([*]T)\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:259` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [38](../../tdocs/tests/batch_details_38.md) \|Func Pointers\|Signature matching, coercion, indirect calls\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:260` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [39](../../tdocs/tests/batch_details_39.md) \|Defer\|LIFO execution, Return/Break/Continue interaction\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:261` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [40](../../tdocs/tests/batch_details_40.md) \|Slices\|Indexing, .len, Array-to-slice coercion, slicing syntax\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:262` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [41-42](../../tdocs/tests/batch_details_41.md) \|For Loops\|Array/Slice/Range iteration, Captures, Mutability\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:263` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [43](../../tdocs/tests/batch_details_43.md) \|Switch\|Noreturn prongs, divergent control flow\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:264` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [44](../../tdocs/tests/batch_details_44.md) \|If/Print\|Braceless if-expr, std.debug.print lowering\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:265` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [45-46](../../tdocs/tests/batch_details_45.md) \|Error Union\|!T representation, Try/Catch lifting (revised)\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:266` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [47](../../tdocs/tests/batch_details_47.md) \|Optionals\|?T, null, orelse, if-capture unwrapping\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:267` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [48-50](../../tdocs/tests/batch_details_48.md) \|Recursion\|Recursive structs/slices, multi-module recursion\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:268` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [51](../../tdocs/tests/batch_details_51.md) \|Unions\|Tagged union captures, nested anonymous structs\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:269` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [53](../../tdocs/tests/batch_details_53.md) \|Metadata\|Transitively reachable types, post-order dependency traversal\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:270` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [54-55](../../tdocs/tests/batch_details_54.md) \|AST/Lifter\|Deep cloning, Control-flow expression hoisting\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:271` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [56-57](../../tdocs/tests/batch_details_56.md) \|Advanced\|Union/Slice lifting, Anonymous aggregate emission\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:272` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [58, 61](../../tdocs/tests/batch_details_58.md) \|Braceless\|Braceless if/while/for normalization\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:273` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [63-65](../../tdocs/tests/batch_details_63.md) \|Tagged Unions\|Naked tags, Implicit enums, Field-wise assignment\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:274` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [66-68](../../tdocs/tests/batch_details_66.md) \|Slices/Strings\|Private nested slices, String literal to ManyPtr coercion\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:275` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [70-71](../../tdocs/tests/batch_details_70.md) \|Unreachable\|Dead code elimination, Error union recursion\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:276` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [73](../../tdocs/tests/batch_details_73.md) \|Recursion\|Value dependency cycles, Pointer dependency forward-decls\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:277` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [74-75](../../tdocs/tests/batch_details_74.md) \|Initialization\|Tagged union nested struct init, Field-level leak tracking\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:278` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [80](../../tdocs/tests/batch_details_80.md) \|Complex Expr\|Tagged union array decomposition, Nested switch/if expr\|` |
| `docs/testing/Z98_TEST_SUITE_SPECIFICATION.md:279` | `tdocs/` | archive candidate: Archive Task 3 (bootstrap test docs); archived original bytes unchanged; no active dependency; not edited | `\| [_bugs](../../tdocs/tests/batch_details__bugs.md) \|Regressions\|String split, For-ptr-to-array, Nested switch lifter\|` |
| `examples/Refactor std-examples.md:604` | `src/runtime/` | active file: Task 5 rewrite refs to `archive/zig0/...`; keep active doc | ``examples/z98/hello/run.sh:5,12` (same in ~10 files). `ZIG0="$SCRIPT_DIR/../../zig0"` resolves to the `examples/zig0/` directory, not a compiler; link line uses legacy `src/runtime` |
| `examples/z98/json_parser/NOTES.md:20` | `examples/zig0/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `./sf/build/zig0 examples/zig0/json_parser/main.zig -o build/json_parser` |
| `examples/z98/json_parser/NOTES.md:62` | `src/runtime/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | ``src/runtime/zig_runtime.c:31/:154-156`, absent from `sf/src/include/zig_runtime.c` — a` |
| `examples/z98/json_parser_upgraded/NOTES.md:20` | `examples/zig0/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `./sf/build/zig0 examples/zig0/json_parser/main.zig -o build/json_parser` |
| `examples/z98/json_parser_upgraded/NOTES.md:53` | `src/runtime/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | ``src/runtime/zig_runtime.c:31/:154-156`, absent from `sf/src/include/zig_runtime.c` — a` |
| `examples/z98/json_parser_workaround/NOTES.md:15` | `examples/zig0/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `./sf/build/zig0 examples/zig0/json_parser_workaround/main.zig -o build/json_parser_workaround` |
| `examples/z98/json_parser_workaround/NOTES.md:63` | `src/runtime/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | ``src/runtime/zig_runtime.c:31/:154-156`, absent from `sf/src/include/zig_runtime.c` — a` |
| `examples/z98/lisp_interpreter/NOTES.md:15` | `examples/zig0/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `./sf/build/zig0 examples/zig0/lisp_interpreter/main.zig -o build/lisp_interpreter` |
| `examples/z98/lisp_interpreter_adv/NOTES.md:15` | `examples/zig0/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `./sf/build/zig0 examples/zig0/lisp_interpreter_adv/main.zig -o build/lisp_interpreter_adv` |
| `examples/z98/lisp_interpreter_curr/NOTES.md:24` | `examples/zig0/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `./sf/build/zig0 examples/zig0/lisp_interpreter_curr/main.zig -o build/lisp_interpreter_curr` |
| `examples/z98/lisp_interpreter_upgraded/NOTES.md:24` | `examples/zig0/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `./sf/build/zig0 examples/zig0/lisp_interpreter_curr/main.zig -o build/lisp_interpreter_curr` |
| `examples/z98/mud_server/missing_features_mud.md:65` | `src/include/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `**Workaround**: Wrapped all networking function declarations in `src/include/platform.hpp` with `extern "C"`.` |
| `examples/z98/rogue_mud/bugs_dive.md:61` | `src/bootstrap/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `The bug is located in `src/bootstrap/cbackend.cpp`, specifically within `CBackend::generateHeaderFile`.` |
| `examples/z98/rogue_mud_upgraded/bugs_dive.md:61` | `src/bootstrap/` | active file: Task 5 rewrite refs to `archive/zig0/...` or current paths; keep active | `The bug is located in `src/bootstrap/cbackend.cpp`, specifically within `CBackend::generateHeaderFile`.` |
| `examples/zig0/days_in_month/run.sh:12` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/fibonacci/README.md:20` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -std=c89 -pedantic -Wno-pointer-sign -o fibonacci main.c std.c std_debug.c ../../../src/runtime/zig_runtime.c -I../../../src/include -I.` |
| `examples/zig0/fibonacci/run.sh:11` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/func_ptr_return/README.md:20` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -std=c89 -pedantic main.c ../../../src/runtime/zig_runtime.c -I../../../src/include -o func_ptr_return` |
| `examples/zig0/func_ptr_return/run.sh:11` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/game_of_life/README.md:25` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -std=c89 -I. -I../../../src/include main_lin.c builtin.c std.c std_debug.c zig_runtime.c -o app` |
| `examples/zig0/heapsort/README.md:20` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -std=c89 -pedantic -Wno-pointer-sign -o heapsort main.c std.c std_debug.c ../../../src/runtime/zig_runtime.c -I../../../src/include -I.` |
| `examples/zig0/heapsort/run.sh:11` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/hello/Makefile:7` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `INCLUDES = -I../../src/include -Ioutput` |
| `examples/zig0/hello/Makefile:17` | `src/runtime/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `hello: output/main.c ../../src/runtime/zig_runtime.c` |
| `examples/zig0/hello/Makefile:18` | `src/runtime/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `$(CC) $(CFLAGS) $(INCLUDES) -o hello output/main.c ../../src/runtime/zig_runtime.c` |
| `examples/zig0/hello/README.md:26` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -std=c89 -pedantic -Wno-pointer-sign -I. -o hello main.c greetings.c std.c std_debug.c ../../../src/runtime/zig_runtime.c -I../../../src/include` |
| `examples/zig0/hello/run.sh:12` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/mandelbrot/run.sh:12` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/mud_server/missing_features_mud.md:65` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `**Workaround**: Wrapped all networking function declarations in `src/include/platform.hpp` with `extern "C"`.` |
| `examples/zig0/prime/README.md:27` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -std=c89 -pedantic -Wno-pointer-sign -o prime main.c std.c std_debug.c ../../../src/runtime/zig_runtime.c -I../../../src/include -I.` |
| `examples/zig0/prime/run.sh:11` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/quicksort/README.md:21` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -std=c89 -pedantic main.c ../../../src/runtime/zig_runtime.c -I../../../src/include -o quicksort` |
| `examples/zig0/quicksort/run.sh:11` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `examples/zig0/rogue_mud/bugs_dive.md:61` | `src/bootstrap/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `The bug is located in `src/bootstrap/cbackend.cpp`, specifically within `CBackend::generateHeaderFile`.` |
| `examples/zig0/sort_strings/README.md:20` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -std=c89 -pedantic main.c ../../../src/runtime/zig_runtime.c -I../../../src/include -o sort_strings` |
| `examples/zig0/sort_strings/run.sh:11` | `src/include/` | archive candidate: Archive Task 2 (bootstrap example tree); archived original bytes unchanged; no active dependency; not edited | `gcc -m32 -Wno-long-long -std=c89 -pedantic -Wno-pointer-sign -I. -o app *.c ../../../src/runtime/zig_runtime.c -I../../../src/include -Wno-error=implicit-function-declaration` |
| `repro/const_assign.z98:7` | `src/bootstrap/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `// (`src/bootstrap/type_checker.cpp:6470`), so this was a regression.` |
| `repro/mi_matrix/EXPECTED_FAIL.md:488` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | ``examples/zig0/**` (retired, not gated) has four` |
| `repro/mi_matrix/EXPECTED_FAIL.md:5461` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | ``var i` is untouched. The `examples/zig0/` copies are not in any gate and were left as-is.` |
| `repro/mi_matrix/EXPECTED_FAIL.md:5525` | `src/bootstrap/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `Assignment to an **immutable l-value** was not enforced. `const x = 1; x = 2;` (plain and compound), a module `const` write, `p.* = 2` through `*const T`, `s[0] = 2` through `[]con` |
| `repro/mi_matrix/EXPECTED_FAIL.md:9287` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `**`examples/zig0/*` still carry the offending syntax (declared, outside the` |
| `repro/mi_matrix/EXPECTED_FAIL.md:9288` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `canonical corpus).** `examples/zig0/json_parser/file.zig:10` and` |
| `repro/mi_matrix/EXPECTED_FAIL.md:9289` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | ``examples/zig0/json_parser_workaround/file.zig:11` keep` |
| `repro/mi_matrix/EXPECTED_FAIL.md:10737` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | ``error[3048]`). zig0 scope per Global Constraints AMENDMENT 2 = `examples/zig0` ONLY` |
| `repro/mi_matrix/EXPECTED_FAIL.md:13434` | `src/runtime/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `(json's legacy-runtime link — `src/runtime/zig_runtime.c` — lacks the new helpers, so the header` |
| `repro/mi_matrix/EXPECTED_FAIL.md:14031` | `src/runtime/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | ``src/runtime/zig_runtime.c:31/:154-156`, **absent from `sf/src/include/zig_runtime.c`**.` |
| `repro/mi_matrix/EXPECTED_FAIL.md:14033` | `docs/reference/runtime_api.md` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `(`docs/reference/runtime_api.md:38-48`). **Deferred to the std-zig1 library — NOT fixed` |
| `repro/mi_matrix/EXPECTED_FAIL.md:14039` | `src/runtime/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | ``src/runtime/zig_runtime.c` object makes json_parser link+run. `json_parser_workaround`` |
| `repro/mi_matrix/extern_runtime_symbol_xmod/NOTES.md:13` | `src/runtime/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `in the legacy `src/runtime/zig_runtime.c:31/:154-156`). Per the I2 report` |
| `repro/mi_matrix/func_ptr_return_type/NOTES.md:12` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `- **Source 1:** `examples/zig0/func_ptr_return/func_ptr_return.zig` — z0 dump rc=0, gcc `main.c` errors=0` |
| `repro/mi_matrix/func_ptr_return_type/NOTES.md:120` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `NONE of man, gol, or mud contain function-pointer types. Source grep for `fn(` type expressions across `examples/zig0/{mandelbrot,game_of_life,mud_server}` and `examples/z98/{mande` |
| `repro/mi_matrix/mod_silent_drop_xmod/NOTES.md:27` | `src/runtime/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `exists only in the LEGACY `src/runtime/zig_runtime.c`, not` |
| `repro/mi_matrix/strtod_endptr_wrongdecl_nonnull_xmod/main.zig:16` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `// examples/z98/json_parser* copies are FIXED to `?*[*]c_char`; examples/zig0/*` |
| `repro/tagged_union_slice_payload/NOTES.md:32` | `examples/zig0/` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | `- `examples/zig0/lisp_interpreter_diag/token.zig:61` — `return Token{ .Symbol = sym }` — the original pattern that this repro mirrors` |
| `repro/vol2_defects/D09_bare_union_offsetof/NOTES.md:44` | `docs/reference/builtins.md` | active file: Task 5 rewrite refs/links to `archive/zig0/...`; keep active repro | ``docs/reference/builtins.md` claim of "offset 0" was already flagged in Task 0),` |
| `scripts/closeout/verify_upgraded.sh:211` | `examples/zig0/` | active file: Task 4 keep active gate and update stale echo/comment lines (`examples/zig0` wording, default) | `echo "    zig0 compiles ONLY the examples/zig0 set; NO zig0 build is attempted against any"` |
| `scripts/closeout/verify_upgraded.sh:309` | `examples/zig0/` | active file: Task 4 keep active gate and update stale echo/comment lines (`examples/zig0` wording, default) | `echo "    zig0 compiles ONLY the examples/zig0 set; NO zig0 build is attempted against any"` |
| `scripts/memory/analyze_compiler_memory.sh:12` | `src/bootstrap/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `-I./src/include src/bootstrap/*.cpp -o build/zig0_instrumented 2>&1 \| tee build.log` |
| `scripts/memory/analyze_compiler_memory.sh:20` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `mkdir -p test/memory_analysis` |
| `scripts/memory/analyze_compiler_memory.sh:24` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `valgrind --tool=massif --massif-out-file=test/memory_analysis/massif_simple.out \\` |
| `scripts/memory/analyze_compiler_memory.sh:26` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `./build/zig0_instrumented full_pipeline test/simple.zig > test/memory_analysis/output_simple.log 2>&1` |
| `scripts/memory/analyze_compiler_memory.sh:27` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `ms_print test/memory_analysis/massif_simple.out > test/memory_analysis/report_simple.txt` |
| `scripts/memory/analyze_compiler_memory.sh:31` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `valgrind --tool=massif --massif-out-file=test/memory_analysis/massif_compiler.out \\` |
| `scripts/memory/analyze_compiler_memory.sh:33` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `./build/zig0_instrumented full_pipeline test/compiler_subset.zig > test/memory_analysis/output_compiler.log 2>&1` |
| `scripts/memory/analyze_compiler_memory.sh:34` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `ms_print test/memory_analysis/massif_compiler.out > test/memory_analysis/report_compiler.txt` |
| `scripts/memory/analyze_compiler_memory.sh:38` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `valgrind --tool=massif --massif-out-file=test/memory_analysis/massif_reject.out \\` |
| `scripts/memory/analyze_compiler_memory.sh:40` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `./build/zig0_instrumented full_pipeline test/with_errors.zig > test/memory_analysis/output_reject.log 2>&1` |
| `scripts/memory/analyze_compiler_memory.sh:41` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `ms_print test/memory_analysis/massif_reject.out > test/memory_analysis/report_reject.txt` |
| `scripts/memory/analyze_compiler_memory.sh:47` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `grep "mem_heap_B=" test/memory_analysis/massif_compiler.out \| tail -1 \| cut -d= -f2` |
| `scripts/memory/analyze_compiler_memory.sh:50` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `grep -A 40 "=== PHASE MEMORY REPORT ===" test/memory_analysis/output_compiler.log` |
| `scripts/memory/analyze_compiler_memory.sh:53` | `test/` | archive candidate: Archive Task 2 (legacy tooling); no active dependency | `echo "Reports available in test/memory_analysis/"` |
| `sf/docs/INDEX.md:39` | `docs/design/` | active file: Task 5 replace future-packing deferral with archive layout and archive pointers | `## zig0-era documentation — `docs/reference/` and `docs/design/`` |
| `sf/docs/INDEX.md:41` | `docs/reference/compilation_model.md` | active file: Task 5 replace future-packing deferral with archive layout and archive pointers | `The zig0-era documents (including `docs/reference/compilation_model.md`,` |
| `sf/docs/INDEX.md:42` | `docs/design/` | active file: Task 5 replace future-packing deferral with archive layout and archive pointers | ``docs/reference/c89_emission.md`, and all of `docs/design/`) stay untouched so` |
| `sf/docs/initial_design/z98_external.md:8` | `src/include/` | active file: Task 5 rewrite bootstrap refs to archive/current paths; keep active | `C prototypes come from `src/include/zig_runtime.h`, included separately at` |
| `sf/docs/initial_design/z98_external.md:39` | `examples/zig0/` | active file: Task 5 rewrite bootstrap refs to archive/current paths; keep active | `examples/zig0/             — oracle (zig0 compile)` |
| `sf/docs/milestone0.md:43` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap sf doc); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0` |
| `sf/docs/milestone0.md:58` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap sf doc); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0` |
| `sf/docs/milestone0.md:149` | `sf/docs/zig0_bootstrap_manual.md` | archive candidate: Archive Task 3 (bootstrap sf doc); archived original bytes unchanged; no active dependency; not edited | `See `sf/docs/zig0_bootstrap_manual.md` for detailed zig0 usage, known bugs, and workarounds.` |
| `sf/docs/milestone_lisp_gaps.md:7` | `sf/docs/zig0_bootstrap_manual.md` | archive candidate: Archive Task 3 (bootstrap sf doc); archived original bytes unchanged; no active dependency; not edited | `**Reference docs:** `sf/docs/milestone0.md` (pipeline + task format), `sf/docs/zig0_bootstrap_manual.md` (quirks §9, §6, §7, §8).` |
| `sf/docs/milestone_lisp_gaps.md:1276` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap sf doc); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o sf/build/zig0` |
| `sf/docs/tech_docs/05_semantic_analysis.md:645` | `src/bootstrap/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `Mirrors zig0's `TypeChecker::isLValueConst` (`src/bootstrap/type_checker.cpp:6470`). Returns true for: an `ident_expr` whose local/param/capture binding has `local_decl_consts[i] !` |
| `sf/docs/tech_docs/10_c_runtime.md:17` | `src/runtime/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `\| Legacy arena functions \| 6 \| `arena_create`/`alloc`/`free`/`reset`/`destroy`/`alloc_default` in `src/runtime/zig_runtime.c` (outside `sf/src`) \|` |
| `sf/docs/tech_docs/10_c_runtime.md:56` | `src/runtime/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `\| `arena_alloc_default` \| decl \| Default-arena entry point \| Defined in the legacy `src/runtime/zig_runtime.c`, not in `sf/src/include` \|` |
| `sf/docs/tech_docs/10_c_runtime.md:123` | `src/runtime/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `### Legacy Arena Allocator (`src/runtime/zig_runtime.c` — outside `sf/src`, linked separately)` |
| `sf/docs/tech_docs/10_c_runtime.md:203` | `src/runtime/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `- **`arena_alloc_default` not found** — this symbol is defined in the legacy `src/runtime/zig_runtime.c`, NOT in `sf/src/include/`. zig1 emits its own arena for user programs; the` |
| `sf/docs/tech_docs/11_build_system.md:90` | `src/bootstrap/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `\| Build zig0 \| Compile bootstrap compiler from C++98 \| `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o sf/build/zig0` \| `sf/build/zig0` \| C++ compile error [infere` |
| `sf/docs/tech_docs/11_build_system.md:110` | `src/bootstrap/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `\| Zig0 check \| Build zig0 if missing \| `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o sf/build/zig0` \| Conditional — only runs if `sf/build/zig0` missing [inferen` |
| `sf/docs/tech_docs/11_build_system.md:153` | `src/include/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `\| `-Iinclude` \| Include path (vestigial) \| The tree is `src/include`; emitted module headers are quote-includes in the output dir, and the compiler reaches no std module, so no pre` |
| `sf/docs/tech_docs/11_build_system.md:215` | `src/bootstrap/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `src/bootstrap/              sf/build/zig0  (g++ -std=c++98)` |
| `sf/docs/tech_docs/11_build_system.md:263` | `src/include/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `- **`-Iinclude` in both zig0 scripts is vestigial.** No `include/` exists at the repo root or under `sf/`; the tree is `src/include`. Generated module headers are quote-includes in` |
| `sf/docs/tech_docs/INDEX.md:5` | `docs/design/` | active file: Task 5 rewrite/drop stale legacy refs (archive pointer or current path); keep active | `> **Doc split:** `sf/docs/tech_docs/` documents the **observed** implementation (as built); `sf/docs/initial_design/` holds the **design intent as first thought** (the moved `Desig` |
| `sf/docs/zig0_bootstrap_manual.md:9` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap sf doc); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0` |
| `sf/docs/zig0_bootstrap_manual.md:12` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap sf doc); archived original bytes unchanged; no active dependency; not edited | `Source: `src/bootstrap/bootstrap_all.cpp` (single-file bootstrap).` |
| `sf/scripts/build_release.sh:12` | `src/bootstrap/` | archive candidate: Archive Task 2 (legacy sf/scripts); no active dependency | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o "$ROOT_DIR/build/zig0"` |
| `sf/scripts/build_test.sh:11` | `src/bootstrap/` | archive candidate: Archive Task 2 (legacy sf/scripts); no active dependency | `g++ -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o "$ZIG0"` |
| `src/bootstrap/cbackend.cpp:553` | `src/include/` | archive candidate: Archive in Task 2/3; no active dependency | `const char* compat_h = "src/include/zig_compat.h";` |
| `src/bootstrap/cbackend.cpp:554` | `src/include/` | archive candidate: Archive in Task 2/3; no active dependency | `const char* runtime_h = "src/include/zig_runtime.h";` |
| `src/bootstrap/cbackend.cpp:555` | `src/runtime/` | archive candidate: Archive in Task 2/3; no active dependency | `const char* runtime_c = "src/runtime/zig_runtime.c";` |
| `src/bootstrap/cbackend.cpp:556` | `src/runtime/` | archive candidate: Archive in Task 2/3; no active dependency | `const char* net_runtime_c = "src/runtime/net_runtime.c";` |
| `src/bootstrap/cbackend.cpp:557` | `src/include/` | archive candidate: Archive in Task 2/3; no active dependency | `const char* win98_h = "src/include/platform_win98.h";` |
| `test.bat:22` | `src/bootstrap/` | archive candidate: Archive Task 2 (legacy root script); no active dependency | `set BOOTSTRAP_SRCS=src/bootstrap/lexer.cpp src/bootstrap/parser.cpp src/bootstrap/string_interner.cpp src/bootstrap/error_handler.cpp src/bootstrap/symbol_table.cpp src/bootstrap/t` |
| `test_suite_status_forward.md:32` | `src/bootstrap/` | archive candidate: Archive Task 2 (root bootstrap document); archived original bytes unchanged; no active dependency; not edited | `- **Cause**: In `src/bootstrap/lifetime_analyzer.cpp`, the `isLocalVariable` helper explicitly returns `false` for any symbol with `SYMBOL_FLAG_PARAM`. While parameters live in the` |
| `tests/analyzers/self_test_dive.md:14` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `The failure occurs in `src/bootstrap/lifetime_analyzer.cpp` within the `isDangerousLocalPointer` method.` |
| `tests/bug_test_memory.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/dynamic_array_copy_test.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/dynamic_array_copy_test.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/extraction_analysis_tests.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/extraction_analysis_catalogue.hpp"` |
| `tests/extraction_analysis_tests.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/extraction_analysis_tests.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/c89_feature_validator.hpp"` |
| `tests/extraction_analysis_tests.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/type_checker.hpp"` |
| `tests/extraction_analysis_tests.cpp:6` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/parser.hpp"` |
| `tests/import/import_deep_dive.md:11` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `1. Build `zig0` in 32-bit mode: `g++ -m32 -std=c++98 -Isrc/include src/bootstrap/bootstrap_all.cpp -o zig0`` |
| `tests/import/import_deep_dive.md:17` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `Based on the deep dive using debug logs and source analysis of `src/bootstrap/`, the following issues were identified:` |
| `tests/import/import_deep_dive.md:41` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `Modify `src/bootstrap/compilation_unit.cpp` to ensure that `setCurrentModule` is called with the imported module's name before processing its imports, and restored afterward.` |
| `tests/import/zig0_resolveCallSite_bug.md:15` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `- **C++ Driver:** `bootstrap_all.cpp` → `g++ -Isrc/include src/bootstrap/bootstrap_all.cpp -o sf/build/zig0`` |
| `tests/import/zig0_resolveCallSite_bug.md:23` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `g++ -Isrc/include src/bootstrap/bootstrap_all.cpp -o sf/build/zig0` |
| `tests/import/zig0_resolveCallSite_bug.md:251` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `g++ -Isrc/include src/bootstrap/bootstrap_all.cpp -o sf/build/zig0` |
| `tests/integration/end_to_end_hello.cpp:81` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `run_command("cp src/include/zig_runtime.h temp_hello/ 2>/dev/null \|\| copy src\\\\include\\\\zig_runtime.h temp_hello\\\\");` |
| `tests/integration/end_to_end_hello.cpp:82` | `src/runtime/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `run_command("cp src/runtime/zig_runtime.c temp_hello/ 2>/dev/null \|\| copy src\\\\runtime\\\\zig_runtime.c temp_hello\\\\");` |
| `tests/integration/end_to_end_hello.cpp:162` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `run_command("cp src/include/zig_runtime.h temp_prime/ 2>/dev/null \|\| copy src\\\\include\\\\zig_runtime.h temp_prime\\\\");` |
| `tests/integration/end_to_end_hello.cpp:163` | `src/runtime/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `run_command("cp src/runtime/zig_runtime.c temp_prime/ 2>/dev/null \|\| copy src\\\\runtime\\\\zig_runtime.c temp_prime\\\\");` |
| `tests/integration/import_repro/bug_deep_dive.md:22` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `3.  In the Code Generation phase, `C89Emitter::emitGlobalVarDecl` (src/bootstrap/codegen.cpp:425) is called for the declaration of `Foo`.` |
| `tests/integration/import_repro/bug_deep_dive.md:32` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `Located in `src/bootstrap/ast_utils.cpp`:` |
| `tests/integration/import_repro/bug_deep_dive.md:52` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `Located in `src/bootstrap/codegen.cpp`:` |
| `tests/integration/import_repro/bug_deep_dive.md:71` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `### Step 1: Update `isTypeExpression` in `src/bootstrap/ast_utils.cpp`` |
| `tests/integration/import_repro/bug_deep_dive.md:87` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `### Step 2: Update `isConstantInitializer` in `src/bootstrap/codegen.cpp`` |
| `tests/integration/import_repro/bug_deep_dive.md:101` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `### Step 3: Harden `emitGlobalVarDecl` in `src/bootstrap/codegen.cpp`` |
| `tests/integration/import_repro/zig0_import_issue.md:78` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `In `src/bootstrap/codegen.cpp`, the function `generateVarDecl` (around line 430)` |
| `tests/integration/task227_try_catch_tests.cpp:52` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `sprintf(cmd, "cp src/include/zig_runtime.h %s/ 2>/dev/null \|\| copy src\\\\include\\\\zig_runtime.h %s\\\\", dir, dir);` |
| `tests/integration/task227_try_catch_tests.cpp:54` | `src/runtime/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `sprintf(cmd, "cp src/runtime/zig_runtime.c %s/ 2>/dev/null \|\| copy src\\\\runtime\\\\zig_runtime.c %s\\\\", dir, dir);` |
| `tests/integration/task3_try_return_tests.cpp:51` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `sprintf(cmd, "cp src/include/zig_runtime.h %s/ 2>/dev/null \|\| copy src\\\\include\\\\zig_runtime.h %s\\\\", dir, dir);` |
| `tests/integration/task3_try_return_tests.cpp:53` | `src/runtime/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `sprintf(cmd, "cp src/runtime/zig_runtime.c %s/ 2>/dev/null \|\| copy src\\\\runtime\\\\zig_runtime.c %s\\\\", dir, dir);` |
| `tests/integration/tuple_tests.cpp:64` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `run_command("cp src/include/zig_runtime.h temp_tuple/ 2>/dev/null \|\| copy src\\\\include\\\\zig_runtime.h temp_tuple\\\\");` |
| `tests/integration/tuple_tests.cpp:65` | `src/runtime/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `run_command("cp src/runtime/zig_runtime.c temp_tuple/ 2>/dev/null \|\| copy src\\\\runtime\\\\zig_runtime.c temp_tuple\\\\");` |
| `tests/lexer_operators_misc_test.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/lexer_operators_misc_test.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/lexer_operators_misc_test.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/source_manager.hpp"` |
| `tests/lexer_operators_misc_test.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/lexer_operators_misc_test.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/memory_alignment_test.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/memory_alignment_test.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/memory_tests.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/memory_tests.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/memory_tests.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/utils.hpp"` |
| `tests/nasty_z0_bugs/nasty_bugs_zig0.md:22` | `src/runtime/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `/tmp/repro/*.c src/runtime/zig_runtime.c -o /tmp/repro 2>&1` |
| `tests/nasty_z0_bugs/nasty_bugs_zig0.md:111` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `**Root cause:** The mangling algorithm in `src/include/mangling.h` strips all` |
| `tests/parser_associativity_test.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/parser_associativity_test.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/parser.hpp"` |
| `tests/task_157_catalogue_test.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/task_157_catalogue_test.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/generic_catalogue.hpp"` |
| `tests/task_157_catalogue_test.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/type_system.hpp"` |
| `tests/task_157_catalogue_test.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/test_arena.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_arena.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/test_arena_overflow.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_arena_overflow.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/test_compile_time_keywords.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_compile_time_keywords.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_compile_time_keywords.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/test_compile_time_keywords.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/parser.hpp"` |
| `tests/test_compile_time_keywords.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_declarations.hpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_hello.sh:7` | `src/bootstrap/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `g++ -std=c++98 -O2 -Isrc/include src/bootstrap/bootstrap_all.cpp src/bootstrap/main.cpp -o zig0` |
| `tests/test_lexer.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_lexer.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_lexer.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/test_lexer.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/parser.hpp"` |
| `tests/test_lexer.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/source_manager.hpp"` |
| `tests/test_lexer.cpp:6` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_lexer_comments.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_lexer_comments.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_lexer_comments.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/source_manager.hpp"` |
| `tests/test_lexer_comments.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_lexer_delimiters.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_lexer_delimiters.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_lexer_delimiters.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/source_manager.hpp"` |
| `tests/test_lexer_delimiters.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_lexer_keywords.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_lexer_keywords.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_lexer_keywords.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/test_lexer_keywords.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/parser.hpp"` |
| `tests/test_lexer_keywords.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_memory.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_memory.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/test_milestone4_generics_integration.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_milestone4_generics_integration.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/test_milestone4_generics_integration.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/type_checker.hpp"` |
| `tests/test_milestone4_generics_integration.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/c89_feature_validator.hpp"` |
| `tests/test_milestone4_generics_integration.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/generic_catalogue.hpp"` |
| `tests/test_milestone4_lexer_parser.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_milestone4_lexer_parser.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_milestone4_lexer_parser.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/test_milestone4_lexer_parser.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/parser.hpp"` |
| `tests/test_milestone4_lexer_parser.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/ast.hpp"` |
| `tests/test_missing_keywords.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_missing_keywords.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_missing_keywords.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/test_missing_keywords.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/parser.hpp"` |
| `tests/test_missing_keywords.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_parser_memory.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_runner_main.hpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_runner_main.hpp:7` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/platform.hpp"` |
| `tests/test_source_manager.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/source_manager.hpp"` |
| `tests/test_string_interner.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_string_interner.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_string_interner.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/memory.hpp"` |
| `tests/test_string_literal.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_string_literal.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/lexer.hpp"` |
| `tests/test_string_literal.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/source_manager.hpp"` |
| `tests/test_string_literal.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/string_interner.hpp"` |
| `tests/test_task_157_implicit_detection.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/test_task_157_implicit_detection.cpp:2` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/compilation_unit.hpp"` |
| `tests/test_task_157_implicit_detection.cpp:3` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/type_checker.hpp"` |
| `tests/test_task_157_implicit_detection.cpp:4` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/generic_catalogue.hpp"` |
| `tests/test_task_157_implicit_detection.cpp:5` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/utils.hpp"` |
| `tests/type_checker_address_of.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/type_checker_expressions.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |
| `tests/type_checker_pointer_arithmetic.cpp:1` | `src/include/` | archive candidate: Archive Task 3 (bootstrap tests); archived original bytes unchanged; no active dependency; not edited | `#include "../src/include/test_framework.hpp"` |

### 4.4.1 Prefix-normalized anchored hits (recount supplement; grouped exact lines)

These 231 raw hits were added by the prefix-normalized scanner (`-I`/`/I`/`/workspace/znineeight/` before root tokens). Repeated generated/legacy command lines are grouped with every exact line listed; the `hits` column totals **231** and reconciles with §4.1 (345 individual rows in §4.4 + 231 hits here = 576 disposition hits).

| file:line(s) | hits | match | disposition / action | representative snippet |
|---|---:|---|---|---|
| `build_target.bat:8-23` | 16 | `src/include/` | archive Task 2 (legacy root generated build script); archived original bytes unchanged | `gcc -std=c89 -m32 -mconsole -static-libgcc -pedantic -Wall -O2 -I. -Isrc/include -c zig_runtime.c -o zig_runtime.o` |
| `build_target.sh:5-20` | 16 | `src/include/` | archive Task 2 (legacy root generated build script); archived original bytes unchanged | `gcc -std=c89 -m32 -pedantic -Wall -O2 -I. -Isrc/include -c zig_runtime.c -o zig_runtime.o` |
| `examples/build_target.bat:5-16` | 12 | `src/include/` | archive Task 2 (generated bootstrap example script); archived original bytes unchanged | `gcc -std=c89 -m32 -mconsole -static-libgcc -pedantic -Wall -O2 -I. -Isrc/include -c zig_runtime.c -o zig_runtime.o` |
| `examples/build_target.sh:5-16` | 12 | `src/include/` | archive Task 2 (generated bootstrap example script); archived original bytes unchanged | `gcc -std=c89 -m32 -pedantic -Wall -O2 -I. -Isrc/include -c zig_runtime.c -o zig_runtime.o` |
| `examples/z98/lisp_interpreter_curr/b_nativ_exp.bat:18,21-31,47,50-60` | 24 | `src/include/` | active kept example script: Task 5 update `/Isrc/include` -> `/Isf/src/include` (current active generated runtime headers) | `cl /O2 /I. /Isrc/include ... -c zig_runtime.c` |
| `examples/z98/lisp_interpreter_upgraded/b_nativ_exp.bat:18,21-31,47,50-60` | 24 | `src/include/` | active kept example script: Task 5 update `/Isrc/include` -> `/Isf/src/include` (current active generated runtime headers) | `cl /O2 /I. /Isrc/include ... -c zig_runtime.c` |
| `examples/z98/rogue_mud/missing_features_rmud.md:53` | 1 | `src/include/` | active kept example doc: Task 5 update `-Isrc/include` -> `-Isf/src/include` | `gcc -m32 examples/rogue_mud/*.c -Isrc/include -Iexamples/rogue_mud ... -o rogue_mud` |
| `examples/z98/rogue_mud_upgraded/missing_features_rmud.md:53` | 1 | `src/include/` | active kept example doc: Task 5 update `-Isrc/include` -> `-Isf/src/include` | `gcc -m32 examples/rogue_mud/*.c -Isrc/include -Iexamples/rogue_mud ... -o rogue_mud` |
| `examples/zig0/lisp_interpreter_curr/b_nativ_exp.bat:18,21-31,47,50-60` | 24 | `src/include/` | archive Task 2 (bootstrap example tree); archived original bytes unchanged | `cl /O2 /I. /Isrc/include ... -c zig_runtime.c` |
| `examples/zig0/lisp_interpreter_diag/b_nativ_exp.bat:18,21-31,47,50-60` | 24 | `src/include/` | archive Task 2 (bootstrap example tree); archived original bytes unchanged | `cl /O2 /I. /Isrc/include ... -c zig_runtime.c` |
| `examples/zig0/lisp_interpreter_curr/build_target.bat:8-20` | 13 | `src/include/` | archive Task 2 (bootstrap example tree); archived original bytes unchanged | `gcc -std=c89 ... -Isrc/include -c zig_runtime.c -o zig_runtime.o` |
| `examples/zig0/lisp_interpreter_curr/build_target.sh:5-17` | 13 | `src/include/` | archive Task 2 (bootstrap example tree); archived original bytes unchanged | `gcc -std=c89 ... -Isrc/include -c zig_runtime.c -o zig_runtime.o` |
| `examples/zig0/rogue_mud/README.md:29,32` | 2 | `src/include/` | archive Task 2 (bootstrap example tree); archived original bytes unchanged | `gcc -m32 examples/rogue_mud/*.c -Isrc/include -Iexamples/rogue_mud -o rogue_mud` |
| `examples/zig0/rogue_mud/missing_features_rmud.md:53` | 1 | `src/include/` | archive Task 2 (bootstrap example tree); archived original bytes unchanged | `gcc -m32 examples/rogue_mud/*.c -Isrc/include -Iexamples/rogue_mud ... -o rogue_mud` |
| `repro/mi_matrix/union_emission_layout_xmod/NOTES.md:50` | 1 | `src/runtime/` | active kept repro doc: Task 5 rewrite repo-absolute path to `archive/zig0/src/runtime/zig_runtime.c` archive pointer | `links /workspace/znineeight/src/runtime/zig_runtime.c` |
| `sf/scripts/build.sh:14` | 1 | `src/include/` | archive Task 2 (legacy sf/scripts); archived original bytes unchanged | `g++ -std=c++98 -Isrc/include "$ROOT_DIR/src/bootstrap/bootstrap_all.cpp" -o "$ZIG0"` |
| `src/bootstrap/cbackend.cpp:211,216,229,293,296,300,341,344,348,485,494,511` | 12 | `src/include/` | archive Task 2 (root bootstrap C++ source); archived original bytes unchanged | `writer.writeLine("... -Isrc/include -c zig_runtime.c ...")` |
| `test.bat:27` | 1 | `src/include/` | archive Task 2 (root legacy script); archived original bytes unchanged | `cl.exe /nologo /EHsc /W4 /Isrc/include ^` |
| `test/phase1_mangling/build_msvc.bat:17,20,23-26` | 6 | `src/include/` | archive Task 3 (root bootstrap test tree); archived original bytes unchanged | `cl /O2 /I. /Isrc/include ...` |
| `test/phase1_mangling/build_openw.bat:14,17,20-23` | 6 | `src/include/` | archive Task 3 (root bootstrap test tree); archived original bytes unchanged | `wcc386 ... /Isrc/include ...` |
| `test/phase1_mangling/build_target.bat:8-13` | 6 | `src/include/` | archive Task 3 (root bootstrap test tree); archived original bytes unchanged | `gcc -std=c89 ... -Isrc/include -c zig_runtime.c ...` |
| `test/phase1_mangling/build_target.sh:5-10` | 6 | `src/include/` | archive Task 3 (root bootstrap test tree); archived original bytes unchanged | `gcc -std=c89 ... -Isrc/include -c zig_runtime.c ...` |
| `tests/bugs/build_target.bat:5-8` | 4 | `src/include/` | archive Task 3 (inactive bootstrap-generated test dir); archived original bytes unchanged | `cl.exe /nologo /W3 /I. /Isrc/include ...` |
| `tests/bugs/build_target.sh:5-8` | 4 | `src/include/` | archive Task 3 (inactive bootstrap-generated test dir); archived original bytes unchanged | `gcc -std=c89 ... -Isrc/include -c zig_runtime.c ...` |
| `tests/c89_validation/gcc_validator.cpp:57` | 1 | `src/include/` | archive Task 3 (bootstrap test source); archived original bytes unchanged | `std::string cmd = "gcc -m32 -std=c89 ... -Isrc/include -c ";` |

### 4.5 Known action findings: legacy script/tooling reference audit

These are exact active-file references to scripts/tooling archived by Task 2, or stale `/tmp/...` compiler defaults in kept active scripts (`scripts/closeout/verify_upgraded.sh`, `scripts/stdlib/verify_stdlib.sh`, `scripts/win32_cross/prepare_p5_all_kit.sh`). Historical/excluded dirs and `.superpowers/**` (215 tracked files) are omitted.

| file:line | reference | action |
|---|---|---|
| `README.md:836` | `sf/scripts/build_test.sh` | Task 5 rewrite/remove legacy script reference; keep current seed/test guidance |
| `docs/sf/QUICK_REF.md:28` | `sf/scripts/build_release.sh` | Task 8 rewrite/trim legacy oracle build note |
| `docs/sf/manuals/pages/en/vol5-22-contribute.html:166` | `sf/scripts/build_test.sh` | Task 5 rewrite/trim legacy script mention |
| `release/seed/CHANGELOG.md:6309` | `sf/scripts/build_release.sh` | Task 5 rewrite to `archive/zig0/sf/scripts/build_release.sh` historical pointer (or Task 13 sync if release docs touched; no edit in Task 1) |
| `repro/mi_matrix/EXPECTED_FAIL.md:479,544,625,685,747,874,958,1032,1105,4979,14447,14531` | `sf/scripts/build_test.sh` | Task 5 rewrite to archive pointer or reword; keep historical test evidence text |
| `sf/docs/tech_docs/10_c_runtime.md:189,201` | `sf/scripts/build_release.sh` | Task 5 rewrite to current seed build path or archive pointer |
| `sf/docs/tech_docs/11_build_system.md:3,9,80,106,199,200,202,203,204,246,248,251,264` | `sf/scripts/*` (build_release.sh, build_test.sh, build.sh, differential_test.sh, validate_c89.sh, memory_profile.sh) | Task 5 rewrite/drop retired legacy build-script docs; point to current seed/compiler gates |
| `sf/docs/tech_docs/Other_arch_supp.md:1161` | `sf/scripts/memory_profile.sh` | Task 5 rewrite/drop retired script reference |
| `sf/docs/tech_docs/10_c_runtime.md:17,56,123,203; sf/docs/tech_docs/11_build_system.md:90,110,153,215,263; sf/docs/tech_docs/05_semantic_analysis.md:645` | root `src/runtime`/`src/bootstrap`/`src/include` refs | Task 5 archive/current path rewrite (also in Section 4.4) |
| `scripts/closeout/verify_upgraded.sh:7,9,17,21,27,210-214,308-313,329,336` | stale `/tmp/fx_subfolder/zig1` default + `examples/zig0`/zig0 echo/comment lines | Task 4 keep gate active; fail-fast require explicit arg/env (remove default) and replace stale echo/comment wording |
| `scripts/stdlib/verify_stdlib.sh:35` | stale `ZIG1="${1:-/tmp/fx_subfolder/zig1}"` default | Task 4 require explicit compiler arg/env with usage fail-fast (remove `/tmp/...` default); keep stdlib gate active |
| `scripts/win32_cross/prepare_p5_all_kit.sh:28` | stale `ZIG="${ZIG:-/tmp/fpe2_seed/zig1_5_clean}"` default | Task 4 remove `/tmp/...` default and fail-fast requiring explicit `ZIG`; keep kit script active |
| `Agents.md:114,149,187,229,309,332,333` | `scripts/setup_clean_env.*`, `scripts/clean_binaries.*`, `scripts/memory/analyze_compiler_memory.sh` | Task 2 archives root `Agents.md` + Task 2 archives those scripts; no active-file refs remain |
| `root legacy scripts / generated build scripts (build.bat, build_target.bat, build_target.sh, clean.bat, run_all_tests.bat, test.bat; examples/build_target.*; tests/build_target.*; tests/bugs/build_target.*; test/phase1_mangling/build_target.*)` | root/generated legacy scripts referencing root `src/include`/`src/bootstrap`/`test/` | Task 2/3 archive all; no active kept reference |
| `tests/bugs (path/basenames); repro_xmod; tests/build_target.*; tests/test_hello.sh` | no active references found (verified by `git grep`) | archive Task 3 as inactive |

### 4.6 Active reference cleanup task map (from this audit)

- Task 4: remove stale `/tmp/...` defaults in `scripts/closeout/verify_upgraded.sh:27` (plus stale echo/comment lines), `scripts/stdlib/verify_stdlib.sh:35`, and `scripts/win32_cross/prepare_p5_all_kit.sh:28`; require explicit compiler arg/env and fail fast with usage; keep gates/scripts active. Also include the two active HTML README pages in the disclaimer gate (Section 3.1/3.3) or record a precise exemption.
- Task 5: active docs/repro/examples refs in Sections 4.3/4.4/4.4.1/4.5 (README, RELEASENOTES, CHANGELOG, docs/sf/manuals pages, docs/sf/initial_design/z98_external.md, sf/docs/INDEX.md, sf/docs/tech_docs/05/10/11/INDEX, examples/z98 NOTES/bugs_dive/missing_features, examples/z98 `lisp_interpreter_{curr,upgraded}/b_nativ_exp.bat` and `rogue_mud{,_upgraded}/missing_features_rmud.md` root-include paths -> `sf/src/include`, examples/Refactor std-examples.md:604, repro notes/fixtures incl. `union_emission_layout_xmod/NOTES.md:50`, legacy script refs). Also rewrite the 7 prose + 2 active app-local comment `test/` false-positive lines in Section 4.3 so the anchored gate passes without extra allowlist.
- Task 7/8: `docs/sf/AGENTS.md` and `docs/sf/QUICK_REF.md` bootstrap-era oracle wording.
- Task 6: disclaimers for all missing active docs in Section 3.4, including active prose HTML README pages `docs/sf/manuals/pages/en/readme.html` and `docs/sf/manuals/pages/root/readme.html`.

## 5. Operator Decisions and Result (Step 5)

- Operator decisions: **NONE**. All dispositions follow plan/spec policies with evidence above; no decision beyond plan/spec is requested.
- No moves/archives/cleanup/fixes were performed in Task 1; only `docs/development/bootstrap-archive-audit.md` was created.
- Verification evidence executed for this task (including review-fix round 1): `git rev-parse HEAD`, `git status --short`, seed `md5sum`, anchored-token negative/positive fixtures (0 failures; prefix-normalized hits recounted), fixture/inactive-path `git grep` checks (0 active refs), and `git diff --cached --check docs/development/bootstrap-archive-audit.md` -> no output (clean).
- Task 1 commits: `77366179` initial audit report; review-fix follow-up commit message `docs: complete bootstrap archive audit coverage` (only audit report staged; spec/plan/future DDraw/y2038 files untouched and not committed).
