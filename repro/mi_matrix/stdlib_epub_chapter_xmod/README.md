> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_epub_chapter_xmod

Provenance: locally authored (no external suite copied). Deterministic PKZIP
archive generated in-fixture by `../stdlib_epub_zipgen.zig`. GREEN fixture for
`sf/src/std_epub.zig`: `parseChapterDoc` full XHTML and fragment inputs via
`std_html`/`std_flow`, link numbering, image alt/missing placeholders, table
rows, MathML/SVG/ruby placeholders, `display:none` drop, preserved pre text,
empty input, invalid UTF-8 `Malformed`, and one-chapter extraction memory
(arena delta shows only the requested chapter materialized). Expected stdout:
`epub chapter ok\n`, exit code 0.
