# Bootstrap Archive, Repository Tidy, and Z98 0.30.0 Release Design

> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

## Intent and Why

The C++98 `zig0` bootstrap era ended on 2026-04-27. Current work is the
self-hosted `zig1` compiler in `sf/src`, rebuilt from committed seed v183, with
active scripts under `scripts/{seed,stdlib,compiler,corpus,win32_cross}` and
active examples under `examples/z98`. Bootstrap-era source, tests, docs, and
tooling still sit in active locations and can be mistaken for supported inputs.

This design archives that material permanently in a tracked `archive/zig0/`
folder, tidies obsolete active documentation, amends `docs/sf/AGENTS.md` and
`docs/sf/QUICK_REF.md`, enforces a project-wide disclaimer requirement, proves
no active tier/compiler/stdlib/script/fixture depends on bootstrap folders, and
cuts release **0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"** using the
established 0.21.x release process.

The earlier deferral in
`docs/superpowers/plans/2026-10-29-phase35-defects-plan.md` and
`sf/docs/INDEX.md` ("archive zig0 docs when `/src` is packed into `zig0/`") is
fulfilled by this design; historical plan/spec records remain untouched.

## Goals

1. Classify every bootstrap-era tracked candidate before moving anything,
   including mixed trees and generated/ambiguous files.
2. Move bootstrap source, tests, docs, examples, and tooling to tracked
   `archive/zig0/` preserving relative paths, provenance, manifest, and
   checksums.
3. Keep active current files untouched as inputs, including `sf/src` (and
   `sf/src/include`), `examples/z98`, active `repro/`, `stdlib_test`, active
   `tests/` `.zig` fixtures, `docs/reference/Language_Spec_Z98.md`, and current
   design/tech/std docs.
4. Tidy active repo docs: remove obsolete bootstrap-era content and stale
   paths; update active references to archive pointers where history matters.
5. Ensure every active project document carries the canonical non-affiliation
   disclaimer; report historical/archive exceptions explicitly.
6. Prove no active tier, script, gate, compiler, stdlib, or fixture uses
   bootstrap-related folders.
7. Amend `docs/sf/AGENTS.md` and `docs/sf/QUICK_REF.md` to current post-bootstrap
   truth.
8. Cut Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)": verified release
   audit, fresh v183 measurements, staged artifacts, changelog, release notes,
   README/status truth-up, and final verification.

## Non-Goals

- No changes to compiler/stdlib Z98 sources, seed rotation, or fixed point.
- No implementation of untracked DDraw or y2038 plans; leave those files
  untouched.
- No rewriting completed historical plans/specs/reviews or editing archived
  originals beyond index/manifest files.
- No deletion of ignored staging/scratch unless explicitly approved.
- No tag, push, merge, or release publication unless operator asks.
- No hardware/Win98/Win9x claims without operator evidence.

## Anti-Goals

- Losing bootstrap history or making archived material look like a supported
  build path.
- Moving active current files because of substring or directory-name
  false positives (`sf/src/include`, `stdlib_test`, app-local `test/`).
- Invented release numbers, hashes, sizes, measurements, or feature bullets.
- Bulk destructive git commands or rewriting history.
- Editing historical `docs/superpowers/{plans,specs,reviews}` records merely to
  satisfy a path scan (except rewriting links in historical root release docs
  like `RELEASENOTES.md` to archive paths while preserving text).

## Constraints and Decisions

### Repository and release baseline

- Repo `/workspace/znineeight`, branch `zig1_start`, baseline HEAD `19af51e0`.
- Current seed: **v183 (P5M5 post-audit stdlib batch)**:
  - fixed point `f6f7fc8adecc6c38802e2acfa04000aa`
  - archive md5 `87cc316158d6f5c59240387a04c43cda`
  - Win9x zip md5 `d458c3babcb71ae0869765dd2f075811`
  - `gen/` 48 `.c` + 49 `.h` (13,488,153 bytes)
  - `lib/` 130 std `.zig`, manifest md5 `c4d2cc2d2b3cbc662dd9f3d033cb75f0`
  - fixture pin 532 dirs.
- Release identity: **0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"**.
  Correct chemical spelling is one word `ethylenediaminetetraacetic`; release
  docs use exact title-cased codename above.

