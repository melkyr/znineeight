> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_dav_perf_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for the
`std_dav` streaming budget: a 1000-entry PROPFIND multistatus response over a
recorded transport must stream all entries in <=300 ms (measured with
`std.time.highRes()/highResFreq()`) and the resident listing allocation
(`arena.used`, which includes the fixed 32 KiB HTTP transport buffer) must stay
<=64 KiB. Timing is not printed; a slow host panics.
Expected stdout: `dav perf ok\n`, exit code 0.
