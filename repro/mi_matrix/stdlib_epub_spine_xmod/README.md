> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_epub_spine_xmod

Provenance: locally authored (no external suite copied). Deterministic PKZIP
archive generated in-fixture by `../stdlib_epub_zipgen.zig`. GREEN fixture for
`sf/src/std_epub.zig`: container first matching rootfile (multiple -> first),
OPF path, version 3.0, title first non-empty, creator join `", "`, manifest vs
spine order, `linear="no"` skip, percent-decoded manifest href, deflate
extraction, cover ignored, chapter doc parse via `std_html`/`std_flow`, image
placeholders, table row, MathML placeholder, hidden text dropped.
Expected stdout: `epub spine ok\n`, exit code 0.
