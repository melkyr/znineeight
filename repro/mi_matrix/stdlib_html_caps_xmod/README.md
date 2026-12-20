> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_html_caps_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_html.zig`: HtmlError mapping, empty doc, per-span 8192, total text
262144, blocks 4096, inline spans 256 (257th), links 256, href 1024 decoded
raw before base resolution, table 256x64 limits, document-order cap precedence,
cap-before-allocation, and OOM.
Expected stdout: `html caps ok\n`, exit code 0.
