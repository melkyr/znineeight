> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Provenance — stdlib_xml_security_xmod

Status: **locally authored**, not copied or vendored from any external suite.

Cases cover the security scope fixed by the binding plan: predefined entities
only, validated numeric refs, DOCTYPE/internal subset skipped, no external or
custom entity resolution, plus locally authored malformed/depth boundaries.
No W3C/xmltest/OWASP corpus files are vendored; operator ruling G1/G2 permits
locally authored corpus with optional operator-supplied external dirs outside
the repo.
