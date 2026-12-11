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
| 1 | aborted or cancelled |
| 2 | bad arguments |
| 3 | transport failure |
| 4 | unsupported format |

## Test tier

`tests/tier_print.sh` builds the app as a no-CRT Windows PE32, runs the Win9x
import gate, and replays recorded HTTP/IPP fixtures under Wine/Xvfb. No live
network, capture, or Win98 hardware is claimed. `--test-events` is test-only
and uses the global 14-field UiEvent format.
