> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98epub reader UI token-grid goldens

Provenance: locally authored by Task A6 with `tests/reader_ui_test.zig` for
`examples/z98/z98epub` (no external or vendored data).

- `library.screen` / `library.tokens` — library view with two books (one
  in-progress at 14%), row 0 header/import key, Title/Author/Size/Progress
  columns, selected row inversion, row 38 status, row 39 hints.
- `reader.screen` / `reader.tokens` — reader view first page of `reader.epub`
  with `"Reader Book · Chapter One"` header, numbered links, image/unsupported
  placeholders, list/pre/UTF-8 text, row 38 progress, row 39 hints.
- `help.screen` / `help.tokens` — F1 focus-trapped key map + colour legend.
- `toc.screen` / `toc.tokens` — TOC tree modal over the nested EPUB3 nav.

Screens are `std_ui` `uiDumpCells` text grids (CP1252 cell bytes); tokens are
`std_ui` semantic row dumps in the task-pinned
`row NN | <text> | fg=<token> bg=<token>` format. The tier asserts fast/safe
byte-identity and equality with these checked-in goldens.
