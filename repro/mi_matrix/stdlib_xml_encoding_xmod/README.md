> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_encoding_xmod

Provenance: locally authored cases (no external suite copied). GREEN fixture
for UTF-8 BOM strip, UTF-16/32 BOM `UnsupportedEncoding`, accepted declaration
encodings UTF-8/ISO-8859-1 case-insensitive and withdrawn aliases rejected, BOM
conflict `Malformed`, Latin-1 to UTF-8 transcoding, strict RFC 3629
`validateUtf8`, declaration whitespace/version grammar, and `decodeEntities`
(predefined/numeric/errors/cap-before-allocation/exact-output-allocation/OOM).
Expected stdout: `xml encoding ok\n`, exit code 0.
