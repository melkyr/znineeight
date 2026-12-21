> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_px_core_damage_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_gfx_px_core.zig`: damage clipping/coalesce/32-rect overflow and
full-repaint arming, presenter info/stats counters and reset, RGB32 640x480
caller-owned-buffer memory open/dump/lock layout, pure RGB32 fill/clip/pitch layout with
the `0x00RRGGBB` lane, and scaled geometry/nearest-neighbour helpers. Imports
only `std_gfx_px_core` (plus `std` for output); `std_gfx_px` imports Windows
PAL and cannot run under host `run_fixtures.sh`. Expected stdout:
`px core damage ok\n`, exit code 0.
