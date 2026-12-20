> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_rss_rss_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_rss.zig` RSS 2.0 fields: channel metadata, item title/link/guid/
description/pubDate, entity decoding once, escaped HTML and CDATA markup
retention, defaults for missing/empty fields, self-closing items, comment/PI
skip, prefix-invariant rss root, and empty channel.
Expected stdout: `rss rss ok\n`, exit code 0.
