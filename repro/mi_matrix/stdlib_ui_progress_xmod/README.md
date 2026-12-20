> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_progress_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_ui.zig`, `sf/src/std_ui_keys.zig`, and
`examples/z98/common/ui_app.zig`: `ProgressModel` determinate/indeterminate
rendering (right-aligned percentage, clamped value, rate and cancel hint),
Esc/Delete cancel callback, extended key constants and raw-VK mapping, F1
key-map modal focus trap/restore, modal-Esc Help/Confirm state synchronization
via `EscStack` modal closers, Ctrl+T all-cells-dirty, Esc hierarchy, inline
attention row tokens, and destructive-confirm count/warning text.
stdout is deterministic token-grid rows plus `progress ok`, exit code 0.
