> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_epub_limits_xmod

Provenance: locally authored (no external suite copied). Deterministic PKZIP
archives generated in-fixture by `../stdlib_epub_zipgen.zig`; random fuzz bytes
use a fixed LCG seed. GREEN fixture for `sf/src/std_epub.zig`: missing and
malformed container/OPF, versions, duplicate manifest ids, missing spine idref,
traversal/absolute/drive/backslash/percent-dotdot entry rejection, duplicate
entries, `./`/`//` normalization, entry count/name caps, archive/chapter caps,
media-type/missing-entry/CRC extraction error mapping, OOM, archive cap before
ZIP parse, and deterministic fuzz under `-fsafe`. Expected stdout:
`epub limits ok\n`, exit code 0.
