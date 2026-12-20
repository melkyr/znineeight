> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98epub — EPUB import, library store, and paginated reader UI (Tasks A5/A6)

`z98epub` imports EPUB archives into a local library beside the executable,
provides the library/book store API, and ships the P5M5UI §5 100x40 library +
paginated reader UI. Import extraction consumes the frozen seed v183 (P5M5
post-audit stdlib batch) `std_epub` (container/OPF/spine/TOC and one-chapter
extraction) and `std_crypto` SHA-256 identity; the app does not parse
ZIP/OPF/XML directly. Records use `common/store_big` (64 KiB CRC frame +
`.tp`/`.bk` rollback), and chapter files use temp+rename rollback. The reader
consumes frozen `std_html`/`std_flow` through `std_epub.parseChapterDoc` and
`std_ui` widgets/keys plus `common/ui_app` conventions. No stdlib, seed, or
other-app edits are made.

## CLI

```
z98epub --import <book.epub>
z98epub ui
```

- `--import FILE` reads one EPUB file, validates/extracts it through
  `std_epub`, writes the CRC-guarded record and index-based chapter files into
  `LIBRARY` beside the executable, and prints `imported <id>` on success.
- `ui` launches the 100x40 interactive library + reader on Windows (the
  recorded native driver covers the same production `ui.zig`/`app.zig` code; on
  non-Windows hosts `z98epub ui` exits 2 with `ui requires Windows`). The
  library view also has a Ctrl+I import dialog with a progress modal and Cancel,
  plus live search and destructive remove confirm.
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
- No credential/config file is used (UI theme/grid settings use the shared
  `ui_settings.ini` when run on Windows).

Exit codes (R17 mapping, same as z98dav/z98feed):

| Code | Meaning |
| ---: | :--- |
| 0 | success |
| 1 | local failure (unreadable input, store/record write failure, OOM, corrupt local record) |
| 2 | bad args/path (usage; `--import` missing/empty; `ui` on non-Windows) |
| 3 | auth/transport/HTTP (unused) |
| 4 | rejected input (corrupt/missing container/OPF, traversal, archive/chapter caps, record too large/library limit) |

## Library and reader UI (P5M5UI §5)

- **Library view** (100x40): row 0 `Library - N books` + `[Ctrl+I] import`,
  row 1 columns `Title` / `Author` / `Size` / `Progress` (widths 30/20/8/22),
  rows 2..37 virtual `std_ui` table, row 38 status or inline notice/error,
  row 39 hints. Keys: Up/Down/Home/End/PgUp/PgDn select, Enter open, Ctrl+I
  import dialog (path edit + determinate/indeterminate progress modal with
  Cancel; cancel is honored during archive reading and before extraction
  starts, while the frozen A5 extraction call itself is synchronous/atomic),
  Del destructive remove confirm (count + irreversible warning),
  `/` live title/author search (Backspace live, Enter keeps filter, Esc
  clears), F1 keymap, Ctrl+T theme/dirty-all, Esc clear/up. Empty library
  shows `No books. Ctrl+I to import.`; corrupt store/record shows an inline
  attention row (`Library error: ...`).
- **Reader view** (100x40): row 0 `"title · chapter"` (middle dot), row 1
  inline notice/separator/error, rows 2..37 paginated `std_ui` pager, row 38
  progress bar + percent + `ch N/M` + `page A/B`, row 39 hints. Keys:
  Space/PgDn/Right/Down next page, PgUp/Left/Up previous page, Home/End
  chapter start/end, `t` TOC tree modal, `b` bookmark add prompt label, `B`
  bookmark list (Enter jump), `g` goto percent prompt, `/` in-book search
  prompt + results list, `[`/`]` measure -/+4 (min 40, max 96, default 76;
  repaginates and restores the codepoint offset), Ctrl+L/Esc back to library,
  `1..9` follow numbered links, F1 keymap, Ctrl+T theme.
- **TOC / bookmarks / search**: TOC uses the A5-persisted `std_epub` TOC
  (EPUB3 nav, EPUB2 NCX fallback) in a `std_ui` tree with depth, expand/collapse
  (Left/Right/Enter) and fragment-aware jump (Enter on a leaf/entry). Bookmark
  offsets are global (`chapter_start + local`) persisted through A5
  `addBookmark`. Goto percent maps over total chapter offsets; search scans
  chapters one at a time and opens a result list with chapter/local offsets.
