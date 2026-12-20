> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_epub_toc_xmod

Provenance: locally authored (no external suite copied). Deterministic PKZIP
archives generated in-fixture by `../stdlib_epub_zipgen.zig`. GREEN fixture for
`sf/src/std_epub.zig` TOC parsing: EPUB3 nav item via manifest `properties`
token `nav`, `<nav epub:type="toc">` selection, nested ol/li depth with cap 8,
relative `../` href resolution, entity decode/trim, nav-over-NCX precedence,
and EPUB2 NCX `navPoint` document order/titles/depth plus unresolved chapter
sentinel. Expected stdout: `epub toc ok\n`, exit code 0.
