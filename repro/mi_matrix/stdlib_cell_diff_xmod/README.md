> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_cell_diff_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_cell.zig`: coalesced style-homogeneous runs, `Run.cells` aliasing
of the back-surface row slice, run pointer/length/style/chars, rect callbacks,
forced-rect recording/clipping, 32-rect overflow to `force_all`, collector
capacity overflow, commit copy/damage clear, and sink failure propagation.
Expected stdout: `cell diff ok\n`, exit code 0.
