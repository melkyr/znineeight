> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_tree_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_ui.zig`: two-space-per-depth indent, `[-]`/`[+]`/leaf glyphs,
callback-owned expanded state with Right/Left/Enter toggles, selected clamp
and top-row follow, and render-callback error row `?` with `model.err`.
stdout is deterministic token-grid rows plus `tree ok`, rc 0.
