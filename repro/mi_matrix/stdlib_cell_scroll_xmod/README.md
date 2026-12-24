> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_cell_scroll_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_cell.zig`: whole-surface and clipped-subrect scrolls, front/back
ghost shift, exposed-band blank fill (ch=' ', fg=0, bg=bg, attr=0), forced
exposed-band rect, diff after caller repaint, invalid geometry no-op, and dy
exceeding rect height.
Expected stdout: `cell scroll ok\n`, exit code 0.
