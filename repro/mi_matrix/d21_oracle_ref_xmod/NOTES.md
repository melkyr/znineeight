> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D21 — Zig 0.17 oracle reference probe (doc-only)

**Defect:** D21 (open documentation debt).
**Ledger:** `examples/compiler_defects.md` → `## D21`.
**Exception:** documentation-only repro. No runtime `mi_matrix` entry, no
`main.zig`, no `expected.txt`/`expected.rc`, and no compiler behavior is tested.

D21 is a stale-reference cleanup contract, not compiler behavior. `check.sh`
scans the current-source paths `sf/src`, `sf/docs/tech_docs`, `docs/reference`,
`docs/sf` for stale `0.15.2` labels. The authoritative oracle is **Zig 0.17**;
the recorded parity binary is **Zig 0.17.1**.

## Recorded Zig 0.17.1 oracle hashes

Preserved verbatim from the recorded parity provenance files:

- version: `0.17.1`
- archive sha256: `3581863e3cbcfd0fce0efc682ce7e9e93da96668a977791d356a26d2a7e9b17a`
  (`repro/mi_matrix/known_excluded/d15_parity/results/compilers.txt`,
  `repro/mi_matrix/known_excluded/d15_assignment_void/results/compilers.txt`)
- binary sha256: `58959f01285c05a74276f09327b551d42ed6006bf325a78dc661a024e314987b`
  (`repro/mi_matrix/known_excluded/d15_assignment_void/results/compilers.txt`,
  `repro/mi_matrix/known_excluded/d15_31_diff/compilers.txt`)

## Exact command and current RED result

Exact command:

```sh
bash repro/compiler_defects/D21_oracle_ref_staleness/check.sh
```

Current output (rc 1, stderr empty):

```text
authoritative oracle: Zig 0.17
stale 0.15.2 references: 148
result: FAIL (stale 0.15.2 references remain)
```

Breakdown: `sf/src` 54, `sf/docs/tech_docs` 34, `docs/reference` 26,
`docs/sf` 34. The same paths contain 0 occurrences of `0.17.1`.
This R9 measurement supersedes the older 131 count recorded elsewhere; the
stale references are not edited here.

## GREEN contract

A separate documentation cleanup updates or annotates stale current-source
`0.15.2` references to the Zig 0.17 oracle. When zero remain, `check.sh` must
exit 0 and print exactly:

```text
authoritative oracle: Zig 0.17
stale 0.15.2 references: 0
result: PASS
```

It must exit 1 while any stale reference remains. No bulk historical rewrite:
historical `docs/superpowers/plans|specs` and `repro/` corpus history stay
frozen.

## Doc-only exception / ladder

The canonical shape is the existing check script plus this NOTES record, so no
runtime ladder applies and no runtime fixture or golden was created.
