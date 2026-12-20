# Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" — Final Verification (Task 14)

> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

**Status: PASS** — all Task 14 verification checks green; no verification defect
found, so no source, archive, or release-doc edits were made. Only this tracked
verification report was created and committed.

- **Date (UTC):** 2026-12-20
- **Branch:** `zig1_start`
- **Baseline HEAD:** `f6a6c4176502d6c011700230aaa391878659be75`
- **Release:** Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" (seed v183,
  fixed point `f6f7fc8adecc6c38802e2acfa04000aa`)
- **Commit:** `docs: record Z98 0.30.0 final release verification`
- **Scope:** final verification/closeout only. No source/stdlib/seed/archive/doc
  edits; no compression used during the build; untracked DDraw/y2038 plans/specs
  and ignored `release/staging/` untouched/uncommitted; no tag/push/merge.

## 1. Archive integrity — PASS

Verified every `archive/zig0/MANIFEST.md` table row against the current
archive tree (existence, size-independent SHA-256, before/after equality,
manifest row count, and extra-file scan), plus `archive/zig0/README.md`
disclaimer and the documented Caveats split.

Exact verification command (inline Python over `archive/zig0/MANIFEST.md`):

```sh
python3 - <<'PY'
# parse all 6-column manifest rows; sha256 each archive path; compare before/after;
# walk archive/zig0 for unlisted files (excluding README.md/MANIFEST.md); check Caveats/README
PY
```

Exact output:

```text
manifest_rows: 888
manifest_malformed_rows: 0 []
rows_missing_file: 0
rows_hash_mismatch: 0
rows_before_after_diff: 0
unlisted_archive_files: 0
unique_archive_paths_in_manifest: 888
archive_file_count_excl_readme_manifest: 888
caveats_sha256: 9eb0039985c0d49fd8bf152ae9dfc5304076cd9b5ee34478ad31360864929dd4 match_expected: True
readme_disclaimer_present: True
```

- Manifest declares **888** archived files (276 Task 2 + 612 Task 3), matching
  888 verified rows.
- Every archived original hash matches its recorded `sha256 after` and
  `sha256 before` (byte-unchanged originals).
- `archive/zig0/docs/reference/Caveats_and_Workarounds.md` is unchanged at
  SHA-256 `9eb0039985c0d49fd8bf152ae9dfc5304076cd9b5ee34478ad31360864929dd4`;
  the active split `docs/reference/Caveats_and_Workarounds.md` is
  `2e2794f34feb83f3a8a129d3b656514d1cdf8653dd8728d474ab9a902458215f`.
- `archive/zig0/README.md` carries the canonical disclaimer verbatim and the
  retired-status/no-active-build warning.

## 2. Active hygiene, archive independence, clean-state gates — PASS

### 2.1 Hygiene gate

Exact command:

```sh
bash scripts/release/check_repo_hygiene.sh
```

Exact output (rc=0):

```text
DISCLAIMER CHECK OK: 685 active doc(s) contain canonical sentence
BOOTSTRAP REF CHECK OK: 0 violations across 6676 active file(s)
```

### 2.2 No active bootstrap/archive dependency

- `git grep` over active code/script/tier/fixture trees (`sf/src/**`,
  `scripts/**`, `examples/z98/**`, `repro/**`, `stdlib_test/**`, `tests/**`,
  `sf/scripts/**`, and executable extensions) for `archive/zig0` found only
  non-executable provenance comments in `repro/const_assign.z98` and
  `repro/mi_matrix/strtod_endptr_wrongdecl_nonnull_xmod/main.zig`, comment/echo
  lines in `scripts/closeout/verify_upgraded.sh`, and the hygiene script's
  own self-tests/exclusions. No active tier/compiler/stdlib/script/fixture
  reads, imports, invokes, or uses an archived path as an input.
- No active command reads archived paths; the hygiene gate independently
  reports 0 violations across 6,676 active files.

### 2.3 Build from committed seed (clean state, explicit compiler)

Exact command (fresh `/tmp/rel030_final`):

```sh
FIXED_POINT_MD5=f6f7fc8adecc6c38802e2acfa04000aa \
  bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/rel030_final
```

