> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_cell_dumps_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_cell.zig`: `surfaceDumpCells` trailing-space row trim,
`surfaceDumpTokens` trailing `00` pair trim, front-buffer source, and
bounded-output truncation behavior matching `std_ui` formatting.
Expected stdout: labeled `CELLS` and `TOKENS` dump bytes, exit code 0.
