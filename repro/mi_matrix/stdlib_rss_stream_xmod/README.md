> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_rss_stream_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_rss.zig` streaming/incremental materialization: byte/odd/small
chunked feeding across tags and entities, fields and items materialized during
feed before finish, finish sealing with no allocation, fixed parser size, and
feed-after-finish terminal rule.
Expected stdout: `rss stream ok\n`, exit code 0.
