> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_qr_order_xmod

Provenance: locally authored (no external suite or third-party corpus copied).

GREEN regression fixture for the D38 hostile import-order pin (`std_ui.zig`
imported before `std_qr.zig`; unique top-level cell bounds `UI_MAX_CELLS = 4000`
and `QR_MAX_CELLS = 1681`) recorded in `NOTES.md`. Expected stdout
`ui_qr order ok 4000/1681`, exit code 0.
