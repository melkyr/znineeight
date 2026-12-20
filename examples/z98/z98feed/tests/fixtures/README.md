> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98feed recorded fixtures

Provenance: locally authored for Tasks A3/A4 (no external or vendored data).

These are deterministic raw HTTP/1.1 responses replayed by
`examples/z98/common/mock_http.zig` through `tests/feed_test.zig` and
`tests/reader_test.zig`, plus the small RSS/Atom bodies used to exercise
refresh, redirects, malformed input, HTTP errors, auth, and retention. Fixtures
are stored LF-only; the test driver expands LF to CRLF when serving the
recorded wire bytes. Feed fixtures use close-delimited HTTP/1.1 responses (the
client sends `Connection: close`).

Task A4 additions (locally authored):

- `reader_atom_xhtml.http` — Atom entry with `content type="xhtml"` used to
  exercise `std_rss` canonical markup retention and `std_html`/`std_flow`
  preview rendering.
- `reader_events.txt` — 14-field `common/ui_replay.zig` event records replayed
  by the reader driver.
- `golden/{main,help,add,confirm}.{screen,tokens}` — task-authored semantic
  token-grid goldens emitted from `std_ui`'s own Cell buffer (see
  `golden/README.md`).
