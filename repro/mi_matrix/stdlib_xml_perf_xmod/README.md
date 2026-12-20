> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_perf_xmod

Provenance: locally authored performance/size gate (no external suite copied).
Measures streaming parsing of 4 MiB of payload with
`std.time.highRes()/highResFreq()` and requires >=3 MB/s, plus
`@sizeOf(Parser) <= 16384`. Timing is asserted internally and not printed, so
stdout is fixed. Expected stdout: `xml perf ok\n`, exit code 0.
