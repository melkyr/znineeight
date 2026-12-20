> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_image_resize_xmod

GREEN fixture for `sf/src/std_image.zig` (design §6/§7.8). It pins the
operator-approved resize/fit/rotate/sniff conventions and prints every output
image as `name WxH rrggbbaa...` rows.

## Box 4x4 -> 2x2 (pass order + truncation)

Source R (G=100, B=200, A=255):

```
1 2 2 2
0 1 2 2
5 6 10 10
7 8 10 10
```

Horizontal pass (floor per 2-pixel average) gives rows `1 2`, `0 2`, `5 10`,
`7 10`; the vertical pass then floors to R `0 2 / 6 10`. A direct 2x2 block
average would give `1 2 / 6 10`, so the fixture proves horizontal-then-vertical
per-pass truncation rather than a single block average.

## Bilinear 2x2 -> 4x4

Source R `0 4 / 8 12`, G=100, B=200, A=255. Half-pixel-center mapping with
clamped edges and 16.16 `>>16` truncation yields R:

```
0 1 3 4
2 3 5 6
6 7 9 10
8 9 11 12
```

## FIT / FILL / STRETCH

- `FIT 2x2 -> 6x3`: scaled body is 3x3, centered at x=1, so the bars are one
  black pixel on the left and two on the right (odd remainder 1/2 split).
- `FILL 5x4 -> 2x4`: cover scaling stays 5x4; crop origin is
  `floor((5-2)/2)=1`, so output R is columns 1..2.
- `STRETCH` down 4x4 -> 2x2 uses box (same golden as box); up 2x2 -> 4x4 uses
  bilinear (same golden as bilinear).

## Rotate / flip

3x2 source R `1 2 3 / 4 5 6` (G=10, B=20, A=255). `rotate90(src,0)` is
clockwise -> `4 1 / 5 2 / 6 3`; `rotate90(src,1)` is counter-clockwise ->
`3 6 / 2 5 / 1 4`; flipH `3 2 1 / 6 5 4`; flipV `4 5 6 / 1 2 3`.

## Sniff

PNG/JPEG/GIF87a/GIF89a/BMP/TGA/PNM hit; WebP, AVIF/HEIC ISO-BMFF brands, and
JPEG XL codestream/container return `unsupported`; truncated PNG, truncated
TGA, and garbage return `unknown`.

## Cap boundary

`bilinearUpscale(1x1, 2000, 2000)` allocates exactly 4,000,000 pixels and is
accepted; `4000001x1` returns `TooLarge` before allocation. The large global
arena is only for this boundary case.

RUNRC=0. Any mismatch panics; only a clean run reaches `resize ok`.
