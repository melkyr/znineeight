> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tls_line_xmod — TLS line reader (P5-M4D Task 7)

Deterministic stdout and rc 0. The fixture drives `std_stream.TlsLineReader`
through a scripted `ByteSource`: the source yields chosen chunk sizes, injected
would-block returns, and a negative close status.

Coverage:

- split TLS records: one line assembled from 2- and 5-byte source reads;
- would-block before a CR and after a CR, with the partial line preserved;
- would-block during a boundary-CR resolution, with `pending_cr` preserved;
- a CR landing at the 8192-byte buffer boundary: the CR is carried, the next
  LF closes the same line, and the returned prefix is 8191 bytes;
- would-block after an overflow prefix, with `overflow_cont` preserved;
- a 8192-byte line and an exact-multiple (2 x 8192) line: no spurious empty
  line after the exact multiple;
- an overlong line: an 8192-byte prefix plus an 808-byte continuation, which
  the application layer discards;
- final unterminated line, LF and CRLF stripping, and `error.Closed` after the
  source closes.

The line contract matches `FileLineReader`/`SocketLineReader`: LF and CRLF are
stripped, a final unterminated line is returned, a boundary CR is carried, an
exact-multiple overflow is carried, an overlong line returns a full-buffer
prefix plus continuation, and `error.WouldBlock` preserves all retry state.
