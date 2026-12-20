> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_iso8601_xmod — ISO8601 UTC formatting

GREEN fixture for M4C Task 4 (plan: `docs/superpowers/plans/2026-12-07-z98-p5-m4c-publish-apps-plan.md`).

## Contract exercised

- `formatIso8601Utc(unix: i64, out: []u8) ?[]const u8` returns exactly 20 bytes
  `YYYY-MM-DDTHH:MM:SSZ`.
- `formatIso8601UtcMillis(unix: i64, out: []u8) ?[]const u8` returns exactly 24
  bytes `YYYY-MM-DDTHH:MM:SS.000Z` (no sub-second source; millis fixed `000`).
- Both reuse `civilFromDays`; fixed width; no allocation; no locale.
- Buffer requirements per the plan: at least **21 bytes** for the seconds form
  and at least **25 bytes** for the `.000Z` form (one extra byte over the 20/24
  payload so callers can NUL-terminate). A shorter buffer returns `null` and
  writes **nothing** (verified with a 0xAA sentinel fill).
- Values outside the std_time window (`0..2147483647`, i.e. pre-1970 or past the
  2038 signed-32-bit bound) return `null`. Range matches `unixToSystemTime`.

## Samples

| unix | seconds / millis |
|---|---|
| 0 | `1970-01-01T00:00:00Z` / `...T00:00:00.000Z` |
| 946684800 | `2000-01-01T00:00:00Z` |
| 1767225600 | `2026-01-01T00:00:00Z` |
| 951827696 | `2000-02-29T12:34:56Z` (leap day 2000) |
| 2147483647 | `2038-01-19T03:14:07Z` (max) |

Reject probes: `-1` (pre-1970) and `2147483648` (first value past the 2038
bound). Too-small probes: seconds with a 20-byte slice and millis with a
24-byte slice, both expecting `null` and no bytes written.

Expected stdout is byte-exact and deterministic; the harness runs it three
times.
