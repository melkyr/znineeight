# z98epub test fixtures

Provenance: locally authored for Task A5 (no external, vendored, or operator
data). All fixtures are deterministic EPUB/ZIP archives: fixed 1980-01-01
DOS timestamps, fixed entry order, stored entries except `chapter_too_big.epub`
(deflate), and fixed metadata. No generator script is required at test time.

- `valid.epub` — EPUB3 with two creators, EPUB3 `nav`, manifest order
  `ch2, nav, ch1, skip` and spine order `ch1, skip(linear=no), ch2`; exercises
  metadata, spine vs manifest order, linear=no skip, TOC persistence, and
  index-based chapter extraction (`ch000.xhtml` = ch1, `ch001.xhtml` = ch2).
- `same_title_diff.epub` — different bytes with the same title `Test Book`
  (one chapter, different author/content); exercises library id `~1` suffix.
- `missing_container.epub` — ZIP without `META-INF/container.xml` (rejected).
- `corrupt_container.epub` — malformed `META-INF/container.xml` (rejected).
- `missing_opf.epub` — container references a missing OPF entry (rejected).
- `corrupt_opf.epub` — malformed OPF XML (rejected).
- `traversal_entry.epub` — ZIP entry name `../evil.xhtml` (traversal rejected).
- `traversal_href.epub` — manifest href `../OEBPS/Text/c1.xhtml` (traversal
  rejected).
- `chapter_too_big.epub` — valid metadata with a 1,048,577-byte chapter
  (over the 1 MiB chapter cap; chapter extraction rejected).

Archive caps over 2 MiB are generated deterministically at test time by the
tier script (zero-filled file) rather than committed.
