# p5m5 perf drivers

Locally authored metric drivers invoked by `scripts/stdlib/p5m5_perf.sh`.
Each driver prints `METRIC <name> value=<n> unit=<u> threshold=<t> PASS|FAIL`
lines and exits nonzero on FAIL. Timing uses `std.time.highRes()` /
`std.time.highResFreq()`; memory values are arena+GPA high-water (not RSS).
Thresholds follow G4/R16: XML >=3 MB/s; flow 50 KB <=60 ms and <=200 KB;
DAV 1000-entry PROPFIND <=300 ms and <=64 KB; WS mask >=30 MB/s; RSS 100
items <=60 ms; apps peak <3 MB. The `apps` driver measures representative
app-shaped stdlib workloads (A7 measures the built apps).
