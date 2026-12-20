> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_epub_links_xmod

Provenance: locally authored (no external suite copied). Deterministic PKZIP
archive generated in-fixture by `../stdlib_epub_zipgen.zig`. GREEN fixture for
`sf/src/std_epub.zig` `resolveLink`: fragment-only same chapter, relative and
`../` target resolution, percent-decoded path/fragment, external scheme null
(raw href left to app), absolute/backslash/drive/traversal/bad-percent null,
missing/non-spine target null, invalid `from_chapter` null. Expected stdout:
`epub links ok\n`, exit code 0.
