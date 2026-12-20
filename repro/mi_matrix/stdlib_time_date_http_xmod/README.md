> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_time_date_http_xmod

Provenance: locally authored (no external suite or third-party corpus copied).

GREEN fixture for `sf/src/std_time.zig` `parseRfc1123HttpDate`: RFC 1123
IMF-fixdate HTTP-date (`Sun, 06 Nov 1994 08:49:37 GMT`) known epochs,
epoch/max bounds, leap day, malformed/out-of-range rejection, weekday mismatch,
and fixed 29-byte shape. Expected stdout ends with `rfc1123 ok`, exit code 0.
