> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_png_decode_xmod

GREEN fixture for `sf/src/std_png.zig` `decode(src, arena, max_pixels)` (design
§7.3). Every PNG is generated in-fixture (signature, real CRC-32 over each chunk
type+data, and a stored-block zlib stream); the decoder is the only consumer.
Small images are dumped as `name WxH rrggbbaa...`; the cap boundary is condensed
to dimensions, stride, and first/last pixel.

## Coverage

- Gray color type 0 at 1/2/4/8 bits: sub-byte samples are extracted MSB-first
  and scaled to 8 bits (1-bit -> 0/255, 2-bit -> *85, 4-bit -> *17).
- Palette color type 3 at 1/2/4/8 bits: each depth has a real PLTE and multiple
  indices (`pal1 trns`, `pal2`, `pal4`, `pal8`); palette bounds are enforced.
  `pal1 trns` carries a 2-entry palette with `tRNS` alpha `{0,128}`
  (index 0 -> alpha 0, index 1 -> alpha 128).
- RGB (type 2), gray+alpha (type 4), and RGBA (type 6) at 8 bits.
- 16-bit inputs (`rgb16`, `gray16 key`, `rgba16`, `gray+alpha16`) emit only the
  high byte of each sample.
- `tRNS` color keys: 8-bit and 16-bit RGB key (`rgb key`, `rgb16 key`) and a
  16-bit gray key (`gray16 key`); a matching sample becomes alpha 0, otherwise
  255. The 16-bit key compares the full 16-bit sample, not the emitted high byte.
- `filters` is a 2x5 RGBA8 image whose five rows use filter bytes 0..4 in order
  (None/Sub/Up/Average/Paeth) with filter bpp = 4. The expected pixels are the
  original unfiltered RGBA rows.
- `concat idat` splits one zlib stream into 3-byte IDAT chunks; `chunk split`
  splits it one byte per IDAT, so the stream crosses many chunk boundaries.
- Cap: `16000x250` 1-bit gray (4,000,000 pixels, rowbytes 2000) is accepted and
  produces a 16,000,000-byte RGBA8 image (stride 64,000); `1x4000001`
  returns `TooLarge` from IHDR. `4097x1` RGBA8 has rowbytes 16388 > 16384 and is
  also `TooLarge` under the row-streaming row cap.

RUNRC=0. Any mismatch panics; only a clean run reaches `png decode ok`.
