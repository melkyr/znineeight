# Bootstrap Archive, Repository Tidy, and Z98 0.30.0 Release Implementation Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: Tasks 1-14 completed and verified; Z98 0.30.0 EDTA release processed; Win9x binaries formally waived in release staging (`W32_WAIVER.md`); remaining operator hardware/live checks accepted as pending.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Archive retired C++98 `zig0` bootstrap material in tracked `archive/zig0/`, tidy active documentation and self-host governance docs, enforce disclaimer/bootstrap-dependency hygiene, and cut Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" with verified evidence.

**Architecture:** Classify and record every disposition, move bootstrap code/docs/tests with `git mv` into a path-preserving archive with manifest, add a tracked hygiene gate and active-reference/disclaimer cleanup in reviewable slices, amend AGENTS/QUICK_REF, then run the established release audit -> measurements -> staging -> docs -> verification sequence.

**Tech Stack:** Markdown, shell/grep/git, seed v183 compiler scripts, gcc/i686 MinGW-w64, tar/zip, existing stdlib/app tiers and release staging conventions.

**Spec:** `docs/superpowers/specs/2026-12-20-bootstrap-archive-0.30-release-design.md`

## Global Constraints

- Baseline: `/workspace/znineeight`, branch `zig1_start`, HEAD `19af51e0`, seed v183 fixed point `f6f7fc8adecc6c38802e2acfa04000aa`.
- Release identity exact: **0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"**.
- Active compiler/stdlib/seed sources stay unchanged; no seed rotation. Script/doc/archive/release-staging edits only as scoped.
- Archive destination exact: tracked **`archive/zig0/`**; use `git mv`, preserve original file bytes, never delete history.
- Do not move active current paths: `sf/src/**` (including `sf/src/include/**` and `sf/src/tests/**`), `examples/z98/**`, active `repro/**`, `stdlib_test/**`, `docs/reference/Language_Spec_Z98.md`, active `tests/` `.zig` fixtures, active docs.
- Do not edit historical `docs/superpowers/{plans,specs,reviews}` records or archived originals; exception: `docs/reference/Caveats_and_Workarounds.md` split uses unchanged archived original + new active trimmed file, and historical root `RELEASENOTES.md` link targets may be rewritten to `archive/zig0/...` while text stays unchanged.
- Do not touch untracked DDraw/y2038 spec/plan files; exclude those future features from 0.30.0 claims.
- Do not use destructive git commands; no tag/push/merge unless operator asks.
- Canonical disclaimer exact sentence: `Z98 is an independent project and is not affiliated with the official Zig project.`
- Active code/scripts/gates/tiers/compiler/stdlib/fixtures must not reference archived bootstrap paths; exemptions: `sf/src/include`, `stdlib_test`, `sf/src/tests`, app-local `test/`, `$OUT/test/`, `*.test` URLs, `__bootstrap_*` identifiers, `archive/zig0/...` historical doc links, provenance-only comments allowlisted in spec, gate script and audit report self-excluded.
- Path scan uses anchored root tokens (not substring matches); exclusion/allowlist rules in spec must be implemented and self-tested.
- Release artifacts live only under ignored `release/staging/0.30.0/`; never stage/commit binaries. Missing required operator Win9x binaries trigger `W32_PENDING.md` STOP before Tasks 12-13, unless a formal `W32_WAIVER.md` is operator-signed.
- `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/` reports/logs are **tracked and committed** with their tasks via explicit `git add -f` (because `.superpowers/sdd/.gitignore` is `*`); do not call them ignored.
- Fresh release facts come from Task 9/10/11 logs/manifest only; no invented numbers or unexecuted feature claims.
- Source/doc edits use repository edit conventions; verification must include command evidence; stage only task files; commit per task with messages below.

## Review Focus

- Active document missing the exact non-affiliation disclaimer, or discovery/exemption rules hiding a user-facing active doc (root, docs, sf/docs, examples, repro, tests, scripts, release seed docs).
- Bootstrap-reference scan false negatives (real use of root `src/bootstrap`, root `src/include`/`src/runtime`, `examples/zig0`, root `test/`, `tdocs`, legacy scripts) or false positives (`sf/src/include`, app-local `test/`, `$OUT/test/`, `example.test`, `__bootstrap_*`, provenance comments, audit/gate self-files).
- Mixed-tree classification errors: active `tests/` `.zig` fixtures moved with bootstrap C++ tests, bootstrap leftovers left active, generated `build_target.*` scripts missed, `tests/bugs`/`repro_xmod`/sf scripts misdisposed, or current self-host caveats lost by the `Caveats_and_Workarounds.md` split.
- Archive integrity/provenance: manifest mismatch, missing checksums, edited archived bytes, duplicate/double `git mv`, or broken active links after moves.
- Release document truth: stale v135/v177/v179 counts/version claims, wrong codename spelling, untraceable changelog bullets, unverified measurements/hashes, unproven Win9x binaries, “PENDING” surviving docs, or mistakenly staging ignored artifacts.
- AGENTS/QUICK_REF contradictions with new archive tree, v183 seed, duplicate memory tables, stale fixed point/paths, or current release status.

---

## Phase A — Classification, archive, and repository tidy

### Task 1: Bootstrap classification and audit matrices

