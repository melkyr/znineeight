# z98epub — EPUB import and library store (Task A5)

`z98epub` imports EPUB archives into a local library beside the executable and
provides the library/book store API consumed by the A6 reader UI. Import
extraction consumes the frozen seed v183 (P5M5 post-audit stdlib batch) `std_epub` (container/OPF/spine/TOC and
one-chapter extraction) and `std_crypto` SHA-256 identity; the app does not
parse ZIP/OPF/XML directly. Records use `common/store_big` (64 KiB CRC frame +
`.tp`/`.bk` rollback), and chapter files use temp+rename rollback. No stdlib,
seed, or other-app edits are made.

## CLI

```
z98epub --import <book.epub>
```

- `--import FILE` reads one EPUB file, validates/extracts it through
  `std_epub`, writes the CRC-guarded record and index-based chapter files into
  `LIBRARY` beside the executable, and prints `imported <id>` on success.
- Library directory: `LIBRARY` beside the executable (`moduleBase`); on hosts
  without a module path (POSIX `std_os.modulePath` null) it is `LIBRARY` in the
  current directory. On Windows the documented layout is `LIBRARY\`.
- Record: `LIBRARY/bookNNN.ini` (`NNN` = 000..999 zero-padded slot).
- Chapters: `LIBRARY/bookNNN/chNNN.xhtml` (`NNN` = 000..999 zero-padded
  spine index; `linear="no"` spine items are skipped, manifest order is not
  used for filenames). The EPUB archive itself is not copied to the library.
- Chapter cap is 1 MiB, archive import cap is 2 MiB (checked before
  allocation); the reader path loads one chapter file at a time. Up to 1000
  slots/chapters are addressable by the three-digit filenames.
- No credential/config file is used. A5 does not implement the interactive
  reader (A6).

Exit codes (R17 mapping, same as z98dav/z98feed):

| Code | Meaning |
| ---: | :--- |
| 0 | success |
| 1 | local failure (unreadable input, store/record write failure, OOM, corrupt local record) |
| 2 | bad args/path (usage; `--import` missing/empty) |
| 3 | auth/transport/HTTP (unused in A5) |
| 4 | rejected input (corrupt/missing container/OPF, traversal, archive/chapter caps, record too large/library limit) |

## Identity and duplicate policy

- Identity is SHA-256 of the complete EPUB file bytes via `std_crypto`
  (`sha256Init/Update/Final`), lowercase 64-hex stored as `hash=`.
- Library id is the first 8 hex digits of the hash, e.g. `56deecef`.
- **Same content hash**: existing slot/id is reused (`updated=true`); metadata
  (title/author/size/chapter count/TOC) is refreshed from the archive, chapters
  are re-extracted through temp+rename, and existing progress/bookmarks are
  preserved. No duplicate record is created.
- **Different content, same title**: a new slot is allocated and the library id
  gets a `~N` suffix (`<hash8>~1`, then `~2`, ...) to disambiguate the title
  collision. Different-content different-title books keep the unsuffixed hash8
  id.
- Slots are allocated at the lowest free `bookNNN`; removing a book deletes its
  record (`bookNNN.ini` plus `.tp`/`.bk` siblings) and chapter directory
  `bookNNN/` (chapters and any temp/backup files), after which the slot is
  reusable.

## Record schema `LIBRARY/bookNNN.ini`

Stored through `common/store_big` (`MAX_BIG_BYTES = 65536`, identical
`std_state` text frame: body followed by `[crc32]\nhash=0x<8hex>\n`). Write
sequence is `.tp` write -> CRC re-read -> current->`.bk` -> `.tp`->current with
rollback on commit failure. The body is LF lines in this order:

```ini
[book]
id=<hash8 or hash8~N>
hash=<64 lowercase hex SHA-256 of epub bytes>
title=<escaped UTF-8>
author=<escaped UTF-8; creators joined ", ">
size=<epub byte length>
chapter_count=<linear spine chapter count>
toc_count=<N>
toc.0.title=<escaped UTF-8>
toc.0.href=<escaped UTF-8>
toc.0.chapter=<spine index or 4294967295 NO_CHAPTER>
toc.0.depth=<u16>
...
[progress]
offset=<signed i64; 0 on import>
[bookmark.0]
offset=<signed i64>
label=<escaped UTF-8>
...
```

- Escaping (title/author/toc title+href/bookmark label): `\\`, `\t`, `\n`,
  `\r`, and other bytes `<0x20` or `0x7F` as `\xHH` lowercase hex; bytes
  `>=0x80` stay raw UTF-8. Fields must be valid UTF-8; the hash must be 64
  lowercase hex; ids are alphanumeric/`~`/`-`/`_` up to 32 bytes.
- `[bookmark.N]` sections are contiguous from 0; max 256 bookmarks; max 2048
  TOC entries. Decode is strict (required fields, duplicate/unknown key reject,
  field count match). Any CRC mismatch or malformed record is rejected by
  `open`/`list`/`updateProgress`/`addBookmark`/`listBookmarks` and is never
  overwritten by a failed update.
- `progress` is an `i64` character offset (full signed range persisted).
- TOC is persisted from `std_epub` (EPUB3 nav or EPUB2 NCX fallback) for A6.

## Chapter files

- `chNNN.xhtml` is raw extracted chapter XHTML from
  `std_epub.extractChapterRawIndexed` in spine order (not manifest order).
  Import resets a reusable chapter scratch arena per chapter so only one
  chapter (<= 1 MiB) is materialized at a time and the validated listing/index
  is reused across chapters.
- Writes use `chNNN.tp` -> verify/rename (`chNNN.xhtml` -> `chNNN.bk`) ->
  `chNNN.tp` -> `chNNN.xhtml`; on failure `chNNN.bk` is restored and
  `chNNN.tp` removed. Successful commits remove the `.bk` sibling. The
  injectable `state_mod.StateIo` seam (`writeChapterWith`, `saveRecordWith`,
  `updateProgressWith`, `addBookmarkWith`, `removeWithIo`) covers rollback
  fault injection.

## Library API (`library.zig` / `book.zig`)

- `library.importBytes(arena, base, archive) LibraryError!ImportResult`
  (and `importBytesWithIo` seam): validates archive len <= `std_epub.EPUB_ARCHIVE_MAX`,
  opens via `std_epub.openIndexed` and extracts chapters with
  `extractChapterRawIndexed` in a bounded retained+scratch workspace split,
  applies duplicate/id policy, writes chapters + record, rolls back new chapter
  dir on failure.
- `library.list(arena, base) LibraryError![]book.BookSummary` — summaries
  (`slot`, `id`, `hash`, `title`, `author`, `size`, `chapter_count`, `progress`,
  `bookmark_count`) for existing `bookNNN.ini` slots. Title/author copies are
  truncated at `SUMMARY_FIELD_MAX` (256 bytes, UTF-8 boundary) while avoiding
  unbounded aggregate arena growth.
- `library.open(arena, base, slot) LibraryError!book.BookRecord` — full record
  (metadata, TOC, progress, bookmarks). `loadRecord` rejects CRC/malformed.
- `library.remove(arena, base, slot) LibraryError!void` (and `removeWithIo`
  fault seam) — renames the chapter dir to a `.del` holding path, rolls back
  dir/record on pre-commit failure (if rollback rename fails, removes the
  record/siblings so no dangling record remains), then commits record removal
  and deletes the `.del` tree. Mid-tree/final-rmdir cleanup failure leaves the
  `.del` tree intact for retry without restoring a stale record; missing slot
  -> `NotFound`.
- `library.updateProgress(arena, base, slot, offset)` — rewrites record with
  `offset:i64` via CRC rollback, preserving metadata/TOC/bookmarks.
- `library.addBookmark(arena, base, slot, offset, label)` — appends
  offset+label bookmark (valid UTF-8, max 256) via CRC rollback.
- `library.listBookmarks(arena, base, slot) LibraryError![]const book.Bookmark`.
- `library.search(arena, base, query) LibraryError![]book.BookSummary` —
  streams records through the scan scratch and matches full title/author
  (case-insensitive ASCII substring), copying only matched bounded summaries;
  empty query returns all.
- `library.readChapter(arena, base, slot, chapter_index) LibraryError![]u8` —
  reads exactly one `chNNN.xhtml` file bounded to 1 MiB (runtime one-chapter
  contract; missing -> `NotFound`, over cap -> `TooLarge` checked before cast).
- Path helpers: `libraryDirPath`, `recordPath`, `bookDirPath`, `chapterPath`.
  Returned records/summaries/bookmarks/chapter bytes are arena-owned and valid
  until the caller resets the arena passed to the call; `readChapter` reads
  exactly one chapter file per call.
- `book.encodeRecord` / `book.decodeRecord` / `book.sha256Hex` / `book.validUtf8`
  / `book.BookRecord` / `book.BookSummary` / `book.TocEntry` / `book.Bookmark`.

`LibraryError`: `OutOfMemory`, `BadEpub`, `ReadFailed`, `WriteFailed`,
`CrcMismatch`, `RenameFailed`, `TooLarge`, `TooManyBooks`, `TooManyBookmarks`,
`BadIndex`, `NotFound`, `Malformed`, `BadUtf8`, `BadValue`.

## Memory / caps

- **Import budget (operator A5/R1 ruling): `<5 MiB` (`<5,242,880` bytes)**
  measured honestly as arena+GPA high-water on a valid cap-sized EPUB (2 MiB
  archive cap). `WORK_ARENA_BYTES = 2944 * 1024` (2,875 KiB) production work
  arena: `COMPACT_ARENA_BYTES = 512 KiB` holds compact metadata + the <=64 KiB
  record, and the remaining `MAX_OPEN_ARENA_BYTES` (2,375 KiB) is bounded even
  for larger caller arenas. Import measures retained metadata with the
  compatibility open, then splits that workspace into retained + transient
  scratch for `std_epub.openIndexed`/`extractChapterRawIndexed`; container/OPF/
  nav resources use one transient scratch buffer at a time (<=2 MiB each), and
  record scanning and one-chapter extraction reuse the scratch (<=1 MiB
  chapter) with no per-chapter listing/validation allocation. Record metadata
  size is checked against the 64 KiB record cap and compact copy bytes are
  bounded before copying. Honest arena+GPA import high-water (2,875 KiB work
  arena + archive buffer) measured: cap-sized `cap_sized.epub` 5,109,656 bytes,
  metadata-heavy `metadata_heavy.epub` 4,118,226 bytes, worst-case
  2MiB-resource `worst_case.epub` 3,022,036 bytes; the test-wide high-water is
  5,111,809 bytes (also counting the oversize rejection slice). All are below
  the operator import threshold `<5,242,880` bytes, reported as
  `METRIC z98epub_peak* unit=bytes threshold=5242880`.
- Residual bound: the fixed open workspace requires retained listing/metadata
  plus the largest single extracted resource to fit `MAX_OPEN_ARENA_BYTES`
  (2,375 KiB); the worst-case fixture (3 x 2 MiB resources, small metadata)
  and metadata-heavy fixture (large listing/OPF, small resources) both pass,
  but a valid archive combining near-cap retained metadata with a near-2 MiB
  container/OPF/nav resource could still return `OutOfMemory` within caps.
- **Runtime reader budget remains `<3 MiB` (`<3,145,728` bytes).** A5
  `readChapter` loads exactly one chapter file (<=1 MiB) per call and does not
  retain the EPUB archive; the A6 reader keeps resident reader state within the
  3 MiB runtime budget. `SCAN_ARENA_BYTES = 192 KiB` is used only by
  list/search; summary title/author copies are bounded to
  `SUMMARY_FIELD_MAX = 256` UTF-8 bytes so 1000 max-metadata records stay
  bounded (<2 MiB tested), while `open` still returns full record metadata.
- Archive import cap: `std_epub.EPUB_ARCHIVE_MAX = 2 MiB` (CLI compares i64
  file size before casting/allocating; library checks slice length before
  `std_epub.open`).
- Chapter cap: `std_epub.EPUB_CHAPTER_MAX = 1 MiB` (import extraction rejects
  `ChapterTooLarge` -> `BadEpub`; `readChapter` compares i64 file size before
  casting and rejects over-cap files).
- ZIP/container/OPF/spine/manifest/TOC validation and traversal rejection are
  delegated to `std_epub`; the app imports no `std_zip`/`std_xml` parser.

## Tests / tier

```
ZIG=/tmp/a0_seed/zig1_5_clean OUT=/tmp/p5m5_a5_epub \
  sh examples/z98/z98epub/tests/tier_epub.sh
