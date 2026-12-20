> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_image_font_blend_xmod

GREEN fixture for `sf/src/std_image.zig` (design §7.8). It pins the approved
blend and private-font conventions.

## blendOver

`blendOver` is straight-alpha source-over with opaque output:
`out.c=(src.c*sa+dst.c*(255-sa))/255`, `out.a=255`, integer truncation.

- Pixel 0: `dst=(100,50,200,111)`, `src=(200,250,10,128)` gives
  `R=(25600+12700)/255=150`, `G=(32000+6350)/255=150`,
  `B=(1280+25400)/255=104`, `A=255` -> `969668ff`.
- Pixel 1: `src alpha=255` replaces the destination and forces `A=255` ->
  `070809ff`.

## drawText8x16

`rgb` packs R in bits 0..7, G in 8..15, B in 16..23 (matching
`std_gfx_pal.rgb`). Glyph pixels use true source-over compositing including the
destination alpha channel (integer, truncating):

```
inv = 255 - sa
tmp_da = (da * inv) / 255
out_a = sa + tmp_da
if out_a == 0: out_r = out_g = out_b = out_a = 0
else: out_c = (src_c * sa + ((dst_c * tmp_da) / 255)) / out_a
```

Top-left anchor, advance `8*scale`, and bytes outside ASCII 32..126 draw a
space.

- Scale 1: glyph `I` (VGA8.F16, 24 set pixels) with `rgb=0x00332211`,
  `alpha=255` over dst alpha 200 gives `tmp_da=0`, `out_a=255`, so set pixels
  become `112233ff`; empty `(2,3)` stays background.
- Scale 2: same glyph with `rgb=0x0000FF00`, `alpha=128`, dst `(10,20,30,200)`
  gives `tmp_da=(200*127)/255=99`, `out_a=227`, `R=0`,
  `G=(32640+1980/255)/227=143`, `B=0` -> `(0,143,0,227)` / `008f00e3`
  for each of the 96 set pixels.
- Advance: `"II"` on a 17x16 canvas gives 48 set pixels; the second glyph
  starts at x=8 so `(10,2)` is ink and `(8,2)` is background.
- Non-printable bytes 31 and 127 draw spaces, leaving all 128 pixels unchanged.
- Fractional anchor is app-side policy and is deliberately not tested here.

RUNRC=0. Any mismatch panics; only a clean run reaches `font ok`.
