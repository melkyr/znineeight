> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D21 — stale current-source 0.15.2 references

**Defect:** D21 (open documentation debt).
**Ledger:** `examples/torrent_example_defects.md` → `## D21`.
**Compiler:** none — this is a documentation probe with no runtime repro.

The parity oracle is **Zig 0.17.1**, but current-source comments/docs still
name **0.15.2**. `check.sh` scans only the ledger's current-source paths:
`sf/src`, `sf/docs/tech_docs`, `docs/reference`, `docs/sf`.

## Command and current result

```sh
bash repro/compiler_defects/D21_oracle_ref_staleness/check.sh
```

Current output (rc 1):

```text
authoritative oracle: Zig 0.17.1
stale 0.15.2 references: 131
result: FAIL (stale 0.15.2 references remain)
```

Breakdown: `sf/src` 54, `sf/docs/tech_docs` 34, `docs/reference` 26,
`docs/sf` 17. The same paths contain 0 occurrences of `0.17.1`.

## Why this is a documentation defect

The labels do not affect code generation or runtime behavior; they misname the
oracle used by the parity probes. There is no compiler program to run and no
runtime repro. Stale comments are intentionally not edited here.

## Expected fix contract

A separate documentation cleanup should update or annotate the stale references
to the Zig 0.17.1 oracle. When zero remain, `check.sh` prints `result: PASS` and
exits 0; it must exit 1 while any remain.
