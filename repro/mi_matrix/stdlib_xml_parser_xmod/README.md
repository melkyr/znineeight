> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_parser_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for the
`sf/src/std_xml.zig` pull-parser contract: initial `Node.kind` none, one event
per `feed()`, empty-chunk draining, `finish()` EOF/malformed draining, sticky
malformed errors, comment/PI/CDATA events, DOCTYPE no-event skip, `attrs()` and
`Attr.resolved`, `xml:` namespace resolution, and self-closing elements.
Expected stdout: `xml parser ok\n`, exit code 0.
