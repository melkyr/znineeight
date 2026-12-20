> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_qr_order_xmod — D38 hostile import-order regression

Imports `std_ui.zig` before `std_qr.zig` and asserts that both modules keep
their own top-level cell bound (`UI_MAX_CELLS = 4000`, `QR_MAX_CELLS = 1681`)
and that the corresponding local and struct arrays have the sizes those
constants imply.

This pins the D38 workaround (unique-prefix top-level constants) for the
`std_ui`/`std_gfx`/`std_qr` recurrence. Import order must not matter.

Deterministic stdout `ui_qr order ok 4000/1681\n`, rc 0.
