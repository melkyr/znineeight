> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_carry_xmod

Provenance: locally authored XML corpus (no external suite copied). GREEN
exhaustive carry-split fixture: canonical event transcripts (consecutive text
events concatenated) must hash identically when fed whole, one byte at a time,
or split into two chunks at every byte offset. Corpus covers BOM/declarations,
comments, CDATA, PI, DOCTYPE internal subsets, entities/charrefs, attribute
quotes/normalization, namespace scopes, UTF-8 multibyte tokens, and Latin-1
transcoding. Expected stdout: `xml carry ok\n`, exit code 0.