**Files:**
- Create: `docs/development/bootstrap-archive-audit.md` (include canonical disclaimer at top)
- Read: `sf/docs/INDEX.md`, `docs/superpowers/specs/2026-10-29-phase35-defects-design.md`, `docs/superpowers/plans/2026-10-29-phase35-defects-plan.md`, `README.md`, `docs/sf/AGENTS.md`, `docs/sf/QUICK_REF.md`, active scripts/tiers/source inventory.
- Test: exact disclaimer/path audits recorded in report.

**Interfaces:**
- Consumes: baseline repo at HEAD `19af51e0`, seed v183 facts, spec policies.
- Produces: complete classification matrix, disclaimer matrix, bootstrap dependency matrix, provenance allowlist proposal, and operator-decision list; no moves yet.

- [ ] **Step 1: Record baseline**

Run and record:
`git rev-parse HEAD`, `git status --short`, seed v183 hashes/counts from spec, active file counts, and list of untracked DDraw/y2038 plan/spec files to preserve untouched.

- [ ] **Step 2: Classify every candidate path**

Build table columns: `path | category | disposition(keep/archive/rewrite/operator) | active refs | evidence`. Seed from:
- source/tooling: root `src/bootstrap/**`, root `src/include/**`, `src/runtime/**`, `examples/zig0/**`, `examples/build_target.sh`, `examples/build_target.bat`, root bootstrap docs (`README_zig0_bootstrap.md`, `Agents.md`, `AI_tasks.md`, `codegen_quick_refactor.MD`, `missing_features_for_jsonparser.md`, `test_suite_status_forward.md`), root legacy scripts (`build.bat`, `build_target.bat`, `build_target.sh`, `clean.bat`, `run_all_tests.bat`, `test.bat`), legacy `sf/scripts/**` (`build.sh`, `build_release.sh`, `build_test.sh`, `differential_test.sh`, `memory_profile.sh`, plus `validate_c89.sh`, `parse_dbg.*` classify keep/archive), `scripts/memory/analyze_compiler_memory.sh`, `scripts/clean_binaries.*`, `scripts/setup_clean_env.*`. **Keep** `scripts/closeout/verify_upgraded.sh` active (it invokes current gates); only update stale default/echo lines.
- docs/tests: `docs/design/**`, bootstrap `docs/reference/*` (`builtins.md`, `c89_emission.md`, `compilation_model.md`, `cross_compatibility_tests.md`, `function_signatures_c89.md`, `generic_functions_c89.md`, `multi_file_considerations.md`, `name_collision_rules.md`, `name_mangling.md`, `runtime_api.md`, `template_instantiation_detection.md`, `z98_bootstrap_manual.md`, `RELEASENOTES_0.12.1.md`; split `Caveats_and_Workarounds.md`), `docs/zig1_memory_profile.md`, `docs/development/msvc6_compatibility.md`, `docs/tech_debt/**`, `docs/testing/**`, `docs/Building.md`, `sf/docs/zig0_bootstrap_manual.md`, `sf/docs/memory_audit_m0.md`, `sf/docs/milestone0.md`, `sf/docs/milestone_lisp_gaps.md`, `test/**`, `tdocs/**`, `tests/**` bootstrap C++/generated/historical files with file-level split: `tests/c89_validation/**`, `integration/**`, `nasty_z0_bugs/**`, `import/**`, `unit/**` if bootstrap, legacy `*.cpp`, root `tests/build_target.*`, `tests/test_hello.sh`, root `tests/*.zig` classify, `tests/bugs/**` + `tests/bugs/build_target.*` (no active refs found; verify and archive if inactive), `tests/analyzers/self_test_dive.md`, `repro_xmod/**` explicit disposition.
- Explicitly mark kept active: `sf/src/**`, `sf/src/include/**`, `examples/z98/**`, active `repro/**`, `stdlib_test/**`, active `tests/` `.zig` fixtures (`tests/analyzers/**` `.zig` fixtures, active `tests/bugs` if referenced else archive), `docs/reference/Language_Spec_Z98.md` and kept active caveats, active `docs/sf/**`, `sf/docs/{tech_docs,initial_design,std_lib}/**`, `docs/superpowers/{plans,specs,reviews}/**`.

- [ ] **Step 3: Disclaimer matrix (exact sentence)**

Use discovery: every tracked `*.md`/`*.MD` prose doc plus active README/NOTES docs, excluding historical `docs/superpowers/{plans,specs,reviews}/**`, archived originals (except `archive/zig0/README.md`), `.superpowers/**`, `.git/**`, `lin_bin/**`, `release/staging/**`, fixture `expected*.txt`/golden files. Search exact canonical sentence:
`Z98 is an independent project and is not affiliated with the official Zig project.`
Record path/present/action; ensure known gaps (`CHANGELOG.md`, `STD_README.MD`, `docs/sf/**`, `sf/docs/**`, `release/seed/CHANGELOG.md`, `examples/README.md`, `examples/compiler_defects.md`, `examples/tls_issue.md`, `docs/zig1_memory_profile.md`, `tests/analyzers/NOTES.md`, `scripts/self_compile/README.md`, `scripts/stdlib/ws_sha1_scope_fixture/README.md`, examples/repro docs) appear in matrix. Report historical/archive gaps separately.

- [ ] **Step 4: Bootstrap dependency matrix and provenance allowlist**

