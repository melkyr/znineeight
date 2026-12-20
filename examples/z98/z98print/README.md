> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98print

Native IPP print client for Z98 (P5-M4D Task 18).

## Usage

```sh
z98print --list ipp://cups.local
z98print --attrs ipp://cups.local/printers/office
z98print --printer ipp://cups.local/printers/office --file page.txt
z98print --printer ipps://cups.local:631/printers/office --file photo.png
z98print
```

The no-argument form opens the full-screen printer/file picker. `ipp://` maps
to plain HTTP on port 631; `ipps://` maps to TOFU TLS on port 631.

## Picker

- The address field accepts `ipp://` or `ipps://`; Enter (or the List button)
  queries the server and fills the printer list.
- `F1` opens a focus-trapped help overlay (close with `F1`/`Esc`/`Enter`) with
  the z98print key map, CLI/commands, and 16-token colour legend. The picker
  hint and status row advertise `F1 help`; no slash commands are used.
- Selecting a printer shows its advertised document formats in the options
  list. `Auto (best)` keeps the negotiation order; choosing a format overrides
  it for the next job.
- The file field names the source document. Print runs as a timer-driven state
  machine: attributes, Validate-Job, Print-Job, then Get-Job-Attributes. The
  progress row shows a bar and the current phase.
- Cancel sends a real Cancel-Job once Print-Job has produced a job URI; before
  submission it aborts the pending stage instead. Cancel no longer closes the
  picker.
- IPPS shows a modal for first-contact, expired, and changed pins with the
  host/port, SHA-256 fingerprint, first-seen, and not-after values. First and
  expired pins are persisted only when Accept is chosen; rejecting leaves
  `known_hosts.ini` untouched. A changed pin is a hard block: the request is
  never sent and a delivered Accept is ignored.
- The picker uses the shared Tasks 5-9 UI substrate, including the solarized
  default theme and grid persistence.

## Behaviour

- CUPS printer discovery (`CUPS-Get-Printers`) and printer attributes
  (`Get-Printer-Attributes`).
- Validate-Job, Print-Job, progress through `Get-Job-Attributes`, and
  Cancel-Job. Request ids are nonzero and strictly increasing.
- Plain IPP uses the opt-in bounded `Expect: 100-continue` std_http API.
  A 401 response is reported as a transport failure.
- Text files are rendered as Level 2 PostScript text through `std_ps`.
- Images are decoded with the frozen `std_image` decoders and negotiated as
  PNG (`std_pngenc`), JPEG pass-through, or PWG Raster (`std_pwg` row
  streaming). An image sent to a PostScript-only printer is unsupported, and
  a non-JPEG source is never labeled as JPEG. The app caps decoding at
  1,000,000 pixels so the 4 MiB image arena always covers RGBA output.
- Source files are read to EOF; a file larger than the 2 MiB input buffer is
  rejected explicitly instead of being silently truncated.
- IPPS uses `examples/z98/common/tls_http.zig` and `std_tls` in TOFU mode:
  `timeEnsure` runs before connecting and its Unix time is copied into the TLS
  config. The peer fingerprint is pinned per `(host, port)` and verified on
  every IPPS request connection; a changed fingerprint is a hard block before
  the IPP request is sent. CertificateVerify/key possession is still enforced.
  Pins are plaintext at rest in `known_hosts.ini`.
- No screen capture and no resident spooler.

### Image decoder policy

The frozen `std_png` decoder accepts a complete PNG and rejects both a
truncated stream and bytes after IEND (the latter is a bad chunk). `z98print`
surfaces that policy unchanged: `truncated.png` is rejected and trailing bytes
after IEND are rejected. PNM and JPEG inputs are decoded and renegotiated
(PNM to PNG; JPEG passes through when the printer advertises `image/jpeg`).

## Exit codes

| code | meaning |
| --- | --- |
| 0 | completed |
| 1 | aborted, cancelled, or timed out (Cancel-Job, rejected validate, incomplete job timeout, hard-blocked pin mismatch) |
| 2 | bad arguments or unreadable source file |
| 3 | transport failure (including HTTP 401 and failed job progress) |
| 4 | unsupported or rejected format/document (text over 60 lines, PostScript-only image, truncated or trailing-byte image, unsupported image/format, oversized file) |

## Test tier

`tests/tier_print.sh` builds the app as a no-CRT Windows PE32, builds the
separate replay harness `tests/z98print_harness.zig` (which imports the
production `ipp_client.zig`/`format.zig`/`app.zig` modules and owns the mock
transport provider, recorded-script replay, test events, and self-tests), runs
the Win9x import gate and production BSS check, and replays recorded HTTP/IPP
fixtures under Wine/Xvfb. No live network, capture, or Win98 hardware is
claimed. `--test-events` uses the global 14-field UiEvent format and belongs to
the test harness only; production `z98print` rejects it. The tier covers CLI
command replay plus picker cases that type the URL/file through the edit
widgets, click the printer list and buttons, drive the timer state machine, and
exercise the first/expired/mismatch TOFU modals. It also replays the `F1` help
overlay (open, `F1`/`Esc`/`Enter` close, focus trap, key map, CLI/commands,
16-token legend, help over a TOFU modal) and verifies the token grid is
restored after close.
