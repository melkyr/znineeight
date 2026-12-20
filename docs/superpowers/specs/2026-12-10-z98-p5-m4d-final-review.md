# P5-M4D Native Clients — Final Review Evidence

Date: 2026-12-11
Branch: `p5/m4d-native-clients`
Base: `4d2a7e83`
Reviewed head: `f2efc2d2` (34 commits), final fix head: `9cb2601e`

## Verdict

Whole-branch independent review: **With fixes**.
Single Important finding: IRC overlong line prefix leak when the 8192nd byte is CR.
Fix `9cb2601e` (`fix(p5m4d): discard CR-boundary IRC overflow`); scoped re-review verdict: **ADDRESSED**, no new Critical/Important.

Final status: code-complete; no Critical/Important findings remaining.

## Seed and gates

- Seed: **v176**
- Fixed point: `1a42993a219f5f402bd906503ba814d5`
- Library: 112 std files / 111 `std_*.zig` / 17 re-exports / by-path 94 = 82 + 11 + 1
- Fixture pin: **444 dirs**
- Full gate: 444 PASS / 0 FAIL; crosscheck 10/10; binding OK; emit 9/9; safe gates PASS
- Seed archive, zip, manifest and lib byte-identity verified in Task 14B
- No stdlib edits after seed v176

## Part A

- `std_ui`: contracts, dock layout, dirty diff/frame skip/scroll, widgets/focus/modal/input
- `std_gfx`: `gfxScroll`, GDI `ScrollDC`, DirectDraw fallback, 100x40 sizing
- `std_tls`: TOFU trust mode, peer fingerprint/not-after, CertificateVerify preserved
- `std_stream`: `TlsLineReader`
- `std_http`: opt-in bounded `100-continue`
- Codecs: `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, `std_pwg`
- D38 recurrence fixed with `UI_MAX_CELLS` / `GFX_MAX_CELLS` / `QR_MAX_CELLS`; no import-order reliance

## Part B

- `examples/z98/common`: `ui_gfx`, `text_fold`, `PixelSource` (PNM neutral, GDI Windows-only)
- `z98gem`: Gemini/TLS/TOFU client with recorded tier
- `z98irc`: TLS 1.3-only IRC client with CAP/SASL, RLE ring, credential handling
- `z98print`: IPP/IPPS print client with TOFU, PWG fallback, exit codes
- `z98shot`: PixelSource integration
- Kit/docs: v176, 444 dirs, source-only kit, import gates, matrix 30/30, corpus recorded

## Deferred minors

Final review triaged all ledger-deferred minors as safe-defer. Notable residuals:

- 16 KiB pin stores can truncate a 64-host store
- Expired IPPS pin auto-continues without explicit operator opt-in
- PostScript text rendering caps at 60 lines
- Transport-internal 15 s wait can exceed a caller 100-continue deadline
- Credential-hygiene script parenthesis heuristic can miss an unbalanced literal

## Operator gate

Hardware/Win98, OWC/MSVC, live Gemini/Libera/CUPS, real printers, and live network behavior remain operator-only **PENDING**.

No push, no remote merge, no hardware claim.