Run exact anchored path audit over active trees (`sf/src`, retained `sf/scripts`, `scripts`, `examples/z98`, active `repro`, `stdlib_test`, active `tests`, active docs) for forbidden root tokens: root `src/bootstrap/`, root `src/include/`, root `src/runtime/`, `examples/zig0/`, root `test/`, `tdocs/`, `docs/design/`, bootstrap `docs/reference/*`, `README_zig0_bootstrap.md`, `docs/Building.md`, `sf/docs/zig0_bootstrap_manual.md`. Record file/line/match/disposition. Exclude false positives by anchored rules: `sf/src/include`, `stdlib_test`, app-local `test/`, `$OUT/test/`, `example.test`, `__bootstrap_*`. Verify current known provenance comments: `sf/src/semantic_analyzer.zig` references `src/bootstrap/type_checker.cpp`; `sf/src/emit_support.zig` and generated `sf/src/include/{zig_runtime.c,zig_runtime.h}` reference `src/include/zig_runtime.h` — record as non-executable provenance allowlist entries, not active dependencies. Also exclude gate script/audit report self-text. Known action findings: `sf/scripts/build*.sh`, `sf/scripts/memory_profile.sh`, `scripts/memory/analyze_compiler_memory.sh`, root legacy scripts, clean/setup scripts, docs/notes refs, `scripts/closeout/verify_upgraded.sh` echo lines + default, unused `tests/bugs`/generated build scripts.

- [ ] **Step 5: Freeze matrix and report**

Write `docs/development/bootstrap-archive-audit.md` (with canonical disclaimer) containing all matrices, active-keep list, archive manifest rows, provenance/false-positive allowlist, and operator decisions (`NONE` or explicit list). Do not include forbidden path text in a way that trips the later path gate; report path is self-excluded by policy. `git diff --check`; commit: `docs: add bootstrap archive and repository hygiene audit`.

### Task 2: Archive bootstrap source, examples, and tooling

**Files:**
- Create: `archive/zig0/README.md`, `archive/zig0/MANIFEST.md`
- Move: `src/bootstrap/**` -> `archive/zig0/src/bootstrap/**`, `src/include/**` -> `archive/zig0/src/include/**`, `src/runtime/**` -> `archive/zig0/src/runtime/**`, `examples/zig0/**` -> `archive/zig0/examples/zig0/**`, `examples/build_target.sh`, `examples/build_target.bat`
- Move: `README_zig0_bootstrap.md`, `Agents.md`, `AI_tasks.md`, `codegen_quick_refactor.MD`, `missing_features_for_jsonparser.md`, `test_suite_status_forward.md`
- Move: root bootstrap scripts `build.bat`, `build_target.bat`, `build_target.sh`, `clean.bat`, `run_all_tests.bat`, `test.bat`; legacy `sf/scripts/**` classified archive (includes `build.sh`, `build_release.sh`, `build_test.sh`, `differential_test.sh`, `memory_profile.sh`, plus audit-confirmed `validate_c89.sh`/`parse_dbg.*` if legacy); `scripts/memory/analyze_compiler_memory.sh`; audit-confirmed `scripts/clean_binaries.*`, `scripts/setup_clean_env.*`.
- Keep: `scripts/closeout/verify_upgraded.sh` active.
- Test: manifest hash/count verification; no active path refs introduced.

**Interfaces:**
- Consumes: Task 1 disposition matrix.
- Produces: tracked `archive/zig0/` source/tooling archive; README provenance; MANIFEST rows.

- [ ] **Step 1: Create archive metadata**

Write `archive/zig0/README.md` with canonical disclaimer, bootstrap era timeline (`2025-12-07` -> `2026-04-27`), retired status/no-active-build warning, inspection guidance; create MANIFEST with spec columns.

- [ ] **Step 2: Move files preserving paths**

Use `git mv` for each Task 1-confirmed path/directory, preserving relative paths under `archive/zig0/`. Do not move `sf/src/include`, `sf/src/tests`, `examples/z98`, active `repro`, `stdlib_test`, or `scripts/closeout/verify_upgraded.sh`.

- [ ] **Step 3: Record hashes and verify**

Populate MANIFEST sha256 for every archived file; verify moved bytes match pre-move hashes and manifest count. Check no active code/script outside archive references moved paths (Task 5 updates docs links). `git diff --check`; commit: `chore(archive): move zig0 bootstrap source and tooling to archive/zig0`.

### Task 3: Archive bootstrap docs, tests, and generated test docs

**Files:**
- Move: `docs/design/**`, bootstrap `docs/reference/*` files listed in Task 1, `docs/zig1_memory_profile.md`, `docs/development/msvc6_compatibility.md` (if classified archive), `docs/tech_debt/**`, `docs/testing/**`, `docs/Building.md`, `sf/docs/zig0_bootstrap_manual.md`, `sf/docs/memory_audit_m0.md`, `sf/docs/milestone0.md`, `sf/docs/milestone_lisp_gaps.md`, `test/**`, `tdocs/**`, Task 1-confirmed bootstrap-only `tests/**` dirs/files (including `tests/bugs/**`, generated `build_target.*`, `tests/test_hello.sh`, `tests/integration` bootstrap files, `tests/analyzers/self_test_dive.md` if classified archive), `repro_xmod/**` if classified archive. Do not move `examples/zig0` here (Task 2).
- Modify: `docs/reference/Caveats_and_Workarounds.md` active trimmed file; `archive/zig0/MANIFEST.md`; `archive/zig0/README.md` if needed.
- Test: manifest checksums; active tests/repro unchanged; no active reference to moved docs/tests.

