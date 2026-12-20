> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_epub_workspace_xmod

Provenance: locally authored (no external suite copied). Deterministic PKZIP
archives generated in-fixture by `../stdlib_epub_zipgen.zig` (including the
fixed-Huffman run-deflate method 9 helper that stores as ZIP method 8). GREEN
fixture for `sf/src/std_epub.zig`: worst-case valid EPUB3 with
container/OPF/nav each at `EPUB_ARCHIVE_MAX` uncompressed (compressed archive
well under the cap) opens within an A5-sized single arena with bounded
retained metadata; additive `openScratch`/`openIndexed`/
`extractChapterRawIndexed` APIs use reusable caller scratch and a validated
listing/chapter-entry index; a 1,000-entry/1,000-chapter archive repeats all
extractions with chapter-only per-call allocation and a bounded wall-clock
guard, proving the listing is validated once per open. Expected stdout:
`epub workspace ok\n`, exit code 0.
