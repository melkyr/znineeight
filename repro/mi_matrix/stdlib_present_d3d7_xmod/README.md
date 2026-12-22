> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_present_d3d7_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_present.zig` pure D3D7 helpers: atlas constants/layout and
glyph-slot/rect math, 1bpp mask to 16-bit A4R4G4B4 white-alpha fixup with
exact pixels/strides/edge clipping and bounds rejection, non-degenerate mask
rectangle contrast validation, D3D7 vertex/quad
geometry (28-byte XYZRHW|DIFFUSE|TEX1 vertex, -0.5 half-pixel offset,
single-glyph atlas UVs, triangle-list expansion), D3D7 color/diffuse/565
conversion, status and selection/fallback helpers, and cleanup/error mapping.
Imports only `std_present.zig` (plus `std` for output); the Windows cross
device/atlas leaf is covered by the alignment harness and Win9x import gate.
Expected stdout: `present d3d7 ok\n`, exit code 0.
