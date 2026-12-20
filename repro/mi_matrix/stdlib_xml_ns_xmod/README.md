> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_ns_xmod

Provenance: locally authored namespace cases (no W3C/xmltest suite vendored;
see PROVENANCE.md). GREEN fixture for URI-based namespace resolution, prefix
invariance, default undeclaration, shadowing/scope pop, implicit `xml` prefix
and reserved bindings, xmlns attrs consumed, URI 1024/1025 limit, 8/9 namespace
declarations per scope, and 32/33 namespace scope depth. Expected stdout:
`xml ns ok\n`, exit code 0.
