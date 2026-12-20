> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_rss_perf_xmod

Provenance: locally authored performance/memory gate (no external suite copied).
Builds a 100-item RSS document (multi-KB descriptions, links, guids, titles,
pubDates), parses it with `std.time.highRes()/highResFreq()`, and asserts
100-item parse <=60 ms and resident arena usage <=64 KiB (fixed parser/items
plus materialized fields). Timing is asserted internally, so stdout is fixed.
Expected stdout: `rss perf ok\n`, exit code 0.
