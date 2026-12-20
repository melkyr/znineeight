> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_rss_dates_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_rss.zig` published dates: RSS pubDate parsed with RFC 1123 HTTP
date, Atom updated parsed with RFC 3339, raw date text preserved, defaults for
missing/empty dates, and malformed/out-of-range dates yielding unix -1 without
failing the feed.
Expected stdout: `rss dates ok\n`, exit code 0.
