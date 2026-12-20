> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tga_decode_xmod

GREEN fixture for `sf/src/std_tga.zig` `decode(src, arena, max_pixels)` (design
§6, §7.7). Every TGA is generated in-fixture (18-byte header, optional image ID,
optional colour map, encoded pixel stream). Small images are compared byte for
byte against an explicit RGBA8 source and dumped as `name WxH rrggbbaa...`; the
4M cap boundary and the RLE cases are condensed to dimensions/stride/edges.

## Coverage

- `cmap24`: type 1, 8-bit indices, 4-entry 24-bit BGR palette, and a non-empty
  image-ID field that must be skipped. `cmap32`: 32-bit BGRA palette, including
  alpha 0 and 128.
- `gray8`: type 3, 8-bit gray -> R=G=B, alpha 255. `gray16`: type 3, 16-bit
  gray+alpha.
- `rgb24 bottom-up` / `rgb24 top-down`: the same logical 24-bit BGR image with
  descriptor bit 5 clear/set, proving both vertical origin conventions decode to
  the same top-down RGBA8. `rgb24 right origin`: descriptor bit 4 set, proving
  the horizontal right-to-left origin is mirrored back.
- `rgba32`: type 2, 32-bit BGRA with alpha 0/40/128/255.
- `rgb16 5551`: type 2, 16-bit 1-bit-alpha 5551. Channels are expanded by bit
  replication `(v << 3) | (v >> 2)`; descriptor bit 15 maps to alpha 255 when
  set and 0 when clear.
- `rle9 cmap run`: type 9, one run packet of 12 identical colour-mapped pixels in
  a 2x6 image, so the packet crosses every scanline.
- `rle10 rgb run`: type 10, one 12-pixel run packet in a 3x4 image crossing rows.
- `rle11 gray raw`: type 11, an alternating stream becomes one 12-pixel raw
  packet in a 3x4 image crossing rows.
- `tga 2.0 footer`: a 26-byte TRUEVISION-XFILE footer after the pixel data is
  ignored.
- `cap 4000000`: 4000x1000 24-bit is accepted and yields a 16,000,000-byte
  RGBA8 image; `4001x1000` (4,001,000) returns `TooLarge` from the header.
- Error probes: <18-byte header -> `BadHeader`; image type 4 -> `Unsupported`;
  type 3 at 24 bpp -> `Unsupported`; truncated pixel data -> `BadHeader`.

## Decisions and limits

- Unsupported type/depth/colour-map combinations are cleanly `Unsupported`; a
  colour-mapped type must carry a non-empty map and a true-colour/gray type must
  not declare one, else `BadHeader`.
- Colour-map `first-index` is honoured and every index is bounds-checked; an
  out-of-range index is `BadHeader`.
- Only the output image is allocated from the arena. §6's 16 KiB row-buffer cap
  names PNG/GIF only, so no extra TGA row cap is invented; RLE packets are
  consumed row-wise with the packet cursor surviving row boundaries.

RUNRC=0. Any mismatch panics; only a clean run reaches `tga decode ok`.
