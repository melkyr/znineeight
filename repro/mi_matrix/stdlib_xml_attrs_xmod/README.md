> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_attrs_xmod

Provenance: locally authored cases (no external suite copied). GREEN fixture
for attribute CDATA normalization (literal space/tab/LF/CR each become one
space, no collapse/trim; character references are not normalized again),
predefined entities, numeric refs, quote styles, `Attr.resolved`, xmlns
consumption, unprefixed attr namespace, expanded-name duplicate detection, and
malformed attribute syntax. Expected stdout: `xml attrs ok\n`, exit code 0.