**Interfaces:**
- Consumes: Task 1 matrix; Task 2 archive layout.
- Produces: archived docs/tests; split self-host/boot caveats; updated manifest.

- [ ] **Step 1: Split `Caveats_and_Workarounds.md`**

Move unchanged original bytes to `archive/zig0/docs/reference/Caveats_and_Workarounds.md` (record sha256); create new active `docs/reference/Caveats_and_Workarounds.md` containing all current self-hosted sections (at minimum self-host §0 and any current caveats), record old/new mapping in MANIFEST/README. Do not leave bootstrap text with dead `src/include/platform.hpp` active.

- [ ] **Step 2: Move docs and bootstrap tests**

Use `git mv` for listed docs, root `test/`, `tdocs/`, and Task 1-confirmed bootstrap-only `tests/` dirs/files and `repro_xmod` if archived. Keep active `.zig` fixtures, `Language_Spec_Z98.md`, and active caveats in place.

- [ ] **Step 3: Verify archive and commit**

Update MANIFEST hashes/counts; verify active `tests/` fixture paths still resolve; `git diff --check`; commit: `chore(archive): move zig0 bootstrap docs and tests to archive/zig0`.

### Task 4: Hygiene gate and active tooling cleanup

**Files:**
- Create: `scripts/release/check_repo_hygiene.sh`
- Modify: `scripts/stdlib/verify_stdlib.sh` (remove stale `/tmp/...` default -> require explicit compiler arg, fail fast with usage), `scripts/closeout/verify_upgraded.sh` (remove stale `/tmp/...` default -> require explicit arg/env fail-fast; update `examples/zig0` echo/comment lines while keeping active gate), `scripts/win32_cross/prepare_p5_all_kit.sh` (remove stale `/tmp/...` default in favor of explicit `ZIG` fail-fast), any Task 1-confirmed stale script/tooling refs.
- Test: `scripts/release/check_repo_hygiene.sh` self-tests; script syntax and caller checks.

**Interfaces:**
- Consumes: spec policies, Task 1 matrices.
- Produces: reusable hygiene gate + active script defaults/refs compatible with archive layout; no bulk disclaimer sweep yet.

- [ ] **Step 1: Implement hygiene gate**

Create `scripts/release/check_repo_hygiene.sh` modes `--disclaimers`, `--bootstrap-refs`, default both; exit 0 pass/1 fail; print offending paths/lines.
- Disclaimers: discovery set per spec; require exact canonical sentence; exclude historical `docs/superpowers/{plans,specs,reviews}/**`, archived originals except `archive/zig0/README.md`, `.superpowers/**`, `.git/**`, `lin_bin/**`, `release/staging/**`, fixture expected/goldens; include `docs/development/bootstrap-archive-audit.md`.
- Bootstrap refs: anchored root-token regexes per spec; scan active code/scripts/docs/tiers/fixtures; exclude archive, historical plans/specs/reviews, `.superpowers`, ignored staging/lin_bin; allow active `sf/src/include`, `stdlib_test`, `sf/src/tests`, app-local `test/`, `$OUT/test/`, `*.test`, `__bootstrap_*`, `archive/zig0/...` links; apply provenance allowlist (`sf/src/semantic_analyzer.zig`, `sf/src/emit_support.zig`, generated `sf/src/include/{zig_runtime.c,zig_runtime.h}` comments) and self-exclude gate script/audit report.
- Add self-test step in script or sibling temp harness using temporary fixture files (outside repo scan roots) proving: missing disclaimer fails; forbidden root path fails; allowed `sf/src/include`, app-local `test/`, `$OUT/test/`, `example.test`, `__bootstrap_*`, `archive/zig0/...` pass.

- [ ] **Step 2: Clean active scripts/tooling**

Update `scripts/stdlib/verify_stdlib.sh` to fail clearly with usage when no compiler arg and require explicit `"$Z"` call; keep `scripts/closeout/verify_upgraded.sh` active, remove its stale `/tmp/...` compiler default so it fails fast unless compiler arg/env is provided, and replace stale `examples/zig0` echo lines with current/archive wording; update `scripts/win32_cross/prepare_p5_all_kit.sh` stale `/tmp/fpe2_seed/zig1_5_clean` default to fail-fast require `ZIG`; update active callers/docs that relied on old defaults. Audit `sf/scripts` leftovers and `scripts/clean*`/`setup*` per Task 1; fix or archive as disposed. Ensure script source refs to archived paths gone (except allowed archive links in comments? prefer current paths).

- [ ] **Step 3: Verify and commit**

`bash -n` changed shell scripts; run hygiene self-tests on temp fixture files (must PASS); run `bash scripts/release/check_repo_hygiene.sh --bootstrap-refs` and verify violations are zero in active code/scripts/gates/tiers/fixtures (document any remaining active-doc link violations as Task 5 work; do not require combined gate pass until Tasks 5-6 complete). `git diff --check`; commit: `chore(release): add repository hygiene gate and clean script defaults`.

### Task 5: Active reference cleanup (discovery-driven)

