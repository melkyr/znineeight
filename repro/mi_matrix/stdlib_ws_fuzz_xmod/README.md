> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

Provenance: locally authored deterministic LCG fuzz corpus (fixed seed in fixture; no external suite copied). Runs under -fsafe: random bytes with WebSocket frame-header prefixes and random chunking, both parser sides; asserts no trap/crash, sticky error stability, Closed terminal. Expected stdout: `ws fuzz ok`, exit code 0.
