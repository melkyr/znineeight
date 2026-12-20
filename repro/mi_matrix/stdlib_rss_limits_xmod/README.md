> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_rss_limits_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_rss.zig` errors/limits: unsupported roots, empty/truncated/
malformed XML, BadUtf8, XML error mapping, field caps (title/link 1024,
description/summary/guid 8192) with whole-feed failure, 512/513 item cap,
sticky-terminal/feed-after-finish/idempotent finish, parse inheritance, OOM,
one-allocation init, and repeated/discarded field arena-copy reuse.
Expected stdout: `rss limits ok\n`, exit code 0.
