> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_dav_redirect_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_dav.zig` self-enforced redirect loop over `TransportFactory` +
non-following `httpRequestOver`: `DAV_REDIRECT`/`NO_FOLLOW` exact fields,
301/302/307/308 method preservation, 303 -> GET, relative/absolute Location
resolution, hop cap 5 (5 followed + success passes, 6th denied), missing/empty
Location `BadResponse`, same-host pin (case-insensitive host, port may change,
`www.` mismatch denied), https latch (http->https upgrade allowed with auth
retained; https->http and post-latch downgrade denied before request), cross-
host denied before request, Authorization rebuilt every hop from
`Client.auth_value`, and redirect status on PUT/DELETE/MKCOL/MOVE/COPY denied
(`RedirectDenied`).
Expected stdout: `dav redirect ok\n`, exit code 0.