Result: rc=0. Exact closure lines:

```text
[seed] hop1 binary md5: f6f7fc8adecc6c38802e2acfa04000aa
[seed] hop2 binary md5: f6f7fc8adecc6c38802e2acfa04000aa
[seed] two-hop closure OK: hop1 == hop2 == f6f7fc8adecc6c38802e2acfa04000aa
[seed] recorded fixed point OK: f6f7fc8adecc6c38802e2acfa04000aa
=== [seed] Done: /tmp/rel030_final ===
```

Verified binary md5s:

```text
f6f7fc8adecc6c38802e2acfa04000aa  /tmp/rel030_final/zig1_5_clean
f6f7fc8adecc6c38802e2acfa04000aa  /tmp/rel030_final/hop2/zig1_hop2
```

### 2.4 Stdlib gate

Exact command:

```sh
bash scripts/stdlib/verify_stdlib.sh /tmp/rel030_final/zig1_5_clean
```

Result: rc=0. Exact summary lines:

```text
run_fixtures: 532 PASS / 0 FAIL over 532 dirs
run_crosscheck: 10 PASS / 0 FAIL over 10 modules
BINDING GATE OK (130 std files; 112 by-path = 94 public/core + 17 PAL + 1 data)
STDLIB GATE OK
```

(Expected trap/abort fixture lines in the raw log are part of their passing
expected-output/rc behavior; final summary is 532/0.)

### 2.5 Emit support gate

Exact command:

```sh
bash scripts/check_emit_support.sh /tmp/rel030_final/zig1_5_clean
```

Result: rc=0. Final line:

```text
[check] OK: 9/9 support files byte-identical to canonical (6 core + 3 conditional preludes)
```

### 2.6 Strict-C89 sweep gate

Exact command (release set):

```sh
bash scripts/compiler/gate_strict_c89.sh --sweep /tmp/rel030_final/zig1_5_clean
```

Result: rc=0. Final line:

```text
[strict-c89] OK: sweep (88 entries: 17 apps + 27 fixtures (6 G1 + 20 F1b + 1 F1c), fast+safe)
```

### 2.7 Task 10 measured kit/app-tier evidence paths

- Tracked measurement tree: 214 files under
  `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements/`
  (all tracked, matching disk count 214).
- All 39 explicit `measurements/...` paths referenced in
  `measurements.md` still exist (39 checked, 0 missing), including
  `build_from_seed.log`, `gates/verify_stdlib.log`,
  `gates/check_emit_support.log`, `gates/check_repo_hygiene.log`,
  `gates/prepare_p5_all_kit.log`, `gates/app_kit_import_gate.log`,
  `ladder6/mm128_oom/STOP.txt`, `deep/`, and console/summary logs.
- Recorded app/kit gate evidence:
  `P5_ALL_KIT OK: 20 apps, 20 prebuilt EXEs, two trees (120 wrappers, 2238 generated C/H)`
  and `IMPORT GATE SUMMARY: 20/20 PASS, 0 FAIL`; `build_from_seed.log` records
  `two-hop closure OK: hop1 == hop2 == f6f7fc8adecc6c38802e2acfa04000aa` and
  `recorded fixed point OK`.

## 3. Release truth and staging — PASS

### 3.1 Task 11 MANIFEST hashes/sizes

Independent parse/verification of `release/staging/0.30.0/MANIFEST.txt`
(all Section A/C/D rows with size/md5/sha256) against staged files:

```text
hashed_rows: 147
missing: 0
bad: 0
lib_file_count: 131
zig1_src_tree_file_count: 388
excluded_present zig1_w32.exe False
excluded_present zig1_w32_msvc.exe False
excluded_present z98_mingw_crt_w32.exe False
```

Verified staged top artifacts (size, md5, sha256):