**Files:**
- Modify active docs/scripts referencing moved paths: discovery via `git grep` over tracked active files excluding `archive/zig0/**`, `docs/superpowers/{plans,specs,reviews}/**`, `.superpowers/**`, ignored dirs.
- Known files: `README.md`, `sf/docs/INDEX.md` (remove future packing deferral; fix wrong `docs/sf/std_lib/` path to actual `sf/docs/std_lib/`; retain valid existing `docs/sf/std_additions.txt` and `docs/sf/zig0_zig1_matriuska_bug.md` entries pointing to their actual existing paths), `sf/docs/tech_docs/INDEX.md` and `05_semantic_analysis.md` + other `07/08/13` tech docs, `sf/docs/initial_design/z98_external.md`, `examples/z98/**/NOTES.md` refs found by audit, `repro/mi_matrix/EXPECTED_FAIL.md` and active repro NOTES refs, `RELEASENOTES.md` historical links to archived docs/Building/design (rewrite targets to `archive/zig0/...`, preserve text), active scripts/comments, and Task 1 doc refs.
- Test: hygiene `--bootstrap-refs` pass after edits; archive links validated.

**Interfaces:**
- Consumes: Task 1 dependency matrix, Task 2/3 archive layout.
- Produces: all active refs rewritten to current paths or `archive/zig0/...`; historical records exempt.

- [ ] **Step 1: Generate active ref list**

Run anchored path audit + broader `git grep` for moved path strings across active tracked docs/scripts; classify each as rewrite current, rewrite to `archive/zig0/...`, or historical allowlist. Confirm `docs/superpowers/{plans,specs,reviews}` untouched.

- [ ] **Step 2: Rewrite active references**

Update docs/scripts listed plus all discovered refs. Rules:
- current operational paths (`sf/src/include`, `scripts/seed`, etc.) stay current;
- historical references/links point to `archive/zig0/...` and retain explanatory text;
- `RELEASENOTES.md` historical text unchanged; only dead link targets updated to archive paths;
- `sf/docs/INDEX.md` future-packing note replaced with actual archive layout/stale pointer cleanup;
- `sf/docs/tech_docs/10_c_runtime.md`, `11_build_system.md` point to current runtime/build files or explicit archive history;
- `scripts/closeout/verify_upgraded.sh`/other active scripts refs cleaned (Task 4 may already touch; ensure final).

- [ ] **Step 3: Verify and commit**

Run anchored path scan over active files; require zero forbidden refs except provenance allowlist/self-exclusions; validate archive links target existing files (script `while` check); `git diff --check`; commit: `docs: update active references for archived bootstrap material`.

### Task 6: Active document disclaimer sweep

**Files:**
- Modify: all active docs reported missing exact disclaimer by Task 1 matrix (discovery-based per spec, including root docs, `release/seed/CHANGELOG.md`, `examples/README.md`, `examples/compiler_defects.md`, `examples/tls_issue.md`, `docs/sf/**`, `sf/docs/**`, active `docs/reference/*`, active examples/z98 README/NOTES/docs, active repro docs, active tests NOTES, scripts READMEs; `docs/zig1_memory_profile.md` was archived in Task 3; `docs/development/bootstrap-archive-audit.md` already has).
- Test: `scripts/release/check_repo_hygiene.sh --disclaimers`.

**Interfaces:**
- Consumes: Task 1 disclaimer matrix, Task 5 link updates.
- Produces: exact canonical disclaimer present in every active doc; historical/archive exceptions reported.

- [ ] **Step 1: Insert canonical disclaimer**

For each missing active doc, add exact sentence near top preserving existing longer disclaimer text. Do not edit historical `docs/superpowers/{plans,specs,reviews}` or archived original docs; ensure `archive/zig0/README.md` has sentence.

- [ ] **Step 2: Verify and commit**

Run `bash scripts/release/check_repo_hygiene.sh --disclaimers`; require PASS; run combined hygiene gate (bootstrap refs should pass after Task 5; if not fix within Task 5 scope and rerun); `git diff --check`; commit: `docs: add non-affiliation disclaimer to active documentation`.

### Task 7: Amend `docs/sf/AGENTS.md`

**Files:**
- Modify: `docs/sf/AGENTS.md`

**Interfaces:**
- Consumes: archive layout, current seed v183, hygiene gate.
- Produces: current self-host governance without obsolete bootstrap-era content.

- [ ] **Step 1: Remove/trim obsolete sections**

Remove `/sf` vs root zig0 distinction wording in §0; remove §3 Historical Milestone Notes; remove §7 bootstrap-vs-self-host appendix; update §6.1 to current `examples/z98` only with archive pointer instead of `examples/zig0` oracle guidance; audit §9.2/9.3 retired zig0 wording. Keep all active workflow, constraints, docs, testing, debugging, memory sections.

- [ ] **Step 2: Fix stale seed/memory facts**

Set §9.4 to seed **v183** exact facts: fixed point `f6f7fc8adecc6c38802e2acfa04000aa`, archive md5 `87cc316158d6f5c59240387a04c43cda`, Win9x zip md5 `d458c3babcb71ae0869765dd2f075811`, `gen/` 48 `.c` + 49 `.h` (13,488,153 bytes), `lib/` 130 std `.zig`, manifest md5 `c4d2cc2d2b3cbc662dd9f3d033cb75f0`, fixture pin 532. Replace stale binding flag-set fixed point `9b0f17fb…` with `f6f7fc8a…`; fix nonexistent `release/seed/SEED_README.txt` reference to `release/seed/zig1-seed.tgz::zig1-seed/SEED_README.txt` (or actual archive member path verified); remove duplicate `## 9. Mnemoria Memory Store` legacy-agent/type tables at end, retaining active memory conventions in §8 and ensuring §8 is the canonical reference; fix section references in AGENTS itself and note that QUICK_REF pointer is updated in Task 8. Add archive layout pointer.

