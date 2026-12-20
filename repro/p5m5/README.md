> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# P5M5 supplemental corpus root

All files under `repro/p5m5/` are **locally authored** (no unlicensed vendored
suites). Layout:

- `repro/p5m5/<module>/README.md` — per-module supplemental provenance notes.
- `repro/p5m5/perf/<xml|flow|dav|ws|rss|apps>/` — metric drivers used by
  `scripts/stdlib/p5m5_perf.sh` (timing via `std.time.highRes()/highResFreq()`,
  memory via arena+GPA high-water).
- `repro/p5m5/fuzz/<xml|dav|ws|rss|epub>/` — 10000-seed `-fsafe` fuzz drivers
  and local seed corpus used by `scripts/stdlib/p5m5_fuzz.sh`.

These supplemental directories do not replace the primary pinned fixtures
`repro/mi_matrix/stdlib_*_xmod/` / `stdlib_test/*/`.