- **Links**: numbered `[n]` markers come from `std_flow`. Internal links
  resolve against the full spine href map retained at import in each book dir's
  `chapters.map` sidecar (all spine chapters, including chapters absent from
  nav/NCX), with TOC-href fallback for libraries imported before the sidecar.
  Fragment targets resolve via `id`/`name` with entity decoding, nested/empty
  tag handling, and duplicate-text occurrence matching. External schemes copy
  the URL to the clipboard with an inline notice (failure is inline attention;
  no EPUB QR). Unresolvable links show inline attention. Images/MathML/SVG/ruby
  use S4.9/std_html placeholders (`[image: alt]`, `[image]`,
  `[unsupported: tag]`); pre is preserved. Missing/corrupt chapters show
  `Chapter error: ...` inline.
- **Position/mapping**: the app reader book record keeps a chapter mapping
  table (`chapter_starts`/`chapter_lens` in the canonical measure-76 std_flow
  offset domain, contiguous chapter indices) and persisted/progress/bookmark
  global offsets live in that same canonical domain (`chapter_start +
  canonical_local`). Active-measure layout offsets convert to/from canonical
  via a measure-independent content-anchor mapping that strips per-line indent
  prefixes/rule-dash length and preserves wrap spaces/newlines. Measure `[`/`]`
  re-layouts the current chapter, converts the saved position to the new
  measure, and back to canonical; resize repaginates existing lines; per-page
  canonical offsets are precomputed once at layout/paginate/measure/resize into
  a cached `page_canonical` array, so page turns are O(1) index/offset updates
  reading the cached canonical value (no line/codepoint scan, no layout or
  paginate).

- **Placeholders/limits**: chapter files are loaded one at a time through A5
  `readChapter` (<=1 MiB) and parsed with `std_epub.parseChapterDoc`
  (`std_html`/`std_flow` caps apply); TOC depth/text and record caps are A5's.
  No stdout for UI mode; `tests/reader_ui_test.zig` drives the production
  state machine with semantic Cell-buffer goldens.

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
- `chapters.map` (in the book directory, written via the same temp+rename
  rollback as chapters) is a bounded binary sidecar `u32 LE count`, then
  `u16 LE length + normalized chapter href` for each linear spine chapter in
  order. The A5 `bookNNN.ini` record schema is unchanged; the sidecar lets the
  reader resolve internal links to any spine chapter, including chapters absent
  from nav/NCX. Removing a book deletes the whole chapter directory including
  `chapters.map`.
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
- `library.readChapterHref(arena, base, slot, chapter_index) LibraryError![]const u8`
  — streams the `chapters.map` sidecar and copies one href into the caller
  arena (missing sidecar/slot -> `NotFound`).
- `library.findChapterByHref(arena, base, slot, target_path) LibraryError!u32`
  — streams `chapters.map` and returns the matching spine index (or
  `book.NO_CHAPTER`; missing sidecar -> `NotFound`).
- Path helpers: `libraryDirPath`, `recordPath`, `bookDirPath`, `chapterPath`,
  `chapterMapPath`.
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
  retain the EPUB archive; the A6 reader keeps fixed `app.State` (68,224 bytes)
  plus the shared 2,944 KiB production work arena (split into 192 KiB metadata,
  256 KiB library I/O scratch, and the remainder for one transient chapter/
  layout/search scan) within the budget. Measured `reader_ui_test` runtime peak
  `3,082,880` bytes (`METRIC z98epub_runtime_peak threshold=3145728`), and UI
  import peak with the cap-sized archive `5,177,880` bytes (state + work arena
  + 2,095,000-byte archive, `METRIC z98epub_import_peak threshold=5242880`).
  `SCAN_ARENA_BYTES = 192 KiB` is used only by A5 list/search; summary
  title/author copies are bounded to `SUMMARY_FIELD_MAX = 256` UTF-8 bytes so
  1000 max-metadata records stay bounded (<2 MiB tested), while `open` still
  returns full record metadata. Page turns are index-only/dirty-diff: measured
  `3 ms` (`METRIC z98epub_page_turn_ms threshold=5`) and `3 ms` on the
  >15,000-line near-limit `large_reader.epub` chapter at default and narrowed
  measure (`METRIC z98epub_page_turn_large_ms threshold=5`) via cached
  per-page canonical offsets, with no layout/paginate/line scan.