- [ ] **Step 3: Verify and commit**

Run disclaimer/hygiene gate; grep no obsolete headings/`seed is **v179**`/`9b0f17fb`/`legacy-zni`/`/sf so we can distinguish`; `git diff --check`; commit: `docs: amend AGENTS guidance for post-bootstrap repository`.

### Task 8: Amend `docs/sf/QUICK_REF.md`

**Files:**
- Modify: `docs/sf/QUICK_REF.md`

**Interfaces:**
- Consumes: archive layout, current seed v183, release docs.
- Produces: current operational quick reference without obsolete bootstrap/deprecated sections.

- [ ] **Step 1: Trim obsolete content**

Remove deprecated memory-recall stub, legacy agent count table, and logfmt->mnemoria type mapping; replace legacy oracle examples section (`examples/zig0`) with archive pointer/current `examples/z98` guidance; update `docs/sf/QUICK_REF.md:1522` "Full reference: docs/sf/AGENTS.md Section 9" memory pointer to the retained AGENTS §8 memory conventions (matching Task 7); remove retired `sf/build/out_release`/`sf/scripts/build_release.sh` active build claims; update stale hardcoded `/tmp/...` defaults where misleading; remove bootstrap-era historical narrative not operational. Preserve current build/seed/fixture/gate/tier/packaging commands.

- [ ] **Step 2: Sync seed/archive/release links**

Keep seed block v183 exact facts; ensure archive links use `archive/zig0/...`; keep current release version/status linked to release docs updated in Task 13.

- [ ] **Step 3: Verify and commit**

Run `scripts/release/check_repo_hygiene.sh`; grep no `examples/zig0`, `DEPRECATED — use mnemoria`, `legacy-zni`, `sf/build/out_release` active instructions; `git diff --check`; commit: `docs: trim obsolete bootstrap sections from QUICK_REF`.

---

## Phase B — Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" release

### Task 9: Release content audit

**Files:**
- Create (tracked; commit): `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/release-audit.md`
- Read: `CHANGELOG.md` `[Unreleased]`, `release/seed/CHANGELOG.md`, `git log` since 0.21.2/seed v135, active plans/specs, archive audit.

**Interfaces:**
- Consumes: repository history post-0.21.2 through current HEAD; Tasks 1-8 changes.
- Produces: evidence table with commit/seed references for every release bullet, feature inventory, breaking changes/known issues, release date source.

- [ ] **Step 1: Collect timeline and evidence**

Record release UTC date from execution (`date -u +%F`), commit count/range from 0.21.2/seed v135 boundary to HEAD, verify every `[Unreleased]` bullet against commits or drop if unsupported. Summarize seed v135 -> v183 rotation history from `release/seed/CHANGELOG.md`.

- [ ] **Step 2: Build feature inventory**

Group verified work: P5M5 stdlib batch/modules/apps, PE1/FPE audits and fixes, A0/A0b/A1-A7 completion, lifecycle/documentation work, archive/tidy work, seed v183, verification evidence. Record commit hashes/seed entries; explicitly exclude unexecuted DDraw/y2038.

- [ ] **Step 3: List breaking changes/known issues**

Extract evidenced breaking changes since 0.21.2 and current known defects from existing docs; do not invent. Note any unresolved operator hardware pending items.

- [ ] **Step 4: Report and commit**

Write `release-audit.md`; verify every bullet has evidence; if any unsupported/missing, STOP/report. Force-add report with `git add -f .superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/release-audit.md` (`.superpowers/sdd/.gitignore` is `*`); commit with Task 9: `docs: add Z98 0.30.0 release audit`. Do not commit other tracked files if none.

### Task 10: Fresh v183 measurements and release verification

**Files:**
- Create (tracked; commit): `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements.md`, `.../measurements/` raw logs.

**Interfaces:**
- Consumes: seed v183 archive, current `sf/src`, Task 9 timeline.
- Produces: fresh v183 fixed-point closure, dump/link timings/RSS/spill-ladder measurements, release gate evidence.

- [ ] **Step 1: Build reference compiler**

Run:
`FIXED_POINT_MD5=f6f7fc8adecc6c38802e2acfa04000aa bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/rel030_build`
Require closure line and record binary path (`/tmp/rel030_build/zig1_5_clean`, or hop2 path if hop1 differs), exact md5. Follow 0.21.0 release plan Task 2 commands.

- [ ] **Step 2: Measure D-safe/D-fast/Row E/spill/deep**

Using fresh dump dirs, run 3x per mode. For each measurement create `D=/tmp/rel030_measure_<case>_<n>` and dump into `D/out`:
- Run `"$Z" -s0 --dump-c89 --output-dir "$D/out" sf/src/main.zig` and `"$Z" -s0 -ffast --dump-c89 --output-dir "$D/out" sf/src/main.zig` under `/usr/bin/time -v` (fresh `$D/out` per run); capture wall/RSS/rc/emitted C count.
- Row E: in that same fresh dump dir run the emitted build script:
  `(cd "$D/out" && /usr/bin/time -v sh build_target.sh linux zig1_next)` 3x; capture wall/RSS/rc/binary md5. Do NOT invoke root archived `build_target.sh`.
