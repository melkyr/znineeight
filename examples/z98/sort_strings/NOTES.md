> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# sort_strings — Z98 Example

**Status:** OK

**Entry file:** `sort_strings.zig`

**Working commit:** `9d029c2e`

**MD5 (`--dump-c89`, seed `zig1_5_clean` v179):** `-fsafe` `7694907faf1a56b849cf3c1a7fad05da`, `-ffast` `584dca1c5cdc7f6da42c6c5e4510f5e6`

## Build Recipes

### seed zig1_5_clean (Linux build + run) — binding
```bash
mkdir -p /tmp/demo_out
timeout 120 /path/to/zig1_5_clean -fsafe -o /tmp/demo_out examples/z98/sort_strings/sort_strings.zig
sh /tmp/demo_out/build_target.sh linux /tmp/demo_out/prog
/tmp/demo_out/prog
```

### seed zig1_5_clean (dump C89) — for the MD5 above
```bash
/path/to/zig1_5_clean -fsafe --dump-c89 examples/z98/sort_strings/sort_strings.zig | md5sum
```

## Expected Output
```
Original: banana apple cherry date
Sorted strings: apple banana cherry date
```

## Notes
Entry file is `sort_strings.zig`, NOT `main.zig`.
[F4 2026-08-08: `__bootstrap_print` extern → `std.io.print` (via local `std.zig`/`std_io.zig`/`std_arena.zig` copies).]
