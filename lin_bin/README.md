# lin_bin - Win98 handoff folder

This folder is for operator testing. It is git-ignored.

Current contents:

- `p5m4_kit/` — source kit for z98view, z98wall, z98res, z98drop, and z98zip
  (z98zip optional)
- `cookbook.md` — step-by-step test instructions

No zip files. No prebuilt EXEs. No UnderSanded kit; that was already tested.

The P5-M4A kit decodes JPEG/PNG at the screen target (scaled JPEG IDCT or PNG
row downscale) and keeps the 2,000,000-pixel output cap and 24,000,000 B live
image budget. z98res hosts the drop listener and spawns no-arg
`z98wall.exe --once`; z98drop is the foreground LAN harness with its own
`--qr`. Hardware OWC/MSVC/Win98 results remain operator evidence and are
**PENDING**. Nothing here claims a hardware PASS.

Start with `cookbook.md`.