- Archive import cap: `std_epub.EPUB_ARCHIVE_MAX = 2 MiB` (CLI compares i64
  file size before casting/allocating; library checks slice length before
  `std_epub.open`).
- Chapter cap: `std_epub.EPUB_CHAPTER_MAX = 1 MiB` (import extraction rejects
  `ChapterTooLarge` -> `BadEpub`; `readChapter` compares i64 file size before
  casting and rejects over-cap files).
- ZIP/container/OPF/spine/manifest/TOC validation and traversal rejection are
  delegated to `std_epub`; the app imports no `std_zip`/`std_xml` parser.

## Kit and operator gate

The P5 kit generator (`scripts/win32_cross/prepare_p5_all_kit.sh`) emits
`prebuilt/z98epub/z98epub.exe` plus source variants
`z98epub_{owc,mingw,msvc}_{crt,nocrt}` linking
`kernel32/user32/gdi32/shell32`. `tests/tier_epub.sh` is the recorded gate.
Real Win98/OWC/MSVC builds and interactive library/reader pixels remain the
operator gate; Wine/Xvfb is evidence only.

## Tests / tier

```
ZIG=/tmp/fpe2_seed/zig1_5_clean OUT=/tmp/p5m5_a6_epub \
  sh examples/z98/z98epub/tests/tier_epub.sh
```

The tier builds/runs `tests/epub_test.zig` and `tests/reader_ui_test.zig` under
both `-ffast` and `-fsafe` with the frozen seed v183 compiler, plus the built
CLI `--import`/`ui` exit checks and guarded no-CRT Win9x cross build +
closed-world import gate when MinGW is present.

`tests/epub_test.zig` covers A5 store/import: valid import
metadata/TOC/chapters/path schema, list/open/search/readChapter, same-hash
metadata update + progress/bookmark preservation, different-content same-title
`~1` suffix, remove record+dir, missing/corrupt container/OPF, traversal
entry/href rejection, archive/chapter caps, valid cap-sized archive import peak
accounting, metadata-heavy manifest/TOC import anti-OOM regression, worst-case
2MiB container/OPF/nav valid archive import/peak regression, runtime
one-chapter budget, i64 progress/bookmarks, record CRC rejection, injected
record/chapter rename rollback, record-cap-before-copy/compact-bound rejection,
1000 max-metadata list/search memory bounds, transactional remove fault
rollback (pre-commit record/rename, mid-tree, final-rmdir), i64 >4 GiB cap
casts, and FPE2 indexed-open/extraction reuse.

`tests/reader_ui_test.zig` covers A6 P5M5UI §5 against locally authored
`reader.epub` (EPUB3 nested nav, links/fragments, placeholders, filler pages),
`ncx_reader.epub` (EPUB2 NCX), `links_extra.epub` (hidden non-TOC spine
chapter, entity/duplicate/empty-nested fragment targets), `measure.epub`
(indented list/quote content whose offset span changes with measure), and
`large_reader.epub` (>15,000-line near-limit chapter / >100 pages): library
columns/search/empty/error, reader header/body/pager/progress/hints, page-turn
index-only `<=5 ms` (small + near-limit default/narrowed measures), measure
`[`/`]` min40/max96 step4 + canonical offset
restore, cross-measure bookmark/goto/reopen mapping, resize repagination, TOC
tree EPUB3/NCX collapse/expand/jump, bookmarks (label prompt, list jump, global
offset = chapter_start + local), goto percent/search prompt+results, internal
links to all spine chapters and fragment/entity/duplicate/empty-nested targets,
external clipboard copy/failure inline notice (no QR), missing-chapter inline
error, Ctrl+I import dialog + progress/cancel + cancel callback finish path +
error inline + real library import, remove confirm, full F1 keymap visibility/
focus trap, Ctrl+T dirty-all, Esc hierarchy, replay fixture, semantic `std_ui`
Cell-buffer fast/safe goldens (`library`/`reader`/`help`/`toc`), and
runtime/import peak metrics.
