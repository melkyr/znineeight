# z98dav recorded fixtures

Provenance: locally authored for Task A1 (no external/vendored data).

These are deterministic raw HTTP/1.1 responses served by
`examples/z98/common/mock_http.zig` through `tests/dav_test.zig`. They cover a
directory-URL 301 redirect, 207 multistatus listing with display names,
percent/UTF-8/relative hrefs and propstat status, GET 200 (small/large/partial),
PUT/MKCOL/MOVE creates, DELETE 204, 401/404/412/500 status mapping, redirect
denial on MOVE, and a malformed/truncated multistatus for partial exit code 4.
Fixtures are stored LF-only for clean git whitespace; `dav_test.zig` expands
each LF to CRLF when loading the recorded wire bytes.