| Artifact | Size (B) | md5 | sha256 |
|---|---:|---|---|
| `zig1_linux32` | 3,891,748 | `f6f7fc8adecc6c38802e2acfa04000aa` | `9f7d7ee010368d3be9b3f29c8f5f2801804e84a68a43f0e38b0930204b434f20` |
| `src_c_zig1_linux.tgz` | 2,225,361 | `55f1bec2f96c48db160d7401387bd647` | `dd0d1c3c8e022bec1457da5b204e704eef9c76ce978efffb23f88017f55b9613` |
| `src_c_zig1_w32.zip` | 2,253,852 | `e55114f5edd0e89b87c46c613b41fc49` | `dad6597ff5b5db6ed117b333e8c9b6f2193729182d965c76490e0d47c822d254` |
| `zig1_src.tgz` | 3,146,951 | `660752cbdc250455af536a9ddab4103c` | `e14ce0dda50857bcc553fc6a7d5419fe07ef3eafe21fd68f3b474661f5f1fcb8` |
| `zig1_src.zip` | 3,285,751 | `6b9b20f6fa2f1a910e308bde8db901b7` | `85dae39776c02168c1c078f3a0b185a1f72a8bd76d9c86a011ec3792bccb4fb9` |
| `zig1-seed.tgz` | 4,953,913 | `87cc316158d6f5c59240387a04c43cda` | `fbc2cee377965268137af4dae1e73c2f3517e53a9a47dd34cc540679dd63a073` |
| `zig1_seed_w9.zip` | 3,771,048 | `d458c3babcb71ae0869765dd2f075811` | `22ab1501ce591e8676460ed811a2130a1f45a499f55fcca00db7cf11f318825b` |
| `z98-0.30.0-p5-kit.zip` | 24,087,473 | `e243009d84c2288cadc929309349b5db` | `d2c5a8a52383c211200469d224927932785d6b1eaeeeb2b4cd8b0ff2d76f479f` |
| `W32_PENDING.md` | 4,977 | `c4734aa2eed38e3e6075d0d08420ef73` | `fe3b472b86e3a60fee918a717d2e57ee4e14d13c73365e3671e4661b1f6079e9` |
| `W32_WAIVER.md` | 2,557 | `2ad5d8669a219ac7c38a7dfbae83e344` | `9e0de9cbcf9f744a04eaabfa6d545ceb703204655ac60442c5500371fdf21d23` |
| `MANIFEST.txt` | 34,205 | `bf66ab2b73b7c6cb3ded2b17a9ff6ea2` | `1415b6490656728a95732e89cfcc3d039760971bda9ed9e9b77f48289bad8743` |

Additional staging checks:

- `cd release/staging/0.30.0/lib && md5sum -c manifest.md5` rc=0 (130/130 OK);
  `lib/` has 131 files (130 std `.zig` + `manifest.md5`).
- `zig1_src_tree/` has 388 files.
- C archives: `src_c_zig1_linux.tgz` 104 entries; `src_c_zig1_w32.zip` 103
  files. Source archives: `zig1_src.tgz` 402 entries; `zig1_src.zip` 388 files.
  Kit zip: 3,049 files.
- Waived/excluded compiler binaries `zig1_w32.exe`, `zig1_w32_msvc.exe`,
  `z98_mingw_crt_w32.exe` are absent from staging.

### 3.2 Waiver / pending resolution

- `W32_WAIVER.md` exists, operator-signed `2026-12-20`, excluding
  `zig1_w32.exe`, `zig1_w32_msvc.exe`, and optional `z98_mingw_crt_w32.exe`;
  release scope is Linux/C/source/seed/kit artifacts only.
- `W32_PENDING.md` is retained as original STOP/blocker provenance with
  `Status: RESOLVED — WAIVED/EXCLUDED PER W32_WAIVER.md` resolution note.
- No staged Win9x/Windows compiler binary exists or is claimed.

### 3.3 Release documentation truth

- Exact release title `Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"`
  present in `README.md` (2), `STD_README.MD` (1), `RELEASENOTES.md` (2),
  `docs/sf/QUICK_REF.md` (1), `docs/sf/AGENTS.md` (1); `CHANGELOG.md` heading
  `## [0.30.0] - "Ethylenediaminetetraacetic Acid (EDTA)"`. No misspelled
  codename found.
- Release date `2026-12-20`, seed `v183`, fixed point
  `f6f7fc8adecc6c38802e2acfa04000aa`, seed archive md5
  `87cc316158d6f5c59240387a04c43cda`, Win9x companion zip md5
  `d458c3babcb71ae0869765dd2f075811`, manifest md5
  `c4d2cc2d2b3cbc662dd9f3d033cb75f0`, and 532-dir pin verified present.
