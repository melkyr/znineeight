> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_cell_surface_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_cell.zig`: init bounds/caps/aliasing/failure-preserves-state,
shared blank-cell values (ch=' ', fg/bg per call, attr=0), rect clipping,
UTF-8/ASCII sanitization, and text clipping.
Expected stdout: `cell surface ok\n`, exit code 0.
