> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_html_table_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_html.zig`: table row/cell linearization to pre blocks, `" | "`
cell separators, th/td inline content, omitted td/tr closes, empty cells, and
recursive flattening of nested tables.
Expected stdout: `html table ok\n`, exit code 0.
