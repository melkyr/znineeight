> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_http_put_xmod

Task 1 fixture for the streaming PUT / generic request-body API in `std_http`.

## Contract

Drives `httpPutStreamBodyOver` and `httpRequestBodyOver` through a mock transport
(no sockets). GREEN contract: deterministic byte-exact stdout `http put ok\n`
with exit code 0.

## Covered

- Request line `<METHOD> <path>?<query> HTTP/1.1`, `Host`, `Connection: close`.
- Caller headers emitted in caller order and nothing else: `Content-Range`,
  `x-archive-auto-make-bucket`, `x-archive-meta-title`. The fixture counts the
  request header lines (9: Host, Connection, 3 caller, Content-Type, Accept,
  Content-Length, Expect) and asserts no Bilibili/upos header is added.
- `Content-Type`, `Accept`, exact `Content-Length`, `Expect: 100-continue`.
- Streamed request body bytes (source hands out 3-byte slices; request body must
  be byte-exact after the blank line).
- Interim `100 Continue` is skipped; the final `308 Resume Incomplete` with
  `Range: bytes=0-4` is returned with an empty body.
- A final chunked `200` response body still streams to the `ResponseSink`.
- An invalid method (`"PU T"`) is rejected (`BadHeader`) before any write.

`httpPutStreamBodyOver` delegates to `httpRequestBodyOver` with `method="PUT"`;
existing POST/GET signatures are unchanged. No redirect/307 handling is added:
the `308 Resume Incomplete` is returned to the caller as-is.
