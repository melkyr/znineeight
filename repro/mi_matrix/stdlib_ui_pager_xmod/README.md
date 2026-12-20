> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_pager_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_ui.zig` over `sf/src/std_flow.zig`: page boundaries and
orphan-heading pagination, style-to-token rendering (h1/h2 select/accent3,
strong attention, emph accent3, code alt bg, link), `selected_run` inversion,
page/scroll PgDn/PgUp/Home/End navigation (UI leaves app offset untouched),
and `pagerRestore` offset/synthetic/past-end/page-index/empty zeros+sentinel
behavior. stdout is deterministic token-grid rows plus `pager ok`, rc 0.
