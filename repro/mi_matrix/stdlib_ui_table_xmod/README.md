> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_table_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_ui.zig`: fixed table header (no horizontal scroll), per-column
widths/alignment (left/center/right), `...` truncation, sort indicator
`^`/`v` cycle asc -> desc -> none, header click sorting, source-owned data row
layout (long data row assertion verifies source-formatted `...` truncation and
column boundaries with no bleed), selection highlight, clamped selected/top-row,
and PgUp/PgDn/Home/End navigation. stdout is deterministic token-grid rows plus
`table ok`, rc 0.
