> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_present_d3d7_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_present.zig` pure D3D7 helpers: atlas constants/layout
(`D3D7_ATLAS_BYTES=65536`, `D3D7_ATLAS_MAX_BYTES=131072`) and
glyph-slot/rect math, runtime atlas format enum/order/names/bpp/byte sizing
and pixel-format descriptor/matching for A8R8G8B8, A4R4G4B4 and A1R5G5B5,
1bpp mask to format-specific white-alpha fixup (exact A8/A4/A1 pixels,
strides/edge clipping and bounds rejection), non-degenerate mask
rectangle contrast validation, D3D7 vertex/quad
geometry (28-byte XYZRHW|DIFFUSE|TEX1 vertex, -0.5 half-pixel offset,
single-glyph atlas UVs, triangle-list expansion), D3D7 color/diffuse/565
conversion, status and selection/fallback helpers, cleanup/error mapping, and
the D2 cell batch planning helpers (batch quad/vertex/byte bounds, metric
range gate 1..8 x 1..16, bounded flush count, and run validation with
horizontal same-bg background merging and space-skipped glyph counts), the D4
scroll copy budget/plan helpers (2 MiB 565 copy budget with overflow/POT-
overflow rejection, metrics-driven cell rect validation, positive/negative
pixel shift source/destination rectangles, zero/over-height no-shift, and
out-of-client rejection; the leaf accounts the POT-rounded copy texture
footprint), and the D6 compatibility helpers (active glyph UV subrect/quad for
8x15+8x16, texture POW2/NONPOW2CONDITIONAL and POT dimension/limit math,
render-depth caps, and DirectDrawCreateEx/legacy path selection).
Imports `std_present.zig` and `std_cell.zig` (plus `std` for output); the
Windows cross device/atlas leaf is covered by the alignment/cell-check
harnesses and Win9x import gate.
Expected stdout: `present d3d7 ok\n`, exit code 0.