- Artifact tables in `README.md` and `RELEASENOTES.md` match Task 11
  `MANIFEST.txt` sizes/md5/sha256 for all included top artifacts
  (TABLE_OK for all 9 included rows each).
- 0.30.0 sections of `RELEASENOTES.md` and `CHANGELOG.md` contain zero
  `PENDING` claims and document `W32_WAIVER.md`. No 0.30.0 Win9x/Windows binary
  claim exists. Two `PENDING` rows in `RELEASENOTES.md` (lines 612, 743) are
  inside preserved historical 0.21.1/0.21.0 release entries, not 0.30.0.
- Markdown archive links in active release/status docs: 19 checked, 0 broken
  (`archive/zig0/README.md`, `archive/zig0/MANIFEST.md`,
  `archive/zig0/README_zig0_bootstrap.md`,
  `archive/zig0/docs/reference/Caveats_and_Workarounds.md`, active Caveats,
  `docs/development/bootstrap-archive-audit.md`, `CHANGELOG.md`,
  `RELEASENOTES.md` all exist).
- Note (pre-existing historical, not an archive link): local link scan over
  the checked docs found 10 historical old-release example-directory links
  (e.g. `examples/hello/` in 0.10.0/0.13.0 Release Notes) plus one URL-encoded
  space path that resolves on disk; these are untouched pre-0.30.0 historical
  entries, not archive links and not release defects.

### 3.4 Repository state

- `git diff --check` rc=0; `git diff --cached --check` rc=0 before this report.
- `git status --short --branch` before final report: only the six pre-existing
  untracked plan/spec files (bootstrap plan/design plus untouched DDraw/y2038
  plan/design); no modified tracked files.
- `release/staging/` is git-ignored (`.gitignore:107`); `git ls-files
  release/staging` is 0; no staging artifacts staged/committed.
- Untracked DDraw/y2038 files untouched and uncommitted; no DDraw/y2038
  feature claims in 0.30.0 release docs (only existing stdlib `std_ddraw*`
  module references).
- No unexpected tracked/untracked changes.

## 4. Residual minor / operator-pending items (not verification blockers)

- **D21 ledger/check-script discrepancy (reported, not resolved here):**
  `examples/compiler_defects.md` still lists D21 open while
  `repro/compiler_defects/D21_oracle_ref_staleness/check.sh` returns PASS after
  prior cleanup; release docs state the discrepancy without claiming closure.
  Ledger edit is outside Task 14 scope.
- **Historical PENDING rows:** `RELEASENOTES.md` retains original `PENDING`
  artifact rows inside historical 0.21.1/0.21.0 entries (lines 612, 743) by
  design; no 0.30.0/current pending claim survives.
- **Waiver scope:** 0.30.0 ships Linux/C/source/seed/kit artifacts only; no
  Win9x/Windows compiler binaries (`zig1_w32.exe`, `zig1_w32_msvc.exe`,
  `z98_mingw_crt_w32.exe` EXCLUDED/WAIVED per `W32_WAIVER.md`).
- **Operator-only hardware/live validation items** remain unverified/not
  claimed: real Win98/Win9x hardware, OWC/MSVC toolchains, live services,
  printers, per-app hardware pending counts, and PII/PIII numbers are labeled
  engineering estimates, not measured hardware timings.
- **Known recorded residuals** remain as documented in Task 9/12/13: D19
  accepted-parenthesis residual, Caveats latent gaps (`try` non-error-union,
  `undefined` poison, pointer-capture limits), `z98epub` near-cap
  metadata/resource OOM bound, deferred no-CRT `zig1`, and absent external
  conformance corpora (SKIP).

## 5. Closeout

- Created this report only; no in-scope fix was required.
- Force-added and committed with exact message
  `docs: record Z98 0.30.0 final release verification` (because
  `.superpowers/sdd/.gitignore` is `*`); commit includes only this report.
- Updated `.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release-plan/task-14-report.md`
  (untracked workspace) with commit hash/evidence/concerns.
- No tag, push, or merge performed.
