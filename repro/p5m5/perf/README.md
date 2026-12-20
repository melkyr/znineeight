> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# p5m5 perf drivers

Locally authored metric drivers invoked by `scripts/stdlib/p5m5_perf.sh`.
Each driver prints `METRIC <name> value=<n> unit=<u> threshold=<t> PASS|FAIL`
lines and exits nonzero on FAIL. Timing uses `std.time.highRes()` /
`std.time.highResFreq()`; memory values are arena+GPA high-water (not RSS).
Thresholds follow G4/R16: XML >=3 MB/s; flow 50 KB <=60 ms and <=200 KB;
DAV 1000-entry PROPFIND <=300 ms and <=64 KB; WS mask >=30 MB/s; RSS 100
items <=60 ms; runtime app peak <3 MB, with the A5 EPUB import exception
<5 MiB (`5242880` bytes). The `apps` driver measures production app-core
workloads at tier sizes: production ui.State + 1000-entry PROPFIND in the
512 KiB DAV work arena, production reader state + 2 MiB GPA work arena with
100-item RSS and 50 KiB HTML layout, and production z98epub library import of
the cap-sized/metadata-heavy fixtures in the 2944 KiB GPA workspace (A7
measures the built apps).