### Archive format (Approach A selected)

Approach A: tracked **`archive/zig0/` folder** preserving original relative
paths. Selected because it is searchable, browsable, reviewable, and already
preserved forever by git history; `git mv` preserves history.

Rejected:
- Compressed tarball only: opaque to grep/review and needs extraction to audit.
- Folder plus duplicate release tarball: duplicate content and maintenance
  burden unless operator requests an extra snapshot later.

Archive rules:
- `archive/zig0/README.md`: disclaimer, bootstrap era dates
  (2025-12-07 -> 2026-04-27), retired status, warning that nothing here is an
  active build/test input, and inspection notes.
- `archive/zig0/MANIFEST.md`: table with old path, archive path, category
  (source/build/tooling/docs/tests/examples), evidence, sha256 before/after.
- `git mv` only for archived originals; archived file bytes stay unchanged
  (except new README/MANIFEST and the explicitly documented split below).
- `docs/reference/Caveats_and_Workarounds.md` split rule: preserve the unchanged
  original file bytes at
  `archive/zig0/docs/reference/Caveats_and_Workarounds.md` (record checksum);
  create a new active `docs/reference/Caveats_and_Workarounds.md` containing
  only current self-hosted sections (at minimum self-host §0 and any other
  current content), with old->new content mapping recorded in MANIFEST/README.
- Archive is excluded from active reference scans; active docs may link to
  `archive/zig0/...`.

### Disclaimer policy

Canonical sentence verbatim:

`Z98 is an independent project and is not affiliated with the official Zig project.`

Every active project document must contain the exact sentence. Active doc set
is discovery-based: every tracked `*.md`/`*.MD` file plus active `README*`/
`NOTES*` prose docs, excluding historical `docs/superpowers/{plans,specs,reviews}/**`,
archived originals under `archive/zig0/**` (except `archive/zig0/README.md`),
`.superpowers/**` reports/ledgers, `.git/**`, `lin_bin/**`, `release/staging/**`,
and fixture expectation/golden files (`expected*.txt`, `*.golden`, etc.).
`docs/development/bootstrap-archive-audit.md` is active and carries the
disclaimer. Historical/archive disclaimer gaps are reported in the audit matrix,
not edited into historical plans or archived originals; new archive README
carries the disclaimer.

### Bootstrap-folder dependency policy

Active compiler (`sf/src`, retained `sf/scripts`), stdlib, scripts, gates,
tiers, examples/z98, active repro/stdlib_test, and active tests must not read,
import, invoke, or instruct use of archived locations:
- root `src/bootstrap/`, root `src/include/`, root `src/runtime/`
- `examples/zig0/`
- root `test/`, `tdocs/`
- `docs/design/`, archived bootstrap `docs/reference/*`
- legacy root build/test scripts, legacy `sf/scripts/build*.sh`/analysis scripts
- `README_zig0_bootstrap.md`, `docs/Building.md`, `sf/docs/zig0_bootstrap_manual.md`.

Explicit exemptions/allowed:
- active `sf/src/include/` (current generated snapshots)
- `stdlib_test/`, `sf/src/tests/`, app-local `test/` directories, generated
  `$OUT/test/` paths
- fixture hosts/URLs containing `.test` such as `example.test`
- current runtime identifiers `__bootstrap_*`
- active docs linking `archive/zig0/...` as historical pointer
- documented provenance-only comments/strings (non-executable): allowlist exact
  entries for `sf/src/semantic_analyzer.zig` comments referencing
  `src/bootstrap/type_checker.cpp`, and `sf/src/emit_support.zig` plus generated
  `sf/src/include/{zig_runtime.c,zig_runtime.h}` comments referencing
  `src/include/zig_runtime.h`.
- The hygiene script itself and `docs/development/bootstrap-archive-audit.md`
  are excluded from path scanning (they contain patterns/matrix text).

Path matching is anchored to root tokens (not substring matches): prefix must
be start-of-line or whitespace/quote/`(`/`=`/`.`-slash boundary, excluding `/`
before the token so `sf/src/include/` never matches root `src/include/`.
`test/` matches only root-level `test/...` after such a boundary, never
app-local or `$OUT/test/`. Bootstrap `docs/reference/*` filenames are matched
explicitly; active `Language_Spec_Z98.md` and `Caveats_and_Workarounds.md` are
allowed.

