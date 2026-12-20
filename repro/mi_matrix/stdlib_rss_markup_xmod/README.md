> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_rss_markup_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_rss.zig` retained-markup boundary: RSS escaped HTML and real nested
markup, Atom content type xhtml canonical re-serialization (local names only,
prefixes and xmlns dropped, namespace-qualified attrs dropped, unprefixed attrs
double-quoted in source order, entities decoded once, whitespace preserved,
nesting preserved), and std_html consumption boundary.
Expected stdout: `rss markup ok\n`, exit code 0.
