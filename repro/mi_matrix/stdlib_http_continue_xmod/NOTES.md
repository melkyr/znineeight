> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_http_continue_xmod

Task 8 fixture for the opt-in bounded `Expect: 100-continue` path in
`std_http` (`httpRequestBodyContinueOver`).

## Contract

Drives `httpRequestBodyContinueOver` through a mock transport (no sockets).
GREEN contract: deterministic byte-exact stdout `http continue ok\n` with exit
code 0.

## Covered

- `100 Continue` then final `200`: headers are sent first; the mock records the
  request body length at the first transport read (must be 0) and the response
  offset when the body first appears (must be at/after the fully consumed
  `100 Continue` head). The exact request body (`hello`) is streamed after the
  100 and the final `200 ok` response is parsed.
- Final response (`200`) before `100`: the request body source is never read and
  no body bytes are written; the early response is returned.
- Early `401 Unauthorized` before `100`: no body is sent and the 401 status is
  returned.
- Waiting seam returns `false` (timeout/not-readable): fail closed with
  `error.Timeout`, no transport read, no body, transport closed once.
- Binary POST payload containing `0x00`/`0xff`/`0x80`: exact `Content-Length`,
  `Content-Type: application/ipp`, and byte-exact body after a `100`, then a
  `401` challenge is parsed.
- Regression: existing `httpRequestBodyOver` and `httpPutStreamBodyOver` keep
  their immediate-body behavior (the body is written before the first transport
  read even when no `100` is sent).

## Notes

The wait seam is called before every transport read with the remaining caller
deadline; this fixture asserts the first call receives at most the caller
`timeout_ms`. No TLS is involved and no sockets are opened.
