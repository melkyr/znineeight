> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_dav_ops_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_dav.zig` request operations and security boundary: GET streaming
with caller headers, PUT streaming body + Content-Type + If-Match ETag, MKCOL,
DELETE If-Match, MOVE/COPY `Destination` percent-encoded absolute URL and
`Overwrite` T/F, Authorization supplied only via `Client.auth_value` (never
Basic constructed, caller Authorization ignored), request path re-encoding
(`%`, space, UTF-8), invalid path rejection (leading `/`, `..`, backslash,
drive prefix, control bytes), status map (200/201/204 success, 401
`AuthRequired`, 409/412 `Conflict`, 403/404/5xx `BadResponse`, redirect on
non-followable method `RedirectDenied`, transport `RedirectDenied` propagation),
`Entry.href` percent-encoding decoded once to a logical request path round-trip
(`/dav/dir/My%20File.txt` -> `dir/My File.txt` -> encoded once), and the app
local-write boundary via
`std_path83.sanitizeFilename` + `reserveUnique` collision (fixture-only file
writes; protocol itself writes no files).
Expected stdout: `dav ops ok\n`, exit code 0.
