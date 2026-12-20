> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ui_flags_panic_xmod

Provenance: locally authored expected-failure probe (no external suite copied).
`sf/src/std_ui.zig` `uiInit` must reject invalid `Widget.flags` bits (anything
outside 1|2|4|8|16) with `@panic("std_ui: widget flags invalid")`. This probe
passes flags=32 and must trap with empty stdout, rc 133. A no-panic run prints
`uiInit invalid flags no-panic FAIL\n` with rc 0.
