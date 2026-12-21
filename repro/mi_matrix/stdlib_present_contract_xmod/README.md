> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_present_contract_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_present.zig`: presenter enum/names, caps/info/stats fields and
reset, fallback selection over mask bits (1=memory, 2=gdi, 4=glyph, 8=d3d7),
glyph-cache constants and deterministic palette-key slots for ASCII 32..126
and palette 0..15, plus `CellSink` callback signatures with `std_cell.Surface`.
Expected stdout: `present contract ok\n`, exit code 0.
