# z98feed recorded fixtures

Provenance: locally authored for Task A3 (no external or vendored data).

These are deterministic raw HTTP/1.1 responses replayed by
`examples/z98/common/mock_http.zig` through `tests/feed_test.zig`, plus the
small RSS/Atom bodies used to exercise refresh, redirects, malformed input,
HTTP errors, auth, and retention. Fixtures are stored LF-only; the test driver
expands LF to CRLF when serving the recorded wire bytes. Feed fixtures use
close-delimited HTTP/1.1 responses (the client sends `Connection: close`).