- Spill ladder `n=0..6` (`-s$n`, `-mm128` for n=2..5, `-mm160` for n=6 per operator ruling 2026-12-20 after `-s6 -mm128` OOM documented in 0.21.2 CHANGELOG) with `-ffast --markers --track-memory --dump-c89 --output-dir "$D/out"`; capture wall/RSS/rc/pool.
- Include optional deep-input evidence and PII/PIII estimates (clearly labeled estimates) per 0.21.0 plan Task 2 Steps 5-6; if skipped, record explicit reason.
Record medians; no source/seed edit.

- [ ] **Step 3: Run release verification evidence**

Set `Z=/tmp/rel030_build/zig1_5_clean` (or hop2 binary). Run sequential commands in fresh dirs/logs:
`bash scripts/stdlib/verify_stdlib.sh "$Z"` (fixtures 532, crosscheck 10/10, bindings),
`bash scripts/check_emit_support.sh "$Z"` (9/9),
`bash scripts/release/check_repo_hygiene.sh`,
and recorded app-kit import gate/`prepare_p5_all_kit.sh` smoke with explicit `ZIG="$Z"` for v183. Record exact outputs; if any fail, STOP.

- [ ] **Step 4: Report and commit**

Write `measurements.md` with exact commands, binary md5, raw log paths, median tables, gate statuses, “v183 / 0.30.0” labels. Force-add logs/reports with `git add -f .superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements.md .superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements/` (`.superpowers/sdd/.gitignore` is `*`); commit with message `docs: add Z98 0.30.0 release measurements`.

### Task 11: Stage 0.30.0 release artifacts

**Files:**
- Create (git-ignored): `release/staging/0.30.0/{zig1_linux32,zig1_w32.exe,zig1_w32_msvc.exe,z98_mingw_crt_w32.exe,zig1_src.tgz,zig1_src.zip,src_c_zig1_linux.tgz,src_c_zig1_w32.zip,zig1-seed.tgz,zig1_seed_w9.zip,z98-0.30.0-p5-kit.zip,MANIFEST.txt}`; `zig1_src_tree/`; `W32_PENDING.md` and/or `W32_WAIVER.md` as applicable.

**Interfaces:**
- Consumes: Task 10 reference compiler/measurements, seed v183, current cleaned repository, operator-built Win9x binaries when supplied.
- Produces: verified ignored staging set with manifest + hashes + commands.

- [ ] **Step 1: Prepare staging and Linux/seed/source/C artifacts**

Create `release/staging/0.30.0/`; extract seed (`mkdir -p /tmp/rel030_seed && tar -xzf release/seed/zig1-seed.tgz -C /tmp/rel030_seed`), copy `/tmp/rel030_seed/zig1-seed/zig1` to `zig1_linux32` (verify ELF32 + md5 `f6f7fc8adecc6c38802e2acfa04000aa`); stage seed tgz/zip copies; emit fresh `-osl`/`-osw` C dumps, pack source C archives; build `zig1_src_tree/` per 0.21.0 Task 3 layout (`sf/src`, current `lib/`, `RELEASE_README.txt`) and explicitly include cleaned provenance pointers `README.md`, `docs/sf/INDEX.md`, `docs/development/bootstrap-archive-audit.md`, `archive/zig0/README.md`, `archive/zig0/MANIFEST.md`; do not duplicate archived source trees beyond README/MANIFEST. Pack `zig1_src.tgz/zip`; verify unpack counts/member list and fixed-point rebuild where applicable.

- [ ] **Step 2: Stage kit**

Run `ZIG=/tmp/rel030_build/zig1_5_clean KIT=/tmp/rel030_kit bash scripts/win32_cross/prepare_p5_all_kit.sh`, verify kit manifest (20 apps/20 prebuilt/120 wrappers/2238 C/H), copy kit contents excluding `.build` into staging/zip `z98-0.30.0-p5-kit.zip` (python3 zipfile if `zip` unavailable), record hashes. Do not edit kit source unless script/path fix required and authorized.

- [ ] **Step 3: Stage operator Win9x binaries or STOP/waiver**

Required: OWC static-CLIB canonical `zig1_w32.exe`; MSVC6 `/MT` `zig1_w32_msvc.exe`; optional MinGW CRT `z98_mingw_crt_w32.exe`. Require operator binaries + provenance/hashes + `check_win9x_imports.sh` 9x gate + Wine smoke. If unavailable: write `W32_PENDING.md` with exact needed recipe/blocker and STOP before Tasks 12-13; only unblock with supplied binaries or explicit operator-signed `W32_WAIVER.md` in staging removing those artifacts from release. Never synthesize hashes/claims. If waiver signed, record which artifacts are excluded and reflect in Task 12/13 docs.

- [ ] **Step 4: Write manifest and verify**

Write `MANIFEST.txt` with size/md5/sha256/exact build/run commands for every included artifact; verify members/hashes/import gates; ensure nothing under `release/staging/0.30.0/` is staged in git. Record manifest summary in Task 12/13 evidence.

