> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_security_xmod

Provenance: locally authored security/malformed cases (no external suite
copied; see PROVENANCE.md). GREEN fixture proving DOCTYPE internal subsets are
skipped without parsing declarations, custom/external entities are never
resolved (XXE/billion-laughs remain unknown-entity Malformed), depth 64/65,
predefined/numeric reference bounds, `]]>` rejection in CharData, comments/PIs,
and unclosed constructs at EOF. Expected stdout: `xml security ok\n`, exit code
0.
