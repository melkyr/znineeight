> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

Provenance: locally authored (no external suite copied). Expected stdout: `ws perf ok`, exit code 0.

std_ws perf/memory gate: maskPayload and encodeClientFrame over 32 MiB >=30 MB/s using std.time.highRes()/highResFreq(), @sizeOf(WsParser)<=64 KiB. Timing asserted internally; stdout fixed `ws perf ok`.