### Task 12: `CHANGELOG.md` and `RELEASENOTES.md`

**Files:**
- Modify: `CHANGELOG.md`, `RELEASENOTES.md`.

**Interfaces:**
- Consumes: Task 9 audit bullets, Task 10 measurements, Task 11 manifest/waiver.
- Produces: verified 0.30.0 changelog/release notes with exact title/date/hashes/artifacts.

- [ ] **Step 1: Confirm staging gate**

Confirm Task 11 has no unresolved `W32_PENDING.md` without `W32_WAIVER.md`. If blocked, STOP before editing release docs.

- [ ] **Step 2: Write changelog block**

Add `## [0.30.0] - "Ethylenediaminetetraacetic Acid (EDTA)"` with release UTC date and verified Added/Changed/Fixed/Breaking/Notes sections. Promote/clear `[Unreleased]` only with audited bullets. Include seed v183 facts (fixed point, archive/zip/manifest md5, 130 std files, fixture pin 532, 20-app kit), archive/docs tidy, P5M5/PE1/FPE/A-series work; known issues/breaking changes from Task 9; exact staged artifacts/waiver exclusions.

- [ ] **Step 3: Write release notes**

Insert top `# Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" Release Notes` above historical entries; include timeline, headline capabilities, performance/measurement claims from Task 10 only, artifacts table with exact hashes/sizes from Task 11 manifest (plus waiver note if any), known issues, archive pointer. Keep historical entry text untouched except links updated in Task 5 if needed.

- [ ] **Step 4: Verify and commit**

Check title/codename spelling exact, every number traced to Task 9/10/11 logs, no DDraw/y2038 claims, no PENDING without waiver; run hygiene gate; `git diff --check`; commit: `docs: Z98 0.30.0 Ethylenediaminetetraacetic Acid (EDTA) release notes + changelog`.

### Task 13: `README.md`, `STD_README.MD`, QUICK_REF/AGENTS release truth-up

**Files:**
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `docs/sf/AGENTS.md` (release/seed/status references only).

**Interfaces:**
- Consumes: Task 11 manifest, Task 12 release docs, current seed v183.
- Produces: root/status docs consistent with 0.30.0 and cleaned repo.

- [ ] **Step 1: Update README truth**

Set title/status to `Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"`; update timeline/current release/date, current seed v183 fixed point/md5/counts, active artifact table (0.30.0 artifacts + historical 0.21.2 note), archive layout/README link; remove stale current v135/v177/v179/v112 claims. Keep disclaimer/independent statement.

- [ ] **Step 2: Sync secondary docs**

Update `STD_README.MD` counts/seed/library/current release references; update `docs/sf/QUICK_REF.md` current release/seed/status/archive links; ensure AGENTS seed/release status matches v183/0.30.0; preserve disclaimer.

- [ ] **Step 3: Verify and commit**

Run `bash scripts/release/check_repo_hygiene.sh`; grep active docs for stale `0.21.2` as current, `v135`, `v177`, `v179`, `112 std` contradictory claims (historical sections labeled historical); verify archive links; `git diff --check`; commit: `docs: Z98 0.30.0 README truth-up`.

### Task 14: Final verification and closeout

**Files:**
- Create (tracked; commit): `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/final-verification.md`; fixes within scope only if verification finds defects.

**Interfaces:**
- Consumes: all prior tasks.
- Produces: final green evidence or explicit operator blockers.

- [ ] **Step 1: Verify archive integrity**

Run manifest checksum/count verification for `archive/zig0/MANIFEST.md` (files exist, hashes match, no active path missing); verify `archive/zig0/README.md` disclaimer; ensure archived originals unchanged (except documented Caveats split active copy/new metadata).

- [ ] **Step 2: Verify active hygiene and no bootstrap dependencies**

Run `bash scripts/release/check_repo_hygiene.sh`; require PASS. Verify no active forbidden refs remain except allowlist/self-exclusions. Run representative active commands from clean state with explicit compiler:
`Z=/tmp/rel030_build/zig1_5_clean`; `bash scripts/seed/build_from_seed.sh ...` closure (`f6f7fc8a…`), `bash scripts/stdlib/verify_stdlib.sh "$Z"`, `bash scripts/check_emit_support.sh "$Z"`, `bash scripts/compiler/gate_strict_c89.sh --sweep "$Z"` if in release set, app tiers/kit import gate recorded in Task 10, and archive-independent paths. Confirm no tier/compiler/stdlib/script reads `archive/zig0/` as active input.

- [ ] **Step 3: Verify release truth and staging**

Re-check Task 11 manifest hashes/sizes, Task 10 fixed point/logs, release docs title/spelling/date/version/seed facts; ensure no `PENDING` survives final docs/README/RELEASENOTES unless a signed `W32_WAIVER.md` is documented; verify docs links and `git diff --check` on tracked changes/new files. Confirm untracked DDraw/y2038 and release staging untouched/uncommitted.

- [ ] **Step 4: Finish and commit report**

Write `final-verification.md` with evidence; force-add tracked report/fixes with `git add -f .superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/final-verification.md` (and any in-scope fixes/diagnostic logs); commit: `docs: record Z98 0.30.0 final release verification`. Report final status, commits, verification evidence, operator-pending hardware items. Stop; no tag/push/merge.
