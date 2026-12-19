# z98epub test fixtures

Provenance: locally authored for Task A5 (no external, vendored, or operator
data). All fixtures are deterministic EPUB/ZIP archives: fixed 1980-01-01
DOS timestamps, fixed entry order, stored entries except `chapter_too_big.epub`
and `worst_case.epub` (deflate), and fixed metadata. No generator script is
required at test time.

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
- `cap_sized.epub` — valid EPUB3 archive of 2,095,000 bytes (just under the
  2 MiB archive cap) with a 1,000,000-byte chapter plus a deterministic filler
  image entry; exercises honest cap-sized import peak accounting and runtime
  one-chapter read.
- `metadata_heavy.epub` — valid EPUB3 archive with 1,503 ZIP entries / 1,500
  manifest items, long entry/href names (<=256 bytes), a large OPF, a 64-entry
  nav TOC, and a 4-chapter spine; exercises large `std_epub` metadata opens
  without sub-arena OOM under the compact/reused import workspace.
- `worst_case.epub` — valid 7,380-byte EPUB3 archive (container/OPF/nav each
  2,097,152 bytes uncompressed, deflated under the archive cap, matching the
  FPE2 `stdlib_epub_workspace_xmod` worst-case semantics) with title `Worst
  Case`, author `Cap Author`, one nav TOC entry, and one chapter; exercises
  transient 2 MiB resource scratch + bounded retained metadata and honest
  worst-case import peak accounting without cumulative-open OOM.

Archive caps over 2 MiB are generated deterministically at test time by the
tier script (zero-filled file) rather than committed.
