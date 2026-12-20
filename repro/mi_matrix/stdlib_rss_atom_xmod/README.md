> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_rss_atom_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_rss.zig` Atom fields: feed/entry title, subtitle, id, updated,
summary/content precedence, link rel selection (case-insensitive alternate +
text/html preferred, first alternate, else first href), prefix-invariant Atom
namespace root, defaults, and empty content overriding summary.
Expected stdout: `rss atom ok\n`, exit code 0.
