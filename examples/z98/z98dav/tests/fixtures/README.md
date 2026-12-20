> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98dav recorded fixtures

Provenance: locally authored for Tasks A1 and A2 (no external/vendored data).

These are deterministic raw HTTP/1.1 responses served by
`examples/z98/common/mock_http.zig` through `tests/dav_test.zig` and
`tests/commander_test.zig`. They cover a directory-URL 301 redirect, 207
multistatus listing with display names, percent/UTF-8/relative hrefs and
propstat status, GET 200 (small/large/partial), PUT/MKCOL/MOVE creates, DELETE
204, 401/404/412/500 status mapping, redirect denial on MOVE, and a
malformed/truncated multistatus for partial exit code 4. Commander fixtures
`cmd_list_{root,conflict,sub,empty,alias,alias_sub,multi,document}.http` were locally authored for Task A2;
`tests/fixtures/golden/` holds the locally authored semantic token-grid
goldens. Fixtures are stored LF-only for clean git whitespace; the test
drivers expand each LF to CRLF when loading the recorded wire bytes.
