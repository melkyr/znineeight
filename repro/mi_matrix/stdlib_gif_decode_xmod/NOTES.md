> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_gif_decode_xmod

GREEN fixture for `sf/src/std_gif.zig` `decode(src, arena, max_pixels)` (design
§6, §7.6). Every GIF is generated in-fixture by a small GIF writer plus an LZW
encoder; the decoder is the only consumer. Small frames are dumped fully as
`name WxH rrggbbaa...`; the 20,000-pixel dictionary cases and the 4M cap case are
condensed to dimensions/stride/first/last pixel, and every decoded image is also
checked against its source index sequence (a mismatch panics).

## Coverage

- `kwkwk`: 2x2 frame whose input `1,1,1,1` makes the LZW decoder receive a code
  equal to `next_code`, exercising the KwKwK append path.
- `width boundary`: 60 four-symbol pixels cross the 3->4->5-bit code-width
  boundaries; the encoder stats print the reached `max_next`.
- `subblock span`: the code stream is split into one-byte data sub-blocks, so
  every multi-byte code crosses at least one sub-block boundary.
- `clear 4096`: 20,000 pseudo-random four-symbol pixels fill the dictionary to
  4096, then the encoder emits a clear and rebuilds; the stats pin `full 1` and
  `max_next 4096`.
- `noclear 4096`: the same 20,000-pixel stream reaches 4096 and then freezes the
  dictionary (no clear). Both cases decode to the same pixels.
- `gct` / `lct`: one frame uses only the global colour table; another supplies a
  local colour table whose RGB values differ, proving LCT overrides GCT.
- `transparency`: a GCE marks index 1 transparent; its RGB still comes from the
  palette while alpha becomes 0, and other indices keep alpha 255.
- `interlace`: a 5x6 frame is written in the four-pass order (rows
  0,8,..; 4,12,..; 2,6,..; 1,3,..) and must decode back to top-down rows where
  pixel (x,y) has palette index `y*5+x`.
- `cap 4000000`: 4000x1000 = 4,000,000 pixels (stride 16000) is accepted and
  produces a 16,000,000-byte RGBA8 image; `4001x1000` = 4,001,000 pixels returns
  `TooLarge` from the logical screen descriptor before any palette or LZW work.
- `subframe gct` / `subframe nogct`: a 2x2 first frame at (1,1) inside a 4x4
  logical screen leaves uncovered pixels. With a GCT the border is the GCT
  background colour (entry 0) with alpha 255; without a GCT the border is
  transparent black `(0,0,0,0)` while the frame uses its LCT.
- `row cap 16384` / `row cap 16385`: a 16384-wide, 1-row GIF is accepted
  (stride 65536); width 16385 (still under the 4M-pixel cap) is the sole
  `TooLarge` reject.
- Error probes: missing GCT/LCT -> `BadTable`; LZW minimum code size 1 ->
  `BadLzw`; a broken GIF magic -> `BadHeader`.

## Row-buffer note

§6 was amended to pin the GIF source index-row cap: `w <= 16384` (wider ->
`TooLarge`). The implementation applies that reading and allocates no index row
or extra RGBA row at all: LZW indices stream straight into the output image, and
only the caller's output image lives in the arena.

RUNRC=0. Any mismatch panics; only a clean run reaches `gif decode ok`.