A tracked script `scripts/release/check_repo_hygiene.sh` enforces both
disclaimer coverage and bootstrap-reference ban with explicit allowlists and
self-tests using temp fixture files.

### Documentation tidy policy

Active docs must describe the current self-hosted repo:
- `docs/sf/AGENTS.md`: remove bootstrap-era `/sf` distinction, historical
  milestone section, bootstrap appendix, obsolete oracle wording; update §9.4
  seed v183 facts, stale binding flag-set fixed point `9b0f17fb…` (use
  `f6f7fc8a…`), fix nonexistent `release/seed/SEED_README.txt` path to the
  in-archive recipe path, and reconcile/remove duplicate §9 Mnemoria legacy
  tables at end of file.
- `docs/sf/QUICK_REF.md`: remove deprecated memory-recall/legacy-agent tables,
  legacy `examples/zig0` guidance, retired `sf/build/out_release` build claims,
  and stale hardcoded paths; update its memory-conventions pointer away from the
  removed AGENTS duplicate §9 to the retained AGENTS memory section; preserve
  current operational commands.
- `sf/docs/INDEX.md` (including removing future packing deferral; fix wrong
  `docs/sf/std_lib/` path to actual `sf/docs/std_lib/`; keep valid existing
  `docs/sf/std_additions.txt` and `docs/sf/zig0_zig1_matriuska_bug.md`
  references), `sf/docs/tech_docs/**`
  stale legacy path refs, `sf/docs/initial_design/z98_external.md`, examples/
  repro NOTES references, and `RELEASENOTES.md` historical links (content text
  unchanged; links rewritten to `archive/zig0/...`).
- `scripts/closeout/verify_upgraded.sh` is an active gate: keep it; remove its
  stale `/tmp/...` compiler default so it requires explicit arg/env and fails
  fast with usage, and update its `examples/zig0` echo/comment lines.
- Active stale compiler defaults in `scripts/stdlib/verify_stdlib.sh`,
  `scripts/closeout/verify_upgraded.sh`, `scripts/win32_cross/prepare_p5_all_kit.sh`
  are removed: scripts require explicit arg/env and fail fast with usage instead
  of falling back to `/tmp/...`.
- Historical `docs/superpowers/{plans,specs,reviews}` stay untouched.

### Release cut design (Approach A selected: cleanup + release)

Follow `docs/superpowers/plans/2026-10-29-z98-0.21.0-release-plan.md` style:
1. Evidence audit of commits since 0.21.2 / seed v135 -> v183 and `[Unreleased]`.
2. Fresh v183 closure + measurements under tracked `.superpowers/sdd/...` report
   directory (not assumed ignored; reports committed with their tasks).
3. Stage artifacts under ignored `release/staging/0.30.0/`.
4. Write version/codename release docs with exact hashes/evidence.
5. Verify and commit; never trust stale `[Unreleased]` or old numbers.

Release artifacts include Linux compiler, C source archives, source archives,
seed archives, 20-app v183 kit package, manifest, and operator-built Win9x
binaries when provided (`zig1_w32.exe` OWC static CLIB canonical,
`zig1_w32_msvc.exe` MSVC6 `/MT`, optional `z98_mingw_crt_w32.exe` MinGW CRT).
If required operator binaries are unavailable at Task 11, record
`W32_PENDING.md`, STOP before Tasks 12-13; the only unblock path is either
supplying the binaries with provenance/gates OR an explicit operator-signed
waiver file `release/staging/0.30.0/W32_WAIVER.md` removing those artifacts
from this release. No `PENDING` survives in final docs/status.

## Release Content Guardrails

- Exclude unexecuted/untracked DDraw and y2038 work from 0.30.0 feature claims.
- Include archive/tidy work and P5M5/PE1/FPE/A-series completed work with
  commit/seed evidence.
- Record actual release UTC date at execution; do not invent future dates.
- All staging artifacts remain ignored; only docs, tracked archive changes, and
  explicit `.superpowers/sdd/...` review/measurement reports are committed.
  Reports/logs under `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/`
  are force-added with `git add -f` because `.superpowers/sdd/.gitignore` uses `*`.
