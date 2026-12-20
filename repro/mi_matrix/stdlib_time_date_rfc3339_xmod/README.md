> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_time_date_rfc3339_xmod

Provenance: locally authored (no external suite or third-party corpus copied).

GREEN fixture for `sf/src/std_time.zig` `parseRfc3339`: UTC `Z`/`z` and
lowercase `t`, fractional seconds truncated to whole seconds, numeric
`+HH:MM`/`-HH:MM` offsets, leap day, epoch/max bounds, and malformed or
out-of-range rejection. Expected stdout ends with `rfc3339 ok`, exit code 0.