```

`tests/epub_test.zig` (built and run under both `-ffast` and `-fsafe`) drives
the production book/library modules against deterministic locally authored
fixtures in `tests/fixtures/` (provenance in `tests/fixtures/README.md`):
valid import metadata/TOC/chapters/path schema, list/open/search/readChapter,
same-hash metadata update + progress/bookmark preservation, different-content
same-title `~1` suffix, remove record+dir, missing/corrupt container/OPF,
traversal entry/href rejection, archive/chapter caps, valid cap-sized archive
import peak accounting, metadata-heavy manifest/TOC import anti-OOM regression,
worst-case 2MiB container/OPF/nav valid archive import/peak regression, runtime
one-chapter budget, i64 progress/bookmarks, record CRC rejection,
injected record/chapter rename rollback, record-cap-before-copy/compact-bound
rejection, 1000 max-metadata list/search memory bounds, transactional remove
fault rollback (pre-commit record/rename, mid-tree, final-rmdir), i64 >4 GiB cap
casts, and FPE2 indexed-open/extraction reuse.
The tier also checks built CLI exit codes/files (including cap-sized,
metadata-heavy, worst-case, and >4 GiB sparse rejection), production source
assertions, and runs the guarded no-CRT Win9x cross build + closed-world import
gate when MinGW is present.
