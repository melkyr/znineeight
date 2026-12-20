> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# lzw — Z98 Example

**Status:** OK

**Entry file:** `main.zig`

**Working commit:** `eb64fbaf` (Task 41 completion/errdefer cleanup)

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):**
- `-fsafe` `0a908226a016e1e9e082a8b1a6c5698e`
- `-ffast` `b4f87eafed1155fadf184c429c7e7b42`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/lzw_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/lzw_out examples/z98/lzw/main.zig
sh /tmp/lzw_out/build_target.sh linux /tmp/lzw_out/prog
printf 'c\nBANANA' | /tmp/lzw_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5s above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/lzw/main.zig | md5sum
```

## Expected Output
```
Interactive compress BANANA → 66 65 78 257 65
```
(round-trip decompress of `66 65 78 257 65` prints `BANANA`; the completion
line `LZW Operation Finished.` is printed on every exit path, including errors,
with a single error report.)

## Notes
Multi-file: `main.zig` imports `dict.zig`, `io.zig`, `compress.zig`, and
`decompress.zig`. Interactive program; `defer` is registered at the start of
`main` so the completion message is emitted on every return path, and
`compress.zig`/`decompress.zig` no longer double-report via `errdefer`.
