> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ps_xmod

Task 12 fixture for the pure `std_ps` Level 2 text PostScript renderer
(P5-M4D design §6.9).

## Contract

Drives the renderer with caller-provided buffers only (no files, no allocation,
no app state). GREEN contract: deterministic byte-exact stdout is the rendered
document with exit code 0. Any mismatch increments `g_fail` and calls `@panic`.

The pinned document is:

```postscript
%!PS-Adobe-3.0
%%BoundingBox: 0 0 612 792
%%Pages: 1
%%EndComments
/Courier findfont 10 scalefont setfont
0 780 moveto
(Hello \(world\) \\ ok) show
12 744 moveto
(A\(B\)\\C) show
24 768 moveto
() show
showpage
%%Trailer
%%EOF
```

## Covered

- `psBegin` Level 2 header (`%!PS-Adobe-3.0`, `%%BoundingBox`, `%%Pages`,
  `%%EndComments`) and Courier selection at `font_size_pt`.
- `psText` `moveto`/`show` lines, including an empty string and two lines whose
  text contains `(`, `)`, and `\`.
- Escaping: each of `(`, `)`, and `\` gains one backslash; the generated line
  bytes are checked directly in addition to the stdout golden.
- Top-left cell conversion: `x_pt = x_cells * cell_w_pt`;
  `y_pt = height_pt - (y_cells + 1) * cell_h_pt`. The cell baseline sits on the
  bottom edge of the addressed cell, so cell `(0,0)` maps to the first row.
- `psEnd` `showpage`, `%%Trailer`, and `%%EOF`.
- Append-by-slice use: each call writes from the start of the caller slice and
  returns its byte count; the fixture advances the offset between calls.
- Too-small output buffers: `psBegin`, `psText`, and `psEnd` each return `null`
  for an exact-length-minus-one buffer.

## Semantics pinned

- No allocation; every function writes into the caller's slice. A call that
  cannot fit its complete output returns `null`.
- The header uses the page width/height in `%%BoundingBox` and `font_size_pt`
  for `/Courier findfont <n> scalefont setfont`.
- Text is emitted as one parenthesized PostScript string per line; only `(`,
  `)`, and `\` are escaped, each with a single backslash.
- PostScript's origin is bottom-left, so the top-left cell row index is flipped
  with `height_pt` and `cell_h_pt`.
