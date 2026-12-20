> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_dav_propfind_xmod

Provenance: locally authored (no external suite copied). GREEN fixture for
`sf/src/std_dav.zig` PROPFIND/multistatus streaming semantics: 207 responses,
namespace-URI matching (arbitrary prefixes/default namespace), multiple
propstat merge, propstat 404 properties retained as missing, non-2xx response
skipped, missing href skipped, status text forms (`HTTP/1.1 200 OK`,
`HTTP/1.0 200`, bare `200`), percent-decoded display names, absolute/relative/
`%20`/UTF-8 href normalization, collection trailing slash, cross-host href
`BadResponse`, invalid content length -> 0, ETag quotes preserved, href >2048
`EntryTooLarge`, >4096 entries `TooManyEntries`, emit callback error abort, and
malformed/non-multistatus body `BadResponse`. Protocol writes no files.
Expected stdout: `dav propfind ok\n`, exit code 0.
