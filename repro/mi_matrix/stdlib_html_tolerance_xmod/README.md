> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_html_tolerance_xmod

Hidden `base`/placeholder handling is pinned before document-base/unsupported
processing.

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_html.zig`: tolerance (comments/PIs, script/style/head drop,
malformed fragments, unquoted attrs, duplicate FIRST wins, void tags/hr,
omitted closes), display:none inheritance, entities/UTF-8, MathML/SVG/ruby
placeholders, and xml:base/document base link resolution.
Expected stdout: `html tolerance ok\n`, exit code 0.
