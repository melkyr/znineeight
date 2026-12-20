> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_xml_limits_xmod

Provenance: locally authored limit cases (no external suite copied). GREEN
fixture pinning `@sizeOf(Parser) <= 16384`, name 256/257, attrs 64/65, raw text
chunks <=8192 split only at UTF-8 code point boundaries, attr value 8192/8193,
and comment/CDATA/PI 8 KiB scratch caps. Expected stdout: `xml limits ok\n`,
exit code 0.
