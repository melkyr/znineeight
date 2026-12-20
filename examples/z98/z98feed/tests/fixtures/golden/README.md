> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98feed reader token-grid goldens

Provenance: locally authored by Task A4 with `tests/reader_test.zig` for
`examples/z98/z98feed` (no external or vendored data).

- `main.screen` / `main.tokens` — All tab with two feeds, selected unread item,
  HTML `<b>` preview, row 14 separator, row 38 status, row 39 hints.
- `help.screen` / `help.tokens` — F1 focus-trapped key map + colour legend.
- `add.screen` / `add.tokens` — Add Feed URL/Title modal.
- `confirm.screen` / `confirm.tokens` — destructive mark-all confirm modal.

Screens are `std_ui` `uiDumpCells` text grids (CP1252 cell bytes); tokens are
`std_ui` semantic row dumps in the task-pinned
`row NN | <text> | fg=<token> bg=<token>` format. The tier asserts fast/safe
byte-identity and equality with these checked-in goldens.
