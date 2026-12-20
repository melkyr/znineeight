> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98epub test fixtures

Provenance: locally authored for Tasks A5/A6 (no external, vendored, or
operator data). All fixtures are deterministic EPUB/ZIP archives: fixed
1980-01-01 DOS timestamps, fixed entry order, stored entries except
`chapter_too_big.epub` and `worst_case.epub` (deflate), and fixed metadata. No
generator script is required at test time.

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
- `reader.epub` — valid 10,294-byte EPUB3 archive with nested `nav` TOC
  (5 entries, depth 0/1), three chapters, numbered internal/external/
  same-chapter-fragment/broken links, UTF-8 text, list/pre/image/MathML/SVG/
  ruby placeholders, and filler paragraphs spanning multiple pages at rows=36;
  exercises the library/reader UI, TOC tree, bookmarks/goto/search, links,
  offset restore, and placeholders.
- `ncx_reader.epub` — valid 2,984-byte EPUB2 archive with nested `toc.ncx`
  navMap (3 entries) and two chapters; exercises the EPUB2 NCX fallback TOC
  tree.
- `links_extra.epub` — valid 3,239-byte EPUB3 archive with a spine chapter
  (`Text/hidden.xhtml`) omitted from the nav TOC plus links to it (entity
  `Fish &amp; Chips` target, no-fragment hidden chapter, duplicate `Repeat
  Text` target with an earlier duplicate, empty/nested `<span>` target, and
  empty-anchor/nested `<em>` target); exercises full-spine href resolution and
  fragment/entity/duplicate/empty-nested handling.
- `measure.epub` — valid 8,788-byte EPUB3 archive with long wrapped list and
  blockquote blocks in chapter one and a unique `MEASURE TARGET AT END` marker;
  exercises measure-dependent offset conversion, cross-measure bookmark/goto/
  reopen mapping, and canonical chapter-local spans.
- `large_reader.epub` — valid 151,884-byte EPUB3 archive with a near-limit
  chapter (seven bounded `<pre>` blocks totaling 13,500 lines plus 500 wrapped
  paragraphs -> 15,508 std_flow lines / >400 pages); exercises O(1) index-only
  page turns and cached per-page canonical offsets at default and narrowed
  measure.
- `reader_events.txt` — 14-field `common/ui_replay.zig` records replayed by
  `tests/reader_ui_test.zig` (char `t` opens TOC; key Esc closes it).
- `golden/{library,reader,help,toc}.{screen,tokens}` — Task A6 semantic
  token-grid goldens emitted from `std_ui`'s own Cell buffer (see
  `golden/README.md`).

Archive caps over 2 MiB are generated deterministically at test time by the
tier script (zero-filled file) rather than committed.
